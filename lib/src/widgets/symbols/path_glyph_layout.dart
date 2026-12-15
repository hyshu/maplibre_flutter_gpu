import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Glyph centers measured from the start of a shaped label, before scaling.
class PathGlyphAdvances {
  PathGlyphAdvances(Iterable<double> advances) {
    for (final advance in advances) {
      final width = advance.isFinite && advance > 0 ? advance : 0.0;
      _centers.add(_width + width / 2);
      _width += width;
    }
  }

  final _centers = <double>[];
  var _width = 0.0;

  /// Places glyphs around [anchor] or the midpoint if the anchor is absent.
  ///
  /// Returns no placements if either outer glyph center falls off the path.
  List<({Offset position, double angle})> layout(
    List<Offset> path, {
    Offset? anchor,
    double scale = 1,
    bool keepUpright = true,
  }) {
    if (path.length < 2 || _width <= 0 || !scale.isFinite || scale <= 0) {
      return const [];
    }
    final points = <Offset>[];
    for (final point in path) {
      if (!point.dx.isFinite || !point.dy.isFinite) continue;
      if (points.isEmpty || (point - points.last).distanceSquared > 0.0001) {
        points.add(point);
      }
    }
    if (points.length < 2) return const [];

    var sampler = _MonotonicPathSampler(points);
    final pathLength = sampler.length;
    final anchorIndex = anchor == null ? -1 : points.indexOf(anchor);
    var center = anchorIndex < 0
        ? pathLength / 2
        : sampler.segments.take(anchorIndex).fold(0.0, (a, b) => a + b);
    if (pathLength <= 0) return const [];

    // Follow the path in the direction that keeps text upright.
    if (keepUpright && math.cos(sampler.sample(center).angle) < 0) {
      final reversed = points.reversed.toList(growable: false);
      points
        ..clear()
        ..addAll(reversed);
      sampler = _MonotonicPathSampler(points);
      center = pathLength - center;
    }

    final start = center - _width * scale / 2;
    if (start + _centers.first * scale < 0 ||
        start + _centers.last * scale > pathLength) {
      return const [];
    }
    return [
      for (final offset in _centers) sampler.sample(start + offset * scale),
    ];
  }
}

class _MonotonicPathSampler(final List<Offset> points) {
  final segments = [
    for (var i = 1; i < points.length; i++)
      (points[i] - points[i - 1]).distance,
  ];
  late final length = segments.fold(0.0, (sum, value) => sum + value);
  var _segmentIndex = 0;
  var _segmentStart = 0.0;

  ({Offset position, double angle}) sample(double distance) {
    final target = distance.clamp(0.0, length);
    if (target < _segmentStart) {
      _segmentIndex = 0;
      _segmentStart = 0;
    }
    while (_segmentIndex < segments.length - 1 &&
        target > _segmentStart + segments[_segmentIndex]) {
      _segmentStart += segments[_segmentIndex];
      _segmentIndex += 1;
    }
    final segmentLength = segments[_segmentIndex];
    final delta = points[_segmentIndex + 1] - points[_segmentIndex];
    final t = segmentLength > 0
        ? (target - _segmentStart) / segmentLength
        : 0.0;

    return (
      position: points[_segmentIndex] + delta * t,
      angle: math.atan2(delta.dy, delta.dx),
    );
  }
}
