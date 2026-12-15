import 'package:flutter_gpu/gpu.dart' as gpu;
import 'package:vector_math/vector_math.dart' as vector_math;

import '../frame/gpu_state.dart';
import '../native/draw_command.dart';
import 'draw_entry.dart';
import 'frame_binder.dart';
import 'pipeline_registry.dart';
import 'render_pass_recorder.dart';

/// Wraps a render-pass creation failure involving a depth/stencil attachment.
final class const DepthStencilAttachmentError(
  final Object cause,
  final StackTrace stackTrace,
) implements Exception {
  @override
  String toString() => 'Depth/stencil attachment failed: $cause';
}

/// Whether every logical render pass is recorded as its own native pass and
/// submitted in its own command buffer.
///
/// Disabled by default on every backend. Set
/// `--dart-define=MAPLIBRE_SUBMIT_EACH_RENDER_PASS=true` for diagnostics.
const submitEachRenderPass = bool.fromEnvironment(
  'MAPLIBRE_SUBMIT_EACH_RENDER_PASS',
);

/// Records planned draw runs into Flutter GPU render passes.
///
/// Methods append work to caller-provided command buffers without submitting.
class FramePassExecutor {
  final _viewport = gpu.Viewport();
  SingleRenderPassRecorder? _singlePassRecorder;
  gpu.ColorAttachment? _colorOnlyAttachment;
  gpu.RenderTarget? _colorOnlyTarget;
  gpu.ColorAttachment? _depthColorAttachment;
  gpu.DepthStencilAttachment? _depthAttachment;
  gpu.RenderTarget? _depthTarget;

  /// Records logical passes inside one native render pass per command buffer.
  ///
  /// One native pass keeps the color and depth/stencil attachments on chip
  /// between logical passes and avoids one command buffer submission per
  /// logical pass. The diagnostic `MAPLIBRE_SUBMIT_EACH_RENDER_PASS` define
  /// restores one native pass and one submission per logical pass.
  void initialize(gpu.ShaderLibrary shaders) {
    if (!submitEachRenderPass) {
      _singlePassRecorder = SingleRenderPassRecorder(shaders);
    }
  }

  /// Advances clear uniforms before recording a new frame.
  void beginFrame() => _singlePassRecorder?.beginFrame();

  /// Returns a render target configured with the requested attachments and
  /// load actions.
  ///
  /// Attachment descriptors are reused between calls. Flutter GPU copies their
  /// fields when the render pass is created.
  gpu.RenderTarget renderTarget(
    gpu.Texture colorTexture,
    vector_math.Vector4 frameClearColor, {
    required bool clearColor,
    gpu.Texture? depthStencilTexture,
    required bool clearDepth,
    required bool clearStencil,
    double depthClearValue = 1.0,
    int stencilClearValue = 0,
  }) {
    final colorLoadAction = clearColor
        ? gpu.LoadAction.clear
        : gpu.LoadAction.load;
    if (depthStencilTexture == null) {
      var color = _colorOnlyAttachment;
      if (color == null) {
        color = .new(
          texture: colorTexture,
          loadAction: colorLoadAction,
          clearValue: frameClearColor,
        );
        _colorOnlyAttachment = color;
        _colorOnlyTarget = .new(colorAttachments: [color]);
      } else {
        color
          ..texture = colorTexture
          ..loadAction = colorLoadAction
          ..clearValue = frameClearColor;
      }
      return _colorOnlyTarget!;
    }

    var color = _depthColorAttachment;
    var depth = _depthAttachment;
    if (color == null || depth == null) {
      color = .new(
        texture: colorTexture,
        loadAction: colorLoadAction,
        clearValue: frameClearColor,
      );
      depth = .new(
        texture: depthStencilTexture,
        depthLoadAction: clearDepth ? .clear : .load,
        depthStoreAction: .store,
        depthClearValue: depthClearValue,
        stencilLoadAction: clearStencil ? .clear : .load,
        stencilStoreAction: .store,
        stencilClearValue: stencilClearValue,
      );
      _depthColorAttachment = color;
      _depthAttachment = depth;
      _depthTarget = .new(
        colorAttachments: [color],
        depthStencilAttachment: depth,
      );
    } else {
      color
        ..texture = colorTexture
        ..loadAction = colorLoadAction
        ..clearValue = frameClearColor;
      depth
        ..texture = depthStencilTexture
        ..depthLoadAction = clearDepth ? .clear : .load
        ..depthStoreAction = .store
        ..depthClearValue = depthClearValue
        ..stencilLoadAction = clearStencil ? .clear : .load
        ..stencilStoreAction = .store
        ..stencilClearValue = stencilClearValue;
    }
    return _depthTarget!;
  }

  /// Creates a render pass and identifies depth/stencil attachment failures.
  gpu.RenderPass createRenderPass(
    gpu.CommandBuffer commandBuffer,
    gpu.RenderTarget renderTarget, {
    required bool hasDepthStencilAttachment,
  }) {
    try {
      return _singlePassRecorder?.createRenderPass(
            commandBuffer,
            renderTarget,
          ) ??
          commandBuffer.createRenderPass(renderTarget);
    } catch (error, stackTrace) {
      if (hasDepthStencilAttachment) {
        throw DepthStencilAttachmentError(error, stackTrace);
      }
      rethrow;
    }
  }

  /// Applies MapLibre's premultiplied-alpha blend state to [pass].
  void setPremultipliedAlphaBlend(gpu.RenderPass pass) {
    pass.setColorBlendEnable(true);
    pass.setColorBlendEquation(premultipliedAlphaBlendEquation());
  }

  /// Begins a pass for map content using the requested attachment state.
  gpu.RenderPass beginOverlayPass(
    gpu.CommandBuffer commandBuffer,
    gpu.Texture texture,
    vector_math.Vector4 frameClearColor, {
    bool clearColor = false,
    gpu.Texture? depthStencilTexture,
    bool clearDepth = false,
    bool clearStencil = false,
    bool depthWrite = false,
    bool discardDepthStencil = false,
  }) {
    final target = renderTarget(
      texture,
      frameClearColor,
      clearColor: clearColor,
      depthStencilTexture: depthStencilTexture,
      clearDepth: clearDepth,
      clearStencil: clearStencil,
    );
    // Only a single native pass can discard both attachments while later
    // logical passes still rely on them. renderTarget resets both actions.
    if (discardDepthStencil && _singlePassRecorder != null) {
      target.depthStencilAttachment
        ?..depthStoreAction = .dontCare
        ..stencilStoreAction = .dontCare;
    }
    final pass = createRenderPass(
      commandBuffer,
      target,
      hasDepthStencilAttachment: depthStencilTexture != null,
    );
    setPremultipliedAlphaBlend(pass);
    if (depthStencilTexture != null) pass.setDepthWriteEnable(depthWrite);

    return pass;
  }

  /// Maps clip depth to the target after primitive clipping.
  void setDepthRange(
    gpu.RenderPass pass,
    gpu.Texture target,
    double near,
    double far,
  ) {
    _viewport.width = target.width;
    _viewport.height = target.height;
    _viewport.depthRange.zNear = near;
    _viewport.depthRange.zFar = far;
    pass.setViewport(_viewport);
  }

  /// Draws entries in the half-open range from [start] to [end].
  ///
  /// Returns the number of recorded draws.
  int drawRun(
    gpu.RenderPass pass,
    ResolvedPipeline pipeline,
    List<DrawEntry> entries,
    int start,
    int end,
    FrameBinder binder, {
    required gpu.Texture? depthStencilTexture,
    required bool propsAreRunConstant,
    bool setPrimitive = false,
    bool depthTest = false,
    int stencilMode = StencilModeType.disabled,
    bool cullBackFaces = false,
  }) {
    // Bindings and every mutable pipeline descriptor field are reset at the
    // run boundary. Flutter GPU snapshots them when a draw command is appended.
    pass.clearBindings();
    pass.setDepthCompareOperation(
      depthTest && depthStencilTexture != null ? .lessEqual : .always,
    );
    pass.setStencilConfig(stencilConfigFor(stencilMode));
    pass.setCullMode(cullBackFaces ? .backFace : .none);
    if (cullBackFaces) pass.setWindingOrder(.counterClockwise);
    pass.setPrimitiveType(_primitiveTypeFor(entries[start].drawMode));
    pass.bindPipeline(pipeline.pipeline);
    binder.bindRunConstants(
      pass,
      pipeline,
      entries[start],
      bindProps: propsAreRunConstant,
    );
    final material = pipeline.fillExtrusionMaterial;
    material?.bind(pass);
    var drawCount = 0;
    var samplingArray = false;
    double? previousNear;
    double? previousFar;
    for (var index = start; index < end; index += 1) {
      final entry = entries[index];
      if (depthStencilTexture != null &&
          (entry.depthNear != previousNear || entry.depthFar != previousFar)) {
        setDepthRange(
          pass,
          depthStencilTexture,
          entry.depthNear,
          entry.depthFar,
        );
        previousNear = entry.depthNear;
        previousFar = entry.depthFar;
      }
      if (setPrimitive) {
        pass.setPrimitiveType(_primitiveTypeFor(entry.drawMode));
      }
      if (stencilMode != StencilModeType.disabled) {
        pass.setStencilReference(entry.stencilReference & 0xff);
      }
      if (entry.rasterArraySlice != null && entry.sampledRenderTarget == null) {
        final next = propsAreRunConstant
            ? rasterInstanceEnd(entries, index, end, stencilMode: stencilMode)
            : index + 1;
        if (!samplingArray) pass.clearBindings();
        binder.drawRasterInstances(
          pass,
          entry,
          entries[next - 1],
          next - index,
        );
        samplingArray = true;
        index = next - 1;
        drawCount++;
        continue;
      }
      if (samplingArray) {
        pass.clearBindings();
        pass.bindPipeline(pipeline.pipeline);
        binder.bindRunConstants(
          pass,
          pipeline,
          entry,
          bindProps: propsAreRunConstant,
        );
        samplingArray = false;
      }
      if (material == null && !pipeline.fillExtrusionMesh) {
        pass.bindVertexBuffer(entry.vertexBuffer!.view);
      } else {
        pass.bindVertexBuffer(entry.materialVertexBuffer!.view);
        final custom = entry.customVertexBuffer;
        if (custom != null && material != null) {
          pass.bindVertexBuffer(custom.view, slot: 1);
        }
      }
      pass.bindIndexBuffer(entry.indexBuffer!.view, entry.indexType);
      binder.bind(pass, pipeline, entry, bindProps: !propsAreRunConstant);
      pass.drawIndexed(entry.indexCount);
      drawCount += 1;
    }
    return drawCount;
  }

  /// Records a pass that clears the shared stencil attachment.
  void clearStencilPass(
    gpu.CommandBuffer commandBuffer,
    gpu.Texture colorTexture,
    vector_math.Vector4 frameClearColor,
    gpu.Texture depthStencilTexture, {
    required bool clearColor,
    required bool attachmentInitialized,
    required int clearValue,
  }) {
    final target = renderTarget(
      colorTexture,
      frameClearColor,
      clearColor: clearColor,
      depthStencilTexture: depthStencilTexture,
      clearDepth: !attachmentInitialized,
      clearStencil: true,
      stencilClearValue: clearValue & 0xff,
    );
    createRenderPass(commandBuffer, target, hasDepthStencilAttachment: true);
  }

  /// Records a pass that clears the frame's render target.
  void clearFramePass(
    gpu.CommandBuffer commandBuffer,
    gpu.Texture colorTexture,
    vector_math.Vector4 frameClearColor, {
    gpu.Texture? depthStencilTexture,
    required bool clearDepthStencil,
  }) {
    final attachedDepthStencil = depthStencilTexture;
    final target = renderTarget(
      colorTexture,
      frameClearColor,
      clearColor: true,
      depthStencilTexture: attachedDepthStencil,
      clearDepth: clearDepthStencil && attachedDepthStencil != null,
      clearStencil: clearDepthStencil && attachedDepthStencil != null,
    );
    createRenderPass(
      commandBuffer,
      target,
      hasDepthStencilAttachment: attachedDepthStencil != null,
    );
  }

  /// Drops cached attachment descriptors and render targets.
  void releaseResources() {
    _singlePassRecorder?.dispose();
    _colorOnlyAttachment = null;
    _colorOnlyTarget = null;
    _depthColorAttachment = null;
    _depthAttachment = null;
    _depthTarget = null;
  }

  static gpu.PrimitiveType _primitiveTypeFor(int drawMode) =>
      switch (drawMode) {
        DrawModeType.lines => .line,
        DrawModeType.lineStrip => .lineStrip,
        DrawModeType.points => .point,
        _ => .triangle,
      };
}

/// Returns the end of an ordered group that can share one raster tile mesh.
///
/// Drawables and paint blocks each occupy one aligned region in the instance
/// stream. Entries with different geometry or viewport state draw separately.
int rasterInstanceEnd(
  List<DrawEntry> entries,
  int start,
  int end, {
  required int stencilMode,
}) {
  final first = entries[start];
  var next = start + 1;
  if (first.vertexBuffer?.isRasterTileQuad != true ||
      first.indexBuffer?.isRasterTileQuad != true) {
    return next;
  }
  final propsOffset = first.propsUniformOffset - first.drawableUniformOffset;
  final stride = propsOffset * 2;
  while (next < end) {
    final entry = entries[next];
    if (entry.rasterArraySlice == null ||
        entry.sampledRenderTarget != null ||
        !identical(first.texture, entry.texture) ||
        entry.vertexBuffer?.isRasterTileQuad != true ||
        entry.indexBuffer?.isRasterTileQuad != true ||
        entry.drawableUniformOffset !=
            first.drawableUniformOffset + (next - start) * stride ||
        entry.propsUniformOffset != entry.drawableUniformOffset + propsOffset ||
        entry.layer != first.layer ||
        entry.drawMode != first.drawMode ||
        entry.textureFilter != first.textureFilter ||
        entry.depthNear != first.depthNear ||
        entry.depthFar != first.depthFar ||
        (stencilMode != StencilModeType.disabled &&
            entry.stencilReference != first.stencilReference)) {
      break;
    }
    next++;
  }
  return next;
}
