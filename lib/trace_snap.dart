import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

/// Pixel-boundary candidates from the original image, composited on white.
class TraceEdges {
  TraceEdges._(this.width, this.height, this.horizontal, this.vertical);
  final int width, height;
  // Differences between neighbouring pixels; locations are their shared edges.
  final Uint8List horizontal, vertical;

  factory TraceEdges.fromRgba(Uint8List rgba, int imageWidth, int imageHeight) {
    final step = math.max(1, (math.max(imageWidth, imageHeight) / 1024).ceil());
    final width = (imageWidth / step).ceil(),
        height = (imageHeight / step).ceil();
    final rgb = Uint8List(width * height * 3);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final sx = math.min(x * step + step ~/ 2, imageWidth - 1);
        final sy = math.min(y * step + step ~/ 2, imageHeight - 1);
        final i = (sy * imageWidth + sx) * 4;
        final a = rgba[i + 3] / 255;
        final index = (y * width + x) * 3;
        for (var c = 0; c < 3; c++) {
          rgb[index + c] = (rgba[i + c] * a + 255 * (1 - a)).round().clamp(
            0,
            255,
          );
        }
      }
    }
    final horizontal = Uint8List(width * height),
        vertical = Uint8List(width * height);
    int difference(int a, int b) {
      var maximum = 0;
      for (var c = 0; c < 3; c++) {
        maximum = math.max(maximum, (rgb[a * 3 + c] - rgb[b * 3 + c]).abs());
      }
      return maximum;
    }

    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final i = y * width + x;
        if (x + 1 < width) horizontal[i] = difference(i, i + 1);
        if (y + 1 < height) vertical[i] = difference(i, i + width);
      }
    }
    return TraceEdges._(width, height, horizontal, vertical);
  }

  /// Input and result are normalized; radius is in displayed logical pixels.
  Offset snap(Offset point, Size display, double radius, {int contrast = 35}) {
    return find(point, display, radius, contrast: contrast) ?? point;
  }

  /// Returns null if there is no candidate in range, even when the point is
  /// already on an edge (which must still be indicated as a successful snap).
  Offset? find(Offset point, Size display, double radius, {int contrast = 35}) {
    return _nearest(point, display, radius, contrast)?.position;
  }

  _EdgeHit? _nearest(Offset point, Size display, double radius, int contrast) {
    if (display.width <= 0 || display.height <= 0 || radius <= 0) return null;
    final cx = point.dx * display.width, cy = point.dy * display.height;
    final x0 = ((cx - radius) / display.width * width).floor().clamp(
      0,
      width - 1,
    );
    final x1 = ((cx + radius) / display.width * width).ceil().clamp(
      0,
      width - 1,
    );
    final y0 = ((cy - radius) / display.height * height).floor().clamp(
      0,
      height - 1,
    );
    final y1 = ((cy + radius) / display.height * height).ceil().clamp(
      0,
      height - 1,
    );
    var bestDistance = radius * radius;
    var bestStrength = 0;
    _EdgeHit? result;
    void consider(double x, double y, int strength, int a, int b) {
      if (strength < contrast) return;
      final dx = x * display.width - cx, dy = y * display.height - cy;
      final d = dx * dx + dy * dy;
      if (d < bestDistance - 1e-8 ||
          ((d - bestDistance).abs() < 1e-8 && strength > bestStrength)) {
        bestDistance = d;
        bestStrength = strength;
        result = _EdgeHit(Offset(x, y), a, b);
      }
    }

    for (var y = y0; y <= y1; y++) {
      for (var x = x0; x <= x1; x++) {
        final i = y * width + x;
        if (x + 1 < width)
          consider(
            (x + 1) / width,
            point.dy.clamp(y / height, (y + 1) / height),
            horizontal[i],
            y * (width + 1) + x + 1,
            (y + 1) * (width + 1) + x + 1,
          );
        if (y + 1 < height)
          consider(
            point.dx.clamp(x / width, (x + 1) / width),
            (y + 1) / height,
            vertical[i],
            (y + 1) * (width + 1) + x,
            (y + 1) * (width + 1) + x + 1,
          );
      }
    }
    return result;
  }

  /// Follow connected image-edge segments rather than drawing a chord.
  /// Returns null if no connected path is found within the bounded search.
  List<Offset>? follow(
    Offset from,
    Offset to,
    Size display,
    double radius, {
    int contrast = 35,
    int maxVisited = 150000,
  }) {
    final start = _nearest(from, display, radius, contrast);
    final end = _nearest(to, display, radius, contrast);
    if (start == null || end == null) return null;
    Offset vertex(int id) =>
        Offset((id % (width + 1)) / width, (id ~/ (width + 1)) / height);
    double length(Offset a, Offset b) => Offset(
      (a.dx - b.dx) * display.width,
      (a.dy - b.dy) * display.height,
    ).distance;
    if ((start.a == end.a && start.b == end.b) ||
        (start.a == end.b && start.b == end.a)) {
      return [start.position, end.position];
    }
    final distances = <int, double>{};
    final previous = <int, int>{};
    final queue = _MinHeap();
    for (final id in [start.a, start.b]) {
      final d = length(start.position, vertex(id));
      if (d < (distances[id] ?? double.infinity)) {
        distances[id] = d;
        queue.add(id, d);
      }
    }
    int? bestEnd;
    var bestDistance = double.infinity;
    var visited = 0;
    while (queue.isNotEmpty) {
      final item = queue.removeFirst();
      if (item.distance > (distances[item.node] ?? double.infinity)) continue;
      if (item.distance >= bestDistance) break;
      if (++visited > maxVisited) return null;
      if (item.node == end.a || item.node == end.b) {
        final total = item.distance + length(vertex(item.node), end.position);
        if (total < bestDistance) {
          bestDistance = total;
          bestEnd = item.node;
        }
      }
      final x = item.node % (width + 1), y = item.node ~/ (width + 1);
      void visit(int nx, int ny, int strength) {
        if (strength < contrast) return;
        final id = ny * (width + 1) + nx;
        final next = item.distance + length(vertex(item.node), vertex(id));
        if (next < (distances[id] ?? double.infinity)) {
          distances[id] = next;
          previous[id] = item.node;
          queue.add(id, next);
        }
      }

      // vertical[] connects vertices along a horizontal pixel boundary.
      if (y > 0 && x < width) visit(x + 1, y, vertical[(y - 1) * width + x]);
      if (y > 0 && x > 0) visit(x - 1, y, vertical[(y - 1) * width + x - 1]);
      // horizontal[] connects vertices along a vertical pixel boundary.
      if (x > 0 && y < height) visit(x, y + 1, horizontal[y * width + x - 1]);
      if (x > 0 && y > 0) visit(x, y - 1, horizontal[(y - 1) * width + x - 1]);
    }
    if (bestEnd == null) return null;
    final nodes = <int>[];
    var cursor = bestEnd;
    while (true) {
      nodes.add(cursor!);
      if (!previous.containsKey(cursor)) break;
      cursor = previous[cursor]!;
    }
    final route = <Offset>[
      start.position,
      ...nodes.reversed.map(vertex),
      end.position,
    ];
    // Remove redundant collinear grid vertices without changing the route.
    final reduced = <Offset>[];
    for (final p in route) {
      if (reduced.isNotEmpty && (p - reduced.last).distanceSquared < 1e-20)
        continue;
      while (reduced.length >= 2) {
        final a = reduced[reduced.length - 2], b = reduced.last;
        final u = b - a, v = p - b;
        if ((u.dx * v.dy - u.dy * v.dx).abs() > 1e-12 ||
            u.dx * v.dx + u.dy * v.dy < 0)
          break;
        reduced.removeLast();
      }
      reduced.add(p);
    }
    return reduced;
  }
}

class _EdgeHit {
  _EdgeHit(this.position, this.a, this.b);
  final Offset position;
  final int a, b;
}

class _HeapItem {
  _HeapItem(this.node, this.distance);
  final int node;
  final double distance;
}

class _MinHeap {
  final _items = <_HeapItem>[];
  bool get isNotEmpty => _items.isNotEmpty;
  void add(int node, double distance) {
    final item = _HeapItem(node, distance);
    _items.add(item);
    var i = _items.length - 1;
    while (i > 0) {
      final parent = (i - 1) ~/ 2;
      if (_items[parent].distance <= distance) break;
      _items[i] = _items[parent];
      i = parent;
    }
    _items[i] = item;
  }

  _HeapItem removeFirst() {
    final first = _items.first, last = _items.removeLast();
    if (_items.isNotEmpty) {
      var i = 0;
      while (true) {
        final left = 2 * i + 1;
        if (left >= _items.length) break;
        final right = left + 1;
        final child =
            right < _items.length &&
                _items[right].distance < _items[left].distance
            ? right
            : left;
        if (_items[child].distance >= last.distance) break;
        _items[i] = _items[child];
        i = child;
      }
      _items[i] = last;
    }
    return first;
  }
}

/// Interpolate pointer updates to cap the spacing even during fast movement.
List<Offset> sampleStroke(Offset start, Offset end, {double spacing = 2}) {
  final count = math.max(1, ((end - start).distance / spacing).ceil());
  return List.generate(count, (i) => Offset.lerp(start, end, (i + 1) / count)!);
}
