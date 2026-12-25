import 'dart:math' as math;
import 'dart:ui';

import 'package:maplibre_flutter_gpu/maplibre_flutter_gpu.dart';

/// Places circular badges against the horizon of the sample's unpadded map.
///
/// The map itself covers the hidden part of a badge in the rear layer.
class GlobeMarkerLayout {
  GlobeMarkerLayout(CameraPosition camera, Size viewport)
    : _center = viewport.center(Offset.zero),
      // Native's default vertical field of view is 2 * atan(1 / 3).
      _focalLength = 1.5 * viewport.height {
    final latitude = camera.target.latitude.clamp(-85.051129, 85.051129);
    final pitch = camera.tilt * math.pi / 180;
    _radius =
        512 *
        math.pow(2, camera.zoom) /
        (2 * math.pi * math.cos(latitude * math.pi / 180));
    _down = _radius * math.sin(pitch);
    _depth = _focalLength + _radius * math.cos(pitch);
  }

  final Offset _center;
  final double _focalLength;
  late final double _radius;
  late final double _down;
  late final double _depth;

  /// Bounds of the projected horizon in logical pixels, or null when the
  /// camera is too close for the contour to form a finite ellipse.
  Rect? get horizon {
    final a = _depth * _depth - _radius * _radius;
    if (a <= 0 || _focalLength <= 0) return null;
    // Complete the square in the ray-sphere tangency equation. Pitch shifts
    // the projected center and stretches the vertical axis.
    final center = _center + Offset(0, _focalLength * _depth * _down / a);
    final width = 2 * _focalLength * _radius / math.sqrt(a);

    return Rect.fromCenter(
      center: center,
      width: width,
      height: width * math.sqrt(1 + _down * _down / a),
    );
  }

  /// Offset from the anchor to the badge center, in units of badge radius.
  /// Returns null for rear anchors safely inside the globe's silhouette.
  Offset? direction(
    Offset anchor, {
    required bool behind,
    required double size,
  }) {
    const upright = Offset(0, -1);
    if (!anchor.isFinite || _focalLength <= 0) return behind ? null : upright;
    final p = anchor - _center;
    // The closest point on the viewing ray to the sphere center coincides
    // with the surface at the horizon. Its transverse normal points outward.
    final t =
        (p.dy * _down + _focalLength * _depth) /
        (p.distanceSquared + _focalLength * _focalLength);
    if (t <= 0) return behind ? null : upright;
    final normal = p * t - Offset(0, _down);
    final length = normal.distance;
    if (length < 1e-6) return behind ? null : upright;
    final z = _focalLength * t - _depth;
    final distanceSquared = normal.distanceSquared + z * z;
    // Convert the gap to screen pixels near tangency. Only the placement
    // uses this estimate. The rendered globe supplies the exact contour.
    final gap = (_radius * _radius - distanceSquared) / (2 * t * length);
    if (behind && gap > 3 * size) return null;
    final outward = normal / length;
    if (behind) return outward;
    final blend = (1 - gap / (2 * size)).clamp(0.0, 1.0);

    return Offset.lerp(upright, outward, blend * blend * (3 - 2 * blend));
  }
}
