import 'dart:ui';

import 'svg_model.dart';

class _Contour {
  _Contour(this.data, this.path);
  final String data;
  final Path path;
  Rect get bounds => path.getBounds();
}

/// Splits a disconnected filled region out of a compound SVG path. The path
/// operations verify that the split preserves the original filled geometry
/// and that removing the chosen part cannot change any remaining component.
/// Returns null when a safe split cannot be established.
List<SvgObject>? splitSvgRegion(SvgObject object, Offset point) {
  // Flutter's native path operations run on the UI isolate. Avoid multi-second
  // stalls on highly detailed artwork until a background geometry engine exists.
  if (object.data.length > 200000) return null;
  if (!object.closed ||
      !object.path.contains(point) ||
      object.originalFill?.toLowerCase() == 'none')
    return null;
  final parts = object.data
      .split(RegExp(r'(?=M)'))
      .where((s) => s.trim().isNotEmpty)
      .toList();
  if (parts.length < 2 || parts.any((s) => !s.trimRight().endsWith('Z')))
    return null;
  try {
    final contours = parts
        .map(
          (data) =>
              _Contour(data, parseNormalizedPath(data, object.path.fillType)),
        )
        .toList();
    final candidates =
        contours
            .where((c) => c.bounds.contains(point) && c.path.contains(point))
            .toList()
          ..sort(
            (a, b) => (a.bounds.width * a.bounds.height).compareTo(
              b.bounds.width * b.bounds.height,
            ),
          );
    if (candidates.isEmpty) return null;
    final root = candidates.first;
    final chosen = <_Contour>[];
    final others = <_Contour>[];
    final inside = <_Contour>[];
    for (final contour in contours) {
      if (identical(contour, root)) {
        chosen.add(contour);
        continue;
      }
      if (!contour.bounds.overlaps(root.bounds)) {
        others.add(contour);
        continue;
      }
      final intersection = Path.combine(
        PathOperation.intersect,
        contour.path,
        root.path,
      );
      if (intersection.getBounds().isEmpty) {
        others.add(contour);
        continue;
      }
      final outside = Path.combine(
        PathOperation.difference,
        contour.path,
        root.path,
      );
      if (!outside.getBounds().isEmpty) return null;
      inside.add(contour);
    }
    // Keep only the immediate inner boundaries with the selected region.
    // Islands nested inside those holes remain independent components.
    bool encloses(Rect outer, Rect inner) =>
        outer.left <= inner.left &&
        outer.top <= inner.top &&
        outer.right >= inner.right &&
        outer.bottom >= inner.bottom;
    for (final contour in inside) {
      var hasIntermediate = false;
      for (final possibleParent in inside) {
        if (identical(contour, possibleParent) ||
            !encloses(possibleParent.bounds, contour.bounds))
          continue;
        if (Path.combine(
          PathOperation.difference,
          contour.path,
          possibleParent.path,
        ).getBounds().isEmpty) {
          hasIntermediate = true;
          break;
        }
      }
      if (hasIntermediate) {
        others.add(contour);
      } else {
        chosen.add(contour);
      }
    }
    if (others.isEmpty) return null;
    Path assemble(List<_Contour> list) {
      final result = Path()..fillType = object.path.fillType;
      for (final c in list) {
        result.addPath(c.path, Offset.zero);
      }
      return result;
    }

    final selectedPath = assemble(chosen), remainingPath = assemble(others);
    if (!selectedPath.contains(point)) return null;
    if (!Path.combine(
      PathOperation.intersect,
      selectedPath,
      remainingPath,
    ).getBounds().isEmpty)
      return null;
    final joined = Path.combine(
      PathOperation.union,
      selectedPath,
      remainingPath,
    );
    if (!Path.combine(
      PathOperation.xor,
      joined,
      object.path,
    ).getBounds().isEmpty)
      return null;
    SvgObject copy(String name, Path path, List<_Contour> subset) => SvgObject(
      name,
      object.sourceColor,
      path,
      subset.map((c) => c.data).join(' '),
      true,
      object.warning,
      object.operation,
      originalFill: object.originalFill,
      originalStroke: object.originalStroke,
      originalStrokeWidth: object.originalStrokeWidth,
    )..confirmed = object.confirmed;
    return [
      copy('${object.name} (übrige Bereiche)', remainingPath, others),
      copy('${object.name} (Bereich)', selectedPath, chosen)..selected = true,
    ];
  } catch (_) {
    return null;
  }
}
