part of '../renderer.dart';

typedef _FrameDrawResult = ({int drawCount, int renderPassCount});

/// Owns pass recording and attachments shared by every stratum in one replay.
final class _GpuFrameReplay {
  _GpuFrameReplay(gpu.ShaderLibrary shaders) {
    _passes.initialize(shaders);
  }

  final _passes = FramePassExecutor();
  final _offscreen = _OffscreenPasses();
  final _tileMask = _TileMaskPass();
  gpu.Texture? _mainDepthStencilTexture;
  var _transientUnsupported = false;
  var _sharedDepthStencilInitialized = false;
  final _renderPassPlans = <RenderPassPlan>[];
  final _renderPassPlanPool = <RenderPassPlan>[];

  /// Whether the backend has rejected depth and stencil attachments.
  ///
  /// Once rejected, later frames use the fallback without attempting another
  /// attachment.
  static var _depthStencilUnsupported = false;

  /// Selects the process-wide fallback after the backend rejects a render pass
  /// that uses the prepared depth and stencil texture.
  void disableDepthStencil(Object error) {
    _depthStencilUnsupported = true;
    _mainDepthStencilTexture = null;
    _sharedDepthStencilInitialized = false;
    debugPrint(
      '[GpuRenderer] depth/stencil attachment unavailable, '
      'falling back to unclipped depth-less rendering: $error',
    );
  }

  gpu.Texture? retryDepthStencilTexture(
    gpu.Texture colorTexture,
    gpu.StorageMode rejected,
    Object error,
  ) {
    if (rejected == .deviceTransient) {
      _transientUnsupported = true;

      return prepareDepthStencilTexture(colorTexture);
    }
    disableDepthStencil(error);

    return null;
  }

  /// Returns the shared depth/stencil texture attached to the frame's first
  /// render pass.
  ///
  /// Attaching it from the first pass keeps the framebuffer complete on
  /// backends that reuse one framebuffer for the color texture.
  gpu.Texture? prepareDepthStencilTexture(
    gpu.Texture colorTexture, {
    bool transient = false,
  }) {
    if (_depthStencilUnsupported) return null;
    final storage = transient && !_transientUnsupported
        ? gpu.StorageMode.deviceTransient
        : gpu.StorageMode.devicePrivate;
    final cached = _mainDepthStencilTexture;
    if (cached != null &&
        cached.storageMode == storage &&
        cached.width == colorTexture.width &&
        cached.height == colorTexture.height) {
      return cached;
    }
    try {
      final depth = gpu.gpuContext.createTexture(
        storage,
        colorTexture.width,
        colorTexture.height,
        format: gpu.gpuContext.defaultDepthStencilFormat,
        enableRenderTargetUsage: true,
        enableShaderReadUsage: storage != .deviceTransient,
      );
      _mainDepthStencilTexture = depth;
      _sharedDepthStencilInitialized = false;

      return depth;
    } catch (e) {
      return retryDepthStencilTexture(colorTexture, storage, e);
    }
  }

  /// Creates an overlay pass with the same attachment semantics as map passes.
  gpu.RenderPass createOverlayRenderPass(
    gpu.CommandBuffer commandBuffer,
    gpu.RenderTarget target, {
    required double depthFar,
  }) {
    final depth = target.depthStencilAttachment;
    final pass = _passes.createRenderPass(
      commandBuffer,
      target,
      hasDepthStencilAttachment: depth != null,
    );
    if (depth != null) _passes.setDepthRange(pass, depth.texture, 0, depthFar);

    return pass;
  }

  int render({
    required int frameSequence,
    required GpuPreparedFrame preparedFrame,
    required int stratumIndex,
    required gpu.CommandBuffer commandBuffer,
    required gpu.Texture texture,
    required vector_math.Vector4 frameClearColor,
    required bool submitEachRenderPass,
    required bool discardDepthStencil,
    gpu.Texture? initialDepthStencilTexture,
    MapLibreGpuRenderCallback? gpuMapRenderCallback,
    MapLibreGpuMapTransform? mapTransform,
  }) {
    if (stratumIndex < 0 || stratumIndex >= preparedFrame.layerRanges.length) {
      throw RangeError.index(
        stratumIndex,
        preparedFrame.layerRanges,
        'stratumIndex',
      );
    }
    final offscreenResult = _offscreen.render(preparedFrame, _passes);
    preparedFrame.drawCount += offscreenResult.drawCount;
    preparedFrame.renderPassCount += offscreenResult.renderPassCount;
    final binder = preparedFrame.binder;
    if (binder != null) {
      binder.tileMask = null;
      _tileMask.prepare(
        frameSequence: frameSequence,
        entries: preparedFrame._graphState.graph.entries,
        binder: binder,
        executor: _passes,
        width: texture.width,
        height: texture.height,
      );
    }
    final partition = preparedFrame._graphState.graph.partitions[stratumIndex];
    final range = partition.range;
    final effectiveMapCallback =
        gpuMapRenderCallback != null &&
            threeDimensionalCallbackInLayerRange(
              preparedFrame.lastFillExtrusionLayerIndex,
              minimumLayerIndex: range.minimumLayerIndex,
              maximumLayerIndex: range.maximumLayerIndex,
            )
        ? gpuMapRenderCallback
        : null;
    final key = preparedFrame._key;
    final customDepthFar = effectiveMapCallback == null
        ? 1.0
        : preparedFrame._depthFar3D;
    final entries = partition.entries;
    if (entries.isEmpty) {
      final clearDepthStencil =
          initialDepthStencilTexture != null && !_sharedDepthStencilInitialized;
      _recordCustomMapPass(
        commandBuffer,
        texture,
        initialDepthStencilTexture,
        frameClearColor: frameClearColor,
        clearColor: true,
        clearDepthStencil: clearDepthStencil,
        frameSequence: frameSequence,
        callback: effectiveMapCallback,
        depthFar: customDepthFar,
        logicalWidth: key.logicalWidth,
        logicalHeight: key.logicalHeight,
        devicePixelRatio: key.devicePixelRatio,
        mapTransform: mapTransform,
      );
      if (effectiveMapCallback == null) {
        _passes.clearFramePass(
          commandBuffer,
          texture,
          frameClearColor,
          depthStencilTexture: initialDepthStencilTexture,
          clearDepthStencil: clearDepthStencil,
        );
      }
      if (initialDepthStencilTexture != null) {
        _sharedDepthStencilInitialized = !discardDepthStencil;
      }
      if (submitEachRenderPass) commandBuffer.submit();

      return 0;
    }
    final drawResult = _recordTexturePasses(
      commandBuffer,
      texture,
      preparedFrame.binder!,
      frameSequence: frameSequence,
      entries: entries,
      submitEachRenderPass: submitEachRenderPass,
      discardDepthStencil: discardDepthStencil,
      frameClearColor: frameClearColor,
      uniformData: preparedFrame.uniformData,
      initialDepthStencilTexture: initialDepthStencilTexture,
      needsMainDepthStencil: partition.needsMainDepthStencil,
      customMapCallback: effectiveMapCallback,
      customDepthFar: customDepthFar,
      logicalWidth: key.logicalWidth,
      logicalHeight: key.logicalHeight,
      devicePixelRatio: key.devicePixelRatio,
      mapTransform: mapTransform,
    );
    preparedFrame.drawCount += drawResult.drawCount;
    preparedFrame.renderPassCount += drawResult.renderPassCount;

    return drawResult.drawCount;
  }

  /// Replays the frame onto [texture] in logical render passes.
  ///
  /// Adjacent pipeline runs keep MapLibre's emission order, but compatible runs
  /// share a logical pass. Stencil clears, custom callbacks, and depth-write
  /// changes remain logical pass barriers. By default these passes are
  /// recorded inside one native render pass.
  _FrameDrawResult _recordTexturePasses(
    gpu.CommandBuffer commandBuffer,
    gpu.Texture texture,
    FrameBinder binder, {
    required int frameSequence,
    required List<DrawEntry> entries,
    required bool submitEachRenderPass,
    required bool discardDepthStencil,
    required vector_math.Vector4 frameClearColor,
    required ByteData uniformData,
    required gpu.Texture? initialDepthStencilTexture,
    required bool needsMainDepthStencil,
    required MapLibreGpuRenderCallback? customMapCallback,
    required double customDepthFar,
    required double? logicalWidth,
    required double? logicalHeight,
    required double devicePixelRatio,
    required MapLibreGpuMapTransform? mapTransform,
  }) {
    var drawCount = 0;
    var renderPassCount = 0;

    // Keep the combined attachment even when a run does not use depth or
    // stencil. One native pass shares one framebuffer across the surface's
    // logical passes.
    final mainDepthStencilTexture =
        initialDepthStencilTexture ??
        (needsMainDepthStencil || customMapCallback != null
            ? prepareDepthStencilTexture(texture)
            : null);

    var colorInitialized = false;
    var attachmentInitialized = _sharedDepthStencilInitialized;
    var currentCommandBuffer = commandBuffer;
    var hasRecordedPass = false;
    gpu.RenderPass? activePass;
    bool? activeDepthWrite;
    gpu.CommandBuffer nextPassCommandBuffer() {
      if (submitEachRenderPass && hasRecordedPass) {
        currentCommandBuffer.submit();
        currentCommandBuffer = gpu.gpuContext.createCommandBuffer();
      }
      hasRecordedPass = true;

      return currentCommandBuffer;
    }

    final passPlans = planRenderPasses(
      entries,
      hasDepthStencilAttachment: mainDepthStencilTexture != null,
      attachmentInitiallyInitialized: attachmentInitialized,
      output: _renderPassPlans,
      pool: _renderPassPlanPool,
    );
    final customMapInsertionIndex = threeDimensionalRenderInsertionIndex(
      passPlans,
      entries,
    );
    for (var planIndex = 0; planIndex < passPlans.length; planIndex++) {
      final plan = passPlans[planIndex];
      final first = entries[plan.start];
      if (plan.kind == .stencilClear) {
        activePass = null;
        activeDepthWrite = null;
        if (mainDepthStencilTexture != null) {
          _passes.clearStencilPass(
            nextPassCommandBuffer(),
            texture,
            frameClearColor,
            mainDepthStencilTexture,
            clearColor: !colorInitialized,
            attachmentInitialized: !plan.clearDepth,
            clearValue: first.stencilReference,
          );
          renderPassCount++;
          colorInitialized = true;
          attachmentInitialized = true;
        }
      } else {
        final isDepthPrepass = plan.kind == .fillExtrusionDepth;
        final pipeline = isDepthPrepass
            ? binder.depthPipelineFor(first)
            : binder.pipelineFor(first);
        // A run never spans a clipping-mask group, so the first entry's group
        // selects the mask every batched draw in the run clips against.
        binder.tileMask = first.batchMemberCount > 0
            ? _tileMask.textureForGroup(first.tileMaskGroup)
            : null;
        if (activePass == null || activeDepthWrite != plan.depthWrite) {
          final initializeDepthStencil =
              mainDepthStencilTexture != null && !attachmentInitialized;
          activePass = _passes.beginOverlayPass(
            nextPassCommandBuffer(),
            texture,
            frameClearColor,
            clearColor: !colorInitialized,
            depthStencilTexture: mainDepthStencilTexture,
            clearDepth: initializeDepthStencil,
            clearStencil: initializeDepthStencil,
            depthWrite: plan.depthWrite,
            discardDepthStencil: discardDepthStencil,
          );
          activeDepthWrite = plan.depthWrite;
          renderPassCount++;
          colorInitialized = true;
          if (mainDepthStencilTexture != null) attachmentInitialized = true;
        }
        drawCount += _passes.drawRun(
          activePass,
          pipeline,
          entries,
          plan.start,
          plan.end,
          binder,
          depthStencilTexture: mainDepthStencilTexture,
          propsAreRunConstant: _runHasConstantProps(
            entries,
            plan.start,
            plan.end,
            uniformData,
          ),
          setPrimitive: plan.setPrimitive,
          depthTest: plan.depthTest,
          stencilMode: plan.stencilMode,
          cullBackFaces: plan.cullBackFaces,
        );
      }
      if (planIndex + 1 == customMapInsertionIndex &&
          customMapCallback != null) {
        _recordCustomMapPass(
          nextPassCommandBuffer(),
          texture,
          mainDepthStencilTexture,
          frameClearColor: frameClearColor,
          clearColor: !colorInitialized,
          clearDepthStencil:
              mainDepthStencilTexture != null && !attachmentInitialized,
          frameSequence: frameSequence,
          callback: customMapCallback,
          depthFar: customDepthFar,
          logicalWidth: logicalWidth,
          logicalHeight: logicalHeight,
          devicePixelRatio: devicePixelRatio,
          mapTransform: mapTransform,
        );
        renderPassCount++;
        colorInitialized = true;
        if (mainDepthStencilTexture != null) attachmentInitialized = true;
        activePass = null;
        activeDepthWrite = null;
      }
    }
    if (passPlans.isEmpty && customMapCallback != null) {
      _recordCustomMapPass(
        nextPassCommandBuffer(),
        texture,
        mainDepthStencilTexture,
        frameClearColor: frameClearColor,
        clearColor: true,
        clearDepthStencil: mainDepthStencilTexture != null,
        frameSequence: frameSequence,
        callback: customMapCallback,
        depthFar: customDepthFar,
        logicalWidth: logicalWidth,
        logicalHeight: logicalHeight,
        devicePixelRatio: devicePixelRatio,
        mapTransform: mapTransform,
      );
      renderPassCount++;
      colorInitialized = true;
      if (mainDepthStencilTexture != null) attachmentInitialized = true;
    }
    if (!colorInitialized) {
      _passes.clearFramePass(
        nextPassCommandBuffer(),
        texture,
        frameClearColor,
        depthStencilTexture: mainDepthStencilTexture,
        clearDepthStencil:
            mainDepthStencilTexture != null && !attachmentInitialized,
      );
      renderPassCount++;
      if (mainDepthStencilTexture != null) attachmentInitialized = true;
    }
    if (submitEachRenderPass && hasRecordedPass) currentCommandBuffer.submit();
    if (mainDepthStencilTexture != null && attachmentInitialized) {
      _sharedDepthStencilInitialized = !discardDepthStencil;
    }
    return (drawCount: drawCount, renderPassCount: renderPassCount);
  }

  static bool _runHasConstantProps(
    List<DrawEntry> entries,
    int start,
    int end,
    ByteData uniformData,
  ) {
    if (end - start < 2) return true;
    final first = entries[start];
    final propsLength = first.propsUniformLength;
    final length =
        first.shader == ShaderType.raster &&
            propsLength == RendererUboAbi.rasterPropsBytes
        ? RendererUboAbi.rasterArraySliceOffset
        : propsLength;
    if (length == 0) return true;
    final firstOffset = first.propsUniformOffset;
    for (var index = start + 1; index < end; index++) {
      final entry = entries[index];
      if (entry.propsUniformLength != propsLength) return false;
      final offset = entry.propsUniformOffset;
      var byte = 0;
      for (; byte + 8 <= length; byte += 8) {
        if (uniformData.getUint64(firstOffset + byte) !=
            uniformData.getUint64(offset + byte)) {
          return false;
        }
      }
      for (; byte < length; byte++) {
        if (uniformData.getUint8(firstOffset + byte) !=
            uniformData.getUint8(offset + byte)) {
          return false;
        }
      }
    }
    return true;
  }

  void _recordCustomMapPass(
    gpu.CommandBuffer commandBuffer,
    gpu.Texture texture,
    gpu.Texture? depthStencilTexture, {
    required vector_math.Vector4 frameClearColor,
    required bool clearColor,
    required bool clearDepthStencil,
    required int frameSequence,
    required MapLibreGpuRenderCallback? callback,
    required double depthFar,
    required double? logicalWidth,
    required double? logicalHeight,
    required double devicePixelRatio,
    required MapLibreGpuMapTransform? mapTransform,
  }) {
    if (callback == null) return;
    final renderTarget = _passes.renderTarget(
      texture,
      frameClearColor,
      clearColor: clearColor,
      depthStencilTexture: depthStencilTexture,
      clearDepth: clearDepthStencil,
      clearStencil: clearDepthStencil,
    );
    final renderPass = createOverlayRenderPass(
      commandBuffer,
      renderTarget,
      depthFar: depthFar,
    );
    try {
      callback(
        .new(
          gpuContext: gpu.gpuContext,
          renderPass: renderPass,
          logicalSize: Size(
            logicalWidth ?? texture.width / devicePixelRatio,
            logicalHeight ?? texture.height / devicePixelRatio,
          ),
          physicalSize: Size(
            texture.width.toDouble(),
            texture.height.toDouble(),
          ),
          devicePixelRatio: devicePixelRatio,
          frameSequence: frameSequence,
          mapTransform: mapTransform,
          hasDepthStencilAttachment: depthStencilTexture != null,
          depthMode: .shared,
        ),
      );
    } catch (error, stackTrace) {
      debugPrint(
        '[GpuRenderer] gpuMapRenderCallback error: $error\n$stackTrace',
      );
    }
  }

  void beginFrame() {
    _offscreen.beginFrame();
    _passes.beginFrame();
    _sharedDepthStencilInitialized = false;
  }

  void logOffscreenDiagnostics() => _offscreen.logDiagnostics();

  void dispose() {
    _offscreen.dispose();
    _tileMask.dispose();
    _mainDepthStencilTexture = null;
    _sharedDepthStencilInitialized = false;
    _renderPassPlans.clear();
    _renderPassPlanPool.clear();
    _passes.releaseResources();
  }
}
