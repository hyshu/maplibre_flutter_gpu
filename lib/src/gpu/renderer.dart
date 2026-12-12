import 'dart:ffi' hide Size;
import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';
import 'package:flutter_gpu/gpu.dart' as gpu;
import 'package:vector_math/vector_math.dart' as vector_math;

import '../frame/command_layout.dart';
import '../frame/draw_flags.dart';
import '../frame/frame_command_summary.dart';
import '../frame/hillshade_preparation_cache.dart';
import '../frame/offscreen_pass_plan.dart';
import '../frame/pipeline_key.dart';
import '../frame/render_pass_plan.dart';
import '../frame/style_pipeline_keys.dart';
import '../frame/ubo_abi.dart';
import '../native/abi_generated.dart';
import '../native/draw_command.dart';
import '../native/command_payload.dart';
import '../native/frame_metadata.dart';
import '../native/vertex_repack.dart';
import 'command_decoder.dart';
import 'cpu_profile.dart';
import 'gpu_profile_counters.dart';
import 'draw_entry.dart';
import 'fill_extrusion_customizer.dart';
import 'frame_binder.dart';
import 'frame_uniforms.dart';
import 'pass_executor.dart';
import 'pipeline_registry.dart';
import 'prepared_graph.dart';
import 'prepared_graph_metrics.dart';
import 'render_context.dart';
import 'renderer_diagnostics.dart';
import 'resource_cache.dart';
import 'tile_mask_plan.dart';
import 'style_layer_partition.dart';

export 'frame_uniforms.dart' show mapGlobalUniformValues;
export 'style_layer_partition.dart';

part 'renderer/prepared_frame.dart';
part 'renderer/graph_preparer.dart';
part 'renderer/frame_replay.dart';
part 'renderer/offscreen_passes.dart';
part 'renderer/tile_mask_pass.dart';

/// Decodes native draw commands and records them as Flutter GPU render passes.
class GpuFrameRenderer {
  final MapPipelineRegistry _pipelines;
  final GpuResourceCache _resourceCache;
  final _GpuFrameReplay _replay;
  final _uniforms = GpuFrameUniforms();
  var _commandLayerSummaryFrameSeq = -1;
  var _commandLayerSummaryAddress = 0;
  var _commandLayerSummaryCount = 0;
  var _commandLayerSummaryStride = 0;
  var _commandLayerIndices = const <int>{};
  late final _graphs = _GpuFrameGraphPreparer(_resourceCache);
  GpuPreparedFrame? _preparedFrame;
  var _resourceFrameNeedsFinalization = false;
  var _resourceCacheNeedsEviction = false;
  var zoom = 0.0;
  var frameSeq = 0;
  final _logSw = Stopwatch()..start();

  /// Creates a renderer with pipelines from [shaders].
  new({
    required gpu.ShaderLibrary shaders,
    GpuResourceCacheBudget cacheBudget = const GpuResourceCacheBudget(),
    NativeVertexRepack? nativeVertexRepack,
  }) : _pipelines = MapPipelineRegistry(shaders),
       _resourceCache = GpuResourceCache(
         budget: cacheBudget,
         nativeVertexRepack: nativeVertexRepack,
       ),
       _replay = _GpuFrameReplay(shaders),
       fillExtrusions = FillExtrusionCustomizer(shaders) {
    _pipelines.prewarmFillExtrusionPipelines();
  }

  /// Applies application renderers to fill-extrusion layers.
  ///
  /// It notifies listeners when the current frame should be replayed.
  final FillExtrusionCustomizer fillExtrusions;

  /// Applies resource retention limits without invalidating the current frame.
  void updateCacheBudget(GpuResourceCacheBudget budget) =>
      _resourceCache.updateBudget(budget);

  /// Returns the pipelines the layers of [styleJson] can draw with that do
  /// not exist yet.
  ///
  /// Creating them with [createPipeline] before a camera gesture first reveals
  /// a layer type keeps backend shader compilation out of that gesture.
  List<RenderPipelineKey> missingStylePipelines(String styleJson) =>
      _pipelines.missing(pipelineKeysForStyle(styleJson));

  /// Creates the pipeline for [key] when it does not exist yet.
  ///
  /// Cold shader compilation can take tens of milliseconds, so callers spread
  /// creation over idle time.
  void createPipeline(RenderPipelineKey key) {
    final stopwatch = Stopwatch()..start();
    if (_pipelines.prewarm([key]) == 0) return;
    debugPrint(
      '[GpuRenderer] created pipeline ${key.name} in '
      '${stopwatch.elapsedMicroseconds}us',
    );
  }

  /// Releases rebuildable resources after a platform memory warning.
  ///
  /// With [retainCurrentFrame], the prepared frame stays valid and keeps
  /// replaying, and only the resources it does not use are released. A visible
  /// map then pays for an eviction pass rather than for rebuilding the whole
  /// scene. Without it, previously prepared frames become invalid. Submitted
  /// GPU commands retain their buffers until completion, and the next
  /// preparation rebuilds the resources needed for the visible map.
  void reduceMemoryUse({bool retainCurrentFrame = false}) {
    if (retainCurrentFrame) {
      _graphs.releaseTemplates();
      fillExtrusions.reduceMemoryUse();
      _resourceCache.evictUnused();

      return;
    }
    _preparedFrame = null;
    _resourceFrameNeedsFinalization = false;
    _resourceCacheNeedsEviction = false;
    _graphs.dispose();
    _uniforms.dispose();
    _replay.dispose();
    fillExtrusions.reduceMemoryUse();
    _resourceCache.reduceMemoryUse();
  }

  /// Uses the map's 3D viewport range when sharing a prepared frame's depth.
  gpu.RenderPass createOverlayRenderPass(
    gpu.CommandBuffer commandBuffer,
    gpu.RenderTarget target, {
    GpuPreparedFrame? sharedDepthFrame,
  }) => _replay.createOverlayRenderPass(
    commandBuffer,
    target,
    depthFar: sharedDepthFrame?._depthFar3D ?? 1,
  );

  /// Returns style layers represented in [metadata] for the current frame.
  ///
  /// The native bytes are scanned once per renderer frame and shared by all
  /// compositing strata.
  Set<int> commandLayerIndices(FrameCommandMetadata metadata) {
    final address = metadata.commands.address;
    if (_commandLayerSummaryFrameSeq == frameSeq &&
        _commandLayerSummaryAddress == address &&
        _commandLayerSummaryCount == metadata.commandCount &&
        _commandLayerSummaryStride == metadata.commandStride) {
      return _commandLayerIndices;
    }
    _commandLayerSummaryFrameSeq = frameSeq;
    _commandLayerSummaryAddress = address;
    _commandLayerSummaryCount = metadata.commandCount;
    _commandLayerSummaryStride = metadata.commandStride;
    if (address == 0 ||
        metadata.commandCount <= 0 ||
        metadata.commandStride != DrawCommandAbi.size) {
      _commandLayerIndices = const {};

      return _commandLayerIndices;
    }
    _commandLayerIndices = frameCommandLayerIndices(
      commands: metadata.commands.cast<Uint8>().asTypedList(
        metadata.commandCount * metadata.commandStride,
      ),
      commandCount: metadata.commandCount,
      commandStride: metadata.commandStride,
      layerIndexOffset: DrawCommandAbi.layerIndex,
      expectedStride: DrawCommandAbi.size,
    );

    return _commandLayerIndices;
  }

  /// Returns the attachment for the frame, or null if depth is unavailable.
  /// Use [transient] only when one native pass clears and discards both aspects.
  gpu.Texture? prepareDepthStencilTexture(
    gpu.Texture colorTexture, {
    bool transient = false,
  }) => _replay.prepareDepthStencilTexture(colorTexture, transient: transient);

  /// Retries a rejected transient attachment with private storage. A rejected
  /// private attachment disables depth and stencil and returns null.
  gpu.Texture? retryDepthStencilTexture(
    gpu.Texture colorTexture,
    gpu.Texture rejected,
    Object error,
  ) => _replay.retryDepthStencilTexture(
    colorTexture,
    rejected.storageMode,
    error,
  );

  /// Refreshes one native frame and reuses its persistent graph when safe.
  ///
  /// All borrowed native data is copied before this returns. A nonzero
  /// [nativeGeneration] identifies the snapshot that can then be released.
  GpuPreparedFrame prepareFrame({
    required FrameCommandMetadata frameMetadata,
    required int physicalWidth,
    required int physicalHeight,
    required double logicalWidth,
    required double logicalHeight,
    required double devicePixelRatio,
    required List<GpuStyleLayerRange> layerRanges,
    MapLibreGpuMapTransform? mapTransform,
    int nativeGeneration = 0,
    bool advanceResourceFrame = true,
  }) {
    final profileClock = gpuCpuProfile.start();
    if (layerRanges.isEmpty) {
      throw ArgumentError.value(
        layerRanges,
        'layerRanges',
        'must not be empty',
      );
    }
    final safeDpr = devicePixelRatio.isFinite && devicePixelRatio > 0
        ? devicePixelRatio
        : 1.0;
    final key = (
      frameSequence: frameSeq,
      nativeGeneration: nativeGeneration,
      commandsAddress: frameMetadata.commands.address,
      payloadAddress: frameMetadata.payload.address,
      payloadSize: frameMetadata.payloadSize,
      commandCount: frameMetadata.commandCount,
      commandStride: frameMetadata.commandStride,
      physicalWidth: physicalWidth,
      physicalHeight: physicalHeight,
      logicalWidth: logicalWidth,
      logicalHeight: logicalHeight,
      devicePixelRatio: safeDpr,
    );
    final current = _preparedFrame;
    if (current != null && current._key == key) {
      if (advanceResourceFrame) beginFrameReplay();
      if (fillExtrusions.needsReapply) {
        fillExtrusions.reapply(current._graphState.graph.entries);
      }
      if (!_GpuFrameGraphPreparer._sameLayerRanges(
        current.layerRanges,
        layerRanges,
      )) {
        _graphs._partitionPreparedEntries(current._graphState, layerRanges);
      }
      gpuCpuProfile.finish('framePrepare', profileClock);

      return current;
    }

    finishFrame();
    _beginPreparedFrame(advanceResourceFrame: advanceResourceFrame);
    final shouldLog = _logSw.elapsedMilliseconds >= 1000;
    if (shouldLog) _logSw.reset();
    final stopwatch = Stopwatch()..start();
    final graphPreparation = _graphs.prepare(
      frameMetadata,
      shouldLog: shouldLog,
    );
    final graphState = graphPreparation.state;
    final decoded = graphPreparation.decoded;
    final reusedGraph = graphPreparation.reused;
    if (decoded != null) {
      fillExtrusions.apply(
        graphState.graph.entries,
        decoded.commandData,
        decoded.payload,
      );
    }
    final graphPrepareMicros = stopwatch.elapsedMicroseconds;
    FrameBinder? binder;
    var uniformData = ByteData(0);
    var uboMicros = 0;
    if (decoded != null && graphState.graph.entries.isNotEmpty) {
      final layout = layoutFrameUniforms(
        drawableCursor: decoded.uniformCursor,
        alignment: decoded.uniformAlignment,
        hasMapGlobal: decoded.hasMapGlobalUniform,
      );
      final uniformLength = layout.totalBytes;
      uniformData = _uniforms.pack(
        layout,
        entries: _graphs._drawEntries,
        payload: decoded.payload,
        commandData: decoded.commandData,
        devicePixelRatio: safeDpr,
        physicalWidth: physicalWidth,
        physicalHeight: physicalHeight,
        logicalWidth: logicalWidth,
        logicalHeight: logicalHeight,
        hasMapGlobal: decoded.hasMapGlobalUniform,
      );
      uboMicros = stopwatch.elapsedMicroseconds - graphPrepareMicros;
      final uniformBuffer = _uniforms.upload(uniformLength);
      binder = .new(
        pipelines: _pipelines,
        uniformBuffer: uniformBuffer,
        mapGlobalOffset: layout.mapGlobalOffset,
        // Oversize emplacements allocate one-shot DeviceBuffers outside the
        // HostBuffer ring. Never retain those through pooled draw entries.
        cacheUniformViews: _uniforms.canRetainViews(uniformLength),
      );
      _graphs._prepareEntryPipelineState(
        uniformData,
        initializePipelines: !reusedGraph,
      );
    }
    final prepared = GpuPreparedFrame._(
      key: key,
      graphState: graphState,
      binder: binder,
      uniformData: uniformData,
      clearColor: frameMetadata.clearColor,
      mapTransform: mapTransform,
      shouldLog: shouldLog,
      uboMicros: uboMicros,
    );
    _preparedFrame = prepared;
    if (!_GpuFrameGraphPreparer._sameLayerRanges(
      graphState.layerRanges,
      layerRanges,
    )) {
      _graphs._partitionPreparedEntries(graphState, layerRanges);
    }
    if (GpuProfileCounters.enabled) {
      GpuProfileCounters.add(GpuProfileCounters.gpuFrames);
      if (reusedGraph) {
        GpuProfileCounters.add(GpuProfileCounters.gpuGraphReuses);
      }
      GpuProfileCounters.add(
        GpuProfileCounters.gpuCommands,
        prepared.commandCount,
      );
      GpuProfileCounters.add(
        GpuProfileCounters.gpuGraphMicros,
        graphPrepareMicros,
      );
      GpuProfileCounters.add(GpuProfileCounters.gpuUboMicros, uboMicros);
      GpuProfileCounters.add(
        GpuProfileCounters.gpuPrepareMicros,
        stopwatch.elapsedMicroseconds,
      );
    }
    gpuCpuProfile.finish('framePrepare', profileClock);

    return prepared;
  }

  /// Prepares the retained frame without borrowing native snapshot memory.
  ///
  /// Returns null when the native frame or viewport changed. Retained uniforms
  /// and geometry remain valid until a different native frame is prepared.
  GpuPreparedFrame? prepareFrameReplay({
    required int physicalWidth,
    required int physicalHeight,
    required double logicalWidth,
    required double logicalHeight,
    required double devicePixelRatio,
    required List<GpuStyleLayerRange> layerRanges,
  }) {
    final current = _preparedFrame;
    if (current == null) return null;
    final key = current._key;
    final safeDpr = devicePixelRatio.isFinite && devicePixelRatio > 0
        ? devicePixelRatio
        : 1.0;
    if (key.frameSequence != frameSeq ||
        key.physicalWidth != physicalWidth ||
        key.physicalHeight != physicalHeight ||
        key.logicalWidth != logicalWidth ||
        key.logicalHeight != logicalHeight ||
        key.devicePixelRatio != safeDpr) {
      return null;
    }
    if (layerRanges.isEmpty) {
      throw ArgumentError.value(
        layerRanges,
        'layerRanges',
        'must not be empty',
      );
    }
    final profileClock = gpuCpuProfile.start();
    if (fillExtrusions.needsReapply) {
      fillExtrusions.reapply(current._graphState.graph.entries);
    }
    if (!_GpuFrameGraphPreparer._sameLayerRanges(
      current.layerRanges,
      layerRanges,
    )) {
      _graphs._partitionPreparedEntries(current._graphState, layerRanges);
    }

    gpuCpuProfile.finish('frameReplayPrepare', profileClock);

    return current;
  }

  /// Replays one prepared layer partition onto [texture].
  ///
  /// Set [discardDepthStencil] only when no later pass reads either attachment.
  int renderPreparedFrame({
    required GpuPreparedFrame preparedFrame,
    required int stratumIndex,
    required gpu.CommandBuffer commandBuffer,
    required gpu.Texture texture,
    required vector_math.Vector4 frameClearColor,
    bool submitEachRenderPass = false,
    bool discardDepthStencil = false,
    gpu.Texture? initialDepthStencilTexture,
    MapLibreGpuRenderCallback? gpuMapRenderCallback,
    MapLibreGpuMapTransform? mapTransform,
  }) {
    final profileClock = gpuCpuProfile.start();
    final recordClock = GpuProfileCounters.enabled
        ? (Stopwatch()..start())
        : null;
    try {
      if (!identical(preparedFrame, _preparedFrame)) {
        throw StateError('The prepared GPU frame is no longer active');
      }

      return _replay.render(
        frameSequence: frameSeq,
        preparedFrame: preparedFrame,
        stratumIndex: stratumIndex,
        commandBuffer: commandBuffer,
        texture: texture,
        frameClearColor: frameClearColor,
        submitEachRenderPass: submitEachRenderPass,
        discardDepthStencil: discardDepthStencil,
        initialDepthStencilTexture: initialDepthStencilTexture,
        gpuMapRenderCallback: gpuMapRenderCallback,
        mapTransform: mapTransform,
      );
    } on DepthStencilAttachmentError {
      rethrow;
    } catch (e, st) {
      debugPrint('[GpuRenderer] error: $e\n$st');

      return 0;
    } finally {
      gpuCpuProfile.finish('stratumRecord', profileClock);
      if (recordClock != null) {
        GpuProfileCounters.add(GpuProfileCounters.gpuStrata);
        GpuProfileCounters.add(
          GpuProfileCounters.gpuRecordMicros,
          recordClock.elapsedMicroseconds,
        );
      }
    }
  }

  /// Runs cache maintenance after the last stratum has handled the frame.
  void finishFrame() {
    if (!_resourceFrameNeedsFinalization) return;
    _resourceFrameNeedsFinalization = false;
    final evictResourceCaches = _resourceCacheNeedsEviction;
    _resourceCacheNeedsEviction = false;
    final prepared = _preparedFrame;
    if (prepared != null && GpuProfileCounters.enabled) {
      GpuProfileCounters.add(GpuProfileCounters.gpuDraws, prepared.drawCount);
      GpuProfileCounters.add(
        GpuProfileCounters.gpuRenderPasses,
        prepared.renderPassCount,
      );
    }
    if (prepared != null && prepared.shouldLog) {
      prepared.shouldLog = false;
      logGpuFrameSummary(
        zoom: zoom,
        entries: prepared._graphState.graph.entries,
        commandCount: prepared.commandCount,
        drawCount: prepared.drawCount,
        renderPassCount: prepared.renderPassCount,
        uboMicros: prepared.uboMicros,
        graphTiming: _graphs._preparedGraphTiming.takeSnapshotAndReset(),
      );
      logGpuResourceSummary(_resourceCache);
      _replay.logOffscreenDiagnostics();
    }
    if (evictResourceCaches) _resourceCache.evictCaches();
    gpuCpuProfile.logIfDue();
  }

  /// Starts another replay of the current preparation without re-uploading it.
  void beginFrameReplay() {
    final prepared = _preparedFrame;
    if (prepared == null || _resourceFrameNeedsFinalization) return;
    _replay.beginFrame();
    _resourceFrameNeedsFinalization = true;
    prepared.drawCount = 0;
    prepared.renderPassCount = 0;
  }

  /// Starts per-frame resources without discarding stable graph state.
  void _beginPreparedFrame({required bool advanceResourceFrame}) {
    _replay.beginFrame();
    if (advanceResourceFrame) _resourceCache.beginFrame();
    _resourceFrameNeedsFinalization = true;
    _resourceCacheNeedsEviction = true;
    _preparedFrame = null;
    _uniforms.beginFrame();
  }

  /// Releases resources owned by this renderer.
  void dispose() {
    fillExtrusions.dispose();
    _resourceCache.dispose();
    _graphs.dispose();
    _preparedFrame = null;
    _resourceFrameNeedsFinalization = false;
    _resourceCacheNeedsEviction = false;
    _uniforms.dispose();
    _replay.dispose();
  }
}
