import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:svg_builder/main.dart';
import 'package:svg_builder/svg_model.dart';
import 'package:svg_builder/vectorize.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'reference and tracing sample identical pixels after crop and rotation',
    () {
      final pixels = Uint8List(7 * 5 * 4);
      for (var i = 0; i < 35; i++) {
        final value = i.isEven ? 0 : 255;
        pixels.setRange(i * 4, i * 4 + 4, [value, value, value, 255]);
      }
      for (var turns = 0; turns < 4; turns++) {
        final mask = prepareRaster(
          pixels,
          7,
          5,
          turns: turns,
          left: .15,
          bottom: .2,
        );
        final image = prepareColorRaster(
          pixels,
          7,
          5,
          turns: turns,
          left: .15,
          bottom: .2,
          preserveAlpha: true,
        );
        expect([image.width, image.height], [mask.width, mask.height]);
        for (var i = 0; i < mask.foreground.length; i++) {
          expect(mask.foreground[i], image.rgb[i * 3] < 128 ? 1 : 0);
        }
      }
    },
  );

  test('outline mode draws cyan paths without covering the image', () async {
    final path = Path()..addRect(const Rect.fromLTWH(25, 25, 50, 50));
    final object = SvgObject(
      'shape',
      '#000000',
      path,
      'M25 25H75V75H25Z',
      true,
      null,
      Operation.line,
    );
    final model = SvgDocumentModel(100, 100, false, [object], []);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawColor(Colors.red, BlendMode.src);
    Preview(model, outlinesOnImage: true).paint(canvas, const Size(100, 100));
    final image = await recorder.endRecording().toImage(100, 100);
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!
        .buffer
        .asUint8List();
    image.dispose();
    final center = (50 * 100 + 50) * 4;
    expect(bytes.sublist(center, center + 4), [244, 67, 54, 255]);
    final line = (50 * 100 + 40) * 4;
    expect(bytes[line + 1], greaterThan(100));
    expect(bytes[line + 2], greaterThan(100));
  });
}
