import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:svg_builder/background_removal.dart';
import 'package:svg_builder/curve_tracer.dart';
import 'package:svg_builder/vectorize.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('mask keeps original alpha and separates foreground', () {
    final prediction = List<double>.generate(
      320 * 320,
      (i) => i % 320 < 160 ? 0 : 1,
    );
    final rgba = Uint8List.fromList([20, 30, 40, 255, 50, 60, 70, 180]);
    final result = applyForegroundMask(rgba, 2, 1, prediction, .5);
    expect(result, [20, 30, 40, 0, 50, 60, 70, 180]);
    expect(rgba[3], 255);
    expect(
      () => applyForegroundMask(rgba, 2, 1, List.filled(320 * 320, 1), .5),
      throwsStateError,
    );
  });
  test('preprocessing retains mask after crop and rotation', () {
    final rgba = Uint8List.fromList([
      255,
      0,
      0,
      0,
      0,
      0,
      255,
      255,
      0,
      255,
      0,
      255,
      255,
      255,
      0,
      0,
    ]);
    final r = prepareColorRaster(rgba, 2, 2, turns: 1, preserveAlpha: true);
    expect(r.alpha, [255, 0, 0, 255]);
  });
  test(
    'color SVG excludes transparent background and preserves a hole',
    () async {
      const w = 60;
      final rgb = Uint8List(w * w * 3);
      final alpha = Uint8List(w * w);
      for (var y = 10; y < 50; y++) {
        for (var x = 10; x < 50; x++) {
          final i = y * w + x;
          rgb[i * 3] = 255;
          if (!(x >= 25 && x < 35 && y >= 25 && y < 35)) alpha[i] = 255;
        }
      }
      final result = await traceColors(
        PreparedColorRaster(w, w, rgb, alpha),
        tolerance: .5,
        minArea: 0,
        colorCount: 2,
        executable: File('windows/vtracer.exe').absolute.path,
      );
      expect(result.objects, isNotEmpty);
      expect(
        result.objects.any((o) => o.path.contains(const Offset(5, 5))),
        isFalse,
      );
      expect(
        result.objects.any((o) => o.path.contains(const Offset(50, 50))),
        isFalse,
      );
      expect(
        result.objects.any((o) => o.path.contains(const Offset(30, 30))),
        isTrue,
      );
    },
    skip: !Platform.isWindows,
  );
}
