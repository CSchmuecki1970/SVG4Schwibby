import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:path_parsing/path_parsing.dart';
import 'package:vector_math/vector_math_64.dart' as v;
import 'package:xml/xml.dart';

enum Operation { cut, line, fill, ignore }

/// Parse common SVG solid-color syntaxes. Unsupported paints stay explicit so
/// the importer can warn instead of silently treating them as source colors.
Color? svgSolidColor(String? input) {
  if (input == null) return null;
  final s = input.trim().toLowerCase();
  const named = <String, int>{
    'black': 0x000000,
    'white': 0xffffff,
    'red': 0xff0000,
    'green': 0x008000,
    'blue': 0x0000ff,
    'yellow': 0xffff00,
    'cyan': 0x00ffff,
    'aqua': 0x00ffff,
    'magenta': 0xff00ff,
    'fuchsia': 0xff00ff,
    'gray': 0x808080,
    'grey': 0x808080,
    'silver': 0xc0c0c0,
    'maroon': 0x800000,
    'olive': 0x808000,
    'lime': 0x00ff00,
    'teal': 0x008080,
    'navy': 0x000080,
    'purple': 0x800080,
    'orange': 0xffa500,
    'brown': 0xa52a2a,
    'pink': 0xffc0cb,
    'rebeccapurple': 0x663399,
  };
  if (s == 'none') return null;
  if (s == 'transparent') return const Color(0x00000000);
  if (named.containsKey(s)) return Color(0xff000000 | named[s]!);
  if (RegExp(r'^#[0-9a-f]{3,4}$').hasMatch(s)) {
    final digits = s.substring(1).split('').map((c) => '$c$c').join();
    final rgb = int.parse(digits.substring(0, 6), radix: 16);
    final alpha = digits.length == 8
        ? int.parse(digits.substring(6, 8), radix: 16)
        : 255;
    return Color((alpha << 24) | rgb);
  }
  if (RegExp(r'^#[0-9a-f]{6}([0-9a-f]{2})?$').hasMatch(s)) {
    final rgb = int.parse(s.substring(1, 7), radix: 16);
    final alpha = s.length == 9 ? int.parse(s.substring(7, 9), radix: 16) : 255;
    return Color((alpha << 24) | rgb);
  }
  final match = RegExp(r'^rgb\(\s*([^,]+),\s*([^,]+),\s*([^,]+)\s*\)$')
      .firstMatch(s);
  if (match != null) {
    int? channel(String raw) {
      final t = raw.trim();
      final n = double.tryParse(
        t.endsWith('%') ? t.substring(0, t.length - 1) : t,
      );
      if (n == null || !n.isFinite) return null;
      return (t.endsWith('%') ? n * 255 / 100 : n).round().clamp(0, 255);
    }

    final r = channel(match[1]!),
        g = channel(match[2]!),
        b = channel(match[3]!);
    if (r != null && g != null && b != null)
      return Color.fromARGB(255, r, g, b);
  }
  return null;
}

extension OperationInfo on Operation {
  String get label => switch (this) {
    Operation.cut => 'Schneiden · C02',
    Operation.line => 'Liniengravur · C01',
    Operation.fill => 'Flächengravur · C00',
    Operation.ignore => 'Ignorieren',
  };
  Color get color => switch (this) {
    Operation.cut => Colors.red,
    Operation.line => Colors.blue,
    Operation.fill => Colors.black,
    Operation.ignore => Colors.grey,
  };
  String get hex => switch (this) {
    Operation.cut => '#FF0000',
    Operation.line => '#0000FF',
    _ => '#000000',
  };
}

class SvgObject {
  SvgObject(
    this.name,
    this.sourceColor,
    this.path,
    this.data,
    this.closed,
    this.warning,
    this.operation, {
    this.originalFill,
    this.originalStroke,
    this.originalStrokeWidth = 1,
  });
  final String name, sourceColor, data;
  final Path path;
  final bool closed;
  final String? warning;

  /// SVG paint information for the source-color preview; null denotes a
  /// generated object without separate source paint attributes.
  final String? originalFill, originalStroke;
  final double originalStrokeWidth;
  Operation operation;
  bool selected = false, confirmed = false;
}

class SvgDocumentModel {
  SvgDocumentModel(
    this.width,
    this.height,
    this.assumed,
    this.objects,
    this.warnings,
  );
  double width, height;
  final bool assumed;
  final List<SvgObject> objects;
  final List<String> warnings;
  bool showSourceColors = false;
  Rect get bounds {
    Rect? b;
    for (final o in objects) {
      final r = o.path.getBounds();
      b = b == null ? r : b.expandToInclude(r);
    }
    return b ?? Rect.zero;
  }

  double scale = 1;
  String export() {
    final b = StringBuffer(
      '<svg xmlns="http://www.w3.org/2000/svg" width="${width * scale}mm" height="${height * scale}mm" viewBox="0 0 ${width * scale} ${height * scale}">\n',
    );
    for (final o in objects) {
      if (o.operation == Operation.ignore) continue;
      final fill = o.operation == Operation.fill;
      b.writeln(
        '<path d="${o.data}" transform="scale($scale)" fill-rule="${o.path.fillType == PathFillType.evenOdd ? 'evenodd' : 'nonzero'}" fill="${fill ? o.operation.hex : 'none'}" stroke="${fill ? 'none' : o.operation.hex}"${fill ? '' : ' stroke-width="0.01"'}/>',
      );
    }
    b.write('</svg>');
    return b.toString();
  }
}

class _Writer implements PathProxy {
  _Writer(this.matrix);
  final v.Matrix4 matrix;
  final Path path = Path();
  final StringBuffer out = StringBuffer();
  bool closed = true, active = false;
  Offset point(double x, double y) {
    final p = matrix.transform3(v.Vector3(x, y, 0));
    return Offset(p.x, p.y);
  }

  String f(double n) {
    final s = n.toStringAsFixed(6).replaceFirst(RegExp(r'\.?0+$'), '');
    return s.isEmpty || s == '-' ? '0' : s;
  }

  @override
  void moveTo(double x, double y) {
    if (active) closed = false;
    active = true;
    final p = point(x, y);
    path.moveTo(p.dx, p.dy);
    out.write('M${f(p.dx)} ${f(p.dy)} ');
  }

  @override
  void lineTo(double x, double y) {
    final p = point(x, y);
    path.lineTo(p.dx, p.dy);
    out.write('L${f(p.dx)} ${f(p.dy)} ');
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
    final a = point(x1, y1), b = point(x2, y2), c = point(x3, y3);
    path.cubicTo(a.dx, a.dy, b.dx, b.dy, c.dx, c.dy);
    out.write(
      'C${f(a.dx)} ${f(a.dy)} ${f(b.dx)} ${f(b.dy)} ${f(c.dx)} ${f(c.dy)} ',
    );
  }

  @override
  void close() {
    path.close();
    out.write('Z ');
    active = false;
  }

  bool get isClosed => closed && !active;
}

/// Normalized path data produced by [_Writer] uses absolute M/L/C/Z commands.
Path parseNormalizedPath(String data, PathFillType fillType) {
  final writer = _Writer(v.Matrix4.identity());
  writeSvgPathDataToPath(data, writer);
  writer.path.fillType = fillType;
  return writer.path;
}

final _num = RegExp(r'[-+]?(?:\d*\.\d+|\d+\.?\d*)(?:[eE][-+]?\d+)?');
List<double> nums(String s) =>
    _num.allMatches(s).map((m) => double.parse(m.group(0)!)).toList();
double number(String? s, [double fallback = 0]) =>
    s == null ? fallback : double.tryParse(s) ?? fallback;
double? lengthMm(String? s, double dpi) {
  if (s == null) return null;
  final m = RegExp(
    r'^\s*([-+]?(?:\d*\.\d+|\d+\.?\d*)(?:[eE][-+]?\d+)?)\s*(mm|cm|in|pt|px)?\s*$',
  ).firstMatch(s);
  if (m == null) return null;
  final x = double.parse(m[1]!);
  return x *
      switch (m[2]) {
        'mm' => 1.0,
        'cm' => 10.0,
        'in' => 25.4,
        'pt' => 25.4 / 72,
        _ => 25.4 / dpi,
      };
}

v.Matrix4 transform(String? s) {
  final result = v.Matrix4.identity();
  if (s == null) return result;
  for (final m in RegExp(r'([a-zA-Z]+)\s*\(([^)]*)\)').allMatches(s)) {
    final a = nums(m[2]!);
    final t = v.Matrix4.identity();
    switch (m[1]) {
      case 'matrix':
        if (a.length >= 6) {
          t.setEntry(0, 0, a[0]);
          t.setEntry(1, 0, a[1]);
          t.setEntry(0, 1, a[2]);
          t.setEntry(1, 1, a[3]);
          t.setEntry(0, 3, a[4]);
          t.setEntry(1, 3, a[5]);
        }
      case 'translate':
        if (a.isNotEmpty)
          t.translateByDouble(a[0], a.length > 1 ? a[1] : 0, 0, 1);
      case 'scale':
        if (a.isNotEmpty)
          t.scaleByDouble(a[0], a.length > 1 ? a[1] : a[0], 1, 1);
      case 'rotate':
        if (a.isNotEmpty) {
          final x = a.length > 2 ? a[1] : 0.0, y = a.length > 2 ? a[2] : 0.0;
          t.translateByDouble(x, y, 0, 1);
          t.rotateZ(a[0] * math.pi / 180);
          t.translateByDouble(-x, -y, 0, 1);
        }
      case 'skewX':
        if (a.isNotEmpty) t.setEntry(0, 1, math.tan(a[0] * math.pi / 180));
      case 'skewY':
        if (a.isNotEmpty) t.setEntry(1, 0, math.tan(a[0] * math.pi / 180));
    }
    result.multiply(t);
  }
  return result;
}

String shape(XmlElement e) {
  String a(String k, [String d = '0']) => e.getAttribute(k) ?? d;
  switch (e.name.local) {
    case 'path':
      return a('d', '');
    case 'line':
      return 'M${a('x1')} ${a('y1')} L${a('x2')} ${a('y2')}';
    case 'polyline':
    case 'polygon':
      final p = nums(a('points', ''));
      if (p.length < 4) return '';
      final s = StringBuffer('M${p[0]} ${p[1]} ');
      for (var i = 2; i + 1 < p.length; i += 2) {
        s.write('L${p[i]} ${p[i + 1]} ');
      }
      if (e.name.local == 'polygon') s.write('Z');
      return s.toString();
    case 'rect':
      final x = number(a('x')),
          y = number(a('y')),
          w = number(a('width')),
          h = number(a('height'));
      var rx = number(e.getAttribute('rx'), number(e.getAttribute('ry'))),
          ry = number(e.getAttribute('ry'), rx);
      rx = rx.clamp(0, w / 2);
      ry = ry.clamp(0, h / 2);
      if (rx == 0 || ry == 0) return 'M$x $y h$w v$h h${-w} Z';
      return 'M${x + rx} $y H${x + w - rx} A$rx $ry 0 0 1 ${x + w} ${y + ry} V${y + h - ry} A$rx $ry 0 0 1 ${x + w - rx} ${y + h} H${x + rx} A$rx $ry 0 0 1 $x ${y + h - ry} V${y + ry} A$rx $ry 0 0 1 ${x + rx} $y Z';
    case 'circle':
    case 'ellipse':
      final x = number(a('cx')),
          y = number(a('cy')),
          rx = number(a(e.name.local == 'circle' ? 'r' : 'rx')),
          ry = number(a(e.name.local == 'circle' ? 'r' : 'ry'));
      return 'M${x - rx} $y A$rx $ry 0 1 0 ${x + rx} $y A$rx $ry 0 1 0 ${x - rx} $y Z';
  }
  return '';
}

SvgDocumentModel parseSvg(String source, double dpi) {
  final doc = XmlDocument.parse(source);
  final root = doc.rootElement;
  if (root.name.local != 'svg') throw FormatException('Keine SVG-Datei');
  final vb = nums(root.getAttribute('viewBox') ?? '');
  final w = lengthMm(root.getAttribute('width'), dpi),
      h = lengthMm(root.getAttribute('height'), dpi);
  final assumed =
      !RegExp(r'(mm|cm|in|pt)\s*$')
          .hasMatch(root.getAttribute('width') ?? '') ||
      !RegExp(r'(mm|cm|in|pt)\s*$').hasMatch(root.getAttribute('height') ?? '');
  final width = w ?? (vb.length == 4 ? vb[2] * 25.4 / dpi : 300 * 25.4 / dpi),
      height = h ?? (vb.length == 4 ? vb[3] * 25.4 / dpi : 150 * 25.4 / dpi);
  if (width <= 0 || height <= 0)
    throw FormatException('Ungültige Zeichenflächengröße');
  final view = vb.length == 4
      ? vb
      : [0.0, 0.0, width * dpi / 25.4, height * dpi / 25.4];
  if (view[2] <= 0 || view[3] <= 0) throw FormatException('Ungültige viewBox');
  var sx = width / view[2], sy = height / view[3];
  double dx = 0, dy = 0;
  final par = root.getAttribute('preserveAspectRatio') ?? 'xMidYMid meet';
  if (!par.contains('none')) {
    final s = par.contains('slice') ? math.max(sx, sy) : math.min(sx, sy);
    sx = sy = s;
    final extraX = width - view[2] * s, extraY = height - view[3] * s;
    dx = par.contains('xMax')
        ? extraX
        : par.contains('xMid')
        ? extraX / 2
        : 0;
    dy = par.contains('YMax')
        ? extraY
        : par.contains('YMid')
        ? extraY / 2
        : 0;
  }
  final base = v.Matrix4.identity()
    ..translateByDouble(dx, dy, 0, 1)
    ..scaleByDouble(sx, sy, 1, 1)
    ..translateByDouble(-view[0], -view[1], 0, 1);
  final ids = <String, XmlElement>{};
  for (final e in doc.descendants.whereType<XmlElement>()) {
    final id = e.getAttribute('id');
    if (id != null) ids[id] = e;
  }
  final objects = <SvgObject>[], warnings = <String>[];
  void visit(
    XmlElement e,
    v.Matrix4 parent,
    Map<String, String> inherited,
    Set<String> refs, {
    bool referenced = false,
  }) {
    final tag = e.name.local;
    if (tag == 'svg' && e != root)
      warnings.add('Verschachtelter SVG-Viewport wird nicht aufgelöst.');
    if (e.getAttribute('opacity') != null || e.getAttribute('filter') != null)
      warnings.add('Transparenz oder Filter bei <> wird nicht angewendet.');
    if ([
          'defs',
          'symbol',
          'clipPath',
          'mask',
          'pattern',
          'linearGradient',
          'radialGradient',
        ].contains(tag) &&
        !referenced)
      return;
    if (['script', 'metadata', 'title', 'desc'].contains(tag)) return;
    final style = Map<String, String>.from(inherited);
    for (final k in [
      'fill',
      'stroke',
      'stroke-width',
      'stroke-dasharray',
      'display',
      'visibility',
      'opacity',
      'fill-rule',
    ]) {
      final value = e.getAttribute(k);
      if (value != null) style[k] = value;
    }
    for (final part in (e.getAttribute('style') ?? '').split(';')) {
      final i = part.indexOf(':');
      if (i > 0)
        style[part.substring(0, i).trim()] = part.substring(i + 1).trim();
    }
    if (style['display'] == 'none' || style['visibility'] == 'hidden') return;
    final mat = parent.clone()
      ..multiply(transform(e.getAttribute('transform')));
    if (tag == 'use') {
      final href =
          e.getAttribute('href') ??
          e.getAttribute('href', namespaceUri: 'http://www.w3.org/1999/xlink');
      if (href == null ||
          !href.startsWith('#') ||
          !ids.containsKey(href.substring(1)) ||
          refs.contains(href)) {
        warnings.add('Nicht auflösbare oder zyklische use-Referenz: $href');
        return;
      }
      mat.translateByDouble(
        number(e.getAttribute('x')),
        number(e.getAttribute('y')),
        0,
        1,
      );
      visit(ids[href.substring(1)]!, mat, style, {
        ...refs,
        href,
      }, referenced: true);
      return;
    }
    if ([
      'path',
      'rect',
      'circle',
      'ellipse',
      'line',
      'polyline',
      'polygon',
    ].contains(tag)) {
      final data = shape(e);
      if (data.isEmpty) return;
      try {
        final writer = _Writer(mat);
        writeSvgPathDataToPath(data, writer);
        writer.path.fillType = style['fill-rule'] == 'evenodd'
            ? PathFillType.evenOdd
            : PathFillType.nonZero;
        final stroke = (style['stroke'] ?? 'none').trim(),
            fill = (style['fill'] ?? 'black').trim();
        if (stroke.toLowerCase() == 'none' && fill.toLowerCase() == 'none')
          return;
        final sourceColor = stroke != 'none' ? stroke : fill;
        for (final paint in [fill, stroke]) {
          if (paint.toLowerCase() != 'none' && svgSolidColor(paint) == null) {
            final warning =
                'SVG-Farbe oder Farbverlauf "$paint" wird in der Vorschau nicht unterstützt.';
            if (!warnings.contains(warning)) warnings.add(warning);
          }
        }
        final op = stroke != 'none' ? Operation.line : Operation.fill;
        final reasons = <String>[];
        if (stroke != 'none' && number(style['stroke-width'], 1) > 1)
          reasons.add('Breite Kontur');
        if (stroke != 'none' &&
            style['stroke-dasharray'] != null &&
            style['stroke-dasharray'] != 'none')
          reasons.add('Gestrichelte Kontur');
        if (style['fill-rule'] == 'evenodd')
          warnings.add(
            'Even-odd-Füllregel bei ${e.getAttribute('id') ?? tag}: Ausgabe in LightBurn prüfen.',
          );
        objects.add(
          SvgObject(
            e.getAttribute('id') ?? '$tag ${objects.length + 1}',
            sourceColor,
            writer.path,
            writer.out.toString(),
            writer.isClosed,
            reasons.isEmpty ? null : reasons.join(' und '),
            op,
            originalFill: fill,
            originalStroke: stroke,
            originalStrokeWidth:
                number(style['stroke-width'], 1) *
                (math.sqrt(
                      mat.storage[0] * mat.storage[0] +
                          mat.storage[1] * mat.storage[1],
                    ) +
                    math.sqrt(
                      mat.storage[4] * mat.storage[4] +
                          mat.storage[5] * mat.storage[5],
                    )) /
                2,
          ),
        );
      } catch (err) {
        warnings.add('Geometrie $tag konnte nicht gelesen werden: $err');
      }
      return;
    }
    if (!['svg', 'g', 'symbol', 'a', 'switch'].contains(tag)) {
      warnings.add('Nicht unterstützt: <$tag>');
      return;
    }
    for (final child in e.children.whereType<XmlElement>()) {
      visit(child, mat, style, refs);
    }
  }

  visit(root, base, {}, {});
  if (source.contains('<style'))
    warnings.add(
      'CSS-Stylesheets werden nicht unterstützt; Darstellung und Farben prüfen.',
    );
  if (source.contains('clip-path') || source.contains('mask='))
    warnings.add('Clipping und Masken werden nicht angewendet.');
  return SvgDocumentModel(width, height, assumed, objects, warnings);
}
