import 'dart:math' as math;
import 'dart:ui';

/// Paints a soft, tapered segment on a closed contour. Distances are logical pixels.
void paintPerimeterLight(
  Canvas canvas,
  PathMetric perimeter,
  Color color, {
  required double start,
  required double span,
  required double fadeLength,
  required double alpha,
  required bool light,
}) {
  final samples = (span / 2).ceil().clamp(12, 160);
  final glow = light ? .13 : .18;
  const across = [-2.5, -1.5, -.5, .5, 1.5, 2.5];
  final positions = <Offset>[];
  final colors = <Color>[];
  final indices = <int>[];
  for (var i = 0; i <= samples; i++) {
    final travelled = span * i / samples;
    final edge =
        (math.min(travelled, span - travelled) / fadeLength).clamp(0.0, 1.0);
    final opacity = alpha * edge * edge * (3 - 2 * edge);
    final tangent =
        perimeter.getTangentForOffset((start + travelled) % perimeter.length)!;
    final normal = Offset(-tangent.vector.dy, tangent.vector.dx);
    final transparent = color.withValues(alpha: 0);
    final halo = color.withValues(alpha: opacity * glow);
    final bright = color.withValues(alpha: opacity);
    for (final distance in across) {
      positions.add(tangent.position + normal * distance);
      colors.add(switch (distance.abs()) {
        2.5 => transparent,
        1.5 => halo,
        _ => bright
      });
    }
    if (i == 0) continue;
    final row = i * across.length;
    for (var j = 0; j < across.length - 1; j++) {
      final previous = row - across.length + j;
      final current = row + j;
      indices.addAll([
        previous,
        previous + 1,
        current,
        current,
        previous + 1,
        current + 1
      ]);
    }
  }
  // Interpolate intensity along the contour, including across the closed path seam.
  final mesh = Vertices(VertexMode.triangles, positions,
      colors: colors, indices: indices);
  canvas.drawVertices(mesh, BlendMode.dst, Paint());
  mesh.dispose();
}
