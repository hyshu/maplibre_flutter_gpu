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

  test('the globe must cover the corners, not just the edges', () {
    const phone = Size(402, 874);
    GlobeMarkerLayout view(double zoom, {double tilt = 0}) => GlobeMarkerLayout(
      CameraPosition(target: const LatLng(0, 0), zoom: zoom, tilt: tilt),
      phone,
    );

    expect(view(2).coversViewport, isFalse);
    expect(view(3).horizon!.height, greaterThan(phone.height));
    expect(view(3).coversViewport, isFalse);
    expect(view(4).coversViewport, isTrue);
    expect(view(4, tilt: 60).coversViewport, isFalse);
    expect(view(9, tilt: 60).coversViewport, isTrue);
  });

  test('overlapping landmarks keep their order across the horizon', () {
    // From these views both anchors are visible, only Paris is visible,
    // then both anchors are hidden. Paris stays closer throughout.
    for (final longitude in [88.0, 92.0, 94.0]) {
      final globe = GlobeMarkerLayout(
        CameraPosition(
          target: LatLng(11.1 - (longitude - 88) * 0.37, longitude),
          zoom: 1.15,
          bearing: -69,
        ),
        const Size(402, 874),
      );
      expect(
        globe.landmarksInPaintOrder.map((pin) => pin.name),
        containsAllInOrder(['Big Ben', 'Eiffel Tower']),
      );
    }
  });

  test('bearing changes the nearest landmark on a tilted globe', () {
    Iterable<String> order(double bearing) {
      final globe = GlobeMarkerLayout(
        CameraPosition(
          target: const LatLng(50, 1),
          zoom: 1,
          tilt: 45,
          bearing: bearing,
        ),
        viewport,
      );

      return globe.landmarksInPaintOrder.map((pin) => pin.name);
    }

    expect(order(90), containsAllInOrder(['Eiffel Tower', 'Big Ben']));
    expect(order(-90), containsAllInOrder(['Big Ben', 'Eiffel Tower']));
  });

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
