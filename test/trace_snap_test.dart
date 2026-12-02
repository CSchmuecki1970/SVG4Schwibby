import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:svg_builder/trace_snap.dart';

void main() {
  test('snaps to a real pixel boundary and keeps distant points unchanged', () {
    final rgba = Uint8List.fromList([
      255,
      255,
      255,
      255,
      0,
      0,
      0,
      255,
      255,
      255,
      255,
      255,
      0,
      0,
      0,
      255,
    ]);
    final edges = TraceEdges.fromRgba(rgba, 2, 2);
    final near = edges.snap(const Offset(.46, .25), const Size(100, 100), 10);
    expect(near.dx, .5);
    expect(near.dy, .25);
    final far = const Offset(.1, .25);
    expect(edges.snap(far, const Size(100, 100), 10), far);
    expect(
      edges.snap(const Offset(.46, .25), const Size(200, 200), 5),
      const Offset(.46, .25),
    );
  });
  test('transparent dark pixels are treated as white, not a false edge', () {
    final edges = TraceEdges.fromRgba(
      Uint8List.fromList([0, 0, 0, 0, 255, 255, 255, 255]),
      2,
      1,
    );
    const point = Offset(.48, .5);
    expect(edges.snap(point, const Size(100, 50), 10), point);
  });
  test('weak contrast is ignored and radius is measured in screen space', () {
    final edges = TraceEdges.fromRgba(
      Uint8List.fromList([100, 100, 100, 255, 120, 120, 120, 255]),
      2,
      1,
    );
    const point = Offset(.48, .5);
    expect(edges.snap(point, const Size(100, 100), 10), point);
    expect(edges.snap(point, const Size(100, 100), 10, contrast: 10).dx, .5);
  });
  test('finds a colored boundary even when brightness is similar', () {
    final edges = TraceEdges.fromRgba(
      Uint8List.fromList([255, 0, 0, 255, 0, 130, 0, 255]),
      2,
      1,
    );
    expect(edges.find(const Offset(.48, .5), const Size(100, 100), 10)?.dx, .5);
  });
  test('reports an edge when the pointer lies exactly on it', () {
    final edges = TraceEdges.fromRgba(
      Uint8List.fromList([0, 0, 0, 255, 255, 255, 255, 255]),
      2,
      1,
    );
    expect(
      edges.find(const Offset(.5, .5), const Size(100, 100), 10),
      const Offset(.5, .5),
    );
  });
  test('interpolates fast pointer movements with bounded spacing', () {
    final samples = sampleStroke(Offset.zero, const Offset(10, 0), spacing: 2);
    expect(samples.length, 5);
    expect(samples.last, const Offset(10, 0));
    var previous = Offset.zero;
    for (final sample in samples) {
      expect((sample - previous).distance, lessThanOrEqualTo(2));
      previous = sample;
    }
  });
  test('connects anchors along a corner rather than cutting across it', () {
    final pixels = Uint8List(6 * 6 * 4);
    for (var y = 0; y < 6; y++) {
      for (var x = 0; x < 6; x++) {
        final value = x >= 1 && x <= 4 && y >= 1 && y <= 4 ? 0 : 255;
        final i = (y * 6 + x) * 4;
        pixels[i] = pixels[i + 1] = pixels[i + 2] = value;
        pixels[i + 3] = 255;
      }
    }
    final edges = TraceEdges.fromRgba(pixels, 6, 6);
    final path = edges.follow(
      const Offset(.4, 1 / 6),
      const Offset(5 / 6, .5),
      const Size(600, 600),
      8,
    );
    expect(path, isNotNull);
    expect(path!.length, greaterThan(2));
    expect(
      path.any(
        (p) => (p.dx - 5 / 6).abs() < 1e-8 && (p.dy - 1 / 6).abs() < 1e-8,
      ),
      true,
    );
    for (var i = 1; i < path.length; i++) {
      expect(
        (path[i].dx - path[i - 1].dx).abs() < 1e-8 ||
            (path[i].dy - path[i - 1].dy).abs() < 1e-8,
        true,
      );
    }
  });
  test('does not invent a straight connection between disconnected edges', () {
    final pixels = Uint8List(7 * 3 * 4);
    for (var y = 0; y < 3; y++) {
      for (var x = 0; x < 7; x++) {
        final value = y == 1 && (x == 1 || x == 5) ? 0 : 255;
        final i = (y * 7 + x) * 4;
        pixels[i] = pixels[i + 1] = pixels[i + 2] = value;
        pixels[i + 3] = 255;
      }
    }
    final edges = TraceEdges.fromRgba(pixels, 7, 3);
    expect(
      edges.follow(
        const Offset(2 / 7, .5),
        const Offset(5 / 7, .5),
        const Size(700, 300),
        5,
      ),
      isNull,
    );
  });
}
