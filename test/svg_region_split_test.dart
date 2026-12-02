import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:svg_builder/svg_model.dart';
import 'package:svg_builder/svg_region_split.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('removing a background keeps islands inside its cutouts', () {
    final m = parseSvg(
      '<svg width="100mm" height="100mm" viewBox="0 0 100 100"><path fill-rule="evenodd" d="M0 0H100V100H0Z M20 20H80V80H20Z M40 40H60V60H40Z"/></svg>',
      96,
    );
    final split = splitSvgRegion(m.objects.single, const Offset(5, 5));
    expect(split, isNotNull);
    expect(split![1].path.contains(const Offset(5, 5)), true);
    expect(split[1].path.contains(const Offset(50, 50)), false);
    expect(split[0].path.contains(const Offset(50, 50)), true);
  });
  test('splits one island and keeps its hole without changing the rest', () {
    final m = parseSvg(
      '<svg width="100mm" height="100mm" viewBox="0 0 100 100"><path fill="#aabbcc" fill-rule="evenodd" d="M0 0H40V40H0Z M10 10H30V30H10Z M60 10H90V40H60Z"/></svg>',
      96,
    );
    final split = splitSvgRegion(m.objects.single, const Offset(5, 5));
    expect(split, isNotNull);
    expect(split![1].path.contains(const Offset(5, 5)), true);
    expect(split[1].path.contains(const Offset(20, 20)), false);
    expect(split[0].path.contains(const Offset(70, 20)), true);
    expect(split[0].path.contains(const Offset(5, 5)), false);
    m.objects
      ..clear()
      ..addAll(split);
    split[1].operation = Operation.ignore;
    final reimport = parseSvg(m.export(), 96);
    expect(reimport.objects.single.path.contains(const Offset(70, 20)), true);
    expect(reimport.objects.single.path.contains(const Offset(5, 5)), false);
  });
  test(
    'refuses overlapping components when safe isolation is not possible',
    () {
      final m = parseSvg(
        '<svg width="100mm" height="100mm" viewBox="0 0 100 100"><path d="M0 0H50V50H0Z M25 0H75V50H25Z M80 80H90V90H80Z"/></svg>',
        96,
      );
      expect(splitSvgRegion(m.objects.single, const Offset(5, 5)), isNull);
    },
  );
}
