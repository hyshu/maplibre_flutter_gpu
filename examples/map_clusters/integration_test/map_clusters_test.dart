import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:maplibre_flutter_gpu/maplibre_flutter_gpu.dart';
import 'package:maplibre_flutter_map_clusters_example/cluster_bubble.dart';
import 'package:maplibre_flutter_map_clusters_example/cluster_controls.dart';
import 'package:maplibre_flutter_map_clusters_example/cluster_style.dart';
import 'package:maplibre_flutter_map_clusters_example/main.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a pitched map draws both halves of a cluster above a fill', (
    tester,
  ) async {
    const size = Size(480, 360);
    tester.view.physicalSize = size * tester.view.devicePixelRatio;
    addTearDown(tester.view.resetPhysicalSize);
    final key = GlobalKey();
    MapLibreMapController? controller;
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          key: key,
          child: MapLibreMap(
            styleString: _pitchedCircleStyle,
            initialCameraPosition: const CameraPosition(
              target: LatLng(37.60, -118.84),
              zoom: 11,
              tilt: 55,
            ),
            onMapCreated: (map) => controller = map,
          ),
        ),
      ),
    );
    await _waitFor(tester, binding, () async {
      final clusters = await controller?.queryRenderedFeaturesInRect(
        Offset.zero & size,
        ['cluster'],
      );

      return clusters?.isNotEmpty ?? false;
    });
    await _wait(tester, binding, () => controller!.isMapIdle);
    await tester.pump();
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await _readback(tester, boundary.toImage());
    try {
      final pixels = (await _readback(
        tester,
        image.toByteData(format: ui.ImageByteFormat.rawRgba),
      ))!;
      for (final dy in [-12, 12]) {
        final offset =
            ((image.height ~/ 2 + dy) * image.width + image.width ~/ 2) * 4;
        expect(
          pixels.getUint8(offset + 2) - pixels.getUint8(offset),
          greaterThan(80),
          reason: 'The cluster fill should cover the pixel at center Y $dy.',
        );
      }
    } finally {
      image.dispose();
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('clusters render, expand on tap, and follow the controls', (
    tester,
  ) async {
    tester.view.physicalSize =
        const Size(390, 844) * tester.view.devicePixelRatio;
    addTearDown(tester.view.resetPhysicalSize);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(key: key, child: const MapClustersApp()),
    );
    final page = tester.state<MapClustersPageState>(
      find.byType(MapClustersPage),
    );
    await _wait(tester, binding, () => page.installed);
    final controller = page.controller!;
    final map = find.byType(MapLibreMap);
    final mapRect = tester.getRect(map);
    final viewport = Offset.zero & mapRect.size;

    Future<List<Map<String, dynamic>>> clusters() =>
        controller.queryRenderedFeaturesInRect(viewport, [clusterLayerId]);
    Future<int> renderedPoints() async {
      var total = 0;
      for (final cluster in await clusters()) {
        total += cluster['properties']['point_count'] as int;
      }
      final points = await controller.queryRenderedFeaturesInRect(viewport, [
        pointLayerId,
      ]);

      return total + points.length;
    }

    ClusterControls controls() =>
        tester.widget<ClusterControls>(find.byType(ClusterControls));
    bool controlsReady() => controls().enabled;
    Future<void> setWidgetMarkers(bool enabled) async {
      await _wait(tester, binding, controlsReady);
      await tester.tap(find.text('Flutter cluster markers'));
      await tester.pump();
      expect(controls().settings.widgetMarkers, enabled);
      await _wait(tester, binding, controlsReady);
    }

    await _waitFor(tester, binding, () async => (await clusters()).isNotEmpty);
    await _wait(tester, binding, () => controller.isMapIdle);
    await _pumpFor(tester, binding, const Duration(seconds: 1));
    await _capture(tester, key, 'clusters');
    final initial = await clusters();
    final initialPoints = await renderedPoints();
    expect(initialPoints, greaterThan(500));
    debugPrint(
      'clusters=${initial.length} points=$initialPoints '
      'labels=${controller.getPlacedLabels().where((l) => l.layer == clusterCountLayerId).length}',
    );

    final countLabels = controller
        .getPlacedLabels()
        .where((label) => label.layer == clusterCountLayerId)
        .toList();
    expect(countLabels, isNotEmpty);
    expect(countLabels.every((label) => label.featureId is int), isTrue);
    final clusterIds = {
      for (final cluster in initial) cluster['properties']['cluster_id'],
    };
    expect(
      countLabels.where((label) => clusterIds.contains(label.featureId)),
      isNotEmpty,
    );

    // Tap the largest cluster and expect the camera to reach its expansion zoom.
    initial.sort(
      (a, b) => (b['properties']['point_count'] as int).compareTo(
        a['properties']['point_count'] as int,
      ),
    );
    final largest = initial.first;
    final coordinates = largest['geometry']['coordinates'] as List;
    final center = LatLng(
      (coordinates[1] as num).toDouble(),
      (coordinates[0] as num).toDouble(),
    );
    final expansion = await controller.getClusterExpansionZoom(
      earthquakeSourceId,
      largest['properties']['cluster_id'] as int,
    );
    expect(expansion, greaterThan(3));
    final leaves = await controller.getClusterLeaves(
      earthquakeSourceId,
      largest['properties']['cluster_id'] as int,
      limit: 5,
    );
    expect(leaves, hasLength(5));
    expect(leaves.first['properties'], contains('mag'));
    await tester.tapAt(mapRect.topLeft + controller.toScreenOffset(center));
    await _waitFor(
      tester,
      binding,
      () async =>
          ((await controller.queryCameraPosition())?.zoom ?? 0) >
          expansion - 0.05,
    );
    await _pumpFor(tester, binding, const Duration(seconds: 2));
    await _capture(tester, key, 'expanded');

    await tester.tap(find.byTooltip('Reset view'));
    await _pumpFor(tester, binding, const Duration(seconds: 2));

    // A higher minimum magnitude replaces the GeoJSON data.
    await tester.tap(find.byTooltip('Cluster controls'));
    await tester.pump();
    final magnitude = find.byKey(const ValueKey('Minimum magnitude'));
    await tester.drag(magnitude, const Offset(120, 0));
    await _waitFor(
      tester,
      binding,
      () async => await renderedPoints() < initialPoints ~/ 2,
    );
    expect(find.textContaining('Could not'), findsNothing);

    // Widget markers replace the circle layer with tappable bubbles.
    await setWidgetMarkers(true);
    await _wait(
      tester,
      binding,
      () => find.byType(ClusterBubble).evaluate().isNotEmpty,
    );
    expect(await clusters(), isEmpty);
    await tester.tap(find.byTooltip('Close cluster controls'));
    await _pumpFor(tester, binding, const Duration(seconds: 2));
    await _capture(tester, key, 'widgets');
    final zoomBefore = (await controller.queryCameraPosition())!.zoom;
    await tester.tap(find.byType(ClusterBubble).first);
    await _waitFor(
      tester,
      binding,
      () async => (await controller.queryCameraPosition())!.zoom > zoomBefore,
    );

    // A new radius recreates the source with the same layers.
    await tester.tap(find.byTooltip('Reset view'));
    await _pumpFor(tester, binding, const Duration(seconds: 2));
    await tester.tap(find.byTooltip('Cluster controls'));
    await tester.pump();
    await setWidgetMarkers(false);
    await _waitFor(tester, binding, () async => (await clusters()).isNotEmpty);
    await tester.drag(magnitude, const Offset(-300, 0));
    await _waitFor(
      tester,
      binding,
      () async => await renderedPoints() == initialPoints,
    );
    final before = (await clusters()).length;
    await _wait(tester, binding, controlsReady);
    await tester.drag(
      find.byKey(const ValueKey('Cluster radius')),
      const Offset(150, 0),
    );
    await _waitFor(tester, binding, () async {
      final after = await clusters();

      return after.isNotEmpty && after.length < before;
    });
    expect(
      await controller.getLayerIds(),
      containsAllInOrder(earthquakeLayerIds),
    );
    expect(find.textContaining('Could not'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

Future<void> _wait(
  WidgetTester tester,
  IntegrationTestWidgetsFlutterBinding binding,
  bool Function() ready,
) => _waitFor(tester, binding, () async => ready());

Future<void> _waitFor(
  WidgetTester tester,
  IntegrationTestWidgetsFlutterBinding binding,
  Future<bool> Function() ready,
) async {
  final deadline = DateTime.now().add(const Duration(seconds: 60));
  while (!await ready()) {
    if (DateTime.now().isAfter(deadline)) fail('The map did not settle.');
    await _pumpFor(tester, binding, const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
  }
}

Future<void> _pumpFor(
  WidgetTester tester,
  IntegrationTestWidgetsFlutterBinding binding,
  Duration duration,
) async {
  // A hidden test window would otherwise pause map rendering.
  binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  final deadline = DateTime.now().add(duration);
  while (DateTime.now().isBefore(deadline)) {
    await tester.pump();
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

Future<void> _capture(WidgetTester tester, GlobalKey key, String name) async {
  if (!const bool.fromEnvironment('SAVE_SCREENSHOTS')) return;
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await _readback(tester, boundary.toImage());
  try {
    final png = await _readback(
      tester,
      image.toByteData(format: ui.ImageByteFormat.png),
    );
    final file = File('${Directory.systemTemp.path}/map-clusters-$name.png');
    await file.writeAsBytes(png!.buffer.asUint8List());
    debugPrint('Screenshot saved to ${file.path}');
  } finally {
    image.dispose();
  }
}

/// Pumps frames until `future` completes, since raster readback needs them.
Future<T> _readback<T>(WidgetTester tester, Future<T> future) async {
  var completed = false;
  final observed = future
      .timeout(const Duration(seconds: 10))
      .whenComplete(() => completed = true);
  while (!completed) {
    await tester.pump();
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }

  return observed;
}

const _pitchedCircleStyle = '''
{
  "version": 8,
  "sources": {
    "ground": {"type": "geojson", "data": {"type": "Polygon", "coordinates": [
      [[-119,37.4],[-118.6,37.4],[-118.6,37.8],[-119,37.8],[-119,37.4]]
    ]}},
    "points": {"type": "geojson", "cluster": true, "data": {
      "type": "FeatureCollection", "features": [
        {"type":"Feature","properties":{},"geometry":{"type":"Point","coordinates":[-118.8401,37.60]}},
        {"type":"Feature","properties":{},"geometry":{"type":"Point","coordinates":[-118.8399,37.60]}}
      ]
    }}
  },
  "layers": [
    {"id":"ground","type":"fill","source":"ground","paint":{"fill-color":"#bbbbbb","fill-antialias":false}},
    {"id":"cluster","type":"circle","source":"points","filter":["has","point_count"],
     "paint":{"circle-color":"#17679a","circle-radius":26}}
  ]
}
''';
