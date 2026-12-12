import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_flutter_gpu/maplibre_flutter_gpu.dart';

import 'support/controller_fixtures.dart';

void main() {
  const points = {
    'type': 'FeatureCollection',
    'features': [
      {
        'type': 'Feature',
        'properties': {'mag': 4.2},
        'geometry': {
          'type': 'Point',
          'coordinates': [139.7, 35.6],
        },
      },
    ],
  };

  test('GeoJSON source properties omit null options', () {
    expect(const GeojsonSourceProperties().toJson(), {
      'type': 'geojson',
      'data': {'type': 'FeatureCollection', 'features': <Object>[]},
    });
    expect(
      const GeojsonSourceProperties(
        data: 'https://example.com/points.geojson',
        maxzoom: 16,
        attribution: 'Sample',
        buffer: 64,
        tolerance: 0.5,
        cluster: true,
        clusterRadius: 40,
        clusterMaxZoom: 12,
        clusterMinPoints: 3,
        clusterProperties: {
          'maxMag': [
            'max',
            ['get', 'mag'],
          ],
        },
        lineMetrics: false,
      ).toJson(),
      {
        'type': 'geojson',
        'data': 'https://example.com/points.geojson',
        'maxzoom': 16,
        'attribution': 'Sample',
        'buffer': 64,
        'tolerance': 0.5,
        'cluster': true,
        'clusterRadius': 40,
        'clusterMaxZoom': 12,
        'clusterMinPoints': 3,
        'clusterProperties': {
          'maxMag': [
            'max',
            ['get', 'mag'],
          ],
        },
        'lineMetrics': false,
      },
    );
  });

  test('clusterMaxZoom is independent of the source maxzoom', () {
    expect(
      const GeojsonSourceProperties(cluster: true, maxzoom: 2).toJson(),
      isNot(contains('clusterMaxZoom')),
    );
    expect(
      const GeojsonSourceProperties(
        cluster: true,
        maxzoom: 2,
        clusterMaxZoom: 0,
      ).toJson(),
      containsPair('clusterMaxZoom', 0),
    );
    expect(
      const GeojsonSourceProperties(
        cluster: true,
        maxzoom: 2,
        clusterMaxZoom: 5,
      ).toJson(),
      containsPair('clusterMaxZoom', 5),
    );
    expect(
      const GeojsonSourceProperties(cluster: true).toJson(),
      isNot(contains('clusterMaxZoom')),
    );
    expect(
      const GeojsonSourceProperties(maxzoom: 2).toJson(),
      isNot(contains('clusterMaxZoom')),
    );
  });

  test('addSource parses inline GeoJSON off the calling thread', () async {
    final bridge = _SourceBridge();
    final events = <String>[];
    bridge.events = events;
    final controller = MapLibreMapController.bind(
      bridge,
      beforeStyleMutation: () async => events.add('before'),
      onStyleMutationRequested: () => events.add('after'),
    );
    addTearDown(controller.dispose);

    final added = controller.addSource(
      'quakes',
      const GeojsonSourceProperties(
        data: points,
        cluster: true,
        clusterRadius: 50,
      ),
    );
    await pumpEventQueue();
    expect(bridge.sources['quakes'], {
      'type': 'geojson',
      'data': {'type': 'FeatureCollection', 'features': <Object>[]},
      'cluster': true,
      'clusterRadius': 50,
    });
    expect(bridge.pendingData.keys, ['quakes']);
    expect(jsonDecode(bridge.pendingData['quakes']!), points);

    var completed = false;
    unawaited(added.then((_) => completed = true));
    await pumpEventQueue();
    expect(completed, isFalse);

    bridge.completeData('quakes', applied: true);
    await added;
    expect(events, [
      'before',
      'addSource',
      'after',
      'before',
      'setGeoJson',
      'after',
    ]);
  });

  test('URL and empty GeoJSON data are added in one native call', () async {
    final bridge = _SourceBridge();
    final controller = MapLibreMapController.bind(bridge);
    addTearDown(controller.dispose);

    await controller.addSource(
      'remote',
      const GeojsonSourceProperties(data: 'https://example.com/a.geojson'),
    );
    await controller.addSource('empty', const GeojsonSourceProperties());

    expect(bridge.sources['remote']!['data'], 'https://example.com/a.geojson');
    expect(bridge.sources['empty']!['data'], {
      'type': 'FeatureCollection',
      'features': <Object>[],
    });
    expect(bridge.pendingData, isEmpty);
  });

  test('a superseded GeoJSON update completes without repainting', () async {
    final bridge = _SourceBridge();
    var repaints = 0;
    final controller = MapLibreMapController.bind(
      bridge,
      onStyleMutationRequested: () => repaints++,
    );
    addTearDown(controller.dispose);

    final update = controller.setGeoJsonSource('quakes', points);
    await pumpEventQueue();
    bridge.completeData('quakes', applied: false);
    await update;
    expect(repaints, 0);

    final applied = controller.setGeoJsonSource('quakes', points);
    await pumpEventQueue();
    bridge.completeData('quakes', applied: true);
    await applied;
    expect(repaints, 1);
  });

  test('UTF-8 updates send only the view and repaint after applying', () async {
    final bridge = _SourceBridge();
    var repaints = 0;
    final controller = MapLibreMapController.bind(
      bridge,
      onStyleMutationRequested: () => repaints++,
    );
    addTearDown(controller.dispose);
    final payload = jsonEncode(points);
    final bytes = utf8.encode('!$payload!');
    final view = Uint8List.sublistView(bytes, 1, bytes.length - 1);
    for (final applied in [false, true]) {
      final update = controller.setGeoJsonSourceBytes('quakes', view);
      await pumpEventQueue();
      expect(bridge.pendingData['quakes'], payload);
      expect(repaints, 0);
      bridge.completeData('quakes', applied: applied);
      await update;
    }
    expect(repaints, 1);
  });

  test('invalid GeoJSON data surfaces as an ArgumentError', () async {
    final bridge = _SourceBridge();
    final controller = MapLibreMapController.bind(bridge);
    addTearDown(controller.dispose);

    final update = controller.setGeoJsonSource('quakes', const {
      'type': 'Nope',
    });
    await pumpEventQueue();
    bridge.rejectData('quakes');

    await expectLater(update, throwsArgumentError);
  });

  test(
    'addGeoJsonSource adds a GeoJSON source and removeSource reaches native',
    () async {
      final bridge = _SourceBridge();
      final controller = MapLibreMapController.bind(bridge);
      addTearDown(controller.dispose);

      final added = controller.addGeoJsonSource('stations', points);
      await pumpEventQueue();
      bridge.completeData('stations', applied: true);
      await added;
      expect(bridge.sources['stations']!['type'], 'geojson');

      await controller.removeSource('stations');
      expect(bridge.sources, isEmpty);
    },
  );

  test('circle and symbol layers split layout from paint', () async {
    final bridge = _SourceBridge();
    final controller = MapLibreMapController.bind(bridge);
    addTearDown(controller.dispose);

    await controller.addCircleLayer(
      'quakes',
      'clusters',
      const CircleLayerProperties(
        circleColor: '#51bbd6',
        circleRadius: [
          'step',
          ['get', 'point_count'],
          20,
          100,
          30,
        ],
        circleSortKey: ['get', 'point_count'],
        visibility: 'visible',
      ),
      filter: const ['has', 'point_count'],
      belowLayerId: 'labels',
    );
    expect(bridge.layers.last, {
      'id': 'clusters',
      'type': 'circle',
      'source': 'quakes',
      'filter': ['has', 'point_count'],
      'layout': {
        'circle-sort-key': ['get', 'point_count'],
        'visibility': 'visible',
      },
      'paint': {
        'circle-color': '#51bbd6',
        'circle-radius': [
          'step',
          ['get', 'point_count'],
          20,
          100,
          30,
        ],
      },
    });
    expect(bridge.belowLayerId, 'labels');

    await controller.addSymbolLayer(
      'quakes',
      'cluster-count',
      const SymbolLayerProperties(
        textField: ['get', 'point_count_abbreviated'],
        textFont: ['Noto Sans Regular'],
        textSize: 12,
        textAllowOverlap: true,
        textColor: '#ffffff',
        textHaloWidth: 1,
      ),
      filter: const ['has', 'point_count'],
    );
    expect(bridge.layers.last, {
      'id': 'cluster-count',
      'type': 'symbol',
      'source': 'quakes',
      'filter': ['has', 'point_count'],
      'layout': {
        'text-field': ['get', 'point_count_abbreviated'],
        'text-font': ['Noto Sans Regular'],
        'text-size': 12,
        'text-allow-overlap': true,
      },
      'paint': {'text-color': '#ffffff', 'text-halo-width': 1},
    });
  });

  test('circle and symbol properties round trip through JSON', () {
    const circle = CircleLayerProperties(
      circleRadius: 4,
      circleStrokeWidth: 1,
      circleSortKey: 2,
    );
    expect(CircleLayerProperties.fromJson(circle.toJson()).toJson(), {
      'circle-radius': 4,
      'circle-stroke-width': 1,
      'circle-sort-key': 2,
    });
    expect(
      circle
          .copyWith(const CircleLayerProperties(circleRadius: 8))
          .toJson()['circle-radius'],
      8,
    );
    expect(
      const CircleLayerProperties().toJson(skipNulls: false),
      hasLength(13),
    );

    const symbol = SymbolLayerProperties(
      iconImage: 'pin',
      textField: 'Tokyo',
      textOpacity: 0.5,
    );
    expect(SymbolLayerProperties.fromJson(symbol.toJson()).toJson(), {
      'icon-image': 'pin',
      'text-field': 'Tokyo',
      'text-opacity': 0.5,
    });
    expect(
      const SymbolLayerProperties().toJson(skipNulls: false),
      hasLength(57),
    );
  });

  test('feature queries pass logical pixels, layers, and filters', () async {
    final bridge = _SourceBridge();
    final controller = MapLibreMapController.bind(bridge);
    addTearDown(controller.dispose);

    final features = await controller.queryRenderedFeatures(
      const math.Point(10, 20),
      ['clusters'],
      ['has', 'point_count'],
    );
    expect(bridge.renderedQuery, (
      10.0,
      20.0,
      10.0,
      20.0,
      '["clusters"]',
      '["has","point_count"]',
    ));
    expect(features.single['properties'], {'cluster_id': 7, 'point_count': 3});

    await controller.queryRenderedFeaturesInRect(
      const Rect.fromLTRB(1, 2, 30, 40),
      const [],
      '["==",["get","kind"],"a"]',
    );
    expect(bridge.renderedQuery, (
      1.0,
      2.0,
      30.0,
      40.0,
      null,
      '["==",["get","kind"],"a"]',
    ));

    await controller.querySourceFeatures('composite', 'water');
    expect(bridge.sourceQuery, ('composite', '["water"]', null));
    await controller.querySourceFeatures('quakes', null, ['has', 'mag']);
    expect(bridge.sourceQuery, ('quakes', null, '["has","mag"]'));
  });

  test('cluster helpers decode native results', () async {
    final bridge = _SourceBridge();
    final controller = MapLibreMapController.bind(bridge);
    addTearDown(controller.dispose);

    expect(await controller.getClusterExpansionZoom('quakes', 7), 9);
    expect(bridge.clusterQuery, ('quakes', 7, 0, 0, 0));
    expect(await controller.getClusterChildren('quakes', 7), hasLength(1));
    expect(bridge.clusterQuery, ('quakes', 7, 1, 0, 0));
    expect(
      await controller.getClusterLeaves('quakes', 7, limit: 25, offset: 50),
      hasLength(1),
    );
    expect(bridge.clusterQuery, ('quakes', 7, 2, 25, 50));
    await expectLater(
      controller.getClusterLeaves('quakes', 7, limit: -1),
      throwsRangeError,
    );
  });
}

const _cluster = {
  'type': 'Feature',
  'id': 7,
  'geometry': {
    'type': 'Point',
    'coordinates': [139.7, 35.6],
  },
  'properties': {'cluster_id': 7, 'point_count': 3},
};

class _SourceBridge extends FakeControllerBridge {
  final sources = <String, Map<String, dynamic>>{};
  final layers = <Map<String, dynamic>>[];
  final pendingData = <String, String>{};
  final _completers = <String, Completer<bool>>{};
  String? belowLayerId;
  List<String>? events;
  (double, double, double, double, String?, String?)? renderedQuery;
  (String, String?, String?)? sourceQuery;
  (String, int, int, int, int)? clusterQuery;

  void completeData(String sourceId, {required bool applied}) {
    pendingData.remove(sourceId);
    _completers.remove(sourceId)!.complete(applied);
  }

  void rejectData(String sourceId) {
    pendingData.remove(sourceId);
    _completers.remove(sourceId)!.completeError(ArgumentError('invalid'));
  }

  @override
  void addStyleSourceJson(String sourceId, String sourceJson) {
    events?.add('addSource');
    sources[sourceId] = jsonDecode(sourceJson) as Map<String, dynamic>;
  }

  @override
  void removeStyleSource(String sourceId) => sources.remove(sourceId);

  @override
  Future<bool> setGeoJsonSourceBytes(String sourceId, Uint8List geojson) =>
      setGeoJsonSourceJson(sourceId, utf8.decode(geojson));

  @override
  Future<bool> setGeoJsonSourceJson(String sourceId, String geojson) {
    events?.add('setGeoJson');
    pendingData[sourceId] = geojson;

    return (_completers[sourceId] = Completer<bool>()).future;
  }

  @override
  void addStyleLayerJson(String layerJson, {String? belowLayerId}) {
    layers.add(jsonDecode(layerJson) as Map<String, dynamic>);
    this.belowLayerId = belowLayerId;
  }

  @override
  String queryRenderedFeaturesJson(
    double left,
    double top,
    double right,
    double bottom, {
    String? layerIdsJson,
    String? filterJson,
  }) {
    renderedQuery = (left, top, right, bottom, layerIdsJson, filterJson);

    return jsonEncode({
      'type': 'FeatureCollection',
      'features': [_cluster],
    });
  }

  @override
  String querySourceFeaturesJson(
    String sourceId, {
    String? sourceLayersJson,
    String? filterJson,
  }) {
    sourceQuery = (sourceId, sourceLayersJson, filterJson);

    return '{"type":"FeatureCollection","features":[]}';
  }

  @override
  String queryClusterJson(
    String sourceId,
    int clusterId,
    int query, {
    int limit = 0,
    int offset = 0,
  }) {
    clusterQuery = (sourceId, clusterId, query, limit, offset);

    return query == 0
        ? '9'
        : jsonEncode({
            'type': 'FeatureCollection',
            'features': [_cluster],
          });
  }
}
