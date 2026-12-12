part of 'maplibre_map_controller.dart';

/// Runtime sources, GeoJSON data updates, and feature queries.
mixin _SourceController on _StyleController {
  /// Adds a source identified by `sourceId`.
  ///
  /// When `properties` is a [GeojsonSourceProperties] with decoded data, the
  /// source is added empty and its data is then parsed off the calling thread
  /// as [setGeoJsonSource] does. The returned future completes after that
  /// data is applied. URL data and other source types are loaded by MapLibre
  /// after the future completes.
  ///
  /// Throws a [StateError] when `sourceId` is already in use or MapLibre
  /// rejects the source. Throws an [ArgumentError] when the GeoJSON data is
  /// invalid, in which case the empty source remains in the style.
  Future<void> addSource(String sourceId, SourceProperties properties) async {
    _ensureNotDisposed();
    final source = properties.toJson();
    final data = source['data'];
    final deferredData =
        properties is GeojsonSourceProperties &&
            data is! String &&
            !identical(data, GeojsonSourceProperties.emptyFeatureCollection)
        ? data
        : null;
    if (deferredData != null) {
      source['data'] = GeojsonSourceProperties.emptyFeatureCollection;
    }
    final sourceJson = jsonEncode(source);
    await _prepareStyleMutation();
    _bridge.addStyleSourceJson(sourceId, sourceJson);
    _onStyleMutationRequested?.call();
    if (deferredData != null) {
      await _applyGeoJson(sourceId, jsonEncode(deferredData));
    }
  }

  /// Adds a GeoJSON source with decoded `geojson` data.
  ///
  /// This is equivalent to [addSource] with a [GeojsonSourceProperties].
  /// Feature identifiers come from the `id` member of each GeoJSON Feature.
  Future<void> addGeoJsonSource(
    String sourceId,
    Map<String, dynamic> geojson,
  ) => addSource(sourceId, GeojsonSourceProperties(data: geojson));

  /// Replaces the data of the GeoJSON source identified by `sourceId`.
  ///
  /// `geojson` is a decoded GeoJSON object. MapLibre parses it and rebuilds
  /// clusters on a background thread while the map keeps showing the previous
  /// data. The returned future completes once the new data is applied. It
  /// does not wait for the next frame to render. When updates overlap, only
  /// the latest is applied and the earlier futures complete without applying
  /// their data. Removing the source or disposing the map first also
  /// completes the future without applying the data.
  ///
  /// Throws a [StateError] when the source does not exist or is not a GeoJSON
  /// source. Throws an [ArgumentError] if the latest update contains invalid
  /// GeoJSON.
  Future<void> setGeoJsonSource(
    String sourceId,
    Map<String, dynamic> geojson,
  ) async {
    _ensureNotDisposed();
    await _applyGeoJson(sourceId, jsonEncode(geojson));
  }

  /// Replaces a GeoJSON source with an already encoded UTF-8 document.
  ///
  /// Keep [geojson] unchanged until the returned future completes. The bytes
  /// may be a view into a larger buffer. Updates, errors and completion follow
  /// [setGeoJsonSource]. Use this for downloaded or background-encoded data
  /// to avoid decoding and encoding the document on the UI isolate.
  Future<void> setGeoJsonSourceBytes(String sourceId, Uint8List geojson) async {
    _ensureNotDisposed();
    await _prepareStyleMutation();
    final applied = await _bridge.setGeoJsonSourceBytes(sourceId, geojson);
    if (applied) _onStyleMutationRequested?.call();
  }

  /// Removes the source identified by `sourceId`.
  ///
  /// Remove every layer that uses the source first. The returned future
  /// completes after MapLibre accepts the removal and a map update has been
  /// requested. Throws a [StateError] when the source does not exist or a
  /// layer still uses it.
  Future<void> removeSource(String sourceId) async {
    _ensureNotDisposed();
    await _prepareStyleMutation();
    _bridge.removeStyleSource(sourceId);
    _onStyleMutationRequested?.call();
  }

  /// Adds a circle layer, such as cluster bubbles, from an existing source.
  ///
  /// The arguments behave as in [addHeatmapLayer]. Throws a [StateError] when
  /// an identifier, source, property, or expression is rejected.
  Future<void> addCircleLayer(
    String sourceId,
    String layerId,
    CircleLayerProperties properties, {
    String? belowLayerId,
    String? sourceLayer,
    double? minzoom,
    double? maxzoom,
    dynamic filter,
    bool enableInteraction = true,
  }) => addLayer(
    sourceId,
    layerId,
    properties,
    belowLayerId: belowLayerId,
    sourceLayer: sourceLayer,
    minzoom: minzoom,
    maxzoom: maxzoom,
    filter: filter,
    enableInteraction: enableInteraction,
  );

  /// Adds a symbol layer, such as cluster counts, from an existing source.
  ///
  /// The arguments behave as in [addHeatmapLayer]. Placed symbols are built
  /// as Flutter widgets by [MapLibreMap.symbolIconBuilder] and
  /// [MapLibreMap.symbolTextBuilder]. Throws a [StateError] when an
  /// identifier, source, property, or expression is rejected.
  Future<void> addSymbolLayer(
    String sourceId,
    String layerId,
    SymbolLayerProperties properties, {
    String? belowLayerId,
    String? sourceLayer,
    double? minzoom,
    double? maxzoom,
    dynamic filter,
    bool enableInteraction = true,
  }) => addLayer(
    sourceId,
    layerId,
    properties,
    belowLayerId: belowLayerId,
    sourceLayer: sourceLayer,
    minzoom: minzoom,
    maxzoom: maxzoom,
    filter: filter,
    enableInteraction: enableInteraction,
  );

  /// Returns the features rendered at `point`, in logical viewport pixels.
  ///
  /// `layerIds` limits the query to those style layers. An empty list queries
  /// every layer. `filter` is an optional MapLibre filter expression, or its
  /// JSON encoding as a [String], evaluated against each feature.
  ///
  /// Each element is a decoded GeoJSON Feature whose coordinates are
  /// longitude and latitude. A cluster feature carries a `cluster_id`
  /// property for [getClusterExpansionZoom], [getClusterChildren], and
  /// [getClusterLeaves]. The result follows no particular layer order.
  /// Queries see the latest rendered frame, so a change appears only after it
  /// has been drawn. Throws a [StateError] when MapLibre rejects `filter`.
  Future<List<Map<String, dynamic>>> queryRenderedFeatures(
    math.Point<num> point,
    List<String> layerIds, [
    Object? filter,
  ]) async => _queryRendered(
    point.x.toDouble(),
    point.y.toDouble(),
    point.x.toDouble(),
    point.y.toDouble(),
    layerIds,
    filter,
  );

  /// Returns the features rendered inside `rect`, in logical viewport pixels.
  ///
  /// The arguments and result behave as in [queryRenderedFeatures].
  Future<List<Map<String, dynamic>>> queryRenderedFeaturesInRect(
    Rect rect,
    List<String> layerIds, [
    Object? filter,
  ]) async => _queryRendered(
    rect.left,
    rect.top,
    rect.right,
    rect.bottom,
    layerIds,
    filter,
  );

  /// Returns the loaded features of the source identified by `sourceId`.
  ///
  /// Unlike [queryRenderedFeatures], the result includes features outside the
  /// viewport and features hidden by layer filters, but only from tiles that
  /// are currently loaded. A feature that crosses tile boundaries can appear
  /// more than once. `sourceLayerId` is required for vector sources and is
  /// ignored for GeoJSON sources. `filter` behaves as in
  /// [queryRenderedFeatures].
  ///
  /// Throws a [StateError] when the source does not exist or MapLibre
  /// rejects `filter`.
  Future<List<Map<String, dynamic>>> querySourceFeatures(
    String sourceId,
    String? sourceLayerId, [
    Object? filter,
  ]) async {
    _ensureNotDisposed();

    return _decodeFeatures(
      _bridge.querySourceFeaturesJson(
        sourceId,
        sourceLayersJson: sourceLayerId == null
            ? null
            : jsonEncode([sourceLayerId]),
        filterJson: _filterJson(filter),
      ),
    );
  }

  /// Returns the zoom level at which the cluster `clusterId` splits apart.
  ///
  /// `sourceId` must identify a GeoJSON source with clustering enabled.
  /// `clusterId` is the `cluster_id` property of a cluster feature, which is
  /// also the [LabelData.featureId] of its symbols. Moving the camera to the
  /// returned zoom at the cluster position reveals its children.
  ///
  /// Cluster queries read the data most recently drawn by the map. Throws a
  /// [StateError] when the source is missing or not clustered, when its data
  /// has not been drawn yet, or when no cluster has the identifier.
  Future<int> getClusterExpansionZoom(String sourceId, int clusterId) async {
    _ensureNotDisposed();
    final value = jsonDecode(_bridge.queryClusterJson(sourceId, clusterId, 0));
    if (value is! num) {
      throw StateError('MapLibre returned an invalid cluster expansion zoom');
    }

    return value.toInt();
  }

  /// Returns the direct children of the cluster `clusterId`.
  ///
  /// Each child is a decoded GeoJSON Feature, either a smaller cluster or an
  /// original point. The arguments and errors behave as in
  /// [getClusterExpansionZoom].
  Future<List<Map<String, dynamic>>> getClusterChildren(
    String sourceId,
    int clusterId,
  ) async {
    _ensureNotDisposed();

    return _decodeFeatures(_bridge.queryClusterJson(sourceId, clusterId, 1));
  }

  /// Returns up to `limit` original points inside the cluster `clusterId`.
  ///
  /// `offset` skips that many points first, which allows paging through a
  /// large cluster. Each point is a decoded GeoJSON Feature from the source
  /// data. The other arguments and errors behave as in
  /// [getClusterExpansionZoom]. Throws a [RangeError] when `limit` or `offset`
  /// is negative.
  Future<List<Map<String, dynamic>>> getClusterLeaves(
    String sourceId,
    int clusterId, {
    int limit = 10,
    int offset = 0,
  }) async {
    _ensureNotDisposed();
    RangeError.checkValueInInterval(limit, 0, _maxUint32, 'limit');
    RangeError.checkValueInInterval(offset, 0, _maxUint32, 'offset');

    return _decodeFeatures(
      _bridge.queryClusterJson(
        sourceId,
        clusterId,
        2,
        limit: limit,
        offset: offset,
      ),
    );
  }

  /// Requests a map update only once the parsed data has been applied.
  Future<void> _applyGeoJson(String sourceId, String geojson) async {
    await _prepareStyleMutation();
    final applied = await _bridge.setGeoJsonSourceJson(sourceId, geojson);
    if (applied) _onStyleMutationRequested?.call();
  }

  List<Map<String, dynamic>> _queryRendered(
    double left,
    double top,
    double right,
    double bottom,
    List<String> layerIds,
    Object? filter,
  ) {
    _ensureNotDisposed();

    return _decodeFeatures(
      _bridge.queryRenderedFeaturesJson(
        left,
        top,
        right,
        bottom,
        layerIdsJson: layerIds.isEmpty ? null : jsonEncode(layerIds),
        filterJson: _filterJson(filter),
      ),
    );
  }

  static const _maxUint32 = 0xffffffff;

  static String? _filterJson(Object? filter) => switch (filter) {
    null => null,
    final String json => json,
    _ => jsonEncode(filter),
  };

  static List<Map<String, dynamic>> _decodeFeatures(String collection) {
    final decoded = jsonDecode(collection);
    final features = decoded is Map ? decoded['features'] : null;
    if (features is! List) {
      throw StateError('MapLibre returned an invalid FeatureCollection');
    }

    return [for (final feature in features) feature as Map<String, dynamic>];
  }
}
