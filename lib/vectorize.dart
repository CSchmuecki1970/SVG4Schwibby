import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'svg_model.dart';

enum BackgroundMode { automatic, light, dark }

/// Traces binary foreground regions. Fully transparent pixels are background.
SvgDocumentModel vectorizePixels(
  Uint8List rgba,
  int width,
  int height, {
  int turns = 0,
  double left = 0,
  double right = 0,
  double top = 0,
  double bottom = 0,
  double contrast = 1,
  double threshold = 128,
  double minArea = 0,
  double simplification = 0,
  BackgroundMode background = BackgroundMode.light,
}) {
  final prepared = prepareRaster(
    rgba,
    width,
    height,
    turns: turns,
    left: left,
    right: right,
    top: top,
    bottom: bottom,
    contrast: contrast,
    threshold: threshold,
    background: background,
  );
  final gw = prepared.width, gh = prepared.height, dark = prepared.foreground;
  final darkBackground = prepared.darkBackground;
  bool isDark(int x, int y) =>
      x >= 0 && y >= 0 && x < gw && y < gh && dark[y * gw + x] == 1;
  final edges = <int, List<int>>{};
  int vertex(int x, int y) => y * (gw + 1) + x;
  void edge(int ax, int ay, int bx, int by) =>
      edges.putIfAbsent(vertex(ax, ay), () => []).add(vertex(bx, by));
  for (var y = 0; y < gh; y++) {
    for (var x = 0; x < gw; x++) {
      if (!isDark(x, y)) continue;
      if (!isDark(x, y - 1)) edge(x, y, x + 1, y);
      if (!isDark(x + 1, y)) edge(x + 1, y, x + 1, y + 1);
      if (!isDark(x, y + 1)) edge(x + 1, y + 1, x, y + 1);
      if (!isDark(x - 1, y)) edge(x, y + 1, x, y);
    }
  }
  final objects = <SvgObject>[];
  final loops = <_Loop>[];
  final scale = 100.0 / gw;
  while (edges.isNotEmpty) {
    final start = edges.keys.first;
    var current = start;
    final points = <int>[start];
    int? previous;
    do {
      final candidates = edges[current];
      if (candidates == null || candidates.isEmpty)
        throw StateError('Kontur konnte nicht geschlossen werden.');
      // At diagonal contacts, keep the dark region on the right of the edge.
      var choice = 0;
      if (previous != null && candidates.length > 1) {
        final dx = current % (gw + 1) - previous % (gw + 1);
        final dy = current ~/ (gw + 1) - previous ~/ (gw + 1);
        for (var n = 0; n < candidates.length; n++) {
          final nx = candidates[n] % (gw + 1) - current % (gw + 1);
          final ny = candidates[n] ~/ (gw + 1) - current ~/ (gw + 1);
          if (dx * ny - dy * nx > 0) {
            choice = n;
            break;
          }
        }
      }
      final next = candidates.removeAt(choice);
      if (candidates.isEmpty) edges.remove(current);
      previous = current;
      current = next;
      points.add(current);
    } while (current != start);
    final simplified = <int>[];
    for (var i = 0; i < points.length - 1; i++) {
      final a = points[(i + points.length - 2) % (points.length - 1)],
          b = points[i],
          c = points[(i + 1) % (points.length - 1)];
      final ax = a % (gw + 1),
          ay = a ~/ (gw + 1),
          bx = b % (gw + 1),
          by = b ~/ (gw + 1),
          cx = c % (gw + 1),
          cy = c ~/ (gw + 1);
      if ((bx - ax) * (cy - by) != (by - ay) * (cx - bx)) simplified.add(b);
    }
    if (simplified.length < 3) continue;
    var twiceArea = 0;
    for (var i = 0; i < simplified.length; i++) {
      final a = simplified[i], b = simplified[(i + 1) % simplified.length];
      twiceArea +=
          (a % (gw + 1)) * (b ~/ (gw + 1)) - (b % (gw + 1)) * (a ~/ (gw + 1));
    }
    loops.add(_Loop(simplified, twiceArea / 2, gw + 1));
  }
  final outers = loops.where((loop) => loop.area > 0).toList();
  final holes = loops.where((loop) => loop.area < 0).toList();
  for (final hole in holes) {
    // Probe just inside the hole, away from vertices and diagonal contacts.
    final a = hole.point(hole.vertices[0]), b = hole.point(hole.vertices[1]);
    final direction = b - a;
    final probe =
        (a + b) / 2 +
        Offset(direction.dy, -direction.dx) / direction.distance * .1;
    _Loop? owner;
    for (final outer in outers) {
      if (outer.area > -hole.area &&
          outer.path.contains(probe) &&
          (owner == null || outer.area < owner.area))
        owner = outer;
    }
    if (owner == null)
      throw StateError('Aussparung konnte keiner Fläche zugeordnet werden.');
    owner.holes.add(hole);
  }
  // Until topology-preserving simplification is available, retain exact geometry
  // for images with holes (including any islands inside those holes).
  final simplify = simplification > 0 && holes.isEmpty;
  for (final outer in outers) {
    final netArea =
        outer.area +
        outer.holes.fold<double>(0, (sum, hole) => sum + hole.area);
    if (netArea < minArea) continue;
    final path = Path()..fillType = PathFillType.evenOdd;
    final data = StringBuffer();
    for (final loop in [outer, ...outer.holes]) {
      final contour = simplify
          ? simplifyContour(loop.vertices, gw + 1, simplification)
          : loop.vertices;
      for (var i = 0; i < contour.length; i++) {
        final p = loop.point(contour[i]) * scale;
        if (i == 0) {
          path.moveTo(p.dx, p.dy);
          data.write('M${p.dx} ${p.dy} ');
        } else {
          path.lineTo(p.dx, p.dy);
          data.write('L${p.dx} ${p.dy} ');
        }
      }
      path.close();
      data.write('Z ');
    }
    objects.add(
      SvgObject(
        'Fläche ${objects.length + 1}',
        '#000000',
        path,
        data.toString().trim(),
        true,
        null,
        Operation.line,
      ),
    );
  }
  return SvgDocumentModel(100, 100 * gh / gw, true, objects, [
    if (background == BackgroundMode.automatic)
      'Hintergrundvorschlag anhand des Bildrands: ${darkBackground ? 'dunkel' : 'hell'}. Bei Bedarf erneut mit anderer Einstellung vektorisieren.',
    if (simplification > 0 && holes.isNotEmpty) 'Vereinfachung für dieses Bild ausgesetzt, damit Aussparungen und eingeschlossene Inseln erhalten bleiben.',
  ]);
}

class PreparedRaster {
  const PreparedRaster(
    this.width,
    this.height,
    this.foreground,
    this.darkBackground,
  );
  final int width, height;
  final Uint8List foreground;
  final bool darkBackground;
}

/// Removes 4-connected foreground components smaller than [minArea] pixels.
/// Background holes are untouched, as are foreground islands above the limit.
PreparedRaster filterSmallComponents(PreparedRaster raster, int minArea) {
  if (minArea <= 1) return raster;
  final width = raster.width, height = raster.height;
  final foreground = Uint8List.fromList(raster.foreground);
  final visited = Uint8List(foreground.length);
  final queue = Int32List(foreground.length);
  for (var start = 0; start < foreground.length; start++) {
    if (foreground[start] == 0 || visited[start] != 0) continue;
    var head = 0, tail = 0;
    queue[tail++] = start;
    visited[start] = 1;
    void add(int next) {
      if (visited[next] == 0 && foreground[next] != 0) {
        visited[next] = 1;
        queue[tail++] = next;
      }
    }

    while (head < tail) {
      final index = queue[head++];
      final x = index % width, y = index ~/ width;
      if (x > 0) add(index - 1);
      if (x + 1 < width) add(index + 1);
      if (y > 0) add(index - width);
      if (y + 1 < height) add(index + width);
    }
    if (tail < minArea) {
      for (var i = 0; i < tail; i++) {
        foreground[queue[i]] = 0;
      }
    }
  }
  return PreparedRaster(width, height, foreground, raster.darkBackground);
}

class PreparedColorRaster {
  const PreparedColorRaster(this.width, this.height, this.rgb, [this.alpha]);
  final int width, height;
  final Uint8List rgb;
  final Uint8List? alpha;
}

/// Uses the same crop, rotation and sampling as the monochrome path.
/// Alpha is composited on white; the color tracer receives opaque pixels.
PreparedColorRaster prepareColorRaster(
  Uint8List rgba,
  int width,
  int height, {
  int turns = 0,
  double left = 0,
  double right = 0,
  double top = 0,
  double bottom = 0,
  double contrast = 1,
  bool preserveAlpha = false,
}) {
  final rw = turns.isOdd ? height : width, rh = turns.isOdd ? width : height;
  final x0 = (rw * left).floor(), x1 = (rw * (1 - right)).ceil().clamp(0, rw);
  final y0 = (rh * top).floor(), y1 = (rh * (1 - bottom)).ceil().clamp(0, rh);
  final w = x1 - x0, h = y1 - y0;
  if (w <= 0 || h <= 0)
    throw const FormatException('Der Bildausschnitt ist leer.');
  final step = math.max(1, (math.max(w, h) / 800).ceil());
  final gw = (w / step).ceil(), gh = (h / step).ceil();
  final rgb = Uint8List(gw * gh * 3);
  final alphas = preserveAlpha ? Uint8List(gw * gh) : null;
  for (var y = 0; y < gh; y++) {
    for (var x = 0; x < gw; x++) {
      final rx = math.min(x0 + x * step + step ~/ 2, x1 - 1);
      final ry = math.min(y0 + y * step + step ~/ 2, y1 - 1);
      final (sx, sy) = switch (turns % 4) {
        1 => (ry, height - 1 - rx),
        2 => (width - 1 - rx, height - 1 - ry),
        3 => (width - 1 - ry, rx),
        _ => (rx, ry),
      };
      final src = (sy * width + sx) * 4, dst = (y * gw + x) * 3;
      final alpha = rgba[src + 3] / 255;
      if (alphas != null) alphas[y * gw + x] = rgba[src + 3];
      for (var c = 0; c < 3; c++) {
        final value = preserveAlpha
            ? rgba[src + c].toDouble()
            : rgba[src + c] * alpha + 255 * (1 - alpha);
        rgb[dst + c] = ((value - 128) * contrast + 128).round().clamp(0, 255);
      }
    }
  }
  return PreparedColorRaster(gw, gh, rgb, alphas);
}

PreparedRaster prepareRaster(
  Uint8List rgba,
  int width,
  int height, {
  int turns = 0,
  double left = 0,
  double right = 0,
  double top = 0,
  double bottom = 0,
  double contrast = 1,
  double threshold = 128,
  BackgroundMode background = BackgroundMode.light,
}) {
  final rw = turns.isOdd ? height : width;
  final rh = turns.isOdd ? width : height;
  final x0 = (rw * left).floor(), x1 = (rw * (1 - right)).ceil().clamp(0, rw);
  final y0 = (rh * top).floor(), y1 = (rh * (1 - bottom)).ceil().clamp(0, rh);
  final w = x1 - x0, h = y1 - y0;
  if (w <= 0 || h <= 0)
    throw const FormatException('Der Bildausschnitt ist leer.');
  // Limit resolution to keep paths and memory manageable for large photographs.
  final step = math.max(1, (math.max(w, h) / 800).ceil());
  final gw = (w / step).ceil(), gh = (h / step).ceil();
  final dark = Uint8List(gw * gh);
  final transparent = Uint8List(gw * gh);
  for (var y = 0; y < gh; y++) {
    for (var x = 0; x < gw; x++) {
      final rx = math.min(x0 + x * step + step ~/ 2, x1 - 1);
      final ry = math.min(y0 + y * step + step ~/ 2, y1 - 1);
      final (sx, sy) = switch (turns % 4) {
        1 => (ry, height - 1 - rx),
        2 => (width - 1 - rx, height - 1 - ry),
        3 => (width - 1 - ry, rx),
        _ => (rx, ry),
      };
      final i = (sy * width + sx) * 4;
      final alpha = rgba[i + 3] / 255;
      if (alpha == 0) transparent[y * gw + x] = 1;
      final luminance =
          (rgba[i] * .299 + rgba[i + 1] * .587 + rgba[i + 2] * .114) * alpha +
          255 * (1 - alpha);
      if (((luminance - 128) * contrast + 128).clamp(0, 255) < threshold)
        dark[y * gw + x] = 1;
    }
  }
  var borderDark = 0, borderLight = 0;
  for (var y = 0; y < gh; y++) {
    for (var x = 0; x < gw; x++) {
      if (x != 0 && y != 0 && x != gw - 1 && y != gh - 1) continue;
      final index = y * gw + x;
      if (transparent[index] != 0) {
        borderLight++;
      } else if (dark[index] == 1) {
        borderDark++;
      } else {
        borderLight++;
      }
    }
  }
  final darkBackground =
      background == BackgroundMode.dark ||
      (background == BackgroundMode.automatic && borderDark > borderLight);
  if (darkBackground) {
    for (var i = 0; i < dark.length; i++) {
      dark[i] = transparent[i] == 1 ? 0 : 1 - dark[i];
    }
  }
  return PreparedRaster(gw, gh, dark, darkBackground);
}

/// Simplifies a closed contour in grid coordinates while keeping at least three vertices.
List<int> simplifyContour(List<int> vertices, int stride, double tolerance) {
  Offset point(int v) =>
      Offset((v % stride).toDouble(), (v ~/ stride).toDouble());
  final first = point(vertices.first);
  var split = 1;
  var distance = 0.0;
  for (var i = 1; i < vertices.length; i++) {
    final d = (point(vertices[i]) - first).distanceSquared;
    if (d > distance) {
      distance = d;
      split = i;
    }
  }
  List<int> reduce(List<int> sequence) {
    final kept = <int>{0, sequence.length - 1};
    final stack = <(int, int)>[(0, sequence.length - 1)];
    while (stack.isNotEmpty) {
      final (start, end) = stack.removeLast();
      final a = point(sequence[start]), b = point(sequence[end]);
      final ab = b - a;
      var largest = tolerance * tolerance;
      int? index;
      for (var i = start + 1; i < end; i++) {
        final ap = point(sequence[i]) - a;
        final t = ab.distanceSquared == 0
            ? 0.0
            : ((ap.dx * ab.dx + ap.dy * ab.dy) / ab.distanceSquared).clamp(
                0.0,
                1.0,
              );
        final d = (ap - ab * t).distanceSquared;
        if (d > largest) {
          largest = d;
          index = i;
        }
      }
      if (index != null) {
        kept.add(index);
        stack.add((start, index));
        stack.add((index, end));
      }
    }
    final ordered = kept.toList()..sort();
    return ordered.map((i) => sequence[i]).toList();
  }

  final a = reduce(vertices.sublist(0, split + 1));
  final b = reduce([...vertices.sublist(split), vertices.first]);
  final result = [...a, ...b.skip(1).take(b.length - 2)];
  return result.length >= 3 ? result : vertices;
}

class _Loop {
  _Loop(this.vertices, this.area, this.stride) {
    path.addPolygon(vertices.map(point).toList(), true);
  }
  final List<int> vertices;
  final double area;
  final int stride;
  final Path path = Path();
  final List<_Loop> holes = [];
  Offset point(int vertex) =>
      Offset((vertex % stride).toDouble(), (vertex ~/ stride).toDouble());
}
