import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:svg_builder/curve_tracer.dart';
import 'package:svg_builder/svg_model.dart';
import 'package:svg_builder/vectorize.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'minimum area removes only smaller disconnected components in curve mode',
    () async {
      final mask = Uint8List(100 * 100);
      for (var y = 5; y < 8; y++) {
        for (var x = 5; x < 8; x++) {
          mask[y * 100 + x] = 1;
        }
      }
      for (var y = 20; y < 30; y++) {
        for (var x = 20; x < 30; x++) {
          mask[y * 100 + x] = 1;
        }
      }
      final original = PreparedRaster(100, 100, mask, false);
      final all = await traceCurves(
        original,
        tolerance: .5,
        minArea: 0,
        executable: File('windows/vtracer.exe').absolute.path,
      );
      final filtered = await traceCurves(
        original,
        tolerance: .5,
        minArea: 10,
        executable: File('windows/vtracer.exe').absolute.path,
      );
      final exact = await traceCurves(
        original,
        tolerance: .5,
        minArea: 100,
        executable: File('windows/vtracer.exe').absolute.path,
      );
      expect(all.objects.length, 2);
      expect(filtered.objects.length, 1);
      expect(exact.objects.length, 1);
      expect(original.foreground[505], 1);
      expect(
        filtered.objects.single.path.contains(const Offset(25, 25)),
        isTrue,
      );
    },
    skip: !Platform.isWindows,
  );

  test('component filter preserves holes and large islands', () {
    final mask = Uint8List(9 * 9);
    for (var y = 1; y < 8; y++) {
      for (var x = 1; x < 8; x++) {
        if (x == 1 || x == 7 || y == 1 || y == 7) mask[y * 9 + x] = 1;
      }
    }
    mask[4 * 9 + 4] = 1;
    final result = filterSmallComponents(PreparedRaster(9, 9, mask, false), 2);
    expect(result.foreground[1 * 9 + 1], 1);
    expect(result.foreground[3 * 9 + 3], 0);
    expect(result.foreground[4 * 9 + 4], 0);
  });
  test('two shapes separated by a narrow gap remain distinct', () async {
    final mask = Uint8List(80 * 60);
    for (var y = 10; y < 50; y++) {
      for (var x = 5; x < 75; x++) {
        if (x < 39 || x >= 41) mask[y * 80 + x] = 1;
      }
    }
    final result = await traceCurves(
      PreparedRaster(80, 60, mask, false),
      tolerance: .5,
      minArea: 0,
      executable: File('windows/vtracer.exe').absolute.path,
    );
    expect(result.objects.length, 2);
    expect(
      result.objects.any((o) => o.path.contains(const Offset(50, 37.5))),
      false,
    );
    expect(
      result.objects.any((o) => o.path.contains(const Offset(40, 37.5))),
      true,
    );
    expect(
      result.objects.any((o) => o.path.contains(const Offset(60, 37.5))),
      true,
    );
  }, skip: !Platform.isWindows);
  test('color regions and nested cutouts retain colors and geometry', () async {
    final rgb = Uint8List(60 * 60 * 3);
    for (var y = 0; y < 60; y++) {
      for (var x = 0; x < 60; x++) {
        final i = (y * 60 + x) * 3;
        final color = x >= 10 && x < 50 && y >= 10 && y < 50
            ? (x >= 25 && x < 35 && y >= 25 && y < 35
                  ? [0, 0, 255]
                  : [255, 0, 0])
            : [255, 255, 255];
        rgb.setRange(i, i + 3, color);
      }
    }
    final model = await traceColors(
      PreparedColorRaster(60, 60, rgb),
      tolerance: .5,
      minArea: 0,
      colorCount: 3,
      palette: ['#FFFFFF', '#FF0000', '#0000FF'],
    );
    final colors = model.objects
        .map((o) => o.sourceColor.toUpperCase())
        .toSet();
    expect(colors, containsAll(['#FFFFFF', '#FF0000', '#0000FF']));
    final red = model.objects
        .where((o) => o.sourceColor.toUpperCase() == '#FF0000')
        .single;
    expect(red.path.contains(const Offset(30, 30)), true);
    expect(red.path.contains(const Offset(50, 50)), false);
    final blue = model.objects
        .where((o) => o.sourceColor.toUpperCase() == '#0000FF')
        .single;
    expect(blue.path.contains(const Offset(50, 50)), true);
    expect(model.objects.every((o) => o.closed), true);
    for (final o in model.objects) {
      o.operation = identical(o, red) ? Operation.fill : Operation.ignore;
    }
    final exported = parseSvg(model.export(), 96);
    expect(exported.objects.length, 1);
    expect(exported.objects.single.path.contains(const Offset(30, 30)), true);
    expect(exported.objects.single.path.contains(const Offset(50, 50)), false);
  }, skip: !Platform.isWindows);

  test('color raster honors rotation crop and composites transparency', () {
    final rgba = Uint8List.fromList([
      255,
      0,
      0,
      255,
      0,
      0,
      255,
      255,
      0,
      0,
      0,
      0,
      0,
      255,
      0,
      255,
    ]);
    final result = prepareColorRaster(rgba, 2, 2, turns: 1, right: .5);
    expect(result.width, 1);
    expect(result.height, 2);
    expect(result.rgb, [255, 255, 255, 0, 255, 0]);
  });
  test('bundled tracer preserves corners of a rectangular mask', () async {
    final mask = Uint8List(60 * 60);
    for (var y = 10; y < 50; y++) {
      for (var x = 10; x < 50; x++) {
        mask[y * 60 + x] = 1;
      }
    }
    final result = await traceCurves(
      PreparedRaster(60, 60, mask, false),
      tolerance: .5,
      minArea: 0,
    );
    expect(result.objects.single.path.contains(const Offset(20, 20)), true);
    expect(result.objects.single.path.contains(const Offset(10, 10)), false);
    expect(result.objects.single.path.contains(const Offset(50, 50)), true);
    expect(result.bounds.left, closeTo(100 / 6, 2));
    expect(result.bounds.right, closeTo(250 / 3, 2));
  }, skip: !Platform.isWindows);
  test(
    'curve tracer keeps hole and island in correct positions and dimensions',
    () async {
      final mask = Uint8List(100 * 100);
      for (var y = 0; y < 100; y++) {
        for (var x = 0; x < 100; x++) {
          final r = (x - 50) * (x - 50) + (y - 50) * (y - 50);
          if ((r < 1600 && r > 400) || r < 36) mask[y * 100 + x] = 1;
        }
      }
      final result = await traceCurves(
        PreparedRaster(100, 100, mask, false),
        tolerance: 1,
        minArea: 0,
        executable: File('windows/vtracer.exe').absolute.path,
      );
      expect(result.width, 100);
      expect(result.height, 100);
      expect(result.objects, isNotEmpty);
      expect(result.objects.any((o) => o.data.contains('C')), true);
      for (final o in result.objects) {
        o.operation = Operation.fill;
      }
      final imported = parseSvg(result.export(), 96);
      bool filled(Offset p) => imported.objects.any((o) => o.path.contains(p));
      expect(filled(const Offset(50, 50)), true);
      expect(filled(const Offset(65, 50)), false);
      expect(filled(const Offset(80, 50)), true);
      expect(filled(const Offset(2, 2)), false);
    },
    skip: !Platform.isWindows,
  );

  test('curve tracer preserves separate components', () async {
    final mask = Uint8List(60 * 40);
    for (var y = 5; y < 35; y++) {
      for (var x = 5; x < 55; x++) {
        if (x < 20 || x >= 40) mask[y * 60 + x] = 1;
      }
    }
    final result = await traceCurves(
      PreparedRaster(60, 40, mask, false),
      tolerance: .5,
      minArea: 0,
      executable: File('windows/vtracer.exe').absolute.path,
    );
    expect(result.objects.length, 2);
    expect(result.width, 100);
    expect(result.height, closeTo(200 / 3, 0.001));
  }, skip: !Platform.isWindows);
}
