import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'background_removal.dart';

/// Changes only pixels inside the circle whose original RGB is close to the clicked color.
int editMask(
  Uint8List original,
  Uint8List mask,
  int width,
  int height,
  int cx,
  int cy,
  int radius,
  int tolerance,
  bool restore,
) {
  if (original.length != width * height * 4 ||
      mask.length != width * height ||
      cx < 0 ||
      cy < 0 ||
      cx >= width ||
      cy >= height ||
      radius < 0 ||
      tolerance < 0) {
    throw ArgumentError('Invalid brush parameters');
  }
  final center = (cy * width + cx) * 4;
  final limit = tolerance * tolerance * 3;
  var changed = 0;
  for (
    var y = math.max(0, cy - radius);
    y <= math.min(height - 1, cy + radius);
    y++
  ) {
    for (
      var x = math.max(0, cx - radius);
      x <= math.min(width - 1, cx + radius);
      x++
    ) {
      if ((x - cx) * (x - cx) + (y - cy) * (y - cy) > radius * radius) continue;
      final index = y * width + x, i = index * 4;
      final dr = original[i] - original[center];
      final dg = original[i + 1] - original[center + 1];
      final db = original[i + 2] - original[center + 2];
      if (dr * dr + dg * dg + db * db > limit) continue;
      final value = restore ? original[i + 3] : 0;
      if (mask[index] != value) {
        mask[index] = value;
        changed++;
      }
    }
  }
  return changed;
}

class MaskEditor extends StatefulWidget {
  const MaskEditor({super.key, required this.original, required this.cutout});
  final Uint8List original, cutout;
  @override
  State<MaskEditor> createState() => _MaskEditorState();
}

class _MaskEditorState extends State<MaskEditor> {
  Uint8List? original, mask, preview;
  int width = 0, height = 0;
  double radius = 30, tolerance = 30;
  bool restore = false, busy = true;
  Offset? cursor;
  String? error;
  final history = <Uint8List>[];

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<ui.Image> decode(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  Future<void> load() async {
    ui.Image? source, edited;
    try {
      source = await decode(widget.original);
      edited = await decode(widget.cutout);
      if (source.width != edited.width || source.height != edited.height)
        throw StateError('Die Bildgrößen stimmen nicht überein.');
      final src = await source.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      final dst = await edited.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      if (src == null || dst == null)
        throw StateError('Bilddaten konnten nicht gelesen werden.');
      width = source.width;
      height = source.height;
      original = Uint8List.fromList(src.buffer.asUint8List());
      mask = Uint8List(width * height);
      final pixels = dst.buffer.asUint8List();
      for (var i = 0; i < mask!.length; i++) {
        mask![i] = pixels[i * 4 + 3];
      }
      preview = widget.cutout;
    } catch (e) {
      error = '$e';
    } finally {
      source?.dispose();
      edited?.dispose();
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> refreshPreview() async {
    final rgba = Uint8List.fromList(original!);
    for (var i = 0; i < mask!.length; i++) {
      rgba[i * 4 + 3] = mask![i];
    }
    final png = await encodeRgbaPng(rgba, width, height);
    if (mounted) setState(() => preview = png);
  }

  Future<void> apply(Offset position, Size size) async {
    if (busy || mask == null) return;
    final x = (position.dx / size.width * width).floor();
    final y = (position.dy / size.height * height).floor();
    if (x < 0 || y < 0 || x >= width || y >= height) return;
    setState(() => busy = true);
    try {
      final before = Uint8List.fromList(mask!);
      if (editMask(
            original!,
            mask!,
            width,
            height,
            x,
            y,
            radius.round(),
            tolerance.round(),
            restore,
          ) >
          0) {
        history.add(before);
        final maxHistory = (64 * 1024 * 1024 ~/ mask!.length).clamp(1, 20);
        while (history.length > maxHistory) {
          history.removeAt(0);
        }
        await refreshPreview();
      }
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Bearbeitung fehlgeschlagen: $e')),
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Freistellung nachbearbeiten'),
      actions: [
        TextButton(
          onPressed: busy || preview == null
              ? null
              : () => Navigator.pop(context, preview),
          child: const Text('Übernehmen'),
        ),
      ],
    ),
    body: error != null
        ? Center(child: Text(error!))
        : preview == null
        ? const Center(child: CircularProgressIndicator())
        : Row(
            children: [
              Expanded(
                child: InteractiveViewer(
                  minScale: 1,
                  maxScale: 12,
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: width / height,
                      child: LayoutBuilder(
                        builder: (context, constraints) => MouseRegion(
                          cursor: SystemMouseCursors.precise,
                          onHover: (event) =>
                              setState(() => cursor = event.localPosition),
                          onExit: (_) => setState(() => cursor = null),
                          child: GestureDetector(
                            key: const ValueKey('mask_canvas'),
                            behavior: HitTestBehavior.opaque,
                            onTapUp: (event) =>
                                apply(event.localPosition, constraints.biggest),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                const ColoredBox(color: Color(0xffdedede)),
                                Opacity(
                                  opacity: .25,
                                  child: Image.memory(
                                    widget.original,
                                    fit: BoxFit.fill,
                                  ),
                                ),
                                Image.memory(
                                  preview!,
                                  fit: BoxFit.fill,
                                  gaplessPlayback: true,
                                ),
                                if (cursor != null)
                                  IgnorePointer(
                                    child: CustomPaint(
                                      painter: _BrushCursor(
                                        cursor!,
                                        radius * constraints.maxWidth / width,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(
                width: 310,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Klicke auf eine Farbe im Bild. Ähnliche Farben im Kreis werden bearbeitet.',
                      ),
                      const SizedBox(height: 12),
                      SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(value: false, label: Text('Entfernen')),
                          ButtonSegment(
                            value: true,
                            label: Text('Wiederherstellen'),
                          ),
                        ],
                        selected: {restore},
                        onSelectionChanged: busy
                            ? null
                            : (v) => setState(() => restore = v.first),
                      ),
                      Text('Radius: ${radius.round()} Bildpixel'),
                      Slider(
                        value: radius,
                        min: 1,
                        max: 250,
                        onChanged: busy
                            ? null
                            : (v) => setState(() => radius = v),
                      ),
                      Text('Farbabweichung: ${tolerance.round()}'),
                      Slider(
                        value: tolerance,
                        min: 0,
                        max: 255,
                        onChanged: busy
                            ? null
                            : (v) => setState(() => tolerance = v),
                      ),
                      const Text(
                        '0 trifft nur genau gleiche Farben; 255 erfasst alle Farben im Kreis. Das Originalbild ist in entfernten Bereichen schwach sichtbar.',
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: busy || history.isEmpty
                            ? null
                            : () async {
                                setState(() {
                                  busy = true;
                                  mask = history.removeLast();
                                });
                                try {
                                  await refreshPreview();
                                } finally {
                                  if (mounted) setState(() => busy = false);
                                }
                              },
                        icon: const Icon(Icons.undo),
                        label: const Text('Rückgängig'),
                      ),
                      const Text(
                        'Mit dem Mausrad vergrößern; zum Verschieben ziehen. Änderungen gelten erst nach „Übernehmen“.',
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
  );
}

class _BrushCursor extends CustomPainter {
  _BrushCursor(this.position, this.radius);
  final Offset position;
  final double radius;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawCircle(
      position,
      radius,
      Paint()
        ..color = Colors.black
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
    canvas.drawCircle(
      position,
      radius,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(_BrushCursor old) =>
      position != old.position || radius != old.radius;
}
