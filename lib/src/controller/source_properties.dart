/// @docImport 'maplibre_map_controller.dart';
library;

/// Properties accepted by a MapLibre style source.
///
/// [MapLibreMapController.addSource] passes the encoded object to MapLibre,
/// which validates it against the style specification.
abstract interface class SourceProperties {
  /// Encodes the source as a style source object, including its `type`.
  Map<String, dynamic> toJson();
}

/// Properties for a `geojson` source.
///
/// Values follow the MapLibre style specification. A null value leaves that
/// option at its MapLibre default. Clustering options take effect only when
/// [cluster] is true, and they cannot change after the source is added.
class const GeojsonSourceProperties({
  /// GeoJSON data as a decoded object, or a URL that MapLibre downloads.
  ///
  /// A null value creates an empty source whose data can be supplied later
  /// with [MapLibreMapController.setGeoJsonSource].
  final Object? data,

  /// Highest zoom level at which MapLibre generates tiles for the data.
  final double? maxzoom,

  /// Attribution HTML shown for the source.
  final String? attribution,

  /// Tile buffer on each side, measured in units of 1/512 of a tile.
  final double? buffer,

  /// Douglas-Peucker simplification tolerance, where higher is simpler.
  final double? tolerance,

  /// Whether nearby points are grouped into clusters.
  ///
  /// A cluster feature has the properties `cluster`, `cluster_id`,
  /// `point_count`, and `point_count_abbreviated`, plus the aggregates defined
  /// by [clusterProperties]. Its feature identifier is also its cluster ID.
  final bool? cluster,

  /// Radius of each cluster in logical pixels.
  final double? clusterRadius,

  /// Highest zoom level at which points are clustered.
  ///
  /// It defaults to one less than [maxzoom].
  final double? clusterMaxZoom,

  /// Minimum number of points that form a cluster.
  final int? clusterMinPoints,

  /// Aggregates computed for each cluster, keyed by property name.
  ///
  /// Each value is `[operator, mapExpression]`, such as
  /// `['max', ['get', 'mag']]`, or `[reduceExpression, mapExpression]` with
  /// `['accumulated']` in the reduce expression.
  final Map<String, dynamic>? clusterProperties,

  /// Whether line distances are computed for `line-gradient`.
  final bool? lineMetrics,

  /// Whether features without an identifier receive their index as one.
  final bool? generateId,

  /// Property name, or an object of names keyed by source layer, used as the
  /// feature identifier.
  final Object? promoteId,
}) implements SourceProperties {
  /// Encodes the source, omitting null options.
  ///
  /// A null [data] encodes an empty FeatureCollection because MapLibre
  /// requires every GeoJSON source to have data.
  @override
  Map<String, dynamic> toJson() => {
    'type': 'geojson',
    'data': data ?? emptyFeatureCollection,
    'maxzoom': ?maxzoom,
    'attribution': ?attribution,
    'buffer': ?buffer,
    'tolerance': ?tolerance,
    'cluster': ?cluster,
    'clusterRadius': ?clusterRadius,
    'clusterMaxZoom': ?clusterMaxZoom,
    'clusterMinPoints': ?clusterMinPoints,
    'clusterProperties': ?clusterProperties,
    'lineMetrics': ?lineMetrics,
    'generateId': ?generateId,
    'promoteId': ?promoteId,
  };

  /// A GeoJSON FeatureCollection without features.
  static const emptyFeatureCollection = <String, dynamic>{
    'type': 'FeatureCollection',
    'features': <Object>[],
  };
}
