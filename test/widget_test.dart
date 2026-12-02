import 'package:flutter_test/flutter_test.dart';
import 'package:svg_builder/svg_model.dart';

void main() {
  test('physical dimensions, inherited transform and export colors', () {
    final m = parseSvg(
      '<svg xmlns="http://www.w3.org/2000/svg" width="100mm" height="50mm" viewBox="0 0 200 100"><g transform="translate(20 10)" stroke="red" fill="none"><rect width="40" height="20"/></g></svg>',
      96,
    );
    expect(m.width, 100);
    expect(m.height, 50);
    expect(m.bounds.left, 10);
    expect(m.bounds.width, 20);
    expect(m.objects.single.closed, true);
    m.objects.single.operation = Operation.cut;
    expect(m.export(), contains('stroke="#FF0000"'));
    expect(m.export(), contains('M10 5'));
  });
  test('pixel DPI and local use with preserveAspectRatio', () {
    final m = parseSvg(
      '<svg width="96px" height="96px" viewBox="0 0 48 24"><defs><circle id="c" cx="12" cy="12" r="6"/></defs><use href="#c" x="12"/></svg>',
      96,
    );
    expect(m.width, closeTo(25.4, 0.0001));
    expect(m.bounds.center.dx, closeTo(12.7, 0.001));
    expect(m.assumed, true);
  });
  test('open contours and stroke concerns are identified', () {
    final m = parseSvg(
      '<svg width="10mm" height="10mm" viewBox="0 0 10 10"><path d="M0 0L10 10" stroke="blue" stroke-width="3" stroke-dasharray="1 1"/></svg>',
      96,
    );
    expect(m.objects.single.closed, false);
    expect(m.objects.single.warning, contains('Gestrichelt'));
  });
}
