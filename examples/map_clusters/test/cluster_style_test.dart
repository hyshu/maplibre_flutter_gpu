import 'dart:convert';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_flutter_map_clusters_example/cluster_bubble.dart';
import 'package:maplibre_flutter_map_clusters_example/cluster_style.dart';

void main() {
  final earthquakes = <String, dynamic>{
    'type': 'FeatureCollection',
    'features': [
      for (final mag in [1.0, 2.5, 4.0, null])
        {
          'type': 'Feature',
          'properties': {'id': 'q$mag', 'mag': mag},
          'geometry': {
            'type': 'Point',
            'coordinates': [-120, 40],
          },
        },
    ],
  };

  test('filtering keeps strong earthquakes without changing the input', () {
    final original = jsonEncode(earthquakes);
    final filtered = filterEarthquakes(earthquakes, 2.5);

    expect((filtered['features'] as List).map((f) => f['properties']['id']), [
      'q2.5',
      'q4.0',
    ]);
    expect(filterEarthquakes(earthquakes, 0)['features'], hasLength(4));
    expect(jsonEncode(earthquakes), original);
  });

  test('the source clusters and aggregates the strongest magnitude', () {
    final source = earthquakeSource(earthquakes, radius: 40).toJson();

    expect(source['type'], 'geojson');
    expect(source['cluster'], isTrue);
    expect(source['clusterRadius'], 40);
    expect(source['clusterMaxZoom'], 14);
    expect(source['clusterProperties'], {
      'maxMag': [
        'max',
        ['get', 'mag'],
      ],
    });
    expect(source['attribution'], contains('USGS'));
    expect(source['data'], same(earthquakes));
  });

  test('layers separate clusters from points', () {
    expect(clusterFilter, ['has', 'point_count']);
    expect(pointFilter, [
      '!',
      ['has', 'point_count'],
    ]);
    expect(clusterLayer(visible: false).toJson()['visibility'], 'none');
    expect(
      clusterCountLayer(widgetMarkers: false).toJson()['text-color'],
      '#ffffff',
    );
    expect(
      clusterCountLayer(widgetMarkers: true).toJson()['text-color'],
      clusterLayer(visible: true).toJson()['circle-color'],
    );
  });

  test('counts have readable contrast across the magnitude scale', () {
    for (var i = 1; i < magnitudeColors.length; i++) {
      final low = Color(magnitudeColors[i - 1].$2);
      final high = Color(magnitudeColors[i].$2);
      for (var step = 0; step <= 100; step++) {
        final fill = Color.lerp(low, high, step / 100)!;
        final contrast =
            (clusterCountColor.computeLuminance() + 0.05) /
            (fill.computeLuminance() + 0.05);
        expect(contrast, greaterThanOrEqualTo(4.5));
      }
    }
  });

  test('abbreviated counts parse and size bubbles like the circle layer', () {
    expect(parseAbbreviatedCount('950'), 950);
    expect(parseAbbreviatedCount('1.2k'), 1200);
    expect(parseAbbreviatedCount('12.500000k'), 12500);
    expect(parseAbbreviatedCount('?'), 0);
    expect(ClusterBubble.diameterFor(49), 32);
    expect(ClusterBubble.diameterFor(50), 44);
    expect(ClusterBubble.diameterFor(250), 60);
  });
}
