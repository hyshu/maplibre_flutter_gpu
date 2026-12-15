import 'dart:async' show unawaited;
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:maplibre_flutter_gpu/maplibre_flutter_gpu.dart';
import 'package:material_ui/material_ui.dart';

import 'cluster_bubble.dart';
import 'cluster_controls.dart';
import 'cluster_style.dart';

void main() => runApp(const MapClustersApp());

class MapClustersApp extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(context) => MaterialApp(
    title: 'Map Clusters',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff2b83ba)),
      useMaterial3: true,
    ),
    home: const MapClustersPage(),
  );
}

class MapClustersPage extends StatefulWidget {
  const new({super.key});

  @override
  State<MapClustersPage> createState() => MapClustersPageState();
}

class MapClustersPageState extends State<MapClustersPage> {
  static const _initialCamera = CameraPosition(
    target: LatLng(40.66, -103.59),
    zoom: 3,
  );

  late var _earthquakes = _loadEarthquakes();
  MapLibreMapController? _controller;
  Map<String, dynamic>? _data;
  var _settings = const ClusterSettings();
  var _appliedSettings = const ClusterSettings();
  var _shownCount = 0;
  var _styleLoaded = false;
  var _installed = false;
  var _controlsOpen = false;
  var _busy = false;
  Map<String, dynamic>? _selected;
  String? _error;

  bool get _ready => _installed && !_busy;

  /// The map controller, exposed so integration tests can query features.
  @visibleForTesting
  MapLibreMapController? get controller => _controller;

  /// Whether the clustered source and its layers have been added.
  @visibleForTesting
  bool get installed => _installed;

  /// Adds the clustered source and its layers once both the basemap and the
  /// earthquake data are available.
  Future<void> _install() async {
    final controller = _controller;
    final data = _data;
    if (controller == null || data == null || !_styleLoaded || _installed) {
      return;
    }
    setState(() => _busy = true);
    try {
      await _addClusters(controller, data, _settings);
      if (!mounted) return;
      setState(() {
        _installed = true;
        _appliedSettings = _settings;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = 'Could not add the clusters: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addClusters(
    MapLibreMapController controller,
    Map<String, dynamic> data,
    ClusterSettings settings,
  ) async {
    final filtered = filterEarthquakes(data, settings.minMagnitude);
    await controller.addSource(
      earthquakeSourceId,
      earthquakeSource(filtered, radius: settings.radius),
    );
    await controller.addCircleLayer(
      earthquakeSourceId,
      clusterLayerId,
      clusterLayer(visible: !settings.widgetMarkers),
      filter: clusterFilter,
    );
    await controller.addSymbolLayer(
      earthquakeSourceId,
      clusterCountLayerId,
      clusterCountLayer(widgetMarkers: settings.widgetMarkers),
      filter: clusterFilter,
    );
    await controller.addCircleLayer(
      earthquakeSourceId,
      pointLayerId,
      pointLayer,
      filter: pointFilter,
    );
    _shownCount = (filtered['features'] as List).length;
  }

  Future<void> _apply(ClusterSettings settings) async {
    final controller = _controller;
    final data = _data;
    if (controller == null || data == null || !_ready) return;
    setState(() {
      _settings = settings;
      _busy = true;
      _error = null;
    });
    final previous = _appliedSettings;
    try {
      if (settings.radius != previous.radius) {
        // Cluster options are fixed when a source is added, so a new radius
        // needs a new source.
        for (final layerId in earthquakeLayerIds.reversed) {
          await controller.removeLayer(layerId);
        }
        await controller.removeSource(earthquakeSourceId);
        await _addClusters(controller, data, settings);
      } else {
        if (settings.minMagnitude != previous.minMagnitude) {
          final filtered = filterEarthquakes(data, settings.minMagnitude);
          await controller.setGeoJsonSource(earthquakeSourceId, filtered);
          _shownCount = (filtered['features'] as List).length;
        }
        if (settings.widgetMarkers != previous.widgetMarkers) {
          await controller.setLayerVisibility(
            clusterLayerId,
            !settings.widgetMarkers,
          );
          // Null values reset properties, so pass the complete layer.
          await controller.setLayerProperties(
            clusterCountLayerId,
            clusterCountLayer(widgetMarkers: settings.widgetMarkers),
          );
        }
      }
      _appliedSettings = settings;
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _settings = _appliedSettings;
        _error = 'Could not update the clusters: $error';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _onMapClick(math.Point<double> point, LatLng coordinates) async {
    final controller = _controller;
    if (controller == null || !_installed) return;
    final features = await controller.queryRenderedFeatures(point, [
      clusterLayerId,
      pointLayerId,
    ]);
    if (!mounted) return;
    final properties = features.isEmpty
        ? null
        : features.first['properties'] as Map<String, dynamic>;
    final clusterId = properties?['cluster_id'];
    if (clusterId is int) {
      final position = (features.first['geometry'] as Map)['coordinates'];
      await _zoomIntoCluster(
        clusterId,
        LatLng(
          (position[1] as num).toDouble(),
          (position[0] as num).toDouble(),
        ),
      );
    } else {
      setState(() => _selected = properties);
    }
  }

  /// Moves the camera to the zoom at which the cluster splits apart.
  Future<void> _zoomIntoCluster(int clusterId, LatLng center) async {
    final controller = _controller;
    if (controller == null) return;
    try {
      final zoom = await controller.getClusterExpansionZoom(
        earthquakeSourceId,
        clusterId,
      );
      await controller.animateCamera(
        CameraUpdate.newLatLngZoom(center, zoom.toDouble()),
        duration: const Duration(milliseconds: 500),
      );
    } on StateError catch (error) {
      // A cluster from a frame that predates a data update can disappear.
      if (mounted) setState(() => _error = 'Cluster unavailable: $error');
    }
  }

  /// Replaces cluster count labels with tappable bubbles in widget mode.
  Widget? _buildSymbolText(BuildContext context, MapSymbol symbol) {
    final clusterId = symbol.data.featureId;
    final position = symbol.textPos;
    if (symbol.data.layer != clusterCountLayerId ||
        clusterId is! int ||
        position == null) {
      return MapLibreMap.defaultSymbolTextBuilder(context, symbol);
    }

    return ClusterBubble(
      label: symbol.data.text,
      count: parseAbbreviatedCount(symbol.data.text),
      color: symbol.data.textColor,
      onTap: () {
        final controller = _controller;
        if (controller == null) return;
        unawaited(
          _zoomIntoCluster(clusterId, controller.toLatLngOffset(position)),
        );
      },
    );
  }

  void _retry() => setState(() {
    _controller = null;
    _data = null;
    _styleLoaded = false;
    _installed = false;
    _settings = const ClusterSettings();
    _appliedSettings = _settings;
    _selected = null;
    _error = null;
    _earthquakes = _loadEarthquakes();
  });

  @override
  Widget build(context) => Scaffold(
    appBar: AppBar(
      title: Column(
        crossAxisAlignment: .start,
        children: [
          const Text('Map clusters', overflow: .ellipsis),
          Text(
            _installed
                ? '$_shownCount earthquakes · Historical USGS sample'
                : 'Historical USGS earthquakes',
            maxLines: 1,
            overflow: .ellipsis,
            style: const TextStyle(fontSize: 12, fontWeight: .normal),
          ),
        ],
      ),
      actions: [
        IconButton(
          tooltip: 'Reset view',
          onPressed: _installed
              ? () => unawaited(
                  _controller?.animateCamera(
                    CameraUpdate.newCameraPosition(_initialCamera),
                  ),
                )
              : null,
          icon: const Icon(Icons.public),
        ),
        IconButton(
          tooltip: 'Cluster controls',
          isSelected: _controlsOpen,
          onPressed: _installed
              ? () => setState(() => _controlsOpen = !_controlsOpen)
              : null,
          icon: const Icon(Icons.tune),
        ),
        const SizedBox(width: 4),
      ],
    ),
    body: FutureBuilder(
      future: _earthquakes,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(
            child: Column(
              mainAxisSize: .min,
              children: [
                CircularProgressIndicator(),
                SizedBox(height: 16),
                Text('Loading the earthquake sample…'),
              ],
            ),
          );
        }
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: .min,
                children: [
                  const Text('Could not load the earthquake data.'),
                  const SizedBox(height: 8),
                  Text('${snapshot.error}', textAlign: .center),
                  const SizedBox(height: 16),
                  FilledButton(onPressed: _retry, child: const Text('Retry')),
                ],
              ),
            ),
          );
        }
        _data = snapshot.requireData;
        final map = MapLibreMap(
          styleString: basemapStyleUrl,
          initialCameraPosition: _initialCamera,
          onMapCreated: (controller) => _controller = controller,
          onStyleLoadedCallback: () {
            _styleLoaded = true;
            unawaited(_install());
          },
          onMapClick: (point, coordinates) =>
              unawaited(_onMapClick(point, coordinates)),
          symbolTextBuilder: _appliedSettings.widgetMarkers
              ? _buildSymbolText
              : MapLibreMap.defaultSymbolTextBuilder,
          scaleControlEnabled: true,
        );

        return Stack(
          children: [
            Positioned.fill(child: map),
            if (_selected case final selected?)
              Positioned(
                left: 12,
                right: 12,
                bottom: 12,
                child: SafeArea(
                  child: _EarthquakeCard(
                    properties: selected,
                    onClose: () => setState(() => _selected = null),
                  ),
                ),
              ),
            if (_error case final error?)
              Positioned(
                left: 12,
                right: 12,
                top: 12,
                child: Material(
                  color: Theme.of(context).colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(error),
                  ),
                ),
              ),
            if (_controlsOpen)
              Positioned.fill(
                child: _ControlsPanel(
                  onClose: () => setState(() => _controlsOpen = false),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: ClusterControls(
                      settings: _settings,
                      enabled: _ready,
                      onChanged: (settings) =>
                          setState(() => _settings = settings),
                      onCommitted: (settings) => unawaited(_apply(settings)),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}

/// Downloads the sample. Network and decoding failures propagate so the page
/// can offer a retry.
Future<Map<String, dynamic>> _loadEarthquakes() async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final request = await client.getUrl(Uri.parse(earthquakeDataUrl));
    final response = await request.close().timeout(const Duration(seconds: 30));
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException(
        'HTTP ${response.statusCode}',
        uri: Uri.parse(earthquakeDataUrl),
      );
    }
    final body = await response.transform(utf8.decoder).join();

    return jsonDecode(body) as Map<String, dynamic>;
  } finally {
    client.close(force: true);
  }
}

class _EarthquakeCard extends StatelessWidget {
  const new({required this.properties, required this.onClose});

  final Map<String, dynamic> properties;
  final VoidCallback onClose;

  @override
  Widget build(context) {
    final magnitude = properties['mag'];
    final time = properties['time'];
    final date = time is int
        ? DateTime.fromMillisecondsSinceEpoch(time, isUtc: true)
        : null;

    return Card(
      margin: .zero,
      child: ListTile(
        leading: const Icon(Icons.waves),
        title: Text(magnitude is num ? 'Magnitude $magnitude' : 'Earthquake'),
        subtitle: Text(
          [
            if (date != null) '${date.toIso8601String().substring(0, 16)} UTC',
            if (properties['tsunami'] == 1) 'Tsunami alert',
            if (properties['id'] case final String id) id,
          ].join(' · '),
        ),
        trailing: IconButton(
          tooltip: 'Close earthquake details',
          onPressed: onClose,
          icon: const Icon(Icons.close),
        ),
      ),
    );
  }
}

class _ControlsPanel extends StatelessWidget {
  const new({required this.onClose, required this.child});

  final VoidCallback onClose;
  final Widget child;

  @override
  Widget build(context) => SafeArea(
    minimum: const EdgeInsets.all(12),
    child: LayoutBuilder(
      builder: (context, constraints) => Align(
        alignment: .topRight,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: math.min(320, constraints.maxWidth),
            maxHeight: constraints.maxHeight * 0.7,
          ),
          child: Card(
            margin: .zero,
            child: Column(
              mainAxisSize: .min,
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 20, right: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Clusters',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close cluster controls',
                        onPressed: onClose,
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
                Flexible(child: child),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
