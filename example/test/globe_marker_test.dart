import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_flutter_gpu/maplibre_flutter_gpu.dart';
import 'package:maplibre_flutter_landmarks_example/globe_marker.dart';

void main() {
  const viewport = Size.square(512);
  const center = Offset(256, 256);
  const camera = CameraPosition(target: LatLng(0, 0), zoom: 1);
  final layout = GlobeMarkerLayout(camera, viewport);
  const focal = 768.0;
  final radius = 1024 / (2 * math.pi);
  final horizon = radius / math.sqrt(1 + 2 * radius / focal);

  test('badges meet the horizon continuously on all sides', () {
    for (final normal in const [
      Offset(1, 0),
      Offset(-1, 0),
      Offset(0, 1),
      Offset(0, -1),
    ]) {
      final anchor = center + normal * horizon;
      final front = layout.direction(anchor, behind: false, size: 28)!;
      final back = layout.direction(anchor, behind: true, size: 28)!;
      expect((front - normal).distance, lessThan(1e-6));
      expect((front - back).distance, lessThan(1e-6));
    }
  });

  test('rear badges remain mounted while crossing the silhouette', () {
    for (final inset in [1, 14, 27]) {
      final anchor = center + Offset(horizon - inset, 0);
      final direction = layout.direction(anchor, behind: true, size: 28)!;
      final outerEdge = anchor.dx + direction.dx * 14 + 14;
      expect(outerEdge - center.dx - horizon, closeTo(28 - inset, 1e-6));
    }
    expect(layout.direction(center, behind: true, size: 28), isNull);
    expect(
      layout.direction(center, behind: false, size: 28),
      const Offset(0, -1),
    );
  });

  test('tilted view moves the horizon above the camera target', () {
    final tilted = GlobeMarkerLayout(
      const CameraPosition(target: LatLng(0, 0), zoom: 1, tilt: 45),
      viewport,
    );
    final depth = focal + radius / math.sqrt2;
    final y = radius / math.sqrt2;
    final angle =
        math.atan2(y, depth) -
        math.asin(radius / math.sqrt(depth * depth + y * y));
    final top = center + Offset(0, focal * math.tan(angle));
    expect(tilted.direction(top, behind: true, size: 28), const Offset(0, -1));
    expect(
      tilted.direction(center, behind: false, size: 28),
      const Offset(0, -1),
    );
  });
}
