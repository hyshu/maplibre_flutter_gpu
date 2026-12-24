import 'package:flutter_gpu/gpu.dart' as gpu;

import '../frame/gpu_state.dart';
import '../frame/pipeline_key.dart';
import '../frame/ubo_abi.dart';
import '../native/draw_command.dart';
import 'draw_entry.dart';
import 'pipeline_registry.dart';

/// Tile mask texels are read one per fragment without filtering.
final _tileMaskSampler = gpu.SamplerOptions(
  minFilter: .nearest,
  magFilter: .nearest,
  mipFilter: .nearest,
  widthAddressMode: .clampToEdge,
  heightAddressMode: .clampToEdge,
);

/// Binds pipelines, uniforms, and textures for one frame's draw entries.
///
/// Pipeline-specific binding slots are described by [ResolvedPipeline].
class FrameBinder({
  required final MapPipelineRegistry _pipelines,
  required final gpu.DeviceBuffer _uniformBuffer,
  required final int _mapGlobalOffset,
  required final bool _cacheUniformViews,
}) {
  /// The tile mask sampled by batched draws in the current frame.
  gpu.Texture? tileMask;

  /// Returns the pipeline registered for [key].
  ResolvedPipeline pipelineForKey(RenderPipelineKey key) => _pipelines[key];

  /// Returns the color-pass pipeline selected for [entry].
  ResolvedPipeline pipelineFor(DrawEntry entry) =>
      entry.customPipeline ??
      _pipelines.forProjection(entry.pipelineKey!, entry.globe);

  /// Returns the depth-prepass pipeline selected for [entry].
  ResolvedPipeline depthPipelineFor(DrawEntry entry) =>
      entry.customDepthPipeline ??
      _pipelines.forProjection(entry.depthPipelineKey!, entry.globe);

  /// Binds resources that are identical for every draw in a pipeline run.
  void bindRunConstants(
    gpu.RenderPass pass,
    ResolvedPipeline pipeline,
    DrawEntry first, {
    required bool bindProps,
  }) {
    final views = first.uniformViews(
      _uniformBuffer,
      _mapGlobalOffset,
      cache: _cacheUniformViews,
    );
    final vertexGlobal = pipeline.vertexGlobal;
    if (vertexGlobal != null) {
      pass.bindUniform(vertexGlobal, views.global);
    }
    if (bindProps) _bindProps(pass, pipeline, views);

    final mask = tileMask;
    final maskSlot = pipeline.fragmentTileMask;
    if (mask != null && maskSlot != null) {
      pass.bindTexture(maskSlot, mask, sampler: _tileMaskSampler);
    }
  }

  /// Binds the per-entry uniforms and texture available to [pipeline].
  void bind(
    gpu.RenderPass pass,
    ResolvedPipeline pipeline,
    DrawEntry entry, {
    required bool bindProps,
  }) {
    final views = entry.uniformViews(
      _uniformBuffer,
      _mapGlobalOffset,
      cache: _cacheUniformViews,
    );
    final projection = pipeline.vertexProjection;
    if (projection != null) pass.bindUniform(projection, views.projection);
    final drawable = views.drawable;
    pass.bindUniform(pipeline.vertexDrawable, drawable);
    final fragmentDrawable = pipeline.fragmentDrawable;
    if (fragmentDrawable != null) {
      pass.bindUniform(fragmentDrawable, drawable);
    }

    if (bindProps) _bindProps(pass, pipeline, views);

    // A pipeline can declare tile props for a command that exported none. A
    // zero length indicates that no tile props are available.
    if (entry.tilePropsUniformLength > 0) {
      final tileProps = views.tileProps;
      final vertexTileProps = pipeline.vertexTileProps;
      final fragmentTileProps = pipeline.fragmentTileProps;
      if (vertexTileProps != null) {
        pass.bindUniform(vertexTileProps, tileProps);
      }
      if (fragmentTileProps != null) {
        pass.bindUniform(fragmentTileProps, tileProps);
      }
    }

    final fragmentImage = pipeline.fragmentImage;
    final texture = entry.texture;
    final image = entry.sampledRenderTarget ?? texture;
    if (fragmentImage != null && image != null) {
      pass.bindTexture(
        fragmentImage,
        image,
        sampler: samplerOptionsFor(entry.shader, entry.textureFilter),
      );
    }
    final colorRamp = pipeline.fragmentColorRamp;
    final ramp = entry.colorRampTexture ?? texture;
    if (colorRamp != null && ramp != null) {
      pass.bindTexture(
        colorRamp,
        ramp,
        sampler: lineSamplerOptions(ShaderType.lineGradient),
      );
    }

    final vertexBatch = pipeline.vertexBatch;
    if (vertexBatch != null) {
      final batch = views.batch;
      pass.bindUniform(vertexBatch, batch);
      final fragmentBatch = pipeline.fragmentBatch;
      if (fragmentBatch != null) pass.bindUniform(fragmentBatch, batch);
    }
  }

  /// Draws consecutive tiles that share geometry, render state and an array page.
  void drawRasterInstances(
    gpu.RenderPass pass,
    DrawEntry first,
    DrawEntry last,
    int count,
  ) {
    final propsOffset = first.propsUniformOffset - first.drawableUniformOffset;
    final pipeline = _pipelines.rasterArrayPipeline(propsOffset);
    final props = first
        .uniformViews(
          _uniformBuffer,
          _mapGlobalOffset,
          cache: _cacheUniformViews,
        )
        .props;
    final instances = gpu.BufferView(
      _uniformBuffer,
      offsetInBytes: first.drawableUniformOffset,
      lengthInBytes:
          last.propsUniformOffset +
          RendererUboAbi.rasterPropsBytes -
          first.drawableUniformOffset,
    );
    pass.bindPipeline(pipeline.pipeline);
    pass.bindUniform(pipeline.vertexProps, props);
    pass.bindUniform(pipeline.fragmentProps, props);
    pass.bindTexture(
      pipeline.image,
      first.texture!,
      sampler: samplerOptionsFor(first.shader, first.textureFilter),
    );
    pass.bindVertexBuffer(first.vertexBuffer!.view);
    pass.bindVertexBuffer(instances, slot: 1);
    pass.bindIndexBuffer(first.indexBuffer!.view, first.indexType);
    pass.drawIndexed(first.indexCount, instanceCount: count);
  }

  static void _bindProps(
    gpu.RenderPass pass,
    ResolvedPipeline pipeline,
    UniformBindingViews views,
  ) {
    final vertexProps = pipeline.vertexProps;
    final fragmentProps = pipeline.fragmentProps;
    if (vertexProps == null && fragmentProps == null) return;
    final props = views.props;
    if (vertexProps != null) pass.bindUniform(vertexProps, props);
    if (fragmentProps != null) pass.bindUniform(fragmentProps, props);
  }
}
