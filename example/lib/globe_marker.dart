import 'dart:math' as math;
import 'dart:ui';

import 'package:maplibre_flutter_gpu/maplibre_flutter_gpu.dart';

import 'landmarks.dart';

/// Places circular badges against the horizon of the sample's unpadded map.
///
/// The map itself covers the hidden part of a badge in the rear layer.
class GlobeMarkerLayout {
  GlobeMarkerLayout(CameraPosition camera, Size viewport)
    : _camera = camera,
      _center = viewport.center(Offset.zero),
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

  final CameraPosition _camera;
  final Offset _center;
  final double _focalLength;
  late final double _radius;
  late final double _down;
  late final double _depth;

  /// Paints distant anchors first on both sides of the horizon. Equal
  /// distances retain the sample's original landmark order.
  Iterable<WorldLandmark> get landmarksInPaintOrder {
    const radians = math.pi / 180;
    final latitude = _camera.target.latitude * radians;
    final sinLat = math.sin(latitude);
    final cosLat = math.cos(latitude);
    final bearing = _camera.bearing * radians;
    final pitch = _camera.tilt * radians;
    // Camera position relative to the globe center in local east, north
    // and up axes. Pitch moves the eye opposite the viewing bearing.
    final horizontal = _focalLength * math.sin(pitch);
    final east = -horizontal * math.sin(bearing);
    final north = -horizontal * math.cos(bearing);
    final up = _radius + _focalLength * math.cos(pitch);

    // All anchors share a radius, so larger dot products mean shorter
    // distances to the camera, including for anchors behind the globe.
    double proximity(LatLng point) {
      final lat = point.latitude * radians;
      final delta = (point.longitude - _camera.target.longitude) * radians;
      final x = math.cos(lat) * math.sin(delta);
      final y = math.sin(lat);
      final z = math.cos(lat) * math.cos(delta);

      return east * x +
          north * (cosLat * y - sinLat * z) +
          up * (sinLat * y + cosLat * z);
    }

    final order =
        [
          for (final (index, landmark) in worldLandmarks.indexed)
            (index: index, proximity: proximity(landmark.location)),
        ]..sort((a, b) {
          final result = a.proximity.compareTo(b.proximity);

          return result == 0 ? a.index.compareTo(b.index) : result;
        });

    return order.map((entry) => worldLandmarks[entry.index]);
  }

  /// Whether the globe covers every corner of the unpadded viewport.
  bool get coversViewport {
    // With nonnegative pitch the top corners are farthest from the globe
    // center. Test the top-left viewing ray, even when the horizon is open.
    final dot = _focalLength * _depth - _center.dy * _down;
    final raySquared = _center.distanceSquared + _focalLength * _focalLength;
    final tangentSquared = _depth * _depth + _down * _down - _radius * _radius;

    return dot > 0 && dot * dot >= raySquared * tangentSquared;
  }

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
