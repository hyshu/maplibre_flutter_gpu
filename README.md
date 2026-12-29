# maplibre_flutter_gpu

Render MapLibre maps with Flutter GPU without Platform Views. Maps and Flutter Widgets stay smooth and synchronized, with support for custom 3D rendering.

## Globe view

Experimental globe support follows the [MapLibre Native globe prerelease](https://github.com/maplibre/maplibre-native/releases/tag/ios-v2026.10.19-globe).

<p align="center">
  <img src="https://raw.githubusercontent.com/hyshu/maplibre_flutter_gpu/refs/heads/feat/globe/doc/images/globe.gif" alt="Zooming from the globe to Sydney Harbour and back" width="480">
</p>

See the [Globe example](https://github.com/hyshu/maplibre_flutter_gpu/tree/feat/globe/examples/map_globe) for implementation details.

## Widgets on the map

Have you ever wanted to place a Flutter widget on a map as a marker?

With conventional map packages, the widget falls out of sync while the map moves.

<p align="center">
  <img src="https://raw.githubusercontent.com/hyshu/maplibre_flutter_gpu/main/doc/images/map-widget-comparison.gif" alt="Flutter widget synchronization comparison" width="600">
</p>

Flutter and the map use different rendering engines,
so their frames cannot stay perfectly synchronized. The effect becomes more
noticeable on lower-end devices and can make the map difficult to use.

MapLibre Flutter GPU solves this by letting Flutter render the map and the
widgets together.

## Everything (Text and Symbols) is a Widget

Every label and symbol on the map is a Flutter widget. You can also place any
widget you like at any geographic coordinate.

Use Flutter to restyle place names and regional labels or bring them to life
with animations. Map content and your interface share the same widget system
and stay synchronized while the camera moves.

## Place 3D objects in map space

Use Flutter GPU from Dart to draw custom geometry in map coordinates, from
a 3D pin to a car moving along a road.

<p align="center">
  <img src="https://raw.githubusercontent.com/hyshu/maplibre_flutter_gpu/main/doc/images/custom-3d-rendering.gif" alt="Custom 3D rendering on a Flutter GPU map" width="400" height="400">
</p>

## Supported platforms

- iOS 15.5 or later
- Android 10 (API level 29) or later
- macOS 14.3 or later
- Windows x64 and ARM64
- Linux x64 and ARM64

Web is unsupported because Flutter GPU is unavailable there.

## Getting started

### Installation

Flutter 3.50.0 or later is required.

```bash
flutter pub add maplibre_flutter_gpu
```

### Enable Flutter GPU

#### iOS and macOS

Enable Flutter GPU in your app's `ios/Runner/Info.plist` and
`macos/Runner/Info.plist`.

```xml
<key>FLTEnableFlutterGPU</key>
<true/>
```

#### Windows

In `windows/runner/main.cpp`, enable Flutter GPU after creating the
`flutter::DartProject` and before creating the Flutter window.

```cpp
flutter::DartProject project(L"data");
project.set_enable_flutter_gpu(true);
```

#### Linux

In `linux/runner/my_application.cc`, enable Flutter GPU after creating
the `FlDartProject` and before creating the Flutter view.

```cpp
g_autoptr(FlDartProject) project = fl_dart_project_new();
fl_dart_project_set_enable_flutter_gpu(project, TRUE);
```

### Add a map

Place `MapLibreMap` in a widget with a bounded size, such as a scaffold body.

```dart
import 'package:maplibre_flutter_gpu/maplibre_flutter_gpu.dart';

final map = MapLibreMap(
  styleString: MapLibreStyles.openfreemapLiberty,
  initialCameraPosition: const CameraPosition(
    target: LatLng(35.6812, 139.7671),
    zoom: 13,
  ),
);
```

## Usage

### Globe projection

The experimental globe follows [MapLibre Native's globe work](https://github.com/maplibre/maplibre-native/pull/4533).
It has been tested on macOS. Add `"projection": {"type": "globe"}` at the top
level of your style JSON, or switch an existing style after it loads.

```dart
late MapLibreMapController controller;

final map = MapLibreMap(
  styleString: MapLibreStyles.openfreemapLiberty,
  initialCameraPosition: const CameraPosition(
    target: LatLng(35, 140),
    zoom: 1,
  ),
  onMapCreated: (value) => controller = value,
  onStyleLoadedCallback: () async {
    await controller.setProjection(MapProjection.globe);
  },
);
```

`MapProjection.globe` blends into Mercator between zoom levels 11 and 12.
Use `MapProjection.verticalPerspective` to keep the spherical projection at
every zoom or `MapProjection.mercator` to switch back to the flat map.
Loading a new style restores its own projection.

For markers, use `controller.toScreenOffsets(position)`. A point behind the
horizon is omitted by default. Pass `includeOccluded: true` to keep its
projected offset within the padded viewport. The [landmarks example](example/)
uses `isCoordinateOccluded(position)` to draw rear markers behind the map
so the globe covers them gradually.

For custom GPU drawing, check
`context.mapTransform` before using it. A single Mercator matrix cannot
describe the globe, so the transform is null while the globe is visible.

### Interactive Flutter markers

Store the controller in your widget's state. Use `overlayBuilder` to update
the marker position as the map moves. This example uses `material_ui` for
the button and icon.

```dart
MapLibreMapController? _controller;

Widget buildMap(VoidCallback onMarkerTap) {
  const station = LatLng(35.6812, 139.7671);

  return MapLibreMap(
    styleString: MapLibreStyles.openfreemapLiberty,
    initialCameraPosition: const CameraPosition(target: station, zoom: 13),
    onMapCreated: (controller) => _controller = controller,
    overlayBuilder: (context, frame) {
      final position = _controller?.toScreenOffset(station);
      if (position == null) return null;

      return Stack(
        children: [
          Positioned(
            left: position.dx,
            top: position.dy,
            child: FractionalTranslation(
              translation: const Offset(-0.5, -1),
              child: IconButton(
                onPressed: onMarkerTap,
                icon: const Icon(Icons.location_pin),
              ),
            ),
          ),
        ],
      );
    },
  );
}
```

### Customizing 3D buildings

Use `fillExtrusionRendererBuilder` to customize individual layers. Return
`null` to keep the default rendering for other layers.

```dart
class HiddenBuildings extends FillExtrusionRenderer {
  const HiddenBuildings(this.ids);

  final Set<Object> ids;

  @override
  bool isVisible(FillExtrusionPart part) => !ids.contains(part.featureId);
}
```

```dart
MapLibreMap(
  styleString: MapLibreStyles.openfreemapLiberty,
  fillExtrusionRendererBuilder: (layer) =>
      layer.id == 'building-3d' ? const HiddenBuildings({42}) : null,
)
```

Replace `42` with a feature ID from your tiles. If one feature contains
multiple buildings, use `part.polygonIndex` to distinguish them.

### User location

Your app manages permissions and supplies location updates. Pass
`MapUserLocation` to show the position, heading, and accuracy area.

```dart
MapLibreMap(
  userLocation: MapUserLocation(
    position: const LatLng(35.6812, 139.7671),
    headingDegrees: 45,
    accuracyMeters: 30,
  ),
)
```

### Map controller

Use the controller from `onMapCreated` to move the camera or update the map.
Wait for `onStyleLoadedCallback` before changing layers or sources.

```dart
_controller?.animateCamera(
  CameraUpdate.newLatLngZoom(const LatLng(35.6586, 139.7454), 15),
);
```

The map owns its controller. Do not dispose of it yourself or use it after
the map widget is removed.

To control the camera from another widget, pass `cameraPosition`. While it
is set, camera gestures are disabled and controller calls that move the
camera throw `StateError`.

## Examples

- [Globe projection, interactive markers and camera movement](example/)
- [Style controls and location tracking](examples/map_style_controls/)
- [Point clustering](examples/map_clusters/)
- [Pacific globe with atmosphere and landmark pins](examples/map_globe/)
- [Heatmap and hillshade layers](examples/map_layers/)
- [Custom 3D rendering](examples/gpu_map_scene/)
- [Android TV navigation](examples/tv_map_explorer/)

## API reference

See the [API documentation](https://pub.dev/documentation/maplibre_flutter_gpu/latest/)
for all widget options, controller methods, and rendering hooks.

## MapLibreMap constructor

### Map and lifecycle

| Parameter | Type | Default | Description |
| --- | --- | --- | --- |
| `initialCameraPosition` | `CameraPosition?` | Style camera | Camera used when the map is created. Use `cameraPosition` or the controller for later changes. |
| `cameraPosition` | `CameraPosition?` | `null` | Externally controlled camera. The latest input takes precedence over the initial camera and disables local camera mutations. |
| `styleString` | `String` | `MapLibreStyles.demo` | Style URL, raw style JSON, absolute file path, file URI, or Flutter asset path. |
| `onMapCreated` | `MapCreatedCallback?` | `null` | Receives the controller after renderer creation. The initial style may still be loading. |
| `onStyleLoadedCallback` | `OnStyleLoadedCallback?` | `null` | Runs after the active style loads and after every successful style replacement. |
| `onCameraMove` | `OnCameraMoveCallback?` | `null` | Reports camera changes adopted from native frames. |
| `onFrame` | `OnMapFrameCallback?` | `null` | Receives immutable camera and viewport metadata when a native frame is adopted for rendering. |
| `onCameraIdle` | `OnCameraIdleCallback?` | `null` | Runs after camera movement settles. It does not mean all map work has finished. |
| `onMapIdle` | `OnMapIdleCallback?` | `null` | Runs whenever style, camera, and pending map work have fully settled. |
| `onMapClick` | `OnMapClickCallback?` | `null` | Reports a tap using logical screen coordinates and geographic coordinates. |
| `onMapLongClick` | `OnMapClickCallback?` | `null` | Reports the start of a long press using screen and geographic coordinates. |

### Camera and gestures

| Parameter | Type | Default | Description |
| --- | --- | --- | --- |
| `cameraTargetBounds` | `CameraTargetBounds` | No explicit bounds | Limits the geographic camera target. Web Mercator projection limits still apply. |
| `cameraConstrainMode` | `CameraConstrainMode?` | Bounds-dependent | Selects `none`, `heightOnly`, or `screen` viewport correction. Explicit modes require a rebuilt native bridge. |
| `minMaxZoomPreference` | `MinMaxZoomPreference` | 0–25.5 | Limits camera zoom. |
| `minMaxTiltPreference` | `MinMaxTiltPreference` | 0–60° | Limits camera tilt in degrees. |
| `tileLodOptions` | `TileLodOptions?` | MapLibre defaults | Reduces tile detail away from the camera above a pitch threshold, so tilted views load and draw fewer tiles. Requires a rebuilt native bridge. |
| `prefetchZoomDelta` | `int?` | 4 | Zoom levels of parent tiles requested before the exact tiles. Requires a rebuilt native bridge. |
| `rotateGesturesEnabled` | `bool` | `true` | Enables two-finger rotation. |
| `scrollGesturesEnabled` | `bool` | `true` | Enables one-finger panning. |
| `zoomGesturesEnabled` | `bool` | `true` | Enables pinch and scroll-wheel zoom. |
| `tiltGesturesEnabled` | `bool` | `true` | Enables three-finger vertical tilt. |
| `doubleClickZoomEnabled` | `bool?` | Follows zoom gestures | Enables double-tap zoom independently. |
| `gestureOptions` | `MapGestureOptions` | `const MapGestureOptions()` | Configures gesture animation, thresholds, and sensitivity. |
| `trackCameraPosition` | `bool` | `false` | Makes the controller notify its listeners when the camera or viewport size changes. |

### Map controls

| Parameter | Type | Default | Description |
| --- | --- | --- | --- |
| `compassEnabled` | `bool` | `true` | Displays the compass when its builder is available. |
| `compassViewPosition` | `CompassViewPosition?` | Top right | Positions the compass. |
| `compassViewMargins` | `Point<num>?` | `(8, 8)` | Sets compass insets in logical pixels. |
| `compassBuilder` | `CompassWidgetBuilder?` | Default compass | Builds the compass from its bearing and reset callback. |
| `logoEnabled` | `bool` | `false` | Displays the MapLibre logo when its builder is available. |
| `logoViewPosition` | `LogoViewPosition?` | Bottom left | Positions the logo. |
| `logoViewMargins` | `Point<num>?` | `(8, 8)` | Sets logo insets in logical pixels. |
| `logoBuilder` | `WidgetBuilder?` | Default logo | Builds the MapLibre logo. |
| `attributionButtonEnabled` | `bool` | `true` | Displays the attribution button. |
| `attributionButtonPosition` | `AttributionButtonPosition?` | Bottom right | Positions the attribution button. |
| `attributionButtonMargins` | `Point<num>?` | `(8, 8)` | Sets attribution-button insets in logical pixels. |
| `onAttributionLinkTap` | `AttributionLinkCallback?` | `null` | Handles links selected in the default attribution dialog. |
| `attributionButtonBuilder` | `AttributionButtonWidgetBuilder?` | Default button | Builds the attribution button. |
| `attributionDialogBuilder` | `WidgetBuilder?` | Default dialog | Builds the dialog opened by the attribution button. |
| `scaleControlEnabled` | `bool` | `false` | Displays a scale bar when its value can be calculated. |
| `scaleControlPosition` | `ScaleControlPosition` | Bottom left | Positions the scale bar. |
| `scaleControlUnit` | `ScaleControlUnit` | Metric | Selects metric or imperial distance. |
| `scaleControlMargins` | `Point<num>` | `(8, 8)` | Sets scale-bar insets in logical pixels. |
| `scaleControlMaxWidth` | `double` | `80` | Sets the maximum scale-bar width in logical pixels. |
| `scaleControlAvoidLogo` | `bool` | `true` | Moves the scale bar above a logo in the same bottom corner. |
| `scaleControlLogoOffset` | `double` | `27` | Sets the logo avoidance offset in logical pixels. |
| `scaleControlBuilder` | `ScaleControlWidgetBuilder?` | Default scale bar | Builds the scale bar from a `ScaleBarValue`. |

### Flutter widgets and custom GPU content

| Parameter | Type | Default | Description |
| --- | --- | --- | --- |
| `foregroundLoadColor` | `Color?` | Transparent | Value supplied to the loading builder. |
| `userLocation` | `MapUserLocation?` | `null` | Displays an application-supplied position with optional heading and horizontal accuracy. |
| `userLocationBuilder` | `MapUserLocationWidgetBuilder?` | Default location marker | Builds a location marker from adopted frame geometry. Return `null` to hide it. |
| `overlayBuilder` | `MapOverlayWidgetBuilder?` | `null` | Builds interactive Flutter content from adopted frame metadata. |
| `loadingBuilder` | `MapLoadingWidgetBuilder?` | Default overlay | Builds the widget displayed while a style loads. |
| `errorBuilder` | `MapErrorWidgetBuilder?` | `ErrorWidget` | Builds the replacement widget when map creation fails. |
| `symbolIconBuilder` | `SymbolWidgetBuilder?` | Style sprite | Builds every placed symbol icon as a Flutter widget. Return `null` to hide one. |
| `symbolTextBuilder` | `SymbolWidgetBuilder?` | Style text | Builds every placed symbol label as a Flutter widget. Return `null` to hide one. |
| `symbolFadeDuration` | `Duration` | 150 ms | Controls symbol fade-in and fade-out. |
| `symbolCullingPadding` | `EdgeInsets` | 120 horizontal, 60 vertical | Keeps symbols built slightly outside the viewport. |
| `symbolCompositingMode` | `SymbolCompositingMode` | `interleaved` | Preserves style layer order or uses a faster single-surface overlay. |
| `gpuMapRenderCallback` | `MapLibreGpuRenderCallback?` | `null` | Records geographic GPU geometry inside the map's 3D sequence with shared depth. |
| `gpuRenderCallback` | `MapLibreGpuRenderCallback?` | `null` | Records a final Flutter GPU overlay above the map. |
| `gpuRepaint` | `Listenable?` | `null` | Requests new frames for animated custom GPU content. |
| `gpuOverlayDepthMode` | `MapLibreGpuDepthMode` | `isolated` | Selects isolated or shared depth for the final GPU overlay. |
| `fillExtrusionRendererBuilder` | `FillExtrusionRendererBuilder?` | `null` | Customizes 3D building layers. See [Customizing 3D buildings](#customizing-3d-buildings). |

On a flat map, GPU callbacks receive a `MapLibreGpuMapTransform.viewProjectionMatrix` with
normalized depth from 0 at the near plane to 1 at the far plane, matching the
map's shared depth buffer. Use this matrix directly in Flutter GPU vertex
shaders without another OpenGL depth conversion. Its X/Y inputs are
origin-relative world pixels, and its Z input is altitude in meters.

## MapLibreMapController

The controller is used to change a map after it has been created. Save the
instance received by `onMapCreated` for later use.

### Style and layers

| Method | Description |
| --- | --- |
| `setStyle(styleString)` | Starts loading a style URL, JSON document, file, or Flutter asset. |
| `setProjection(projection)` | Changes the loaded style's projection without reloading its sources. |
| `getStyle()` | Returns the active style JSON when available. |
| `getLayerIds()` | Returns the IDs of the loaded style layers. |
| `getSourceIds()` | Returns the IDs of the loaded style sources. |
| `getSourceAttributions()` | Returns unique source attribution strings. |
| `setLayerVisibility(layerId, visible)` | Shows or hides a loaded layer. |
| `getLayerVisibility(layerId)` | Returns layer visibility, or `null` when the layer does not exist. |
| `addFillExtrusionLayer(...)` | Adds a `maplibre_gl`-compatible fill-extrusion layer. |
| `addHeatmapLayer(...)` | Adds a heatmap layer from point features in an existing source. |
| `addHillshadeLayer(...)` | Adds shaded relief from an existing raster-dem source. |
| `addCircleLayer(...)` | Adds a circle layer, such as cluster bubbles, from an existing source. |
| `addSymbolLayer(...)` | Adds a symbol layer whose placed icons and text are Flutter widgets. |
| `addLayer(...)` | Adds a circle, fill-extrusion, heatmap, hillshade, or symbol layer from a `LayerProperties` object. |
| `setLayerProperties(layerId, properties)` | Updates the properties of a loaded layer. |
| `removeLayer(layerId)` | Removes a loaded layer. |
| `setFilter(layerId, filter)` | Applies a JSON-compatible filter and throws when the layer is missing. |
| `setLayerFilter(layerId, filter)` | Applies a JSON filter string and reports whether the layer was found. |
| `getFilter(layerId)` | Returns the parsed filter for a layer. |

### Sources and features

| Method | Description |
| --- | --- |
| `addSource(sourceId, properties)` | Adds a source. Inline GeoJSON data is parsed off the UI thread. |
| `addGeoJsonSource(sourceId, geojson)` | Adds a GeoJSON source with decoded data. |
| `setGeoJsonSource(sourceId, geojson)` | Replaces GeoJSON data. Overlapping updates apply only the latest. |
| `setGeoJsonSourceBytes(sourceId, bytes)` | Supplies an encoded UTF-8 document. Keep the bytes unchanged until the update completes. |
| `removeSource(sourceId)` | Removes a source that no layer uses. |
| `queryRenderedFeatures(point, layerIds, filter)` | Returns the GeoJSON features rendered at a logical pixel. |
| `queryRenderedFeaturesInRect(rect, layerIds, filter)` | Returns the GeoJSON features rendered inside a logical rectangle. |
| `querySourceFeatures(sourceId, sourceLayerId, filter)` | Returns loaded source features, including those outside the viewport. |
| `getClusterExpansionZoom(sourceId, clusterId)` | Returns the zoom at which a cluster splits apart. |
| `getClusterChildren(sourceId, clusterId)` | Returns the direct children of a cluster. |
| `getClusterLeaves(sourceId, clusterId, limit: ..., offset: ...)` | Returns a page of the original points in a cluster. |

### Camera and coordinates

| Method or property | Description |
| --- | --- |
| `cameraPosition` | Latest camera position cached by the controller. |
| `isCameraMoving` | Whether a programmatic camera transition is active. |
| `moveCamera(update)` | Applies a camera update immediately. |
| `animateCamera(update, duration: ...)` | Animates to a camera update. |
| `easeCamera(update, duration: ..., interpolation: ...)` | Applies a camera update with configurable easing. |
| `queryCameraPosition()` | Refreshes and returns the current camera position. |
| `toScreenLocation(latLng)` | Converts a geographic coordinate to logical screen pixels. |
| `toScreenLocationBatch(latLngs)` | Converts multiple geographic coordinates in one call. |
| `toScreenOffset(latLng)` | Synchronous `Offset` version of `toScreenLocation`. |
| `toScreenOffsets(latLng, padding: ..., includeOccluded: false)` | Returns visible viewport positions, including wrapped copies on a flat map. |
| `isGlobeRendering` | Whether the map is rendering the globe or blending into Mercator. |
| `isCoordinateOccluded(latLng)` | Whether a point is behind the globe's horizon, independent of viewport bounds. |
| `toLatLng(screenLocation)` | Converts logical screen pixels to a geographic coordinate. |
| `toLatLngOffset(screenLocation)` | Synchronous `Offset` version of `toLatLng`. |
| `getVisibleRegion()` | Returns the current visible geographic bounds. |
| `getMetersPerPixelAtLatitude(latitude)` | Returns map resolution at a latitude. |
| `setCameraBounds(...)` | Animates the camera to fit geographic bounds. |
| `updateContentInsets(...)` | Updates camera padding in logical pixels. |
| `resetNorth()` | Resets the camera bearing to north. |
| `getPlacedLabels()` | Returns the latest native label-placement snapshot. |
| `isMapIdle` | Whether the native map had no pending work after its last frame. This does not include Flutter fling animation. |
| `isRenderingPaused` | Whether rendering has been explicitly paused on this map. |
| `setRenderingPaused(paused: ...)` | Pauses or resumes rendering while keeping the last completed display. |

## Project status

This package is in beta. APIs and runtime behavior may change. Please report
bugs and Android device compatibility results in
[GitHub Issues](https://github.com/hyshu/maplibre_flutter_gpu/issues).

This independent community project is not affiliated with or endorsed by
the MapLibre organization.
