import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';

import 'svg_model.dart';
import 'trace_snap.dart';

class TracePath {
  TracePath(this.points, this.closed);
  final List<Offset> points;
  final bool closed;
}

class TraceLayer {
  TraceLayer(this.name);
  final String name;
  final List<TracePath> paths = [];
  Operation operation = Operation.line;
  bool visible = true;
}

class ManualTrace extends StatefulWidget {
  const ManualTrace({super.key, required this.path});
  final String path;
  @override
  State<ManualTrace> createState() => _ManualTraceState();
}

class _ManualTraceState extends State<ManualTrace> {
  final layers = <TraceLayer>[TraceLayer('Ebene 1')];
  final points = <Offset>[];
  final anchorStarts = <int>[];
  int active = 0;
  double? aspect;
  TraceEdges? edges;
  bool freehand = true, snapToContour = true;
  double snapRadius = 12;
  double edgeContrast = 35;
  Offset? pointerPosition, snapPosition;
  Offset? lastPointer;
  Size? drawingSize;
  String? loadError;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    ui.Codec? codec;
    ui.Image? image;
    try {
      codec = await ui.instantiateImageCodec(
        await File(widget.path).readAsBytes(),
      );
      image = (await codec.getNextFrame()).image;
      final a = image.width / image.height;
      final bytes = await image.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      if (bytes == null)
        throw StateError('Bilddaten konnten nicht gelesen werden.');
      final found = TraceEdges.fromRgba(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        image.width,
        image.height,
      );
      if (mounted)
        setState(() {
          aspect = a;
          edges = found;
        });
    } catch (e) {
      if (mounted)
        setState(() => loadError = 'Bild konnte nicht geladen werden: $e');
    } finally {
      image?.dispose();
      codec?.dispose();
    }
  }

  void addPoint(Offset local, Size size) {
    final normalized = Offset(
      (local.dx / size.width).clamp(0, 1),
      (local.dy / size.height).clamp(0, 1),
    );
    final point = snapToContour && edges != null
        ? edges!.snap(
            normalized,
            size,
            snapRadius,
            contrast: edgeContrast.round(),
          )
        : normalized;
    if (points.isEmpty ||
        ((points.last.dx - point.dx) * size.width).abs() +
                ((points.last.dy - point.dy) * size.height).abs() >
            .2) {
      points.add(point);
    }
  }

  void placeAnchor(Offset local, Size size) {
    final normalized = Offset(
      (local.dx / size.width).clamp(0, 1),
      (local.dy / size.height).clamp(0, 1),
    );
    if (!snapToContour || edges == null) {
      setState(() {
        layers[active].visible = true;
        final before = points.length;
        addPoint(local, size);
        if (points.length > before) anchorStarts.add(before);
      });
      return;
    }
    final snapped = edges!.find(
      normalized,
      size,
      snapRadius,
      contrast: edgeContrast.round(),
    );
    if (snapped == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Keine Kante im Suchradius. Punkt näher an die Kontur setzen oder Konturhilfe ausschalten.',
          ),
        ),
      );
      return;
    }
    if (points.isEmpty) {
      setState(() {
        layers[active].visible = true;
        anchorStarts.add(points.length);
        points.add(snapped);
      });
      return;
    }
    final route = edges!.follow(
      points.last,
      snapped,
      size,
      snapRadius,
      contrast: edgeContrast.round(),
    );
    if (route == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Kein zusammenhängender Kantenweg gefunden. Abstand oder Kantenkontrast anpassen; für eine Gerade die Konturhilfe ausschalten.',
          ),
        ),
      );
      return;
    }
    setState(() {
      layers[active].visible = true;
      final before = points.length;
      for (final p in route) {
        if ((points.last - p).distanceSquared > 1e-20) points.add(p);
      }
      if (points.length > before) anchorStarts.add(before);
    });
  }

  void updatePointer(Offset local, Size size) {
    if (local.dx < 0 ||
        local.dy < 0 ||
        local.dx > size.width ||
        local.dy > size.height) {
      pointerPosition = snapPosition = null;
      return;
    }
    final normalized = Offset(local.dx / size.width, local.dy / size.height);
    pointerPosition = normalized;
    snapPosition = snapToContour
        ? edges?.find(
            normalized,
            size,
            snapRadius,
            contrast: edgeContrast.round(),
          )
        : null;
  }

  void finish(bool closed) {
    if (points.length < (closed ? 3 : 2)) return;
    if (closed &&
        anchorStarts.isNotEmpty &&
        snapToContour &&
        edges != null &&
        drawingSize != null) {
      final route = edges!.follow(
        points.last,
        points.first,
        drawingSize!,
        snapRadius,
        contrast: edgeContrast.round(),
      );
      if (route == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Die Kontur lässt sich nicht über eine zusammenhängende Kante schließen. Konturhilfe für eine gerade Verbindung ausschalten.',
            ),
          ),
        );
        return;
      }
      for (final p in route.skip(1)) {
        if ((points.last - p).distanceSquared > 1e-20 &&
            (p - points.first).distanceSquared > 1e-20)
          points.add(p);
      }
    }
    setState(() {
      layers[active].paths.add(TracePath(List.of(points), closed));
      points.clear();
      anchorStarts.clear();
    });
  }

  void usePaths() {
    if (points.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Bitte den aktuellen Pfad zuerst abschließen oder verwerfen.',
          ),
        ),
      );
      return;
    }
    final objects = <SvgObject>[];
    for (final layer in layers) {
      if (!layer.visible) continue;
      for (final trace in layer.paths) {
        final path = Path();
        final data = StringBuffer();
        for (var i = 0; i < trace.points.length; i++) {
          final x = trace.points[i].dx * 100,
              y = trace.points[i].dy * 100 / aspect!;
          if (i == 0) {
            path.moveTo(x, y);
            data.write('M$x $y ');
          } else {
            path.lineTo(x, y);
            data.write('L$x $y ');
          }
        }
        if (trace.closed) {
          path.close();
          data.write('Z');
        }
        objects.add(
          SvgObject(
            '${layer.name} · Pfad',
            '#000000',
            path,
            data.toString(),
            trace.closed,
            null,
            layer.operation,
          ),
        );
      }
    }
    if (objects.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Keine sichtbaren Pfade vorhanden.')),
      );
      return;
    }
    Navigator.pop(
      context,
      SvgDocumentModel(100, 100 / aspect!, true, objects, []),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Bild manuell nachzeichnen'),
      actions: [
        FilledButton.icon(
          onPressed: aspect == null ? null : usePaths,
          icon: const Icon(Icons.check),
          label: const Text('Pfade übernehmen'),
        ),
        const SizedBox(width: 16),
      ],
    ),
    body: Row(
      children: [
        Expanded(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: loadError != null
                  ? Text(loadError!)
                  : aspect == null
                  ? const CircularProgressIndicator()
                  : AspectRatio(
                      aspectRatio: aspect!,
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final size = Size(
                            constraints.maxWidth,
                            constraints.maxHeight,
                          );
                          drawingSize = size;
                          return MouseRegion(
                            cursor: SystemMouseCursors.precise,
                            onHover: (event) => setState(
                              () => updatePointer(event.localPosition, size),
                            ),
                            onExit: (_) => setState(() {
                              pointerPosition = null;
                              snapPosition = null;
                            }),
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              dragStartBehavior: DragStartBehavior.down,
                              onTapUp: (d) =>
                                  placeAnchor(d.localPosition, size),
                              onPanStart: freehand
                                  ? (d) => setState(() {
                                      layers[active].visible = true;
                                      anchorStarts.clear();
                                      lastPointer = d.localPosition;
                                      updatePointer(d.localPosition, size);
                                      addPoint(d.localPosition, size);
                                    })
                                  : null,
                              onPanUpdate: freehand
                                  ? (d) => setState(() {
                                      final start =
                                          lastPointer ?? d.localPosition;
                                      for (final sample in sampleStroke(
                                        start,
                                        d.localPosition,
                                      )) {
                                        addPoint(sample, size);
                                      }
                                      lastPointer = d.localPosition;
                                      updatePointer(d.localPosition, size);
                                    })
                                  : null,
                              onPanEnd: freehand
                                  ? (_) => lastPointer = null
                                  : null,
                              onPanCancel: freehand
                                  ? () => lastPointer = null
                                  : null,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  Image.file(
                                    File(widget.path),
                                    fit: BoxFit.fill,
                                  ),
                                  CustomPaint(
                                    painter: _TracePainter(
                                      layers,
                                      points,
                                      active,
                                      pointerPosition,
                                      snapPosition,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
            ),
          ),
        ),
        SizedBox(
          width: 330,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Ebenen', style: Theme.of(context).textTheme.titleLarge),
                const Text(
                  'Ebene wählen und auf dem Originalbild nachzeichnen.',
                ),
                const SizedBox(height: 12),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('Punkte')),
                    ButtonSegment(value: true, label: Text('Freihand')),
                  ],
                  selected: {freehand},
                  onSelectionChanged: (v) => setState(() {
                    freehand = v.first;
                    anchorStarts.clear();
                  }),
                ),
                const Text(
                  'Freihand: Maus gedrückt halten und ziehen. Punkte werden etwa alle 2 Bildschirmpixel gesetzt.',
                ),
                const Text(
                  'Punkte: Mit aktiver Konturhilfe zwei Stellen derselben Bildkante anklicken. Der Abschnitt folgt der Kante.',
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('An Bildkontur anlegen'),
                  value: snapToContour,
                  onChanged: edges == null
                      ? null
                      : (v) => setState(() {
                          snapToContour = v;
                          snapPosition = null;
                        }),
                ),
                if (snapToContour) ...[
                  Text(
                    pointerPosition == null
                        ? 'Maus zum Bild bewegen'
                        : snapPosition == null
                        ? 'Keine Kante im Suchradius'
                        : 'Kante gefunden',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: snapPosition == null
                          ? Colors.black54
                          : Colors.green.shade700,
                    ),
                  ),
                  Text('Suchradius: ${snapRadius.round()} Bildschirmpixel'),
                  Slider(
                    value: snapRadius,
                    min: 4,
                    max: 24,
                    divisions: 20,
                    onChanged: (v) => setState(() => snapRadius = v),
                  ),
                  Text('Kantenkontrast: ${edgeContrast.round()}'),
                  Slider(
                    value: edgeContrast,
                    min: 5,
                    max: 100,
                    divisions: 19,
                    onChanged: (v) => setState(() {
                      edgeContrast = v;
                      snapPosition = null;
                    }),
                  ),
                  const Text(
                    'Grüner Kreis: Kante gefunden. Grauer Kreis: keine Kante im Radius. Kleinere Kontrastwerte erkennen schwächere Kanten, aber auch mehr Bildrauschen.',
                  ),
                ],
                ...List.generate(
                  layers.length,
                  (i) => RadioListTile<int>(
                    title: Text(layers[i].name),
                    subtitle: Text('${layers[i].paths.length} Pfade'),
                    value: i,
                    groupValue: active,
                    onChanged: points.isNotEmpty
                        ? null
                        : (v) => setState(() => active = v!),
                    secondary: IconButton(
                      tooltip: layers[i].visible ? 'Ausblenden' : 'Einblenden',
                      icon: Icon(
                        layers[i].visible
                            ? Icons.visibility
                            : Icons.visibility_off,
                      ),
                      onPressed: () => setState(
                        () => layers[i].visible = !layers[i].visible,
                      ),
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: points.isNotEmpty
                      ? null
                      : () => setState(() {
                          layers.add(TraceLayer('Ebene ${layers.length + 1}'));
                          active = layers.length - 1;
                        }),
                  icon: const Icon(Icons.add),
                  label: const Text('Ebene hinzufügen'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<Operation>(
                  key: ValueKey(active),
                  isExpanded: true,
                  initialValue: layers[active].operation,
                  decoration: const InputDecoration(
                    labelText: 'Bearbeitung der Ebene',
                  ),
                  items: const [Operation.line, Operation.cut, Operation.fill]
                      .map(
                        (o) => DropdownMenuItem(value: o, child: Text(o.label)),
                      )
                      .toList(),
                  onChanged: (v) =>
                      setState(() => layers[active].operation = v!),
                ),
                const Divider(),
                Text('Aktueller Pfad: ${points.length} Punkte'),
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: points.isEmpty
                          ? null
                          : () => setState(() {
                              if (anchorStarts.isNotEmpty) {
                                points.removeRange(
                                  anchorStarts.removeLast(),
                                  points.length,
                                );
                              } else {
                                points.removeLast();
                              }
                            }),
                      child: const Text('Punkt zurück'),
                    ),
                    OutlinedButton(
                      onPressed: points.isEmpty
                          ? null
                          : () => setState(() {
                              points.clear();
                              anchorStarts.clear();
                            }),
                      child: const Text('Verwerfen'),
                    ),
                    OutlinedButton(
                      onPressed: points.length < 2 ? null : () => finish(false),
                      child: const Text('Offen abschließen'),
                    ),
                    FilledButton(
                      onPressed: points.length < 3 ? null : () => finish(true),
                      child: const Text('Geschlossen abschließen'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text(
                  'Ausgeblendete Ebenen werden nicht übernommen. Offene Pfade eignen sich nicht für Flächengravur.',
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class _TracePainter extends CustomPainter {
  _TracePainter(
    this.layers,
    this.points,
    this.active,
    this.pointer,
    this.snapped,
  );
  final List<TraceLayer> layers;
  final List<Offset> points;
  final int active;
  final Offset? pointer, snapped;
  @override
  void paint(Canvas canvas, Size size) {
    Offset at(Offset p) => Offset(p.dx * size.width, p.dy * size.height);
    void draw(List<Offset> pts, bool closed, Color color) {
      if (pts.isEmpty) return;
      final path = Path()..moveTo(at(pts.first).dx, at(pts.first).dy);
      for (final p in pts.skip(1)) {
        final q = at(p);
        path.lineTo(q.dx, q.dy);
      }
      if (closed) path.close();
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
      if (pts.length <= 60) {
        for (final p in pts) {
          canvas.drawCircle(at(p), 3, Paint()..color = color);
        }
      }
    }

    for (final layer in layers) {
      if (layer.visible) {
        for (final p in layer.paths) {
          draw(p.points, p.closed, layer.operation.color);
        }
      }
    }
    draw(points, false, Colors.orange);
    if (pointer != null) {
      final mouse = at(pointer!);
      final target = snapped == null ? mouse : at(snapped!);
      if (snapped != null) {
        canvas.drawLine(
          mouse,
          target,
          Paint()
            ..color = Colors.lightGreenAccent
            ..strokeWidth = 2,
        );
      }
      canvas.drawCircle(
        target,
        6,
        Paint()
          ..color = Colors.black
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4,
      );
      canvas.drawCircle(
        target,
        6,
        Paint()
          ..color = snapped == null ? Colors.white70 : Colors.lightGreenAccent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TracePainter oldDelegate) => true;
}
