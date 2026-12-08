part of '../resource_cache.dart';

/// Each native texture generation owns one immutable slice until its page is
/// evicted. Submitted draw commands can continue sampling an evicted page.
class _RasterTexturePages {
  final tiles =
      <GpuTextureCacheKey, ({_RasterTexturePage page, GpuTextureEntry tile})>{};
  final open = <(int, int), _RasterTexturePage>{};
  var nextPageId = -1;

  void remove(_RasterTexturePage page) {
    for (final key in page.keys) {
      tiles.remove(key);
    }
    final size = (page.texture.width, page.texture.height);
    if (identical(open[size], page)) open.remove(size);
  }

  void clear() {
    tiles.clear();
    open.clear();
  }
}

class _RasterTexturePage(
  super.texture,
  super.lengthInBytes,
  final GpuTextureCacheKey cacheKey,
  final _RasterTexturePages owner,
) extends GpuTextureEntry {
  final keys = <GpuTextureCacheKey>[];

  void detach() => owner.remove(this);
}

/// Stores raster tiles in pages charged at their full allocated size.
extension RasterTextureCache on GpuResourceCache {
  /// Returns a sampled tile or null when its page would exceed the budget.
  ///
  /// Requires array texture support and positive dimensions. [pixels] supplies
  /// tightly packed RGBA8 data that remains valid until this call returns.
  /// Each native generation is uploaded once while its page remains cached.
  GpuTextureEntry? rasterTexture(
    GpuTextureCacheKey key, {
    required int width,
    required int height,
    required Uint8List Function() pixels,
  }) {
    final cached = _rasterPages.tiles[key];
    if (cached != null) {
      cached.page.lastUsed = _frame;
      timingMetrics.recordTextureLookup(hit: true);

      return cached.tile;
    }

    final bytes = width * height * 4;
    // Bound unused capacity in the last page for each tile size.
    final pageBudget = _budget.textureBytes.clamp(0, 4 * 1024 * 1024);
    final layers = (pageBudget ~/ bytes).clamp(0, 16);
    if (layers < 2) return null;
    final size = (width, height);
    var page = _rasterPages.open[size];
    final watch = Stopwatch()..start();
    if (page == null || page.lengthInBytes > pageBudget) {
      final texture = gpu.gpuContext.createTexture(
        .devicePrivate,
        width,
        height,
        textureType: .texture2DArray,
        layerCount: layers,
        enableRenderTargetUsage: false,
      );
      // Native texture IDs are unsigned. Negative IDs belong to whole pages.
      final pageKey = (textureId: _rasterPages.nextPageId--, textureVersion: 0);
      page = _RasterTexturePage(texture, layers * bytes, pageKey, _rasterPages);
    }
    final slice = page.keys.length;
    page.texture.overwrite(ByteData.sublistView(pixels()), slice: slice);
    final tile = GpuTextureEntry(page.texture, bytes, arraySlice: slice);
    page.keys.add(key);
    _rasterPages.tiles[key] = (page: page, tile: tile);
    if (slice == 0) storeTexture(page.cacheKey, page);
    page.lastUsed = _frame;
    if (page.keys.length < page.texture.layerCount) {
      _rasterPages.open[size] = page;
    } else {
      _rasterPages.open.remove(size);
    }
    timingMetrics.recordTextureLookup(hit: false);
    timingMetrics.recordTextureUpload(
      micros: watch.elapsedMicroseconds,
      bytes: bytes,
    );

    return tile;
  }
}
