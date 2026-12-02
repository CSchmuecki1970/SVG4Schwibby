import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:svg_builder/main.dart';
import 'package:svg_builder/svg_model.dart';

Future<List<int>> previewPixels(SvgDocumentModel model) async {
  model.showSourceColors = true;
  final recorder = ui.PictureRecorder();
  Preview(model).paint(Canvas(recorder), const Size(100, 100));
  final image = await recorder.endRecording().toImage(100, 100);
  try {
    return (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer
        .asUint8List();
  } finally {
    image.dispose();
  }
}

List<int> pixel(List<int> data, int x, int y) =>
    data.sublist((y * 100 + x) * 4, (y * 100 + x) * 4 + 4);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('SVG fill colors appear in source-color preview', () async {
    final model = parseSvg(
      '<svg width="100mm" height="100mm" viewBox="0 0 100 100"><rect width="50" height="100" fill="#f00"/><rect x="50" width="50" height="100" fill="rgb(0,128,0)"/></svg>',
      96,
    );
    final pixels = await previewPixels(model);
    expect(pixel(pixels, 40, 50), [255, 0, 0, 255]);
    expect(pixel(pixels, 60, 50), [0, 128, 0, 255]);
  });
  test('closed stroke-only SVG shapes are not filled', () async {
    final model = parseSvg(
      '<svg width="100mm" height="100mm" viewBox="0 0 100 100"><rect x="25" y="25" width="50" height="50" fill="none" stroke="blue" stroke-width="5"/></svg>',
      96,
    );
    final pixels = await previewPixels(model);
    expect(pixel(pixels, 50, 50), [255, 255, 255, 255]);
    expect(pixel(pixels, 40, 50)[2], greaterThan(200));
    expect(pixel(pixels, 40, 50)[0], lessThan(100));
  });
  test('invisible shapes are skipped and unsupported paints are reported', () {
    final model = parseSvg(
      '<svg width="10mm" height="10mm"><rect width="5" height="5" fill="none" stroke="none"/><rect width="2" height="2" fill="url(#gradient)"/></svg>',
      96,
    );
    expect(model.objects.length, 1);
    expect(model.warnings.join(' '), contains('nicht unterstützt'));
  });
}
