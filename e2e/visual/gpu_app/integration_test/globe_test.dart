import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:maplibre_flutter_gpu/maplibre_flutter_gpu.dart' as gpu;

const _size = 512.0;
const _pixelRatio = int.fromEnvironment('GLOBE_DPR', defaultValue: 1) * 1.0;
const _pixels = _size * _pixelRatio;
const _globe = '''
{
  "version": 8,
  "projection": {"type": "globe"},
  "sources": {},
  "layers": [
    {"id": "ocean", "type": "background", "paint": {"background-color": "#196594"}}
  ]
}
''';

gpu.CameraPosition _cameraFor(String style) {
  final json = jsonDecode(style) as Map<String, dynamic>;
  final center = json['center'] as List<dynamic>? ?? [0, 0];

  return gpu.CameraPosition(
    target: gpu.LatLng(
      (center[1] as num).toDouble(),
      (center[0] as num).toDouble(),
    ),
    zoom: (json['zoom'] as num? ?? 0).toDouble(),
    bearing: (json['bearing'] as num? ?? 0).toDouble(),
    tilt: (json['pitch'] as num? ?? 0).toDouble(),
  );
}

class _Fixture {
  final key = GlobalKey();
  late gpu.MapLibreMapController controller;
  var _idle = false;
  var _loaded = false;

  Future<void> mount(WidgetTester tester, String style) async {
    final camera = _cameraFor(style);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(
            size: Size.square(_size),
            devicePixelRatio: _pixelRatio,
          ),
          child: Center(
            child: SizedBox.square(
              dimension: _size,
              child: RepaintBoundary(
                key: key,
                child: gpu.MapLibreMap(
                  styleString: style,
                  initialCameraPosition: camera,
                  trackCameraPosition: true,
                  minMaxTiltPreference: const gpu.MinMaxTiltPreference(0, 85),
                  compassEnabled: false,
                  logoEnabled: false,
                  attributionButtonEnabled: false,
                  scaleControlEnabled: false,
                  onMapCreated: (value) => controller = value,
                  onStyleLoadedCallback: () async {
                    await controller.moveCamera(
                      gpu.CameraUpdate.newCameraPosition(camera),
                    );
                    _loaded = true;
                  },
                  onMapIdle: () => _idle = true,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await settle(tester);
    expect(controller.frameState!.logicalSize, const Size.square(_size));
    expect(controller.frameState!.physicalSize, const Size.square(_pixels));
    expect(controller.frameState!.devicePixelRatio, _pixelRatio);
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 200 && !(_idle && _loaded); i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(_loaded, isTrue, reason: 'The style did not finish loading');
    expect(_idle, isTrue, reason: 'The map did not become idle');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
  }

  Future<void> setStyle(WidgetTester tester, String style) async {
    _loaded = _idle = false;
    await controller.setStyle(style);
    await settle(tester);
  }

  Future<void> project(
    WidgetTester tester,
    gpu.MapProjection projection,
  ) async {
    _idle = false;
    await controller.setProjection(projection);
    await settle(tester);
  }

  Future<void> zoom(WidgetTester tester, double level) async {
    _idle = false;
    await controller.moveCamera(gpu.CameraUpdate.zoomTo(level));
    await settle(tester);
  }

  Future<ui.Image> capture() {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;

    return boundary.toImage(pixelRatio: _pixelRatio);
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('globe projection, gesture anchors and style changes', (
    tester,
  ) async {
    final fixture = _Fixture();
    try {
      await fixture.mount(tester, _globe);
      final map = fixture.controller;
      const origin = gpu.LatLng(0, 0);
      const farSide = gpu.LatLng(0, 180);
      expect(map.isGlobeRendering, isTrue);
      expect(map.frameState!.isGlobeRendering, isTrue);
      expect(map.frameState!.mapTransform, isNull);
      expect(map.isCoordinateOccluded(origin), isFalse);
      expect(map.isCoordinateOccluded(farSide), isTrue);
      expect(map.toScreenOffsets(farSide), isEmpty);
      expect(map.toScreenOffsets(farSide, includeOccluded: true), [
        map.toScreenOffset(farSide),
      ]);
      expect(map.toScreenOffsets(origin), hasLength(1));
      expect(
        (map.toScreenOffset(origin) - const Offset(256, 256)).distance,
        lessThan(0.1),
      );
      const sample = gpu.LatLng(21, -35);
      final roundTrip = map.toLatLngOffset(map.toScreenOffset(sample));
      expect(roundTrip.latitude, closeTo(sample.latitude, 0.001));
      expect(roundTrip.longitude, closeTo(sample.longitude, 0.001));
      final bounds = await map.getVisibleRegion();
      expect(bounds.contains(origin), isTrue);

      Future<void> checkSurface({required bool spherical}) async {
        final image = await fixture.capture();
        try {
          final pixels = (await image.toByteData())!;
          expect(pixels.getUint8(3), spherical ? 0 : 255);
          final center = (image.height ~/ 2) * image.width + image.width ~/ 2;
          expect(pixels.getUint8(4 * center + 3), 255);
        } finally {
          image.dispose();
        }
      }

      await checkSurface(spherical: true);
      await fixture.project(tester, gpu.MapProjection.mercator);
      await checkSurface(spherical: false);
      await fixture.project(tester, gpu.MapProjection.globe);
      await checkSurface(spherical: true);

      final center = tester.getCenter(find.byKey(fixture.key));
      final pointer = await tester.startGesture(center);
      for (var i = 0; i < 8; i++) {
        await pointer.moveBy(const Offset(6, 0));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pump(const Duration(milliseconds: 250));
      await pointer.up();
      await tester.pump(const Duration(milliseconds: 250));
      expect(map.toScreenOffset(origin).dx, greaterThan(265));
      await fixture.zoom(tester, 11.5);
      expect(map.isGlobeRendering, isTrue);
      await fixture.zoom(tester, 16);
      expect(map.isGlobeRendering, isFalse);
      expect(map.frameState!.mapTransform, isNotNull);
      expect(map.isCoordinateOccluded(farSide), isFalse);
      final changes = <bool>[];
      map.addListener(() => changes.add(map.frameState!.isGlobeRendering));
      await fixture.project(tester, gpu.MapProjection.verticalPerspective);
      expect(map.isGlobeRendering, isTrue);
      expect(changes.last, isTrue);
      await fixture.project(tester, gpu.MapProjection.mercator);
      expect(map.isGlobeRendering, isFalse);
      expect(changes.last, isFalse);
      await fixture.project(tester, gpu.MapProjection.globe);
      expect(map.isGlobeRendering, isFalse);
      await fixture.zoom(tester, 1);
      expect(map.isGlobeRendering, isTrue);
      await fixture.setStyle(tester, _globe.replaceFirst('globe', 'mercator'));
      expect(map.isGlobeRendering, isFalse);
      await fixture.setStyle(tester, _globe);
      expect(map.isGlobeRendering, isTrue);
    } finally {
      await fixture.unmount(tester);
    }
  });

  const root = String.fromEnvironment('GLOBE_OUTPUT');
  if (root.isEmpty) return;
  final files =
      Directory('$root/scenes')
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.json'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  if (files.isEmpty) throw StateError('No globe scenes found in $root/scenes');
  for (final file in files) {
    final name = file.uri.pathSegments.last.replaceFirst(
      RegExp(r'\.json$'),
      '',
    );
    testWidgets('globe $name', (tester) async {
      final fixture = _Fixture();
      try {
        final style = file.readAsStringSync();
        await fixture.mount(tester, style);
        final image = await fixture.capture();
        try {
          expect(image.width, _pixels);
          expect(image.height, _pixels);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File('$root/gpu/$name.png')
              .writeAsBytes(bytes!.buffer.asUint8List());
        } finally {
          image.dispose();
        }
        final map = fixture.controller;
        final actual = (await map.queryCameraPosition())!;
        final expected = _cameraFor(style);
        double angularDistance(double a, double b) =>
            ((a - b + 180) % 360 - 180).abs();
        expect(
          actual.target.latitude,
          closeTo(expected.target.latitude, 0.001),
        );
        expect(
          angularDistance(actual.target.longitude, expected.target.longitude),
          lessThan(0.001),
        );
        expect(actual.zoom, closeTo(expected.zoom, 0.001));
        expect(actual.tilt, closeTo(expected.tilt, 0.001));
        expect(
          angularDistance(actual.bearing, expected.bearing),
          lessThan(0.001),
        );
        debugPrint(
          'GLOBE $name camera=$actual labels=${map.getPlacedLabels().length}',
        );
      } finally {
        await fixture.unmount(tester);
      }
    });
  }
}
