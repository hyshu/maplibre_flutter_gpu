import 'dart:async' show Completer, unawaited;
import 'dart:math' as math;

import 'package:flutter/widgets.dart' show EdgeInsets, Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_flutter_gpu/maplibre_flutter_gpu.dart';

import 'support/controller_fixtures.dart';

Future<CameraPosition> _apply(CameraUpdate update) async {
  final bridge = FakeControllerBridge();
  final controller = MapLibreMapController.bind(bridge);
  await controller.moveCamera(update);
  final result = controller.cameraPosition!;
  controller.dispose();

  return result;
}

class _WorldBridge extends FakeControllerBridge {
  @override
  ({double south, double west, double north, double east}) getVisibleRegion() =>
      (south: -80, west: -180, north: 80, east: 180);
}

void main() {
  final mutations = <String, Future<bool?> Function(MapLibreMapController)>{
    'move': (controller) => controller.moveCamera(CameraUpdate.zoomTo(15)),
    'animate': (controller) => controller.animateCamera(
      CameraUpdate.zoomTo(15),
      duration: Duration.zero,
    ),
    'ease': (controller) =>
        controller.easeCamera(CameraUpdate.zoomTo(15), duration: Duration.zero),
  };

  final controlledMutations =
      <String, Future<void> Function(MapLibreMapController)>{
        for (final mutation in mutations.entries)
          mutation.key: (controller) async => await mutation.value(controller),
        'insets': (controller) =>
            controller.updateContentInsets(const EdgeInsets.all(20)),
        'bounds': (controller) => controller.setCameraBounds(
          west: 138,
          north: 36,
          south: 34,
          east: 140,
          padding: 20,
        ),
        'north': (controller) => controller.resetNorth(),
      };
  for (final mutation in controlledMutations.entries) {
    test('${mutation.key} rejects external camera ownership', () async {
      final bridge = FakeControllerBridge();
      var changes = 0;
      final controller = MapLibreMapController.bind(
        bridge,
        isCameraControlled: () => true,
        onCameraChangeRequested: () => changes++,
      );
      addTearDown(controller.dispose);
      final callsBefore = bridge.callCount;
      await expectLater(mutation.value(controller), throwsStateError);
      expect(bridge.callCount, callsBefore);
      expect(changes, 0);
      expect(bridge.cancelCount, 0);
    });
  }

  for (final mutation in mutations.entries) {
    test(
      '${mutation.key} cancels when external control begins during frame wait',
      () async {
        final bridge = FakeControllerBridge();
        final barrier = Completer<void>();
        var controlled = false;
        final controller = MapLibreMapController.bind(
          bridge,
          isCameraControlled: () => controlled,
          beforeCameraMutation: () => barrier.future,
        );
        addTearDown(controller.dispose);
        final callsBefore = bridge.callCount;
        final result = mutation.value(controller);
        controlled = true;
        barrier.complete();
        expect(await result, isFalse);
        expect(bridge.callCount, callsBefore);
      },
    );
  }

  test(
    'external ownership cancels queued moves before frame preparation',
    () async {
      final bridge = FakeControllerBridge();
      final barrier = Completer<void>();
      var controlled = false;
      var preparations = 0;
      final controller = MapLibreMapController.bind(
        bridge,
        isCameraControlled: () => controlled,
        beforeCameraMutation: () {
          preparations++;

          return barrier.future;
        },
      );
      addTearDown(controller.dispose);
      final first = controller.moveCamera(CameraUpdate.zoomTo(15));
      final second = controller.moveCamera(CameraUpdate.bearingTo(40));
      controlled = true;
      barrier.complete();
      expect(await Future.wait([first, second]), [false, false]);
      expect(preparations, 1);
      expect(bridge.zoom, 12);
      expect(bridge.bearing, 15);
    },
  );

  test(
    'external ownership cancels content insets waiting for a frame',
    () async {
      final bridge = FakeControllerBridge();
      final barrier = Completer<void>();
      var controlled = false;
      final controller = MapLibreMapController.bind(
        bridge,
        isCameraControlled: () => controlled,
        beforeCameraMutation: () => barrier.future,
      );
      addTearDown(controller.dispose);
      final result = controller.updateContentInsets(const EdgeInsets.all(20));
      controlled = true;
      barrier.complete();
      await result;
      expect(bridge.lastContentInsets, isNull);
    },
  );

  test(
    'ownership transfer cancels earlier requests after control is released',
    () async {
      final bridge = FakeControllerBridge();
      final barrier = Completer<void>();
      var controlled = false;
      var changes = 0;
      var notifications = 0;
      final controller = MapLibreMapController.bind(
        bridge,
        isCameraControlled: () => controlled,
        beforeCameraMutation: () => barrier.future,
        onCameraChangeRequested: () => changes++,
      );
      addTearDown(controller.dispose);
      controller.addListener(() => notifications++);
      final stale = controller.moveCamera(CameraUpdate.zoomTo(15));
      controlled = true;
      controller.cancelCameraUpdates();
      controlled = false;
      final current = controller.moveCamera(CameraUpdate.bearingTo(40));
      barrier.complete();
      expect(await Future.wait([stale, current]), [false, true]);
      expect(bridge.cancelCount, 1);
      expect(bridge.zoom, 12);
      expect(bridge.bearing, 40);
      expect(changes, 1);
      expect(notifications, 0);
    },
  );

  test(
    'ownership transfer cancels an active native transition quietly',
    () async {
      final bridge = FakeControllerBridge();
      var controlled = false;
      var changes = 0;
      var notifications = 0;
      final controller = MapLibreMapController.bind(
        bridge,
        isCameraControlled: () => controlled,
        onCameraChangeRequested: () => changes++,
      );
      addTearDown(controller.dispose);
      controller.addListener(() => notifications++);
      final transition = controller.animateCamera(
        CameraUpdate.zoomTo(15),
        duration: const Duration(seconds: 5),
      );
      await Future<void>.delayed(Duration.zero);
      expect(changes, 1);
      controlled = true;
      controller.cancelCameraUpdates();
      expect(await transition, isFalse);
      expect(bridge.cancelCount, 1);
      expect(changes, 1);
      expect(notifications, 0);
    },
  );

  test(
    'controlled camera still permits queries and style operations',
    () async {
      final bridge = FakeControllerBridge();
      final controller = MapLibreMapController.bind(
        bridge,
        isCameraControlled: () => true,
      );
      addTearDown(controller.dispose);
      expect((await controller.queryCameraPosition())!.zoom, 12);
      expect(await controller.getLayerIds(), ['background', 'roads']);
    },
  );

  test('frame adoption updates camera and metadata before listeners', () {
    final bridge = FakeControllerBridge();
    final controller = MapLibreMapController.bind(bridge);
    addTearDown(controller.dispose);
    expect(controller.frameState, isNull);
    const frame = MapFrameState(
      camera: CameraPosition(target: LatLng(36, 140), zoom: 15),
      logicalSize: Size(800, 600),
      physicalSize: Size(1600, 1200),
      devicePixelRatio: 2,
      sequence: 1,
    );
    var notifications = 0;
    controller.addListener(() {
      notifications++;
      expect(controller.frameState, same(frame));
      expect(controller.cameraPosition, same(frame.camera));
    });
    final callsBefore = bridge.callCount;
    expect(controller.notifyCameraChanged(frameState: frame), isTrue);
    expect(bridge.callCount, callsBefore);
    expect(notifications, 1);
  });

  test(
    'live queries in listeners do not hide a later adopted camera change',
    () async {
      final bridge = FakeControllerBridge();
      final controller = MapLibreMapController.bind(bridge);
      addTearDown(controller.dispose);
      const first = MapFrameState(
        camera: CameraPosition(target: LatLng(36, 140), zoom: 15),
        logicalSize: Size(800, 600),
        physicalSize: Size(1600, 1200),
        devicePixelRatio: 2,
        sequence: 1,
      );
      const next = MapFrameState(
        camera: CameraPosition(target: LatLng(37, 141), zoom: 18),
        logicalSize: Size(800, 600),
        physicalSize: Size(1600, 1200),
        devicePixelRatio: 2,
        sequence: 2,
      );
      bridge
        ..lat = next.camera.target.latitude
        ..lon = next.camera.target.longitude
        ..zoom = next.camera.zoom
        ..bearing = next.camera.bearing
        ..pitch = next.camera.tilt;
      var notifications = 0;
      final queries = <Future<CameraPosition?>>[];
      controller.addListener(() {
        notifications++;
        queries.add(controller.queryCameraPosition());
      });

      expect(controller.notifyCameraChanged(frameState: first), isTrue);
      expect(controller.cameraPosition, next.camera);
      expect(controller.frameState, same(first));
      expect(controller.notifyCameraChanged(frameState: next), isTrue);
      expect(notifications, 2);
      expect(controller.frameState, same(next));
      expect(await Future.wait(queries), [next.camera, next.camera]);
    },
  );

  test(
    'frame adoption retains metadata while camera notifications are disabled',
    () {
      final bridge = FakeControllerBridge();
      final controller = MapLibreMapController.bind(bridge);
      addTearDown(controller.dispose);
      const frame = MapFrameState(
        camera: CameraPosition(
          target: LatLng(35, 139),
          zoom: 12,
          bearing: 15,
          tilt: 30,
        ),
        logicalSize: Size(800, 600),
        physicalSize: Size(1600, 1200),
        devicePixelRatio: 2,
        sequence: 1,
      );
      var notifications = 0;
      controller.addListener(() => notifications++);
      expect(
        controller.notifyCameraChanged(
          frameState: frame,
          notifyListeners: false,
        ),
        isFalse,
      );
      expect(controller.frameState, same(frame));
      expect(notifications, 0);
      controller.dispose();
      expect(() => controller.frameState, throwsStateError);
    },
  );

  for (final mutation in mutations.entries) {
    test(
      '${mutation.key} canceled during frame wait avoids native calls',
      () async {
        final bridge = FakeControllerBridge();
        final barrier = Completer<void>();
        final controller = MapLibreMapController.bind(
          bridge,
          beforeCameraMutation: () => barrier.future,
        );
        final callsBefore = bridge.callCount;
        final result = mutation.value(controller);
        expect(controller.isCameraMoving, isTrue);
        controller.dispose();
        barrier.complete();
        expect(await result, isFalse);
        expect(bridge.callCount, callsBefore);
      },
    );
  }

  for (final waitsForFrame in [false, true]) {
    test(
      'unawaited partial moves apply in order with frame wait=$waitsForFrame',
      () async {
        final bridge = FakeControllerBridge();
        final barrier = Completer<void>();
        final applied = <CameraPosition>[];
        final controller = MapLibreMapController.bind(
          bridge,
          beforeCameraMutation: () =>
              waitsForFrame ? barrier.future : Future<void>.value(),
          onCameraChangeRequested: () => applied.add(
            CameraPosition(
              target: LatLng(bridge.lat, bridge.lon),
              zoom: bridge.zoom,
              bearing: bridge.bearing,
              tilt: bridge.pitch,
            ),
          ),
        );
        addTearDown(controller.dispose);
        final zoom = controller.moveCamera(CameraUpdate.zoomTo(15));
        final target = controller.moveCamera(
          CameraUpdate.newLatLng(const LatLng(36, 140)),
        );
        final bearing = controller.moveCamera(CameraUpdate.bearingTo(40));
        expect(applied, isEmpty);
        barrier.complete();
        expect(await Future.wait([zoom, target, bearing]), [true, true, true]);
        expect(applied.map((camera) => camera.zoom), [15, 15, 15]);
        expect(applied.map((camera) => camera.target), [
          const LatLng(35, 139),
          const LatLng(36, 140),
          const LatLng(36, 140),
        ]);
        expect(applied.map((camera) => camera.bearing), [15, 15, 40]);
        expect(controller.cameraPosition!.zoom, 12);
      },
    );
  }

  test(
    'a newer animation supersedes moves still waiting for a frame',
    () async {
      final bridge = FakeControllerBridge();
      final barrier = Completer<void>();
      final controller = MapLibreMapController.bind(
        bridge,
        beforeCameraMutation: () => barrier.future,
      );
      addTearDown(controller.dispose);
      final zoom = controller.moveCamera(CameraUpdate.zoomTo(15));
      final target = controller.moveCamera(
        CameraUpdate.newLatLng(const LatLng(36, 140)),
      );
      final animation = controller.animateCamera(
        CameraUpdate.bearingTo(40),
        duration: Duration.zero,
      );
      barrier.complete();
      expect(await Future.wait([zoom, target, animation]), [
        false,
        false,
        true,
      ]);
      expect(bridge.zoom, 12);
      expect(bridge.lat, 35);
      expect(bridge.bearing, 40);
    },
  );

  test(
    'a newer move cancels a waiting animation without dropping later moves',
    () async {
      final bridge = FakeControllerBridge();
      final barrier = Completer<void>();
      final controller = MapLibreMapController.bind(
        bridge,
        beforeCameraMutation: () => barrier.future,
      );
      addTearDown(controller.dispose);
      final animation = controller.easeCamera(CameraUpdate.zoomTo(18));
      final zoom = controller.moveCamera(CameraUpdate.zoomTo(15));
      final target = controller.moveCamera(
        CameraUpdate.newLatLng(const LatLng(36, 140)),
      );
      barrier.complete();
      expect(await Future.wait([animation, zoom, target]), [false, true, true]);
      expect(bridge.zoom, 15);
      expect(bridge.lat, 36);
    },
  );

  test('a gesture cancels every move queued behind the frame lease', () async {
    final bridge = FakeControllerBridge();
    final barrier = Completer<void>();
    final controller = MapLibreMapController.bind(
      bridge,
      beforeCameraMutation: () => barrier.future,
    );
    addTearDown(controller.dispose);
    final first = controller.moveCamera(CameraUpdate.zoomTo(15));
    final second = controller.moveCamera(CameraUpdate.bearingTo(40));
    controller.notifyCameraGestureStarted();
    barrier.complete();
    expect(await Future.wait([first, second]), [false, false]);
    expect(bridge.zoom, 12);
    expect(bridge.bearing, 15);
  });

  test('a failed frame barrier does not block later camera requests', () async {
    final bridge = FakeControllerBridge();
    final barrier = Completer<void>();
    var preparations = 0;
    final controller = MapLibreMapController.bind(
      bridge,
      beforeCameraMutation: () =>
          preparations++ == 0 ? barrier.future : Future<void>.value(),
    );
    addTearDown(controller.dispose);
    final first = controller.moveCamera(CameraUpdate.zoomTo(15));
    final firstFailure = expectLater(first, throwsStateError);
    final second = controller.moveCamera(CameraUpdate.bearingTo(40));
    barrier.completeError(StateError('frame release failed'));
    await firstFailure;
    expect(await second, isTrue);
    expect(bridge.zoom, 12);
    expect(bridge.bearing, 40);
  });

  test('a camera callback can queue another partial update', () async {
    final bridge = FakeControllerBridge();
    final barrier = Completer<void>();
    late MapLibreMapController controller;
    Future<bool?>? followup;
    controller = MapLibreMapController.bind(
      bridge,
      beforeCameraMutation: () => barrier.future,
      onCameraChangeRequested: () =>
          followup ??= controller.moveCamera(CameraUpdate.bearingTo(40)),
    );
    addTearDown(controller.dispose);
    final first = controller.moveCamera(CameraUpdate.zoomTo(15));
    barrier.complete();
    expect(await first, isTrue);
    expect(await followup, isTrue);
    expect(bridge.zoom, 15);
    expect(bridge.bearing, 40);
    expect(controller.isCameraMoving, isFalse);
  });

  test(
    'an immediate animation canceled before completion returns false',
    () async {
      final controller = MapLibreMapController.bind(FakeControllerBridge());
      final animation = controller.animateCamera(
        CameraUpdate.zoomTo(15),
        duration: Duration.zero,
      );
      controller.dispose();
      expect(await animation, isFalse);
    },
  );

  test('content insets share the camera frame barrier', () async {
    final bridge = FakeControllerBridge();
    final barrier = Completer<void>();
    final controller = MapLibreMapController.bind(
      bridge,
      beforeCameraMutation: () => barrier.future,
    );
    addTearDown(controller.dispose);
    final insets = controller.updateContentInsets(const EdgeInsets.all(20));
    final zoom = controller.moveCamera(CameraUpdate.zoomTo(15));
    expect(bridge.lastContentInsets, isNull);
    barrier.complete();
    await insets;
    expect(await zoom, isTrue);
    expect(bridge.lastContentInsets, const EdgeInsets.all(20));
    expect(bridge.zoom, 15);
  });

  test(
    'resetNorth preserves pending moves and current native properties',
    () async {
      final bridge = FakeControllerBridge();
      final controller = MapLibreMapController.bind(
        bridge,
        beforeCameraMutation: () => Future<void>.value(),
        onCameraChangeRequested: () {},
      );
      addTearDown(controller.dispose);
      final zoom = controller.moveCamera(CameraUpdate.zoomTo(15));
      final north = controller.resetNorth();
      expect(await zoom, isTrue);
      await north;
      expect(bridge.zoom, 15);
      expect(bridge.bearing, 0);
      expect(bridge.pitch, 30);
    },
  );

  test('a gesture cancels a camera update waiting for a frame lease', () async {
    final bridge = FakeControllerBridge();
    final barrier = Completer<void>();
    final controller = MapLibreMapController.bind(
      bridge,
      beforeCameraMutation: () => barrier.future,
    );
    addTearDown(controller.dispose);
    final update = controller.moveCamera(CameraUpdate.zoomTo(15));
    controller.notifyCameraGestureStarted();
    barrier.complete();
    expect(await update, isFalse);
    expect(bridge.zoom, 12);
  });

  test(
    'camera mutation waits for a frame lease before resolving native state',
    () async {
      final bridge = FakeControllerBridge();
      final barrier = Completer<void>();
      final controller = MapLibreMapController.bind(
        bridge,
        beforeCameraMutation: () => barrier.future,
        onCameraChangeRequested: () {},
      );
      addTearDown(controller.dispose);
      bridge.cameraSnapshotCallCount = 0;
      final update = controller.moveCamera(
        CameraUpdate.newLatLng(const LatLng(36, 140)),
      );
      expect(bridge.lat, 35);
      expect(bridge.cameraSnapshotCallCount, 0);
      bridge.zoom = 15;
      barrier.complete();
      expect(await update, isTrue);
      expect(bridge.cameraSnapshotCallCount, 0);
      expect(bridge.zoom, 15);
      expect(bridge.lat, 36);
      expect(controller.cameraPosition!.zoom, 12);
    },
  );

  test(
    'partial updates preserve native changes before the next frame',
    () async {
      final bridge = FakeControllerBridge();
      final controller = MapLibreMapController.bind(
        bridge,
        onCameraChangeRequested: () {},
      );
      addTearDown(controller.dispose);
      var notifications = 0;
      controller.addListener(() => notifications++);

      await controller.moveCamera(CameraUpdate.zoomTo(15));
      await controller.moveCamera(
        CameraUpdate.newLatLng(const LatLng(36, 140)),
      );
      expect(bridge.zoom, 15);
      expect(controller.cameraPosition!.zoom, 12);
      expect(notifications, 0);

      // Native constraints can adjust a requested position before rendering.
      bridge.zoom = 14;
      await controller.moveCamera(CameraUpdate.bearingTo(40));
      expect(bridge.zoom, 14);
      expect(bridge.lat, 36);
      controller.notifyCameraChanged();
      expect(controller.cameraPosition!.zoom, 14);
      expect(notifications, 1);
    },
  );

  test('screen offsets retain every visible wrapped world copy', () {
    final bridge = FakeControllerBridge()
      ..lat = 0
      ..lon = 180
      ..zoom = 0;
    final controller = MapLibreMapController.bind(bridge);

    expect(controller.toScreenOffsets(const LatLng(0, 0)), <Offset>[
      const Offset(144, 300),
      const Offset(656, 300),
    ]);
    expect(
      controller.toScreenOffsets(const LatLng(0, 0), includeOccluded: true),
      controller.toScreenOffsets(const LatLng(0, 0)),
    );
    controller.dispose();
  });

  test('projection changes refresh markers without moving the camera', () {
    final controller = MapLibreMapController.bind(FakeControllerBridge());
    MapFrameState frame(bool globe) => MapFrameState(
      camera: const CameraPosition(target: LatLng(0, 0)),
      logicalSize: const Size(400, 300),
      physicalSize: const Size(800, 600),
      devicePixelRatio: 2,
      sequence: 1,
      isGlobeRendering: globe,
    );
    controller.notifyCameraChanged(frameState: frame(false));
    final observed = <bool>[];
    controller.addListener(
      () => observed.add(controller.frameState!.isGlobeRendering),
    );
    expect(frame(true), isNot(frame(false)));
    expect(controller.notifyCameraChanged(frameState: frame(true)), isFalse);
    expect(controller.notifyCameraChanged(frameState: frame(true)), isFalse);
    expect(controller.notifyCameraChanged(frameState: frame(false)), isFalse);
    expect(observed, [true, false]);
    controller.dispose();
  });

  test('globe offsets suppress hidden anchors and extra worlds', () {
    final bridge = FakeControllerBridge()
      ..isGlobeRendering = true
      ..zoom = 0;
    final controller = MapLibreMapController.bind(bridge);
    const point = LatLng(0, 0);
    expect(controller.isGlobeRendering, isTrue);
    expect(controller.toScreenOffsets(point), [Offset.zero]);
    bridge.occluded = true;
    expect(controller.isCoordinateOccluded(point), isTrue);
    expect(
      controller.toScreenOffsets(point, padding: const EdgeInsets.all(100)),
      isEmpty,
    );
    expect(controller.toScreenOffsets(point, includeOccluded: true), [
      Offset.zero,
    ]);
    expect(controller.toScreenOffsets(point), isEmpty);
    controller.dispose();
    expect(() => controller.isGlobeRendering, throwsStateError);
    expect(() => controller.isCoordinateOccluded(point), throwsStateError);
  });

  test('camera values serialize like maplibre_gl', () {
    const position = CameraPosition(
      bearing: 20,
      target: LatLng(35, 139),
      tilt: 30,
      zoom: 12,
    );
    expect(position.toMap(), <String, dynamic>{
      'bearing': 20.0,
      'target': <double>[35, 139],
      'tilt': 30.0,
      'zoom': 12.0,
    });

    const bounds = LatLngBounds(
      southwest: LatLng(34, 138),
      northeast: LatLng(36, 140),
    );
    expect(CameraUpdate.newCameraPosition(position).toJson(), <dynamic>[
      'newCameraPosition',
      position.toMap(),
    ]);
    expect(CameraUpdate.newLatLng(const LatLng(1, 2)).toJson(), <dynamic>[
      'newLatLng',
      <double>[1, 2],
    ]);
    expect(
      CameraUpdate.newLatLngBounds(
        bounds,
        left: 1,
        top: 2,
        right: 3,
        bottom: 4,
      ).toJson(),
      <dynamic>['newLatLngBounds', bounds.toList(), 1.0, 2.0, 3.0, 4.0],
    );
    expect(
      CameraUpdate.newLatLngZoom(const LatLng(1, 2), 3).toJson(),
      <dynamic>[
        'newLatLngZoom',
        <double>[1, 2],
        3.0,
      ],
    );
    expect(CameraUpdate.scrollBy(4, 5).toJson(), <dynamic>[
      'scrollBy',
      4.0,
      5.0,
    ]);
    expect(CameraUpdate.zoomBy(2).toJson(), <dynamic>['zoomBy', 2.0]);
    expect(CameraUpdate.zoomBy(2, const Offset(10, 20)).toJson(), <dynamic>[
      'zoomBy',
      2.0,
      <double>[10, 20],
    ]);
    expect(CameraUpdate.zoomIn().toJson(), <dynamic>['zoomIn']);
    expect(CameraUpdate.zoomOut().toJson(), <dynamic>['zoomOut']);
    expect(CameraUpdate.zoomTo(8).toJson(), <dynamic>['zoomTo', 8.0]);
    expect(CameraUpdate.bearingTo(90).toJson(), <dynamic>['bearingTo', 90.0]);
    expect(CameraUpdate.tiltTo(45).toJson(), <dynamic>['tiltTo', 45.0]);
  });

  test('placed labels prefer the widget-owned snapshot provider', () {
    final bridge = FakeControllerBridge();
    final cached = <LabelData>[];
    final controller = MapLibreMapController.bind(
      bridge,
      placedLabelsProvider: () => cached,
    );
    final callsBefore = bridge.callCount;

    expect(controller.getPlacedLabels(), same(cached));
    expect(bridge.callCount, callsBefore);
    controller.dispose();
  });

  test('camera partial updates preserve valid zero values', () async {
    expect(
      await _apply(CameraUpdate.zoomTo(0)),
      const CameraPosition(
        bearing: 15,
        target: LatLng(35, 139),
        tilt: 30,
        zoom: 0,
      ),
    );
    expect(
      await _apply(CameraUpdate.newLatLng(const LatLng(0, 0))),
      const CameraPosition(
        bearing: 15,
        target: LatLng(0, 0),
        tilt: 30,
        zoom: 12,
      ),
    );
    expect(
      await _apply(CameraUpdate.newLatLngZoom(const LatLng(0, 0), 0)),
      const CameraPosition(
        bearing: 15,
        target: LatLng(0, 0),
        tilt: 30,
        zoom: 0,
      ),
    );
    expect(
      await _apply(
        CameraUpdate.newCameraPosition(
          const CameraPosition(target: LatLng(0, 0), zoom: 0),
        ),
      ),
      const CameraPosition(target: LatLng(0, 0), zoom: 0),
    );
  });

  test('controller preserves and updates bearing and tilt', () async {
    final bridge = FakeControllerBridge();
    final controller = MapLibreMapController.bind(bridge);

    await controller.moveCamera(
      CameraUpdate.newCameraPosition(
        const CameraPosition(
          bearing: 90,
          target: LatLng(36, 140),
          tilt: 45,
          zoom: 14,
        ),
      ),
    );

    expect(
      controller.cameraPosition,
      const CameraPosition(
        bearing: 90,
        target: LatLng(36, 140),
        tilt: 45,
        zoom: 14,
      ),
    );
    expect(
      await controller.toLatLng(const math.Point<double>(140, 36)),
      const LatLng(36, 140),
    );
    bridge.cameraSnapshotCallCount = 0;
    await controller.queryCameraPosition();
    expect(bridge.cameraSnapshotCallCount, 1);
    controller.dispose();
  });

  test('relative camera updates dispatch and query compatibly', () async {
    final bridge = FakeControllerBridge();
    final controller = MapLibreMapController.bind(bridge);

    expect(await controller.moveCamera(CameraUpdate.scrollBy(4, 5)), isTrue);
    expect(bridge.lastMoveDx, 4);
    expect(bridge.lastMoveDy, 5);

    expect(
      await controller.moveCamera(CameraUpdate.zoomBy(2, const Offset(10, 20))),
      isTrue,
    );
    expect(bridge.lastZoomAmount, 2);
    expect(bridge.lastZoomFocus, const Offset(10, 20));
    expect((await controller.queryCameraPosition())!.zoom, 14);

    expect(
      await controller.toScreenLocation(const LatLng(35, 139)),
      const math.Point<double>(0, 0),
    );
    expect(
      await controller.toScreenLocationBatch(const [
        LatLng(35, 139),
        LatLng(36, 140),
      ]),
      const [math.Point<double>(0, 0), math.Point<double>(0, 0)],
    );
    expect(
      await controller.getVisibleRegion(),
      const LatLngBounds(
        southwest: LatLng(34, 138),
        northeast: LatLng(36, 140),
      ),
    );
    expect(await controller.getMetersPerPixelAtLatitude(35), 70);
    controller.dispose();
  });

  test('content insets keep each edge on its own axis', () async {
    // The controller unpacks EdgeInsets into four named arguments, so a
    // transposed pair would shift the camera's focal point in a way that
    // still renders a plausible map.
    final bridge = FakeControllerBridge();
    final controller = MapLibreMapController.bind(bridge);

    await controller.updateContentInsets(const EdgeInsets.fromLTRB(1, 2, 3, 4));

    expect(bridge.lastContentInsets, const EdgeInsets.fromLTRB(1, 2, 3, 4));
    expect(bridge.lastContentInsetsAnimated, isFalse);
    controller.dispose();
  });

  test('content insets only await a transition when animated', () async {
    final bridge = FakeControllerBridge();
    final controller = MapLibreMapController.bind(bridge);

    // An unanimated update applies immediately with nothing to wait for.
    var completed = false;
    unawaited(
      controller
          .updateContentInsets(const EdgeInsets.all(8))
          .then((_) => completed = true),
    );
    await Future<void>.delayed(Duration.zero);
    expect(completed, isTrue);
    expect(bridge.lastContentInsetsAnimated, isFalse);

    await controller.updateContentInsets(const EdgeInsets.all(8), true);
    expect(bridge.lastContentInsetsAnimated, isTrue);
    expect(bridge.lastContentInsetsDuration, const Duration(milliseconds: 300));

    await controller.updateContentInsets(
      const EdgeInsets.all(8),
      true,
      const Duration(milliseconds: 10),
    );
    expect(bridge.lastContentInsetsDuration, const Duration(milliseconds: 10));
    controller.dispose();
  });

  test('bounds and easing preserve maplibre_gl camera contracts', () async {
    final bridge = FakeControllerBridge();
    final controller = MapLibreMapController.bind(bridge);
    const bounds = LatLngBounds(
      southwest: LatLng(34, 138),
      northeast: LatLng(36, 140),
    );

    expect(
      await controller.moveCamera(
        CameraUpdate.newLatLngBounds(
          bounds,
          left: 1,
          top: 2,
          right: 3,
          bottom: 4,
        ),
      ),
      isTrue,
    );
    expect(controller.cameraPosition!.target, const LatLng(35, 139));
    expect(controller.cameraPosition!.bearing, 0);
    expect(controller.cameraPosition!.tilt, 0);
    expect(bridge.lastFitFlight, isFalse);

    expect(
      await controller.easeCamera(
        CameraUpdate.bearingTo(180),
        duration: Duration.zero,
        interpolation: CameraAnimationInterpolation.linear,
      ),
      isTrue,
    );
    expect(controller.cameraPosition!.bearing, 180);

    await controller.setCameraBounds(
      west: 138,
      north: 36,
      south: 34,
      east: 140,
      padding: 8,
    );
    expect(bridge.lastDuration, const Duration(milliseconds: 200));
    await controller.setCameraBounds(
      west: 138,
      north: 36,
      south: 34,
      east: 140,
      padding: 8,
      duration: const Duration(milliseconds: 25),
    );
    expect(bridge.lastDuration, const Duration(milliseconds: 25));
    expect(bridge.lastFitFlight, isTrue);
    controller.dispose();
  });

  test('a newer camera update cancels the active animation future', () async {
    final bridge = FakeControllerBridge();
    final controller = MapLibreMapController.bind(bridge);

    final animation = controller.animateCamera(
      CameraUpdate.zoomTo(15),
      duration: const Duration(milliseconds: 50),
    );
    expect(bridge.lastDuration, const Duration(milliseconds: 50));
    expect(bridge.usedFlight, isTrue);

    expect(await controller.moveCamera(CameraUpdate.zoomTo(10)), isTrue);
    expect(await animation, isFalse);
    expect(controller.cameraPosition!.zoom, 10);
    controller.dispose();
  });

  test('a camera gesture cancels the active native transition', () async {
    final bridge = FakeControllerBridge();
    final controller = MapLibreMapController.bind(bridge);

    final animation = controller.animateCamera(
      CameraUpdate.zoomTo(15),
      duration: const Duration(milliseconds: 50),
    );
    controller.notifyCameraGestureStarted();

    expect(bridge.cancelCount, 1);
    expect(await animation, isFalse);
    controller.dispose();
  });

  test(
    'programmatic camera callback renders before one listener update',
    () async {
      final bridge = FakeControllerBridge();
      late MapLibreMapController controller;
      var callbackCount = 0;
      var listenerCount = 0;
      controller = MapLibreMapController.bind(
        bridge,
        onCameraChangeRequested: () {
          callbackCount++;
          controller.notifyCameraChanged();
        },
      )..addListener(() => listenerCount++);

      await controller.moveCamera(CameraUpdate.zoomTo(0));

      expect(callbackCount, 1);
      expect(listenerCount, 1);
      expect(controller.cameraPosition!.zoom, 0);
      controller.dispose();
    },
  );

  test('viewport changes reproject overlays with an unchanged camera', () {
    final bridge = FakeControllerBridge();
    final controller = MapLibreMapController.bind(bridge);
    final camera = controller.cameraPosition;
    final location = camera!.target;
    var offsets = controller.toScreenOffsets(location);
    var listenerCount = 0;
    controller.addListener(() {
      listenerCount++;
      offsets = controller.toScreenOffsets(location);
    });
    expect(offsets, [const Offset(400, 300)]);

    bridge.logicalWidth = 1000;
    bridge.logicalHeight = 800;
    expect(controller.notifyCameraChanged(viewportChanged: true), isFalse);
    expect(controller.cameraPosition, camera);
    expect(offsets, [const Offset(500, 400)]);
    expect(listenerCount, 1);

    expect(controller.notifyCameraChanged(), isFalse);
    expect(listenerCount, 1);

    bridge.logicalWidth = 600;
    expect(
      controller.notifyCameraChanged(
        viewportChanged: true,
        notifyListeners: false,
      ),
      isFalse,
    );
    expect(listenerCount, 1);
    controller.dispose();
  });

  test('unchanged native frames do not repeat camera notifications', () {
    final bridge = FakeControllerBridge();
    final controller = MapLibreMapController.bind(bridge);
    var listenerCount = 0;
    controller.addListener(() => listenerCount++);

    expect(controller.notifyCameraChanged(), isFalse);
    expect(listenerCount, 0);

    bridge.lat = 36;
    expect(controller.notifyCameraChanged(), isTrue);
    expect(listenerCount, 1);
    expect(controller.cameraPosition!.target.latitude, 36);

    expect(controller.notifyCameraChanged(), isFalse);
    expect(listenerCount, 1);

    bridge.zoom = 14;
    expect(controller.notifyCameraChanged(notifyListeners: false), isTrue);
    expect(controller.cameraPosition!.zoom, 14);
    expect(listenerCount, 1);
    controller.dispose();
  });

  test(
    'disposed controller rejects public API without bridge or render callbacks',
    () async {
      final bridge = FakeControllerBridge();
      var callbackCount = 0;
      final controller = MapLibreMapController.bind(
        bridge,
        onCameraChangeRequested: () => callbackCount++,
      );
      final bridgeCallsBeforeDispose = bridge.callCount;

      controller.dispose();
      controller.dispose();

      expect(() => controller.cameraPosition, throwsStateError);
      await expectLater(
        controller.moveCamera(CameraUpdate.zoomTo(10)),
        throwsStateError,
      );
      await expectLater(
        controller.animateCamera(CameraUpdate.zoomTo(10)),
        throwsStateError,
      );
      await expectLater(
        controller.setStyle('{"version":8,"sources":{},"layers":[]}'),
        throwsStateError,
      );
      await expectLater(controller.getStyle(), throwsStateError);
      await expectLater(controller.getLayerIds(), throwsStateError);
      await expectLater(controller.getSourceIds(), throwsStateError);
      await expectLater(
        controller.setLayerVisibility('roads', false),
        throwsStateError,
      );
      await expectLater(
        controller.getLayerVisibility('roads'),
        throwsStateError,
      );
      await expectLater(
        controller.setFilter('roads', const ['==', 1, 1]),
        throwsStateError,
      );
      await expectLater(controller.getFilter('roads'), throwsStateError);
      await expectLater(
        controller.toScreenLocation(const LatLng(35, 139)),
        throwsStateError,
      );
      expect(controller.getPlacedLabels, throwsStateError);
      expect(() => controller.isMapIdle, throwsStateError);
      expect(() => controller.bridge, throwsStateError);
      expect(controller.notifyCameraChanged, throwsStateError);

      expect(bridge.callCount, bridgeCallsBeforeDispose);
      expect(callbackCount, 0);
    },
  );
  test('visible whole-world bounds remain whole-world when fitted', () async {
    final bridge = _WorldBridge();
    final controller = MapLibreMapController.bind(bridge);
    addTearDown(controller.dispose);
    final bounds = await controller.getVisibleRegion();
    expect(bounds.contains(const LatLng(0, 0)), isTrue);
    expect(bounds.coversAllLongitudes, isTrue);
    await controller.moveCamera(CameraUpdate.newLatLngBounds(bounds));
    expect(bridge.lastFitWest, -180);
    expect(bridge.lastFitEast, 180);
  });
}
