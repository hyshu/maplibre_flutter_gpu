part of '../renderer.dart';

/// Renders each tile's clip reference into a texture that batched draws
/// sample instead of testing the stencil attachment.
///
/// The masks are rendered once per native frame from the frame's clipping
/// mask commands and shared by every stratum. A frame holds one texture per
/// clipping-mask group, because MapLibre renders masks again mid-frame when a
/// layer group's tiles differ from the masks already in the stencil, and a
/// batched draw must clip against the masks that were current when it was
/// emitted. Only sampled groups need a texture.
final class _TileMaskPass {
  final _textures = <gpu.Texture>[];
  late gpu.PixelFormat _format = tileMaskFormat(
    platform: defaultTargetPlatform,
    supportsTextureArrays: gpu.gpuContext.doesSupportTextureArrays,
    supportsR8Target: gpu.gpuContext.supportsTextureFormat(
      .r8UNormInt,
      renderTarget: true,
    ),
  );
  var _underusedFrames = 0;
  var _width = 0;
  var _height = 0;
  var _renderedFrameSequence = -1;

  /// Renders the masks of [frameSequence] when a batched entry exists and
  /// they were not rendered for this frame yet, and records each entry's
  /// [DrawEntry.tileMaskGroup]. Empty plans also count once per frame.
  void prepare({
    required int frameSequence,
    required List<DrawEntry> entries,
    required FrameBinder binder,
    required FramePassExecutor executor,
    required int width,
    required int height,
  }) {
    if (_renderedFrameSequence == frameSequence &&
        _width == width &&
        _height == height) {
      return;
    }
    final ranges = planTileMasks(entries);
    while (true) {
      try {
        if (!_ensureTextures(ranges.length, width, height)) return;
        if (ranges.isNotEmpty) _record(ranges, entries, binder, executor);
        _renderedFrameSequence = frameSequence;
        break;
      } on Exception catch (error) {
        if (_format != .r8UNormInt) rethrow;
        // A driver can reject the target when recording or submitting it.
        // Replay every group before any map draw samples the replacement.
        debugPrint('[GpuRenderer] retrying tile masks in RGBA8: $error');
        _format = .r8g8b8a8UNormInt;
        _textures.clear();
      }
    }
  }

  void _record(
    List<({int start, int end})> ranges,
    List<DrawEntry> entries,
    FrameBinder binder,
    FramePassExecutor executor,
  ) {
    final pipeline = binder.pipelineForKey(RenderPipelineKey.tileMaskId);
    // Impeller Vulkan opens the native pass at creation and ends it on
    // submit. Each target needs its own command buffer to avoid nesting.
    var runs = 0;
    var draws = 0;
    for (var group = 0; group < ranges.length; group += 1) {
      final commands = gpu.gpuContext.createCommandBuffer();
      final pass = commands.createRenderPass(
        gpu.RenderTarget(
          colorAttachments: [
            gpu.ColorAttachment(
              texture: _textures[group],
              loadAction: .clear,
              storeAction: .store,
              clearValue: vector_math.Vector4(0, 0, 0, 1),
            ),
          ],
        ),
      );
      pass.setColorBlendEnable(false);
      pass.setDepthWriteEnable(false);
      final range = ranges[group];
      var index = range.start;
      while (index < range.end) {
        final entry = entries[index];
        if (entry.vertexBuffer == null || entry.indexBuffer == null) {
          index++;
          continue;
        }
        final start = index++;
        while (index < range.end &&
            entries[index].drawMode == entry.drawMode &&
            entries[index].vertexBuffer != null &&
            entries[index].indexBuffer != null) {
          index++;
        }
        runs++;
        draws += executor.drawRun(
          pass,
          pipeline,
          entries,
          start,
          index,
          binder,
          depthStencilTexture: null,
          propsAreRunConstant: false,
        );
      }
      commands.submit();
    }
    GpuProfileCounters.add(GpuProfileCounters.tileMaskRuns, runs);
    GpuProfileCounters.add(GpuProfileCounters.tileMaskDraws, draws);
    if (GpuProfileCounters.enabled) {
      GpuProfileCounters.add(
        GpuProfileCounters.tileMaskBytes,
        ranges.length * _width * _height * _format.bytesPerBlock,
      );
    }
  }

  /// Returns the mask texture of [group], or null when the frame has none.
  gpu.Texture? textureForGroup(int group) =>
      group >= 0 && group < _textures.length ? _textures[group] : null;

  bool _ensureTextures(int count, int width, int height) {
    if (_width != width || _height != height) {
      _textures.clear();
      _renderedFrameSequence = -1;
      _width = width;
      _height = height;
    }
    // Allow transient changes in tile coverage without retaining peak
    // full-resolution allocations for the rest of the map's lifetime.
    if (_textures.length <= count) {
      _underusedFrames = 0;
    } else if (++_underusedFrames >= 60) {
      _textures.length = count;
      _underusedFrames = 0;
    }
    while (_textures.length < count) {
      try {
        _textures.add(
          gpu.gpuContext.createTexture(
            .devicePrivate,
            width,
            height,
            format: _format,
            enableRenderTargetUsage: true,
            enableShaderReadUsage: true,
          ),
        );
      } catch (error) {
        if (_format == .r8UNormInt) rethrow;
        debugPrint('[GpuRenderer] tile mask texture unavailable: $error');
        _textures.clear();

        return false;
      }
    }
    return true;
  }

  void dispose() {
    _textures.clear();
    _width = 0;
    _height = 0;
    _renderedFrameSequence = -1;
  }
}
