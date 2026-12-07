import 'dart:ffi';

import 'package:flutter/foundation.dart';
import 'package:flutter_gpu/gpu.dart' as gpu;

import '../frame/draw_flags.dart';
import '../native/draw_command.dart';
import 'buffer_accounting.dart';
import 'resource_cache.dart';

/// A view over the [byteLength] bytes native owns at [dataAddress].
///
/// The bytes are borrowed rather than copied and remain valid only until the
/// native frame that exported them ends. Callers must upload them before
/// returning.
Uint8List _nativeBytes(int dataAddress, int byteLength) =>
    Pointer<Uint8>.fromAddress(dataAddress).asTypedList(byteLength);

/// Copies [bytes] into a fresh device buffer.
GpuBufferEntry _uploadBuffer(Uint8List bytes) => .new(
  accountGpuBuffer(
    gpu.gpuContext.createDeviceBufferWithCopy(ByteData.sublistView(bytes)),
  ),
  bytes.lengthInBytes,
);

// A standard raster vertex repeats the tile corner as its texture coordinates.
const _tileCorners = [(0, 0), (8192, 0), (0, 8192), (8192, 8192)];
final _rasterQuadVertices = [
  for (final (x, y) in _tileCorners) ...[x, y, x, y],
];

/// Resolves native geometry and pixels into frame-owned or cached GPU resources.
///
/// Native data is borrowed only while each call uploads its contents.
final class GpuCommandResources {
  /// Uses [resourceCache] for persistent resources and upload metrics.
  GpuCommandResources(GpuResourceCache resourceCache)
    : _resourceCache = resourceCache;

  final GpuResourceCache _resourceCache;
  late final _supportsTextureArrays = gpu.gpuContext.doesSupportTextureArrays;

  /// Returns cached geometry or uploads it using the shader's GPU layout.
  GpuBufferEntry cachedVertexBuffer(
    int bufferId,
    int bufferVersion,
    int dataAddress,
    int vertexCount,
    int sourceStride,
    int shader,
    int flags,
  ) {
    final cacheKey = (
      bufferId: bufferId,
      bufferVersion: bufferVersion,
      dataAddress: dataAddress,
      vertexCount: vertexCount,
      sourceStride: sourceStride,
      shader: shader,
      gpuStride: gpuVertexStride(shader, flags),
    );
    var cached = _resourceCache.vertexBuffer(cacheKey);
    if (cached != null) return cached;
    final repackStopwatch = Stopwatch()..start();
    final uploaded = _resourceCache.withRepackedVertices(
      sourceAddress: dataAddress,
      vertexCount: vertexCount,
      sourceStride: sourceStride,
      shader: shader,
      flags: flags,
      upload: (vertices) {
        _resourceCache.timingMetrics.recordRepack(
          micros: repackStopwatch.elapsedMicroseconds,
        );
        final uploadStopwatch = Stopwatch()..start();
        final entry = _resourceCache.uploadCachedBuffer(
          vertices,
          isFillExtrusion: shader == ShaderType.fillExtrusion,
        );
        _resourceCache.timingMetrics.recordVertexUpload(
          micros: uploadStopwatch.elapsedMicroseconds,
          bytes: vertices.lengthInBytes,
        );

        return entry;
      },
    );
    if (shader == ShaderType.raster && vertexCount == 4 && sourceStride == 8) {
      uploaded.isRasterTileQuad = listEquals(
        _nativeBytes(dataAddress, 32).buffer.asInt16List(0, 16),
        _rasterQuadVertices,
      );
    }
    _resourceCache.storeVertexBuffer(cacheKey, uploaded);

    return uploaded;
  }

  /// Returns cached 16-bit indices or uploads their current native generation.
  GpuBufferEntry cachedIndexBuffer(
    int bufferId,
    int bufferVersion,
    int dataAddress,
    int indexCount,
    int shader,
  ) {
    final cacheKey = (
      bufferId: bufferId,
      bufferVersion: bufferVersion,
      dataAddress: dataAddress,
    );
    var cached = _resourceCache.indexBuffer(cacheKey);
    if (cached != null) return cached;
    final bytes = _nativeBytes(dataAddress, indexCount * 2);
    final uploadStopwatch = Stopwatch()..start();
    cached = _resourceCache.uploadCachedBuffer(
      bytes,
      isFillExtrusion: shader == ShaderType.fillExtrusion,
    );
    _resourceCache.timingMetrics.recordIndexUpload(
      micros: uploadStopwatch.elapsedMicroseconds,
      bytes: bytes.lengthInBytes,
    );
    if (shader == ShaderType.raster && indexCount == 6) {
      cached.isRasterTileQuad = listEquals(
        bytes.buffer.asUint16List(bytes.offsetInBytes, 6),
        const [0, 1, 2, 1, 2, 3],
      );
    }
    _resourceCache.storeIndexBuffer(cacheKey, cached);

    return cached;
  }

  /// Uploads frame-owned 16-bit indices without retaining them in the cache.
  GpuBufferEntry frameIndexBuffer(int dataAddress, int byteLength) {
    final bytes = _nativeBytes(dataAddress, byteLength);
    final uploadStopwatch = Stopwatch()..start();
    final uploaded = _uploadBuffer(bytes);
    _resourceCache.timingMetrics.recordIndexUpload(
      micros: uploadStopwatch.elapsedMicroseconds,
      bytes: bytes.lengthInBytes,
      frameOwned: true,
    );

    return uploaded;
  }

  /// Uploads frame-owned geometry, repacking only when its stride differs.
  GpuBufferEntry frameVertexBuffer(
    int dataAddress,
    int vertexCount,
    int sourceStride,
    int shader,
    int flags,
  ) {
    final repackStopwatch = sourceStride == gpuVertexStride(shader, flags)
        ? null
        : (Stopwatch()..start());

    return _resourceCache.withRepackedVertices(
      sourceAddress: dataAddress,
      vertexCount: vertexCount,
      sourceStride: sourceStride,
      shader: shader,
      flags: flags,
      upload: (vertices) {
        if (repackStopwatch != null) {
          _resourceCache.timingMetrics.recordRepack(
            micros: repackStopwatch.elapsedMicroseconds,
          );
        }
        final uploadStopwatch = Stopwatch()..start();
        final uploaded = _uploadBuffer(vertices);
        _resourceCache.timingMetrics.recordVertexUpload(
          micros: uploadStopwatch.elapsedMicroseconds,
          bytes: vertices.lengthInBytes,
          frameOwned: true,
        );

        return uploaded;
      },
    );
  }

  /// Gets or creates a GPU texture for exported native pixel data.
  ///
  /// One-channel data uploads as R8. Four-channel data uploads as RGBA8.
  GpuTextureEntry? textureForCommand(
    int textureId,
    int textureVersion,
    int dataAddress,
    int width,
    int height,
    int channels, {
    required bool rasterQuad,
  }) {
    if (dataAddress == 0 ||
        width <= 0 ||
        height <= 0 ||
        (channels != 1 && channels != 4)) {
      return null;
    }
    final cacheKey = (textureId: textureId, textureVersion: textureVersion);
    if (rasterQuad && channels == 4 && _supportsTextureArrays) {
      try {
        final tile = _resourceCache.rasterTexture(
          cacheKey,
          width: width,
          height: height,
          pixels: () => _nativeBytes(dataAddress, width * height * channels),
        );
        if (tile != null) return tile;
      } on Exception catch (error) {
        debugPrint('[GpuRenderer] raster texture array upload failed: $error');
      }
    }
    final cached = _resourceCache.texture(cacheKey);
    if (cached != null) return cached;
    try {
      final uploadStopwatch = Stopwatch()..start();
      final texture = gpu.gpuContext.createTexture(
        gpu.StorageMode.hostVisible,
        width,
        height,
        format: channels == 1
            ? gpu.PixelFormat.r8UNormInt
            : gpu.PixelFormat.r8g8b8a8UNormInt,
        enableRenderTargetUsage: false,
        enableShaderReadUsage: true,
      );
      final byteLength = width * height * channels;
      final bytes = Pointer<Uint8>.fromAddress(dataAddress)
          .asTypedList(byteLength);
      texture.overwrite(ByteData.sublistView(bytes));
      _resourceCache.timingMetrics.recordTextureUpload(
        micros: uploadStopwatch.elapsedMicroseconds,
        bytes: byteLength,
      );
      final entry = GpuTextureEntry(texture, byteLength);
      _resourceCache.storeTexture(cacheKey, entry);

      return entry;
    } catch (e) {
      debugPrint(
        '[GpuRenderer] texture upload failed '
        '($width x $height ch=$channels): $e',
      );

      return null;
    }
  }
}
