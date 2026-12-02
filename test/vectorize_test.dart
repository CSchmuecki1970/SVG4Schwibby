import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:svg_builder/vectorize.dart';
import 'package:svg_builder/svg_model.dart';

Uint8List pixels(List<int> values) =>
    Uint8List.fromList(values.expand((v) => [v, v, v, 255]).toList());
void main() {
  test('automatic background handles light and dark borders', () {
    for (final inverted in [false, true]) {
      final values = List<int>.generate(
        25,
        (i) => i == 12 ? (inverted ? 255 : 0) : (inverted ? 0 : 255),
      );
      final model = vectorizePixels(
        pixels(values),
        5,
        5,
        background: BackgroundMode.automatic,
      );
      expect(model.objects.length, 1);
      expect(model.objects.single.path.contains(const Offset(50, 50)), true);
      expect(model.objects.single.path.contains(const Offset(10, 10)), false);
      expect(model.warnings.join(), contains(inverted ? 'dunkel' : 'hell'));
    }
  });
  test('manual background overrides the border suggestion', () {
    final values = List<int>.filled(25, 0)..[12] = 255;
    final m = vectorizePixels(
      pixels(values),
      5,
      5,
      background: BackgroundMode.light,
    );
    expect(m.objects.single.path.contains(const Offset(10, 10)), true);
    expect(m.objects.single.path.contains(const Offset(50, 50)), false);
  });
  test('transparent pixels are never light foreground on dark background', () {
    final data = pixels([0, 0, 0, 0, 255, 0, 0, 0, 0]);
    data[3] = 0;
    final m = vectorizePixels(data, 3, 3, background: BackgroundMode.dark);
    expect(m.objects.single.path.contains(const Offset(50, 50)), true);
    expect(m.objects.any((o) => o.path.contains(const Offset(10, 10))), false);
  });
  test('all 3 by 3 masks preserve filled pixels through SVG round trip', () {
    for (var mask = 0; mask < 512; mask++) {
      final values = List<int>.generate(
        9,
        (i) => mask & (1 << i) != 0 ? 0 : 255,
      );
      final model = vectorizePixels(pixels(values), 3, 3);
      for (final object in model.objects) {
        object.operation = Operation.fill;
      }
      if (model.objects.isEmpty) continue;
      final imported = parseSvg(model.export(), 96);
      for (var i = 0; i < 9; i++) {
        final point = Offset((i % 3 + .5) * 100 / 3, (i ~/ 3 + .5) * 100 / 3);
        expect(
          model.objects.any((o) => o.path.contains(point)),
          values[i] == 0,
          reason: 'preview mask $mask pixel $i',
        );
        expect(
          imported.objects.any((o) => o.path.contains(point)),
          values[i] == 0,
          reason: 'export mask $mask pixel $i',
        );
      }
    }
  });
  test('traces outer boundary and hole as closed paths', () {
    final m = vectorizePixels(pixels([0, 0, 0, 0, 255, 0, 0, 0, 0]), 3, 3);
    expect(m.objects.length, 1);
    expect(m.objects.single.path.contains(const Offset(50, 50)), false);
    expect(m.objects.single.path.contains(const Offset(10, 10)), true);
    expect(m.objects.every((o) => o.closed && o.data.endsWith('Z')), true);
    expect(m.export(), contains('stroke="#0000FF"'));
    m.objects.single.operation = Operation.fill;
    final exported = m.export();
    expect(exported, contains('fill-rule="evenodd"'));
    final imported = parseSvg(exported, 96);
    expect(imported.objects.single.path.contains(const Offset(50, 50)), false);
    expect(imported.objects.single.path.contains(const Offset(10, 10)), true);
  });
  test('island inside a hole remains independently filled', () {
    final values = List<int>.generate(49, (i) {
      final x = i % 7, y = i ~/ 7;
      return x == 0 || y == 0 || x == 6 || y == 6 || (x == 3 && y == 3)
          ? 0
          : 255;
    });
    final m = vectorizePixels(pixels(values), 7, 7, simplification: 4);
    expect(m.objects.length, 2);
    expect(
      m.objects.where((o) => o.path.contains(const Offset(50, 50))).length,
      1,
    );
    expect(m.objects.any((o) => o.path.contains(const Offset(30, 30))), false);
    expect(m.warnings, isNotEmpty);
  });
  test('minimum area preserves holes and filters by filled area', () {
    final input = pixels([0, 0, 0, 0, 255, 0, 0, 0, 0]);
    final m = vectorizePixels(input, 3, 3, minArea: 2);
    expect(m.objects.single.path.contains(const Offset(50, 50)), false);
    expect(vectorizePixels(input, 3, 3, minArea: 9).objects, isEmpty);
  });
  test('rotation and cropping use the selected image region', () {
    final m = vectorizePixels(
      pixels([0, 255, 255, 255, 255, 255]),
      3,
      2,
      turns: 1,
      right: .5,
    );
    expect(m.objects, isEmpty);
    final full = vectorizePixels(
      pixels([0, 255, 255, 255, 255, 255]),
      3,
      2,
      turns: 1,
    );
    expect(full.objects.single.path.getBounds().left, 50);
  });
  test('transparent black is treated as white', () {
    final m = vectorizePixels(Uint8List.fromList([0, 0, 0, 0]), 1, 1);
    expect(m.objects, isEmpty);
  });
  test('diagonal contacts create closed separate contours', () {
    final m = vectorizePixels(pixels([0, 255, 255, 0]), 2, 2);
    expect(m.objects.length, 2);
  });
  test('minimum area removes small contours without changing the default', () {
    final input = pixels([0, 255, 0, 0, 255, 255, 0, 0]);
    expect(vectorizePixels(input, 4, 2).objects.length, 2);
    expect(vectorizePixels(input, 4, 2, minArea: 2).objects.length, 1);
  });
  test(
    'simplification reduces staircase vertices and keeps contours closed',
    () {
      final input = pixels([0, 255, 255, 0, 0, 255, 0, 0, 0]);
      final raw = vectorizePixels(input, 3, 3).objects.single;
      final reduced = vectorizePixels(
        input,
        3,
        3,
        simplification: 1,
      ).objects.single;
      expect(
        reduced.data.split('L').length,
        lessThan(raw.data.split('L').length),
      );
      expect(reduced.closed, true);
    },
  );
}
