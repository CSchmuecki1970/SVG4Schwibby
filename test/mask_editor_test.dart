import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:svg_builder/mask_editor.dart';

void main() {
  test('brush selects by original color and stays inside its circle', () {
    final original = Uint8List(5 * 5 * 4);
    for (var i = 0; i < 25; i++) {
      original.setRange(i * 4, i * 4 + 4, [100, 100, 100, 255]);
    }
    original.setRange((2 * 5 + 3) * 4, (2 * 5 + 3) * 4 + 4, [
      200,
      200,
      200,
      255,
    ]);
    final mask = Uint8List.fromList(List.filled(25, 255));
    expect(editMask(original, mask, 5, 5, 2, 2, 1, 10, false), 4);
    expect(mask[2 * 5 + 3], 255);
    expect(mask[1 * 5 + 1], 255);
    expect(mask[2 * 5 + 2], 0);
    expect(editMask(original, mask, 5, 5, 2, 2, 1, 10, true), 4);
    expect(mask.every((value) => value == 255), isTrue);
  });

  test('restoring respects the source alpha and bounds', () {
    final original = Uint8List.fromList([
      10,
      20,
      30,
      120,
      10,
      20,
      30,
      0,
      100,
      100,
      100,
      255,
      10,
      20,
      30,
      255,
    ]);
    final mask = Uint8List(4);
    expect(editMask(original, mask, 2, 2, 0, 0, 20, 0, true), 2);
    expect(mask, [120, 0, 0, 255]);
    expect(
      () => editMask(original, mask, 2, 2, -1, 0, 1, 0, false),
      throwsArgumentError,
    );
  });
}
