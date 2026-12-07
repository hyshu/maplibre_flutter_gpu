import 'dart:ui' show Color;

import 'package:maplibre_flutter_gpu/maplibre_flutter_gpu.dart';

const basemapStyleUrl = 'https://tiles.openfreemap.org/styles/positron';
const earthquakeDataUrl =
    'https://maplibre.org/maplibre-gl-js/docs/assets/earthquakes.geojson';

const earthquakeSourceId = 'earthquakes';
const clusterLayerId = 'earthquake-clusters';
const clusterCountLayerId = 'earthquake-cluster-count';
const pointLayerId = 'earthquake-points';

/// Layers that use [earthquakeSourceId], in the order they are added.
const earthquakeLayerIds = [clusterLayerId, clusterCountLayerId, pointLayerId];

/// Magnitude stops shared by the map colors and the legend.
const magnitudeColors = [
  (2.0, 0xff17679a),
  (4.0, 0xffab5000),
  (6.0, 0xffd7191c),
];

/// Text color used over the magnitude scale in both marker modes.
const clusterCountColor = Color(0xffffffff);

/// Clustering and filtering choices shown by the sample.
class const ClusterSettings({
  /// Cluster radius in logical pixels. Changing it recreates the source.
  final double radius = 50,

  /// Earthquakes below this magnitude are left out of the source data.
  final double minMagnitude = 0,

  /// Whether cluster bubbles are Flutter widgets instead of circle layers.
  final bool widgetMarkers = false,
}) {
  ClusterSettings copyWith({
    double? radius,
    double? minMagnitude,
    bool? widgetMarkers,
  }) => .new(
    radius: radius ?? this.radius,
    minMagnitude: minMagnitude ?? this.minMagnitude,
    widgetMarkers: widgetMarkers ?? this.widgetMarkers,
  );
}

/// Returns a new FeatureCollection with the earthquakes of `earthquakes` whose
/// magnitude is at least `minMagnitude`.
Map<String, dynamic> filterEarthquakes(
  Map<String, dynamic> earthquakes,
  double minMagnitude,
) => {
  'type': 'FeatureCollection',
  'features': [
    for (final feature in earthquakes['features'] as List)
      if (((feature['properties'] as Map)['mag'] as num? ?? 0) >= minMagnitude)
        feature,
  ],
};

/// A clustered source that also tracks the strongest earthquake per cluster.
GeojsonSourceProperties earthquakeSource(
  Map<String, dynamic> data, {
  required double radius,
}) => .new(
  data: data,
  cluster: true,
  clusterRadius: radius,
  clusterMaxZoom: 14,
  clusterProperties: {
    'maxMag': [
      'max',
      ['get', 'mag'],
    ],
  },
  attribution:
      '<a href="https://earthquake.usgs.gov/">USGS</a> earthquakes · '
      '<a href="https://maplibre.org/">MapLibre</a> sample',
);

List<Object> _magnitudeColor(String property) => [
  'interpolate',
  ['linear'],
  ['get', property],
  for (final (magnitude, color) in magnitudeColors) ...[magnitude, _hex(color)],
];

String _hex(int color) =>
    '#${(color & 0xffffff).toRadixString(16).padLeft(6, '0')}';

/// Cluster bubbles sized by point count and colored by their strongest
/// earthquake.
CircleLayerProperties clusterLayer({required bool visible}) => .new(
  circleColor: _magnitudeColor('maxMag'),
  circleRadius: [
    'step',
    ['get', 'point_count'],
    16,
    50,
    22,
    250,
    30,
  ],
  circleStrokeColor: '#ffffff',
  circleStrokeWidth: 2,
  visibility: visible ? 'visible' : 'none',
);

/// Abbreviated point counts drawn above each cluster bubble.
///
/// With `widgetMarkers`, the text color carries the magnitude color, which the
/// Flutter bubble reads from [LabelData.textColor] as its fill.
SymbolLayerProperties clusterCountLayer({required bool widgetMarkers}) => .new(
  textField: const ['get', 'point_count_abbreviated'],
  textFont: const ['Noto Sans Bold'],
  textSize: 12,
  textAllowOverlap: true,
  textIgnorePlacement: true,
  textColor: widgetMarkers
      ? _magnitudeColor('maxMag')
      : _hex(clusterCountColor.toARGB32()),
);

/// Individual earthquakes outside any cluster.
final pointLayer = CircleLayerProperties(
  circleColor: _magnitudeColor('mag'),
  circleRadius: const [
    'interpolate',
    ['linear'],
    ['get', 'mag'],
    1,
    4,
    6,
    9,
  ],
  circleStrokeColor: '#ffffff',
  circleStrokeWidth: 1,
);

/// Matches cluster features, which carry a `point_count` property.
const clusterFilter = ['has', 'point_count'];

/// Matches the original earthquakes that are not part of a cluster.
const pointFilter = [
  '!',
  ['has', 'point_count'],
];

/// Parses a `point_count_abbreviated` value such as `950`, `1.2k`, or `12k`.
int parseAbbreviatedCount(String text) {
  final thousands = text.endsWith('k');
  final value = num.tryParse(
    thousands ? text.substring(0, text.length - 1) : text,
  );
  if (value == null) return 0;

  return (thousands ? value * 1000 : value).round();
}
