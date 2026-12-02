import 'package:flutter_test/flutter_test.dart';
import 'package:svg_builder/geometry_check.dart';
import 'package:svg_builder/svg_model.dart';

SvgDocumentModel document(String paths) => parseSvg(
  '<svg width="100mm" height="100mm" viewBox="0 0 100 100">$paths</svg>',
  96,
);

void main() {
  test('ordinary polygon and compound hole have no crossing warnings', () {
    expect(
      checkGeometry(
        document(
          '<path d="M0 0L10 0L10 10L0 10Z M2 2L2 8L8 8L8 2Z" fill-rule="evenodd"/>',
        ),
      ),
      isEmpty,
    );
  });
  test('bow tie is detected despite zero signed area', () {
    expect(
      checkGeometry(document('<path d="M0 0L10 10L0 10L10 0Z"/>')).join(),
      contains('Selbstüberschneidung'),
    );
  });
  test('reverse direction and partially overlapping lines are detected', () {
    for (final second in ['M10 0L0 0', 'M5 0L15 0']) {
      final m = document(
        '<path d="M0 0L10 0" stroke="black"/><path d="$second" stroke="black"/>',
      );
      expect(checkGeometry(m).join(), contains('überlappende'));
      m.objects.last.operation = Operation.ignore;
      expect(checkGeometry(m), isEmpty);
    }
  });
  test('touching endpoints are permitted, crossing objects are reported', () {
    expect(
      checkGeometry(
        document(
          '<path d="M0 0L10 0" stroke="black"/><path d="M10 0L10 10" stroke="black"/>',
        ),
      ),
      isEmpty,
    );
    expect(
      checkGeometry(
        document(
          '<path d="M0 0L10 10" stroke="black"/><path d="M0 10L10 0" stroke="black"/>',
        ),
      ).join(),
      contains('kreuzen'),
    );
  });
  test('curves are approximated rather than treated as chords', () {
    final warnings = checkGeometry(
      document('<path d="M0 0C0 10 10 10 10 0Z"/>'),
    );
    expect(warnings.join(), contains('angenähert'));
    expect(warnings.join(), isNot(contains('überlappende')));
  });
  test('curve crossing and close non-crossing curves', () {
    final crossing = document(
      '<path d="M0 0C0 10 10 10 10 0" stroke="black"/><path d="M0 5L10 5" stroke="black"/>',
    );
    expect(checkGeometry(crossing).join(), contains('kreuzen'));
    final separated = document(
      '<path d="M0 0C0 10 10 10 10 0" stroke="black"/><path d="M0 8L10 8" stroke="black"/>',
    );
    expect(checkGeometry(separated).join(), isNot(contains('kreuzen')));
    expect(checkGeometry(separated).join(), contains('angenähert'));
  });
  test('zero length segments are reported', () {
    expect(
      checkGeometry(document('<path d="M0 0L0 0L10 10" stroke="black"/>'))
          .join(),
      contains('ohne Länge'),
    );
  });
}
