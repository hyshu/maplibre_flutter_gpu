# Source layout

The public Dart entry point is `lib/maplibre_flutter_gpu.dart`. It exposes map
widgets, controllers, camera values, symbols, and sprite APIs. Implementation
libraries live under `lib/src`. Parts keep private implementation types inside
their owning library while separating responsibilities into files.

| Location | Responsibility |
| --- | --- |
| `lib/src/controller/` | Application camera, style, source, and feature query operations. |
| `lib/src/geo/` | Camera values, geographic bounds, and constraints. |
| `lib/src/state/` | Viewport changes, style sessions, render scheduling, and gestures. |
| `lib/src/widgets/map/` | Map lifecycle, layer composition, gesture region, and GPU image ownership. |
| `lib/src/widgets/controls/` | Control options, attribution, compass, logo, and scale bar presentation. |
| `lib/src/widgets/symbols/` | Symbol identity, fades, projection, layout, text, and icon rendering. |
| `lib/src/labels/` | Placement snapshots, reconciliation, and ordering of symbol and GPU layers. |
| `lib/src/sprites/` | Atlas loading, icon metadata, stretch geometry, and sprite painting. |
| `lib/src/frame/` | Draw-command admission, GPU state, pass planning, uniform packing, and vertex formats. |
| `lib/src/gpu/` | Command decoding, resource uploads, uniforms, prepared graphs, caches, and pass execution. |
| `lib/src/native/bindings/` | FFI operations grouped by native capability. |
| `lib/src/native/labels/` | Binary label records, cached static content, placement data, and blob decoding. |
| `native/src/` | Native session lifecycle, camera operations, projection, frame publication, and style mutation. |
| `native/src/labels/` | Label ABI definitions, encoding, session caches, and publication. |
| `e2e/visual/shared/lib/src/` | Visual test configuration, scenes, local assets, font setup, capture, and performance probes. |

The map state owns the bridge, renderer, controller, and compositing resources.
The renderer coordinates command decoding, resource caches, uniform uploads,
and render passes. Decoded command views borrow native memory and must remain
inside the acquired frame snapshot's lifetime. The final GPU stratum releases
the shared snapshot after all strata have recorded their work.

Label content and placement have different lifetimes. Static records cache
strings, formatting, and evaluated style values. Placement records supply
frame-specific anchors, paths, and transforms. Full static decoding and scalar
refresh share the same scalar reader, so their field mappings stay aligned.

`native/cmake/bridge_sources.cmake` and
`native/scripts/packaging/darwin_common.sh` list native compilation units.
`tool/gen_abi.dart` reads the native ABI definitions and generates
`lib/src/native/abi_generated.dart`. Update these together when moving native
sources or changing binary layouts.

Behavior tests live in `test/` and each example or visual harness package.
Native, shader, and ABI contracts that require source inspection use the narrow
file sets in `test/support/source_files.dart`. Update the relevant set when
moving its implementation. `tool/ci/quality.sh` runs package tests, coverage,
formatting, and analysis across the repository.

## Depth and stencil storage

A single GPU stratum without custom GPU callbacks can discard its depth and
stencil contents at the end of a native pass. On iOS this pass uses a
transient attachment. Its first logical pass clears both aspects, including
when the frame only clears the surface. Later logical passes share the same
native pass. The attachment is never sampled or stored.

Multiple strata, custom GPU callbacks and separate pass submissions use
private storage. If transient allocation or pass creation fails synchronously,
the renderer retries with private storage and retains that choice. A private
attachment failure selects the existing fallback without depth or stencil.

## Tile batching

MapLibre exports one draw command per tile and layer, each clipped by a stencil
reference that the tile's clipping mask wrote earlier in the frame. The native
bridge replaces consecutive commands of one layer that share a pipeline, paint,
and texture with one command over concatenated geometry
(`native/src/commands/tile_batches.cpp`). The concatenated bytes are cached by
their member identities and published under a stable buffer id, so Dart keeps
the device buffers while the tile set is unchanged.

A batched command carries the `TileBatched` flag. Its drawable payload holds
every member's drawable UBO followed by eight-byte entries of vertex start and
clip reference, and its tile property payload holds one block per member. The
Dart renderer sizes batched uniform ranges for `RendererUboAbi.tileBatchMembers`
members, packs each member like a per-tile command, and fills `TileBatchUBO`
with the mask size, member count, vertex starts, and clip references. Batched
vertex shaders select their member from `gl_VertexIndex`; batched fragment
shaders sample the tile mask, a texture holding each tile's clip reference that
`_TileMaskPass` renders once per native frame from the frame's clipping mask
commands, and discard fragments outside their tile. MapLibre renders masks
again mid-frame when a layer group's tiles differ from the masks in the
stencil. `planTileMasks` walks the commands once and assigns texture slots to
the mask groups sampled by batched draws. The renderer releases excess slots
after 60 consecutive frames of lower demand. The generated shader variants
come from `tool/gen_tile_batch_shaders.py`.

The clip reference occupies only the red channel. On iOS and Android the
renderer uses R8 when Flutter GPU supports R8 render targets. Android also
requires texture arrays to exclude Impeller GLES, which accepts the query but
cannot render this pass to R8. A synchronous R8 failure retries all groups
in RGBA8 and keeps that format for the renderer's lifetime. Other platforms
use RGBA8.

A frame with a mid-frame stencil clear, fill-extrusion, raster, pattern,
heatmap, or hillshade commands keeps those commands per tile. Batching is
enabled by Dart at initialization and can be disabled with
`--dart-define=MAPLIBRE_TILE_BATCHING=false`.

## Android symbol layer reuse

Android wraps each symbol stratum in `MapSymbolLayer` by default. Set
`--dart-define=MAPLIBRE_REUSE_SYMBOL_LAYERS=false` to disable reuse.
Other platforms retain the ordinary composition path. Reuse requires
both exact default builder functions. Custom or wrapped builders and null
builders receive ordinary overlay updates.

Each wrapper retains the actual `MapSymbolOverlay` widget it returned and its
immutable placement snapshot. Incoming symbols are compared with that retained
baseline, which does not advance on a reuse hit. Geographic anchors, native
center offsets and projected positions may differ. Ordered identities,
component availability, visibility, content, paint, dimensions, paths, and
atlas identity must match. A new fade replaces the snapshot. Point text can
follow a changing nonidentity transform through the live source while its
shaped content stays inside a repaint boundary. Crossing the identity
transform requires a fresh check for pixel alignment. Source, layer, viewport,
relayout notifier and overlay options must also match.

A hit returns the same child and notifies it to read current positions from the
live label source. A miss replaces the widget configuration through the normal
Flutter update path, preserving compatible overlay State. Culling can still
rebuild the retained child, and fades, pause behavior, inherited dependencies
and text-settle timers remain active. Custom builders keep current placement
data and tap closures through ordinary updates. The wrapper owns one retained
baseline and one local notifier per live stratum, with no snapshot history or
native frame lease.

`--dart-define=MAPLIBRE_SYMBOL_LAYER_REUSE_DIAGNOSTICS=true` separately enables
cumulative reuse counters in the internal `SymbolProfileCounters` API. It is
disabled by default and requires Android reuse plus a debug or profile build.
It records wrapper checks, hits, exclusive miss reasons, entry counts,
baseline mounts and forwarded upstream relayout notifications. Entry counts
sum the current symbol list length at each decision and include repeated
observations. A hit does not prove that culling, layout or paint was skipped.

The elapsed microsecond counter covers the synchronous reuse comparison only.
It excludes counter updates, notifications, widget replacement and later
rendering work. Record counter differences at measurement boundaries and keep
diagnostic runs separate from clean performance comparisons. These decisions
refer to the installed child baseline, unlike the separate label projection
classifier below. Neither counter set measures presentation or guarantees a
frame-rate improvement.

## Android label update diagnostics

`--dart-define=MAPLIBRE_LABEL_UPDATE_DIAGNOSTICS=true` enables classification
after each label projection on Android. It is disabled by default. The internal
`LabelUpdateDiagnostics.snapshot()` API returns cumulative isolate counters.
It does not change rendering or the decision to rebuild symbol overlays.

Each map retains only its previous copied scalar snapshot. Nested font,
formatting, and path values are copied. No placement object, atlas, image,
native buffer, or GPU resource is retained. Reset discards the map's comparison
baseline while preserving cumulative counters.

The classifier compares the complete ordered label set and each layer in the
union of previous and current layers. Allowed anchor changes are geographic
coordinates, native center offsets, and projected positions. Membership,
component availability, order, fading, style, content, atlas identity, affine
transforms, sizes, and paths reject anchor-only classification. Even data for
absent components is compared, making this a conservative opportunity check.

Observations are label projections, not presented frames or overlay builds.
Layers have independent outcomes, and rejection reasons can overlap. Eligible
observations do not establish unchanged culling, GPU stratum topology, or custom
builder output. The `nativeChanged` counter families restrict comparisons to
changed native placement versions, excluding projections that already use the
position-only update path. Entry totals weight outcomes by current reconciled
label counts, including fading labels. Record cumulative reads at measurement
boundaries and keep these results separate from clean performance runs.
`comparisonMicros` measures
elapsed capture, comparison, and tally work, not CPU utilization.

## Android tile observer diagnostics

The Android CMake option `MAPLIBRE_ANDROID_TILE_DIAGNOSTICS` defaults to `OFF`.
Set it to `ON` when configuring a diagnostic native build to log tile events
from `SimpleObserver::onTileAction`. The definition applies only to the bridge
target. It does not change native core settings, cache policy, or repaint
behavior. When disabled, the formatter and observer trace state are excluded
from compilation. Restore `OFF` explicitly when reusing a diagnostic CMake
build directory.

Each `MapTileTrace` Android log message contains one JSON object with schema
version 1. All tile operations are recorded before the observer's existing
`EndParse` handling.

| Fields | Meaning |
| --- | --- |
| `session`, `event` | A unique observer serial within the process and its event sequence, starting at 1. Serials do not depend on allocator addresses. |
| `time_ns`, `clock_ok` | `CLOCK_MONOTONIC` nanoseconds at the observer callback. A failed clock read reports zero and `false`. |
| `operation`, `op` | The operation name and numeric `TileOperation` value, including cancellation, errors, and `NullOp`. |
| `z`, `x`, `y`, `overscaled_z`, `wrap` | The canonical and overscaled tile identity. Keep the source and session when grouping events. |
| `source_hex`, `source_bytes`, `source_truncated` | Lowercase hexadecimal source bytes, the original byte length, and whether the 512-byte encoding limit was exceeded. Hex preserves arbitrary identifiers on one bounded log line. |

Reject truncated source identities and failed clock reads when correlating
events. Check event sequences for missing records. A contiguous observed
sequence does not prove that the beginning or end of a capture is complete.
The observer serial identifies a map observer, not a style revision or tile
request generation.

`RequestedFromCache` and `LoadFromCache` describe the raw FileSource cache.
They do not report hits in the decoded tile retention cache. A cache request
can be followed by a network request in the same load cycle, and a network
response can be unchanged without triggering parsing. `StartParse` can follow
either new data or changed layers and is coalesced while work is pending.
`EndParse` marks an accepted layout result. These notifications neither count
every worker parse nor prove that repeated tile IDs used identical payloads.
Their intervals include scheduling and dependencies, so they are not worker
CPU durations.

Keep these recordings separate from performance measurements. Logging adds
work, and CPU values from a trace build must not be used to claim a performance
improvement or regression.
