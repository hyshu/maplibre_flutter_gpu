# Map clusters

This sample clusters historical earthquakes from a GeoJSON source over the
OpenFreeMap Positron basemap.

- Adds a clustered source with `addSource` and `GeojsonSourceProperties`, and
  aggregates the strongest magnitude of each cluster with `clusterProperties`.
- Draws cluster bubbles, counts, and single earthquakes with `addCircleLayer`
  and `addSymbolLayer`.
- Zooms into a tapped cluster with `queryRenderedFeatures` and
  `getClusterExpansionZoom`, and shows the details of a tapped earthquake.
- Filters by magnitude with `setGeoJsonSource`, which parses the new data off
  the UI thread.
- Recreates the source with `removeSource` when the cluster radius changes.
- Optionally builds cluster bubbles as Flutter widgets with
  `symbolTextBuilder`, using `LabelData.featureId` as the cluster ID.

The historical USGS earthquake sample comes from the
[MapLibre cluster example](https://maplibre.org/maplibre-gl-js/docs/examples/create-and-style-clusters/).
The basemap comes from [OpenFreeMap](https://openfreemap.org/quick_start/), using
[OpenStreetMap data](https://www.openstreetmap.org/copyright).
The data sources require internet access and no API key.
