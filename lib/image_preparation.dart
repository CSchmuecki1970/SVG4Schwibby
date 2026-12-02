import 'dart:typed_data';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'svg_model.dart';
import 'vectorize.dart';
import 'manual_trace.dart';
import 'curve_tracer.dart';
import 'background_removal.dart';
import 'mask_editor.dart';

Future<ui.Image> _decode(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

Future<void> validateImage(Uint8List bytes) async {
  final image = await _decode(bytes);
  image.dispose();
}

class ImagePreparation extends StatefulWidget {
  const ImagePreparation({
    super.key,
    required this.path,
    required this.onVectorized,
  });
  final String path;
  final void Function(SvgDocumentModel, Uint8List?) onVectorized;
  @override
  State<ImagePreparation> createState() => _ImagePreparationState();
}

class _ImagePreparationState extends State<ImagePreparation> {
  int turns = 0;
  double contrast = 1, threshold = 128, minArea = 0, simplification = 0;
  double curveTolerance = 1;
  double colorFilter = 0;
  bool useCurves = true;
  bool useColors = false;
  double colorCount = 6;
  final palette = TextEditingController();
  bool grayscale = false, binary = true;
  bool working = false;
  Uint8List? cutoutPng;
  List<double>? foregroundPrediction;
  double maskCutoff = .5;
  bool useCutout = true;
  bool silhouette = true;
  bool maskManuallyEdited = false;
  BackgroundMode background = BackgroundMode.automatic;
  double left = 0, right = 0, top = 0, bottom = 0;

  @override
  void dispose() {
    palette.dispose();
    super.dispose();
  }

  Future<void> removeBackground() async {
    setState(() => working = true);
    try {
      final bytes = await File(widget.path).readAsBytes();
      final prediction = await detectForeground(bytes);
      if (!mounted) return;
      foregroundPrediction = prediction;
      await updateCutout(bytes);
      if (mounted)
        setState(() {
          useCutout = true;
          maskManuallyEdited = false;
        });
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Freistellung fehlgeschlagen: $e')),
        );
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> editCutout() async {
    setState(() => working = true);
    try {
      final original = await File(widget.path).readAsBytes();
      if (!mounted) return;
      final edited = await Navigator.push<Uint8List>(
        context,
        MaterialPageRoute(
          builder: (_) => MaskEditor(original: original, cutout: cutoutPng!),
        ),
      );
      if (mounted && edited != null) {
        setState(() {
          cutoutPng = edited;
          useCutout = true;
          maskManuallyEdited = true;
        });
      }
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Nachbearbeitung fehlgeschlagen: $e')),
        );
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> updateCutout([Uint8List? bytes]) async {
    final prediction = foregroundPrediction;
    if (prediction == null) return;
    final decoded = await _decode(
      bytes ?? await File(widget.path).readAsBytes(),
    );
    try {
      final data = await decoded.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      if (data == null)
        throw StateError('Bilddaten konnten nicht gelesen werden.');
      final rgba = applyForegroundMask(
        data.buffer.asUint8List(),
        decoded.width,
        decoded.height,
        prediction,
        maskCutoff,
      );
      final png = await encodeRgbaPng(rgba, decoded.width, decoded.height);
      if (mounted) setState(() => cutoutPng = png);
    } finally {
      decoded.dispose();
    }
  }

  Future<void> vectorize() async {
    setState(() => working = true);
    ui.Image? decoded;
    try {
      decoded = await _decode(
        useCutout && cutoutPng != null
            ? cutoutPng!
            : await File(widget.path).readAsBytes(),
      );
      final pixels = await decoded.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      if (pixels == null)
        throw StateError('Bilddaten konnten nicht gelesen werden.');
      final originalRgba = pixels.buffer.asUint8List();
      final maskOnly =
          useCutout && cutoutPng != null && silhouette && !useColors;
      final tracingRgba = maskOnly
          ? Uint8List.fromList(originalRgba)
          : originalRgba;
      if (maskOnly) {
        for (var i = 0; i < tracingRgba.length; i += 4) {
          tracingRgba[i] = tracingRgba[i + 1] = tracingRgba[i + 2] = 0;
        }
      }
      final prepared = prepareRaster(
        tracingRgba,
        decoded.width,
        decoded.height,
        turns: turns,
        left: left,
        right: right,
        top: top,
        bottom: bottom,
        contrast: maskOnly ? 1 : contrast,
        threshold: maskOnly ? 128 : threshold,
        background: maskOnly ? BackgroundMode.light : background,
      );
      final result = useColors
          ? await traceColors(
              prepareColorRaster(
                pixels.buffer.asUint8List(),
                decoded.width,
                decoded.height,
                turns: turns,
                left: left,
                right: right,
                top: top,
                bottom: bottom,
                contrast: contrast,
                preserveAlpha: useCutout && cutoutPng != null,
              ),
              tolerance: curveTolerance,
              minArea: colorFilter.round(),
              colorCount: colorCount.round(),
              palette: palette.text.trim().isEmpty
                  ? []
                  : palette.text
                        .split(RegExp(r'[,;\s]+'))
                        .where((s) => s.isNotEmpty)
                        .toList(),
            )
          : useCurves
          ? await traceCurves(
              prepared,
              tolerance: curveTolerance,
              minArea: minArea.round(),
            )
          : vectorizePixels(
              tracingRgba,
              decoded.width,
              decoded.height,
              turns: turns,
              left: left,
              right: right,
              top: top,
              bottom: bottom,
              contrast: maskOnly ? 1 : contrast,
              threshold: maskOnly ? 128 : threshold,
              minArea: minArea,
              simplification: simplification,
              background: maskOnly ? BackgroundMode.light : background,
            );
      if (useColors) {
        result.showSourceColors = true;
        result.warnings.add(
          useCutout && cutoutPng != null
              ? 'Die Freistellungsmaske wird bei der Farbvektorisierung berücksichtigt. Die SVG-Ausgabe verwendet LightBurn-Bearbeitungsfarben.'
              : 'Transparenz wurde auf Weiß zusammengesetzt. Die SVG-Ausgabe verwendet LightBurn-Bearbeitungsfarben.',
        );
      }
      if (!maskOnly &&
          !useColors &&
          useCurves &&
          background == BackgroundMode.automatic) {
        result.warnings.add(
          'Hintergrundvorschlag anhand des Bildrands: ${prepared.darkBackground ? 'dunkel' : 'hell'}.',
        );
      }
      if (!mounted) return;
      if (result.objects.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Keine Motivbereiche gefunden. Hintergrund oder Schwellenwert anpassen.',
            ),
          ),
        );
      } else {
        // Use the same crop, rotation and sampling grid as the vectorization,
        // so the photographic reference and the resulting paths line up.
        final reference = prepareColorRaster(
          pixels.buffer.asUint8List(),
          decoded.width,
          decoded.height,
          turns: turns,
          left: left,
          right: right,
          top: top,
          bottom: bottom,
          preserveAlpha: true,
        );
        final rgba = Uint8List(reference.width * reference.height * 4);
        for (var i = 0; i < reference.width * reference.height; i++) {
          rgba.setRange(i * 4, i * 4 + 3, reference.rgb, i * 3);
          rgba[i * 4 + 3] = reference.alpha![i];
        }
        final referencePng = await encodeRgbaPng(
          rgba,
          reference.width,
          reference.height,
        );
        if (mounted) widget.onVectorized(result, referencePng);
      }
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Vektorisierung fehlgeschlagen: $e')),
        );
    } finally {
      decoded?.dispose();
      if (mounted) setState(() => working = false);
    }
  }

  Widget slider(
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> change,
  ) => Row(
    children: [
      SizedBox(width: 125, child: Text(label)),
      Expanded(
        child: Slider(value: value, min: min, max: max, onChanged: change),
      ),
      SizedBox(
        width: 42,
        child: Text(value.toStringAsFixed(max <= 1 ? 2 : (max <= 4 ? 1 : 0))),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    // ColorFilter applies contrast and grayscale to the preview without changing the source file.
    final showCutoutSilhouette =
        useCutout && cutoutPng != null && silhouette && !useColors;
    final c = showCutoutSilhouette ? 1.0 : contrast;
    final offset = 128 * (1 - c);
    final matrix = !showCutoutSilhouette && !useColors && (grayscale || binary)
        ? <double>[
            .299 * c,
            .587 * c,
            .114 * c,
            0,
            offset,
            .299 * c,
            .587 * c,
            .114 * c,
            0,
            offset,
            .299 * c,
            .587 * c,
            .114 * c,
            0,
            offset,
            0,
            0,
            0,
            1,
            0,
          ]
        : <double>[
            c,
            0,
            0,
            0,
            offset,
            0,
            c,
            0,
            0,
            offset,
            0,
            0,
            c,
            0,
            offset,
            0,
            0,
            0,
            1,
            0,
          ];
    // A steep color transform approximates a hard threshold for display.
    final filter = !showCutoutSilhouette && binary && !useColors
        ? ColorFilter.matrix(<double>[
            255,
            0,
            0,
            0,
            -255 * threshold,
            0,
            255,
            0,
            0,
            -255 * threshold,
            0,
            0,
            255,
            0,
            -255 * threshold,
            0,
            0,
            0,
            1,
            0,
          ])
        : null;
    Widget image = useCutout && cutoutPng != null
        ? Image.memory(cutoutPng!, fit: BoxFit.contain, gaplessPlayback: true)
        : Image.file(
            File(widget.path),
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) =>
                const Text('Bild konnte nicht geladen werden.'),
          );
    image = ColorFiltered(
      colorFilter: ColorFilter.matrix(matrix),
      child: image,
    );
    if (filter != null)
      image = ColorFiltered(colorFilter: filter, child: image);
    return Row(
      children: [
        Expanded(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: ClipRect(
                clipper: _CropClipper(left, right, top, bottom),
                child: RotatedBox(quarterTurns: turns, child: image),
              ),
            ),
          ),
        ),
        SizedBox(
          width: 360,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Bild vorbereiten',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                const Text('Die Vorschau verändert die Originaldatei nicht.'),
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => setState(() => turns = (turns + 3) % 4),
                      icon: const Icon(Icons.rotate_left),
                      label: const Text('Links drehen'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => setState(() => turns = (turns + 1) % 4),
                      icon: const Icon(Icons.rotate_right),
                      label: const Text('Rechts drehen'),
                    ),
                  ],
                ),
                const Divider(),
                OutlinedButton.icon(
                  onPressed: working ? null : removeBackground,
                  icon: const Icon(Icons.auto_fix_high),
                  label: Text(
                    working
                        ? 'Wird verarbeitet …'
                        : 'Hintergrund automatisch entfernen',
                  ),
                ),
                const Text(
                  'Lokale KI-Freistellung für Fotos. Das Bild wird nicht hochgeladen.',
                ),
                if (cutoutPng != null) ...[
                  OutlinedButton.icon(
                    onPressed: working ? null : editCutout,
                    icon: const Icon(Icons.brush),
                    label: const Text('Freistellung nachbearbeiten'),
                  ),
                  SwitchListTile(
                    title: const Text('Freistellung verwenden'),
                    value: useCutout,
                    onChanged: working
                        ? null
                        : (v) => setState(() => useCutout = v),
                  ),
                  if (!useColors && useCutout)
                    SwitchListTile(
                      title: const Text('Nur Motivumriss vektorisieren'),
                      subtitle: const Text(
                        'Die Freistellungsmaske bestimmt die Kontur.',
                      ),
                      value: silhouette,
                      onChanged: working
                          ? null
                          : (v) => setState(() => silhouette = v),
                    ),
                  Text('Motivgrenze: ${maskCutoff.toStringAsFixed(2)}'),
                  Slider(
                    value: maskCutoff,
                    min: .05,
                    max: .95,
                    onChanged: working || maskManuallyEdited
                        ? null
                        : (v) => setState(() => maskCutoff = v),
                    onChangeEnd: (v) async {
                      setState(() => working = true);
                      try {
                        await updateCutout();
                      } catch (e) {
                        if (mounted)
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Maske konnte nicht aktualisiert werden: $e',
                              ),
                            ),
                          );
                      } finally {
                        if (mounted) setState(() => working = false);
                      }
                    },
                  ),
                  const Text(
                    'Kleiner: mehr erhalten. Größer: Hintergrund stärker entfernen.',
                  ),
                  if (maskManuallyEdited) ...[
                    const Text(
                      'Die Motivgrenze ist gesperrt, damit deine Nachbearbeitung erhalten bleibt.',
                    ),
                    TextButton(
                      onPressed: working
                          ? null
                          : () async {
                              setState(() => working = true);
                              try {
                                await updateCutout();
                                if (mounted)
                                  setState(() => maskManuallyEdited = false);
                              } catch (e) {
                                if (mounted)
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Zurücksetzen fehlgeschlagen: $e',
                                      ),
                                    ),
                                  );
                              } finally {
                                if (mounted) setState(() => working = false);
                              }
                            },
                      child: const Text('Nachbearbeitung zurücksetzen'),
                    ),
                  ],
                ],
                const Divider(),
                SwitchListTile(
                  title: const Text('Mehrfarbig vektorisieren'),
                  subtitle: const Text('In Farbbereiche aufteilen'),
                  value: useColors,
                  onChanged: (v) => setState(() => useColors = v),
                ),
                if (useColors) ...[
                  slider(
                    'Anzahl Farben',
                    colorCount,
                    2,
                    16,
                    (v) => setState(() => colorCount = v.roundToDouble()),
                  ),
                  TextField(
                    controller: palette,
                    decoration: const InputDecoration(
                      labelText: 'Feste Palette (optional)',
                      hintText: '#FF0000, #0000FF, #FFFFFF',
                    ),
                  ),
                  const Text(
                    '2 bis 16 Farben als Hexwerte eingeben oder leer lassen für automatische Auswahl. Transparenz wird weiß dargestellt.',
                  ),
                ],
                if (!useColors)
                  SwitchListTile(
                    title: const Text('Graustufen'),
                    value: grayscale,
                    onChanged: (v) => setState(() => grayscale = v),
                  ),
                if (!useColors)
                  SwitchListTile(
                    title: const Text('Schwarz-Weiß'),
                    value: binary,
                    onChanged: (v) => setState(() => binary = v),
                  ),
                if (!useColors)
                  DropdownButtonFormField<BackgroundMode>(
                    initialValue: background,
                    decoration: const InputDecoration(labelText: 'Hintergrund'),
                    items: const [
                      DropdownMenuItem(
                        value: BackgroundMode.automatic,
                        child: Text('Automatisch anhand des Bildrands'),
                      ),
                      DropdownMenuItem(
                        value: BackgroundMode.light,
                        child: Text('Hell – dunkles Motiv'),
                      ),
                      DropdownMenuItem(
                        value: BackgroundMode.dark,
                        child: Text('Dunkel – helles Motiv'),
                      ),
                    ],
                    onChanged: (value) => setState(() => background = value!),
                  ),
                if (!useColors)
                  const Text(
                    'Der Vorschlag berücksichtigt die Mehrheit am Rand des gewählten Ausschnitts. Bei unpassendem Ergebnis den Hintergrund selbst wählen.',
                  ),
                slider(
                  'Kontrast',
                  contrast,
                  .2,
                  3,
                  (v) => setState(() => contrast = v),
                ),
                if (!useColors && binary)
                  slider(
                    'Schwellenwert',
                    threshold,
                    0,
                    255,
                    (v) => setState(() => threshold = v),
                  ),
                if (useColors)
                  slider(
                    'Farbfilter',
                    colorFilter,
                    0,
                    128,
                    (v) => setState(() => colorFilter = v.roundToDouble()),
                  )
                else
                  slider(
                    'Mindestfläche',
                    minArea,
                    0,
                    2500,
                    (v) => setState(() => minArea = v.roundToDouble()),
                  ),
                if (!useColors)
                  SwitchListTile(
                    title: const Text('Kurven anpassen'),
                    subtitle: const Text(
                      'Bézierkurven mit VTracer; ausgeschaltet: Pixelkonturen',
                    ),
                    value: useCurves,
                    onChanged: (value) => setState(() => useCurves = value),
                  ),
                if (!useColors && !useCurves)
                  slider(
                    'Vereinfachung',
                    simplification,
                    0,
                    4,
                    (v) => setState(() => simplification = v),
                  ),
                if (useColors || useCurves)
                  slider(
                    'Kurventoleranz',
                    curveTolerance,
                    .1,
                    4,
                    (v) => setState(() => curveTolerance = v),
                  ),
                if (useColors || useCurves)
                  const Text(
                    'Kleinere Werte erhalten mehr Details; größere Werte vereinfachen die Kurven. Einheit: Pixel des verarbeiteten Bildes.',
                  ),
                Text(
                  useColors
                      ? 'Farbfilter: Höhere Werte führen kleine Farbbereiche mit benachbarten Bereichen zusammen. Die Wirkung erscheint erst nach „Bild vektorisieren“. Prüfe das Ergebnis.'
                      : 'Mindestfläche in Pixeln des vorbereiteten Bildes: Getrennte Motivflächen unter diesem Wert werden entfernt. Die Vorschau zeigt weiterhin das Bild; die Wirkung erscheint erst nach „Bild vektorisieren“. Aussparungen bleiben erhalten.',
                ),
                const Divider(),
                const Text('Zuschneiden'),
                slider('Links', left, 0, .45, (v) => setState(() => left = v)),
                slider(
                  'Rechts',
                  right,
                  0,
                  .45,
                  (v) => setState(() => right = v),
                ),
                slider('Oben', top, 0, .45, (v) => setState(() => top = v)),
                slider(
                  'Unten',
                  bottom,
                  0,
                  .45,
                  (v) => setState(() => bottom = v),
                ),
                const Divider(),
                OutlinedButton.icon(
                  onPressed: () async {
                    final result = await Navigator.push<SvgDocumentModel>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ManualTrace(path: widget.path),
                      ),
                    );
                    if (result != null && context.mounted)
                      widget.onVectorized(result, null);
                  },
                  icon: const Icon(Icons.edit),
                  label: const Text('Manuell nachzeichnen'),
                ),
                const Text(
                  'Manuelles Nachzeichnen verwendet das Originalbild.',
                ),
                const SizedBox(height: 12),
                const Text(
                  'Motivbereiche werden als geschlossene Linienkonturen erkannt. Die Startbreite beträgt 100 mm.',
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: working ? null : vectorize,
                  icon: const Icon(Icons.polyline),
                  label: Text(
                    working ? 'Wird vektorisiert …' : 'Bild vektorisieren',
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _CropClipper extends CustomClipper<Rect> {
  _CropClipper(this.left, this.right, this.top, this.bottom);
  final double left, right, top, bottom;
  @override
  Rect getClip(Size size) => Rect.fromLTRB(
    size.width * left,
    size.height * top,
    size.width * (1 - right),
    size.height * (1 - bottom),
  );
  @override
  bool shouldReclip(_CropClipper old) =>
      left != old.left ||
      right != old.right ||
      top != old.top ||
      bottom != old.bottom;
}
