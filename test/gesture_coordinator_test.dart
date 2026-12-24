import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_flutter_gpu/src/native/maplibre_ffi.dart';
import 'package:maplibre_flutter_gpu/src/state/gesture/gesture_coordinator.dart';
import 'package:maplibre_flutter_gpu/src/state/gesture/gesture_options.dart';

class _RecordingBridge implements MaplibreBridge {
  final scaleCalls = <({double scale, double x, double y})>[];
  final moveCalls = <Offset>[];
  final dragPositions = <Offset>[];
  final rotationCalls = <double>[];
  final pitchCalls = <double>[];
  final animatedScaleCalls = <({double amount, Offset? focus})>[];

  @override
  void dragBy(Offset delta, Offset position) {
    moveCalls.add(delta);
    dragPositions.add(position);
  }

  @override
  void moveBy(double dx, double dy) => moveCalls.add(Offset(dx, dy));

  @override
  void scaleBy(double scale, double cx, double cy) =>
      scaleCalls.add((scale: scale, x: cx, y: cy));

  @override
  void rotateBy(double degrees) => rotationCalls.add(degrees);

  @override
  void pitchBy(double degrees) => pitchCalls.add(degrees);

  @override
  bool scaleByAnimated({
    required double amount,
    Offset? focus,
    required Duration duration,
    required int easing,
  }) {
    animatedScaleCalls.add((amount: amount, focus: focus));

    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('unexpected ${invocation.memberName}');
}

class _FakeHost implements MapGestureHost {
  new({this.bridge, MapGestureSettings? settings, this.options = const .new()})
    : settings = settings ?? _allGesturesEnabled;

  static const MapGestureSettings _allGesturesEnabled = (
    scrollEnabled: true,
    zoomEnabled: true,
    rotateEnabled: true,
    tiltEnabled: true,
    doubleClickZoomEnabled: null,
  );

  MaplibreBridge? bridge;
  MapGestureSettings settings;
  final MapGestureOptions options;
  var beginCalls = 0;
  var endCalls = 0;
  var renderCalls = 0;
  var scheduleRepaintCalls = 0;

  @override
  MaplibreBridge? get gestureBridge => bridge;

  @override
  MapGestureSettings get gestureSettings => settings;

  @override
  MapGestureOptions get gestureOptions => options;

  @override
  Size get logicalMapSize => const Size(400, 300);

  @override
  void beginCameraGesture() => beginCalls++;

  @override
  void endCameraGesture() => endCalls++;

  @override
  void renderGesture() => renderCalls++;

  @override
  void scheduleRepaint() => scheduleRepaintCalls++;
}

Widget _gestureRegion(MapGestureCoordinator coordinator) => Directionality(
  textDirection: TextDirection.ltr,
  child: Listener(
    onPointerDown: coordinator.onPointerDown,
    onPointerMove: coordinator.onPointerMove,
    onPointerUp: coordinator.onPointerEnd,
    onPointerCancel: coordinator.onPointerEnd,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onScaleStart: coordinator.onScaleStart,
      onScaleUpdate: coordinator.onScaleUpdate,
      onScaleEnd: coordinator.onScaleEnd,
      child: const SizedBox.expand(),
    ),
  ),
);

Future<void> _dragAt1000PixelsPerSecond(
  WidgetTester tester, {
  required PointerDeviceKind kind,
  Duration hold = Duration.zero,
}) async {
  final gesture = await tester.startGesture(const Offset(100, 100), kind: kind);
  for (var i = 1; i <= 6; i++) {
    await tester.pump(const Duration(milliseconds: 20));
    await gesture.moveBy(
      const Offset(20, 0),
      timeStamp: Duration(milliseconds: i * 20),
    );
  }
  if (hold != Duration.zero) await tester.pump(hold);
  await gesture.up(timeStamp: const Duration(milliseconds: 120) + hold);
}

void main() {
  testWidgets('wheel burst extends idle deadline and disposal cancels it', (
    tester,
  ) async {
    final host = _FakeHost(bridge: _RecordingBridge());
    final coordinator = MapGestureCoordinator(
      vsync: const TestVSync(),
      host: host,
    );
    const event = PointerScrollEvent(scrollDelta: Offset(0, 1));
    coordinator.onPointerSignal(event);
    await tester.pump(const Duration(milliseconds: 100));
    coordinator.onPointerSignal(event);
    await tester.pump(const Duration(milliseconds: 100));
    expect(host.beginCalls, 1);
    expect(host.endCalls, 0);
    await tester.pump(const Duration(milliseconds: 50));
    expect(host.endCalls, 1);
    coordinator.onPointerSignal(event);
    coordinator.dispose();
    await tester.pump(const Duration(seconds: 1));
    expect(host.endCalls, 1);
  });

  testWidgets('horizontal wheel does not begin or change a camera gesture', (
    tester,
  ) async {
    final bridge = _RecordingBridge();
    final host = _FakeHost(bridge: bridge);
    final coordinator = MapGestureCoordinator(
      vsync: const TestVSync(),
      host: host,
    );
    addTearDown(coordinator.dispose);
    coordinator.onPointerSignal(
      const PointerScrollEvent(scrollDelta: Offset(10, 0)),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(bridge.scaleCalls, isEmpty);
    expect(host.beginCalls, 0);
    expect(host.endCalls, 0);
  });

  testWidgets('cancelling a two-finger tap does not zoom', (tester) async {
    final bridge = _RecordingBridge();
    final coordinator = MapGestureCoordinator(
      vsync: const TestVSync(),
      host: _FakeHost(bridge: bridge),
    );
    addTearDown(coordinator.dispose);
    coordinator.onPointerDown(
      const PointerDownEvent(pointer: 1, position: Offset(50, 50)),
    );
    coordinator.onPointerDown(
      const PointerDownEvent(
        pointer: 2,
        position: Offset(70, 50),
        timeStamp: Duration(milliseconds: 20),
      ),
    );
    coordinator.onPointerEnd(
      const PointerCancelEvent(
        pointer: 1,
        timeStamp: Duration(milliseconds: 40),
      ),
    );
    coordinator.onPointerEnd(
      const PointerUpEvent(pointer: 2, timeStamp: Duration(milliseconds: 50)),
    );
    expect(bridge.animatedScaleCalls, isEmpty);
  });

  testWidgets('release velocity controls fling after a stationary hold', (
    tester,
  ) async {
    final bridge = _RecordingBridge();
    final host = _FakeHost(bridge: bridge);
    final coordinator = MapGestureCoordinator(
      vsync: const TestVSync(),
      host: host,
    );
    addTearDown(coordinator.dispose);
    await tester.pumpWidget(_gestureRegion(coordinator));
    final gesture = await tester.startGesture(const Offset(100, 100));
    for (var i = 1; i <= 3; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      await gesture.moveBy(
        const Offset(50, 0),
        timeStamp: Duration(milliseconds: i * 20),
      );
    }
    await tester.pump(const Duration(milliseconds: 300));
    await gesture.up(timeStamp: const Duration(milliseconds: 360));
    expect(coordinator.isFlinging, isFalse);
    expect(host.endCalls, 1);

    final swipe = await tester.startGesture(const Offset(100, 100));
    for (var i = 1; i <= 3; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      await swipe.moveBy(
        const Offset(50, 0),
        timeStamp: Duration(milliseconds: 400 + i * 20),
      );
    }
    await swipe.up(timeStamp: const Duration(milliseconds: 470));
    expect(coordinator.isFlinging, isTrue);
    await tester.pumpAndSettle();
    expect(host.endCalls, 2);
  });

  testWidgets('macOS mouse drag settles after 60 pixels and 400 milliseconds', (
    tester,
  ) async {
    final bridge = _RecordingBridge();
    final host = _FakeHost(bridge: bridge);
    final coordinator = MapGestureCoordinator(
      vsync: const TestVSync(),
      host: host,
    );
    addTearDown(coordinator.dispose);
    await tester.pumpWidget(_gestureRegion(coordinator));

    await _dragAt1000PixelsPerSecond(tester, kind: PointerDeviceKind.mouse);
    expect(coordinator.isFlinging, isTrue);
    expect(host.endCalls, 0);
    bridge.moveCalls.clear();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 399));
    expect(coordinator.isFlinging, isTrue);
    await tester.pump(const Duration(milliseconds: 2));

    expect(coordinator.isFlinging, isFalse);
    expect(host.beginCalls, 1);
    expect(host.endCalls, 1);
    final mouseDistance = bridge.moveCalls.fold(Offset.zero, (a, b) => a + b);
    expect(mouseDistance.dx, closeTo(60, 0.05));
    expect(mouseDistance.dy, closeTo(0, 1e-6));

    await _dragAt1000PixelsPerSecond(tester, kind: PointerDeviceKind.touch);
    expect(coordinator.isFlinging, isTrue);
    bridge.moveCalls.clear();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(coordinator.isFlinging, isTrue);
    await tester.pump(const Duration(milliseconds: 599));

    expect(coordinator.isFlinging, isFalse);
    expect(host.beginCalls, 2);
    expect(host.endCalls, 2);
    final touchDistance = bridge.moveCalls.fold(Offset.zero, (a, b) => a + b);
    expect(touchDistance.dx, closeTo(249.5, 0.05));
    expect(touchDistance.dy, closeTo(0, 1e-6));
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('mouse release after a stationary hold stops immediately', (
    tester,
  ) async {
    final bridge = _RecordingBridge();
    final host = _FakeHost(bridge: bridge);
    final coordinator = MapGestureCoordinator(
      vsync: const TestVSync(),
      host: host,
    );
    addTearDown(coordinator.dispose);
    await tester.pumpWidget(_gestureRegion(coordinator));

    await _dragAt1000PixelsPerSecond(
      tester,
      kind: PointerDeviceKind.mouse,
      hold: const Duration(milliseconds: 300),
    );

    expect(coordinator.isFlinging, isFalse);
    expect(host.endCalls, 1);
    bridge.moveCalls.clear();
    await tester.pump(const Duration(seconds: 1));
    expect(bridge.moveCalls, isEmpty);
    expect(host.endCalls, 1);
  });

  testWidgets('explicit fling duration overrides automatic mouse duration', (
    tester,
  ) async {
    final bridge = _RecordingBridge();
    final host = _FakeHost(
      bridge: bridge,
      options: const MapGestureOptions(
        flingDuration: Duration(milliseconds: 998),
      ),
    );
    final coordinator = MapGestureCoordinator(
      vsync: const TestVSync(),
      host: host,
    );
    addTearDown(coordinator.dispose);
    await tester.pumpWidget(_gestureRegion(coordinator));

    await _dragAt1000PixelsPerSecond(tester, kind: PointerDeviceKind.mouse);
    bridge.moveCalls.clear();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(coordinator.isFlinging, isTrue);
    expect(host.endCalls, 0);
    await tester.pump(const Duration(milliseconds: 599));

    expect(coordinator.isFlinging, isFalse);
    expect(host.endCalls, 1);
    final distance = bridge.moveCalls.fold(Offset.zero, (a, b) => a + b);
    expect(distance.dx, closeTo(60, 0.05));
    expect(distance.dy, closeTo(0, 1e-6));
  });

  for (final (name, options) in [
    ('disabled fling', const MapGestureOptions(flingEnabled: false)),
    ('custom threshold', const MapGestureOptions(flingVelocityThreshold: 2000)),
  ]) {
    testWidgets('mouse drag respects $name', (tester) async {
      final bridge = _RecordingBridge();
      final host = _FakeHost(bridge: bridge, options: options);
      final coordinator = MapGestureCoordinator(
        vsync: const TestVSync(),
        host: host,
      );
      addTearDown(coordinator.dispose);
      await tester.pumpWidget(_gestureRegion(coordinator));

      await _dragAt1000PixelsPerSecond(tester, kind: PointerDeviceKind.mouse);

      expect(coordinator.isFlinging, isFalse);
      expect(host.endCalls, 1);
      bridge.moveCalls.clear();
      await tester.pump(const Duration(seconds: 1));
      expect(bridge.moveCalls, isEmpty);
    });
  }

  testWidgets('pinch release does not pan while another finger remains', (
    tester,
  ) async {
    final bridge = _RecordingBridge();
    final host = _FakeHost(bridge: bridge);
    final coordinator = MapGestureCoordinator(
      vsync: const TestVSync(),
      host: host,
    );
    addTearDown(coordinator.dispose);
    await tester.pumpWidget(_gestureRegion(coordinator));
    final first = await tester.startGesture(const Offset(200, 200), pointer: 1);
    final second = await tester.startGesture(
      const Offset(400, 200),
      pointer: 2,
    );
    for (var i = 1; i <= 4; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      await first.moveBy(
        const Offset(-15, 0),
        timeStamp: Duration(milliseconds: i * 20),
      );
      await second.moveBy(
        const Offset(15, 0),
        timeStamp: Duration(milliseconds: i * 20),
      );
      await tester.pump();
    }
    expect(bridge.moveCalls, isEmpty);
    expect(bridge.scaleCalls, isNotEmpty);

    await second.up(timeStamp: const Duration(milliseconds: 90));
    expect(coordinator.isFlinging, isFalse);
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    expect(bridge.moveCalls, isEmpty);
    await first.up(timeStamp: const Duration(milliseconds: 122));
    await tester.pumpAndSettle();
    expect(coordinator.isFlinging, isFalse);
    expect(bridge.moveCalls, isEmpty);
  });

  testWidgets('a one-finger pan can fling after a two-finger gesture', (
    tester,
  ) async {
    final bridge = _RecordingBridge();
    final coordinator = MapGestureCoordinator(
      vsync: const TestVSync(),
      host: _FakeHost(bridge: bridge),
    );
    addTearDown(coordinator.dispose);
    await tester.pumpWidget(_gestureRegion(coordinator));
    final first = await tester.startGesture(const Offset(200, 200), pointer: 1);
    final second = await tester.startGesture(
      const Offset(400, 200),
      pointer: 2,
    );
    await tester.pump(const Duration(milliseconds: 20));
    await second.moveBy(
      const Offset(30, 0),
      timeStamp: const Duration(milliseconds: 20),
    );
    await tester.pump();
    await second.up(timeStamp: const Duration(milliseconds: 30));
    expect(coordinator.isFlinging, isFalse);
    for (var i = 1; i <= 4; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      await first.moveBy(
        const Offset(-20, 0),
        timeStamp: Duration(milliseconds: 30 + i * 20),
      );
    }
    await first.up(timeStamp: const Duration(milliseconds: 120));
    expect(coordinator.isFlinging, isTrue);
    await tester.pumpAndSettle();
    expect(bridge.moveCalls, isNotEmpty);
  });

  testWidgets('coalesces wheel renders within one frame', (tester) async {
    final bridge = _RecordingBridge();
    final host = _FakeHost(bridge: bridge);
    final coordinator = MapGestureCoordinator(
      vsync: const TestVSync(),
      host: host,
    );
    addTearDown(coordinator.dispose);

    coordinator.onPointerSignal(
      const PointerScrollEvent(
        position: Offset(20, 30),
        scrollDelta: Offset(0, -1),
      ),
    );
    coordinator.onPointerSignal(
      const PointerScrollEvent(
        position: Offset(40, 50),
        scrollDelta: Offset(0, 1),
      ),
    );

    expect(bridge.scaleCalls, [
      (scale: 1.03, x: 20, y: 30),
      (scale: 0.97, x: 40, y: 50),
    ]);
    expect(host.beginCalls, 1);
    expect(host.scheduleRepaintCalls, 2);
    expect(host.renderCalls, 0);

    await tester.pump();

    expect(host.renderCalls, 1);
    expect(host.endCalls, 0);
    await tester.pump(const Duration(milliseconds: 150));
    expect(host.endCalls, 1);
    await tester.pump(const Duration(seconds: 1));
    expect(host.endCalls, 1);
  });

  testWidgets('drops scheduled wheel render when bridge becomes unavailable', (
    tester,
  ) async {
    final bridge = _RecordingBridge();
    final host = _FakeHost(bridge: bridge);
    final coordinator = MapGestureCoordinator(
      vsync: const TestVSync(),
      host: host,
    );
    addTearDown(coordinator.dispose);

    coordinator.onPointerSignal(
      const PointerScrollEvent(
        position: Offset(20, 30),
        scrollDelta: Offset(0, -1),
      ),
    );
    host.bridge = null;

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));

    expect(bridge.scaleCalls, hasLength(1));
    expect(host.renderCalls, 0);
  });

  testWidgets('suppresses touch scale while every input is disabled', (
    tester,
  ) async {
    final bridge = _RecordingBridge();
    final host = _FakeHost(
      bridge: bridge,
      settings: (
        scrollEnabled: false,
        zoomEnabled: false,
        rotateEnabled: false,
        tiltEnabled: false,
        doubleClickZoomEnabled: null,
      ),
    );
    final coordinator = MapGestureCoordinator(
      vsync: const TestVSync(),
      host: host,
    );
    addTearDown(coordinator.dispose);

    coordinator.onPointerDown(
      const PointerDownEvent(pointer: 1, position: Offset(10, 10)),
    );
    coordinator.onScaleStart(
      ScaleStartDetails(kind: PointerDeviceKind.touch, pointerCount: 1),
    );
    coordinator.onScaleUpdate(
      ScaleUpdateDetails(focalPointDelta: const Offset(8, 5), pointerCount: 1),
    );

    expect(coordinator.isScaleGestureActive, isFalse);
    expect(host.beginCalls, 0);
    expect(bridge.moveCalls, isEmpty);

    coordinator.onPointerEnd(
      const PointerUpEvent(pointer: 1, position: Offset(10, 10)),
    );
    host.settings = (
      scrollEnabled: true,
      zoomEnabled: false,
      rotateEnabled: false,
      tiltEnabled: false,
      doubleClickZoomEnabled: null,
    );
    coordinator.onScaleStart(
      ScaleStartDetails(kind: PointerDeviceKind.touch, pointerCount: 1),
    );
    coordinator.onScaleUpdate(
      ScaleUpdateDetails(
        focalPoint: const Offset(90, 120),
        localFocalPoint: const Offset(36, 42),
        focalPointDelta: const Offset(8, 5),
        pointerCount: 1,
      ),
    );

    expect(coordinator.isScaleGestureActive, isTrue);
    expect(host.beginCalls, 1);
    expect(bridge.moveCalls, [const Offset(8, 5)]);
    expect(bridge.dragPositions, [const Offset(36, 42)]);

    coordinator.onScaleEnd(ScaleEndDetails(pointerCount: 1));
    await tester.pump();
  });

  testWidgets('applies incremental trackpad pan zoom and rotation', (
    tester,
  ) async {
    final bridge = _RecordingBridge();
    final host = _FakeHost(bridge: bridge);
    final coordinator = MapGestureCoordinator(
      vsync: const TestVSync(),
      host: host,
    );
    addTearDown(coordinator.dispose);

    coordinator.onScaleStart(
      ScaleStartDetails(kind: PointerDeviceKind.trackpad, pointerCount: 2),
    );
    coordinator.onScaleUpdate(
      ScaleUpdateDetails(
        localFocalPoint: const Offset(20, 30),
        focalPointDelta: const Offset(4, -3),
        scale: 1.2,
        rotation: math.pi / 4,
        pointerCount: 2,
      ),
    );
    coordinator.onScaleUpdate(
      ScaleUpdateDetails(
        localFocalPoint: const Offset(25, 35),
        scale: 1.8,
        rotation: math.pi / 2,
        pointerCount: 2,
      ),
    );

    expect(host.beginCalls, 1);
    expect(bridge.moveCalls, [const Offset(4, -3)]);
    expect(bridge.scaleCalls, hasLength(2));
    expect(bridge.scaleCalls[0].scale, closeTo(1.2, 0.0001));
    expect(bridge.scaleCalls[1].scale, closeTo(1.5, 0.0001));
    expect(bridge.rotationCalls, hasLength(2));
    expect(bridge.rotationCalls[0], closeTo(-45, 0.0001));
    expect(bridge.rotationCalls[1], closeTo(-45, 0.0001));

    await tester.pump();
    coordinator.onScaleEnd(
      ScaleEndDetails(
        velocity: const Velocity(pixelsPerSecond: Offset(1000, 0)),
      ),
    );

    expect(coordinator.isFlinging, isFalse);
    expect(host.renderCalls, 2);
    expect(host.endCalls, 1);

    await tester.pump(const Duration(seconds: 2));

    expect(bridge.moveCalls, [const Offset(4, -3)]);
    expect(bridge.scaleCalls, hasLength(2));
    expect(host.endCalls, 1);
  });

  testWidgets('applies macOS three-finger trackpad tilt', (tester) async {
    final bridge = _RecordingBridge();
    final host = _FakeHost(bridge: bridge);
    final coordinator = MapGestureCoordinator(
      vsync: const TestVSync(),
      host: host,
    );
    addTearDown(coordinator.dispose);

    coordinator.onMacosTrackpadTiltStart();
    coordinator.onMacosTrackpadTiltUpdate(8);
    coordinator.onMacosTrackpadTiltUpdate(-4);

    expect(host.beginCalls, 1);
    expect(bridge.pitchCalls, [-4, 2]);

    await tester.pump();
    coordinator.onMacosTrackpadTiltEnd();

    expect(host.renderCalls, 2);
    expect(host.endCalls, 1);
  });

  testWidgets('applies Windows and Linux modifier mouse drags', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final bridge = _RecordingBridge();
    final host = _FakeHost(bridge: bridge);
    final coordinator = MapGestureCoordinator(
      vsync: const TestVSync(),
      host: host,
    );
    addTearDown(coordinator.dispose);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    coordinator.onPointerDown(
      const PointerDownEvent(
        pointer: 10,
        kind: PointerDeviceKind.mouse,
        buttons: kPrimaryMouseButton,
        position: Offset(20, 20),
      ),
    );
    coordinator.onPointerMove(
      const PointerMoveEvent(
        pointer: 10,
        kind: PointerDeviceKind.mouse,
        buttons: kPrimaryMouseButton,
        position: Offset(20, 28),
        delta: Offset(0, 8),
      ),
    );
    coordinator.onPointerEnd(
      const PointerUpEvent(
        pointer: 10,
        kind: PointerDeviceKind.mouse,
        position: Offset(20, 28),
      ),
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    coordinator.onPointerDown(
      const PointerDownEvent(
        pointer: 11,
        kind: PointerDeviceKind.mouse,
        buttons: kPrimaryMouseButton,
        position: Offset(20, 20),
      ),
    );
    coordinator.onPointerMove(
      const PointerMoveEvent(
        pointer: 11,
        kind: PointerDeviceKind.mouse,
        buttons: kPrimaryMouseButton,
        position: Offset(28, 20),
        delta: Offset(8, 0),
      ),
    );
    coordinator.onPointerEnd(
      const PointerUpEvent(
        pointer: 11,
        kind: PointerDeviceKind.mouse,
        position: Offset(28, 20),
      ),
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);

    expect(bridge.pitchCalls, [-4]);
    expect(bridge.rotationCalls, [4]);
    expect(bridge.moveCalls, isEmpty);
    expect(host.beginCalls, 2);
    expect(host.endCalls, 2);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('two-finger tap zooms once around the pointer center', (
    tester,
  ) async {
    final bridge = _RecordingBridge();
    final host = _FakeHost(bridge: bridge);
    final coordinator = MapGestureCoordinator(
      vsync: const TestVSync(),
      host: host,
    );
    addTearDown(coordinator.dispose);

    coordinator.onPointerDown(
      const PointerDownEvent(pointer: 1, position: Offset(100, 100)),
    );
    coordinator.onPointerDown(
      const PointerDownEvent(
        pointer: 2,
        position: Offset(200, 100),
        timeStamp: Duration(milliseconds: 40),
      ),
    );
    coordinator.onPointerEnd(
      const PointerUpEvent(
        pointer: 1,
        position: Offset(100, 100),
        timeStamp: Duration(milliseconds: 120),
      ),
    );
    coordinator.onPointerEnd(
      const PointerUpEvent(
        pointer: 2,
        position: Offset(200, 100),
        timeStamp: Duration(milliseconds: 140),
      ),
    );

    expect(bridge.animatedScaleCalls, [
      (amount: -1, focus: const Offset(150, 100)),
    ]);
    expect(host.beginCalls, 1);
    expect(host.scheduleRepaintCalls, 1);

    await tester.pump(host.options.doubleTapZoomDuration);

    expect(host.endCalls, 1);
    expect(host.renderCalls, 1);
  });

  testWidgets('quick zoom flushes on release and suppresses double tap', (
    tester,
  ) async {
    final bridge = _RecordingBridge();
    final host = _FakeHost(bridge: bridge);
    final coordinator = MapGestureCoordinator(
      vsync: const TestVSync(),
      host: host,
    );
    addTearDown(coordinator.dispose);

    coordinator.onPointerDown(
      const PointerDownEvent(pointer: 1, position: Offset(80, 90)),
    );
    coordinator.onPointerEnd(
      const PointerUpEvent(
        pointer: 1,
        position: Offset(80, 90),
        timeStamp: Duration(milliseconds: 40),
      ),
    );
    coordinator.onPointerDown(
      const PointerDownEvent(
        pointer: 2,
        position: Offset(80, 90),
        timeStamp: Duration(milliseconds: 120),
      ),
    );
    coordinator.onScaleStart(
      ScaleStartDetails(kind: PointerDeviceKind.touch, pointerCount: 1),
    );
    coordinator.onScaleUpdate(
      ScaleUpdateDetails(focalPointDelta: const Offset(0, 6), pointerCount: 1),
    );
    coordinator.onPointerMove(
      const PointerMoveEvent(pointer: 2, position: Offset(80, 96)),
    );
    coordinator.onPointerMove(
      const PointerMoveEvent(pointer: 2, position: Offset(80, 105)),
    );

    expect(bridge.scaleCalls, isEmpty);
    expect(bridge.moveCalls, isEmpty);

    coordinator.onPointerEnd(
      const PointerUpEvent(pointer: 2, position: Offset(80, 105)),
    );
    coordinator.onDoubleTap();

    expect(bridge.scaleCalls, hasLength(1));
    expect(bridge.scaleCalls.single.scale, closeTo(math.exp(0.15), 0.0001));
    expect(bridge.scaleCalls.single.x, 80);
    expect(bridge.scaleCalls.single.y, 90);
    expect(bridge.animatedScaleCalls, isEmpty);
    expect(host.beginCalls, 1);
    expect(host.endCalls, 1);

    await tester.pump();

    expect(bridge.scaleCalls, hasLength(1));
  });

  testWidgets('dispose cancels pending tap zoom completion', (tester) async {
    final bridge = _RecordingBridge();
    final host = _FakeHost(bridge: bridge);
    final coordinator = MapGestureCoordinator(
      vsync: const TestVSync(),
      host: host,
    );

    coordinator.onDoubleTapDown(
      TapDownDetails(localPosition: const Offset(80, 90)),
    );
    coordinator.onDoubleTap();

    expect(bridge.animatedScaleCalls, hasLength(1));
    expect(host.beginCalls, 1);
    expect(host.scheduleRepaintCalls, 1);

    coordinator.dispose();
    await tester.pump(const Duration(seconds: 1));

    expect(host.renderCalls, 0);
    expect(host.endCalls, 0);
  });
}
