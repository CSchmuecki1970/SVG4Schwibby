import 'dart:math' as math;
import 'dart:ui';

import 'package:path_parsing/path_parsing.dart';

import 'svg_model.dart';

/// Curves are flattened adaptively; this detects crossings approximately and
/// does not establish safety for tangencies or gaps near the tolerance.
List<String> checkGeometry(SvgDocumentModel model) {
  final messages = <String>{};
  final segments = <_Segment>[];
  final active = model.objects
      .where((o) => o.operation != Operation.ignore)
      .toList();
  if (active.isEmpty) return ['Keine exportierbaren Objekte ausgewählt.'];
  for (var i = 0; i < active.length; i++) {
    final object = active[i];
    final reader = _Reader(i, .01 / model.scale);
    try {
      writeSvgPathDataToPath(object.data, reader);
      if (reader.invalid)
        messages.add('${object.name}: ungültige Koordinaten.');
      if (reader.zeroLength) messages.add('${object.name}: Linien ohne Länge.');
      if (reader.curves)
        messages.add(
          '${object.name}: Kurvenprüfung ist angenähert (0,01 mm); knappe Abstände und Berührungen gesondert prüfen.',
        );
      if (reader.curveLimit)
        messages.add(
          '${object.name}: Kurvenprüfung wegen hoher Komplexität begrenzt.',
        );
      if (reader.segments.isEmpty && !reader.curves)
        messages.add('${object.name}: keine nutzbare Geometrie.');
      if (!object.closed && object.operation == Operation.fill)
        messages.add('${object.name}: offene Kontur für Flächengravur.');
      segments.addAll(reader.segments);
    } catch (_) {
      messages.add('${object.name}: Geometrie konnte nicht geprüft werden.');
    }
  }
  // Bound UI work for large photographs. Never silently claim a complete check.
  var comparisons = 0;
  for (var i = 0; i < segments.length; i++) {
    for (var j = i + 1; j < segments.length; j++) {
      if (++comparisons > 250000) {
        messages.add(
          'Prüfung wegen hoher Konturzahl begrenzt; weitere Überschneidungen können vorhanden sein.',
        );
        return messages.toList();
      }
      final a = segments[i], b = segments[j];
      final issue = _intersection(a, b);
      if (issue == null) continue;
      final names = a.owner == b.owner
          ? active[a.owner].name
          : '${active[a.owner].name} / ${active[b.owner].name}';
      messages.add('$names: $issue');
    }
  }
  return messages.toList();
}

double _cross(Offset a, Offset b) => a.dx * b.dy - a.dy * b.dx;

String? _intersection(_Segment a, _Segment b) {
  const epsilon = 1e-8;
  final r = a.end - a.start, s = b.end - b.start, q = b.start - a.start;
  final denominator = _cross(r, s);
  final tolerance = epsilon * math.max(1.0, r.distance * s.distance);
  if (denominator.abs() <= tolerance) {
    if (_cross(q, r).abs() > epsilon * math.max(1.0, q.distance * r.distance))
      return null;
    final length = r.distanceSquared;
    if (length == 0) return null;
    double project(Offset p) => (p.dx * r.dx + p.dy * r.dy) / length;
    final t0 = project(q), t1 = project(b.end - a.start);
    final overlap =
        math.min(1.0, math.max(t0, t1)) - math.max(0.0, math.min(t0, t1));
    return overlap > epsilon ? 'Doppelte oder überlappende Linien.' : null;
  }
  final t = _cross(q, s) / denominator, u = _cross(q, r) / denominator;
  if (t < -epsilon || t > 1 + epsilon || u < -epsilon || u > 1 + epsilon)
    return null;
  // Shared endpoints are valid for polygon corners and touching components.
  final tEnd = t.abs() <= epsilon || (t - 1).abs() <= epsilon;
  final uEnd = u.abs() <= epsilon || (u - 1).abs() <= epsilon;
  if (tEnd && uEnd) return null;
  return a.owner == b.owner
      ? 'Selbstüberschneidung oder Berührung einer Kontur.'
      : 'Konturen kreuzen oder berühren sich.';
}

class _Segment {
  _Segment(this.start, this.end, this.owner);
  final Offset start, end;
  final int owner;
}

class _Reader implements PathProxy {
  _Reader(this.owner, this.tolerance);
  final int owner;
  final double tolerance;
  final segments = <_Segment>[];
  Offset? current, start;
  bool curves = false, invalid = false, zeroLength = false, curveLimit = false;
  bool valid(Offset p) => p.dx.isFinite && p.dy.isFinite;
  @override
  void moveTo(double x, double y) {
    current = start = Offset(x, y);
    invalid |= !valid(current!);
  }

  @override
  void lineTo(double x, double y) {
    final next = Offset(x, y);
    if (current == null || !valid(next) || !valid(current!)) {
      invalid = true;
    } else if ((next - current!).distanceSquared < 1e-20) {
      zeroLength = true;
    } else {
      segments.add(_Segment(current!, next, owner));
    }
    current = next;
  }

  @override
  void cubicTo(
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  ) {
    curves = true;
    final a = current,
        b = Offset(x1, y1),
        c = Offset(x2, y2),
        d = Offset(x3, y3);
    if (a == null || !valid(a) || !valid(b) || !valid(c) || !valid(d)) {
      invalid = true;
      current = d;
      return;
    }
    void flatten(Offset p0, Offset p1, Offset p2, Offset p3, int depth) {
      if (segments.length >= 10000) {
        curveLimit = true;
        return;
      }
      final chord = p3 - p0;
      double distance(Offset p) {
        if (chord.distanceSquared == 0) return (p - p0).distance;
        final v = p - p0;
        final t = ((v.dx * chord.dx + v.dy * chord.dy) / chord.distanceSquared)
            .clamp(0.0, 1.0);
        return (v - chord * t).distance;
      }

      if (math.max(distance(p1), distance(p2)) <= tolerance || depth >= 16) {
        if (depth >= 16 && math.max(distance(p1), distance(p2)) > tolerance)
          curveLimit = true;
        if ((p3 - p0).distanceSquared > 1e-20)
          segments.add(_Segment(p0, p3, owner));
        return;
      }
      final ab = (p0 + p1) / 2, bc = (p1 + p2) / 2, cd = (p2 + p3) / 2;
      final abc = (ab + bc) / 2, bcd = (bc + cd) / 2, mid = (abc + bcd) / 2;
      flatten(p0, ab, abc, mid, depth + 1);
      flatten(mid, bcd, cd, p3, depth + 1);
    }

    flatten(a, b, c, d, 0);
    current = d;
  }

  @override
  void close() {
    if (start != null && current != start) lineTo(start!.dx, start!.dy);
    current = start;
  }
}
