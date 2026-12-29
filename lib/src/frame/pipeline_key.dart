// Maps each DrawCommand to a render pipeline key.
//
// The pass planner and binder both use the stored key. Keeping the mapping here
// ensures both stages use the same decision.
//
// A key identifies a pipeline without creating one, so this logic can be
// tested without a GPU context.
import '../native/draw_command.dart';
import 'draw_flags.dart';

/// Every render pipeline the map can draw with.
///
/// Each value identifies a shader pair and its uniform-slot layout.
/// `DataDriven` variants use vertex attributes for evaluated paint values.
/// `Depth` variants are used by the fill-extrusion depth prepass.
enum RenderPipelineKey {
  fill,
  fillDataDriven,
  fillMerged,
  fillOutline,
  fillOutlineTriangulated,
  fillOutlineTriangulatedPacked,
  fillOutlineTriangulatedDataDriven,
  fillExtrusion,
  fillExtrusionHeight,
  fillExtrusionHeightDepth,
  fillExtrusionDataDriven,
  fillExtrusionDepth,
  fillExtrusionDataDrivenDepth,
  fillExtrusionExpandedDataDriven,
  fillExtrusionExpandedDataDrivenDepth,
  line,
  linePacked,
  lineDataDriven,
  lineSdf,
  lineSdfPacked,
  lineSdfDataDriven,
  lineGradientSdf,
  lineGradientSdfPacked,
  lineGradientSdfDataDriven,
  lineGradient,
  lineGradientPacked,
  lineGradientDataDriven,
  linePattern,
  linePatternPacked,
  linePatternDataDriven,
  circle,
  circleDataDriven,
  heatmap,
  heatmapDataDriven,
  heatmapTexture,
  hillshadePrepare,
  hillshade,
  raster,
  backgroundPattern,
  clippingMask,
  globeDepth,
  sky,
  atmosphere,
  colorRelief,
  tileMaskId,
  fillBatched,
  fillDataDrivenBatched,
  fillOutlineBatched,
  fillOutlineTriangulatedBatched,
  fillOutlineTriangulatedPackedBatched,
  fillOutlineTriangulatedDataDrivenBatched,
  lineBatched,
  linePackedBatched,
  lineDataDrivenBatched,
  lineSdfBatched,
  lineSdfPackedBatched,
  lineSdfDataDrivenBatched,
  lineGradientBatched,
  lineGradientPackedBatched,
  lineGradientDataDrivenBatched,
  circleBatched,
  circleDataDrivenBatched,
}

/// The pipeline a tile-batched command draws with, or null when the shader
/// has no batched variant.
RenderPipelineKey? tileBatchedPipelineKeyFor({
  required int shader,
  required int flags,
}) => switch (shader) {
  ShaderType.fill =>
    fillUsesDataDrivenPipeline(flags) ? .fillDataDrivenBatched : .fillBatched,
  ShaderType.fillOutline => .fillOutlineBatched,
  ShaderType.fillOutlineTriangulated =>
    lineUsesPackedFloatVertices(shader, flags)
        ? .fillOutlineTriangulatedPackedBatched
        : fillOutlineUsesDataDrivenPipeline(flags)
        ? .fillOutlineTriangulatedDataDrivenBatched
        : .fillOutlineTriangulatedBatched,
  ShaderType.line =>
    lineUsesPackedFloatVertices(shader, flags)
        ? .linePackedBatched
        : lineUsesDataDrivenPipeline(flags)
        ? .lineDataDrivenBatched
        : .lineBatched,
  ShaderType.lineSDF =>
    lineUsesPackedFloatVertices(shader, flags)
        ? .lineSdfPackedBatched
        : lineUsesDataDrivenPipeline(flags)
        ? .lineSdfDataDrivenBatched
        : .lineSdfBatched,
  ShaderType.lineGradient =>
    lineUsesPackedFloatVertices(shader, flags)
        ? .lineGradientPackedBatched
        : lineUsesDataDrivenPipeline(flags)
        ? .lineGradientDataDrivenBatched
        : .lineGradientBatched,
  ShaderType.circle =>
    circleUsesDataDrivenPipeline(flags)
        ? .circleDataDrivenBatched
        : .circleBatched,
  _ => null,
};

/// The pipeline a command's color pass draws with.
///
/// Cross-tile merged geometry uses screen-space positions and selects the
/// merged pipeline instead of the shader's original vertex layout.
RenderPipelineKey pipelineKeyFor({required int shader, required int flags}) =>
    (drawCommandIsTileBatched(flags)
        ? tileBatchedPipelineKeyFor(shader: shader, flags: flags)
        : null) ??
    switch (shader) {
      ShaderType.fillOutline => .fillOutline,
      ShaderType.fillOutlineTriangulated =>
        lineUsesPackedFloatVertices(shader, flags)
            ? .fillOutlineTriangulatedPacked
            : fillOutlineUsesDataDrivenPipeline(flags)
            ? .fillOutlineTriangulatedDataDriven
            : .fillOutlineTriangulated,
      ShaderType.line =>
        lineUsesPackedFloatVertices(shader, flags)
            ? .linePacked
            : lineUsesDataDrivenPipeline(flags)
            ? .lineDataDriven
            : .line,
      ShaderType.lineSDF when (flags & DrawCommandFlags.colorRamp) != 0 =>
        lineUsesPackedFloatVertices(shader, flags)
            ? .lineGradientSdfPacked
            : lineUsesDataDrivenPipeline(flags)
            ? .lineGradientSdfDataDriven
            : .lineGradientSdf,
      ShaderType.lineSDF =>
        lineUsesPackedFloatVertices(shader, flags)
            ? .lineSdfPacked
            : lineUsesDataDrivenPipeline(flags)
            ? .lineSdfDataDriven
            : .lineSdf,
      ShaderType.lineGradient =>
        lineUsesPackedFloatVertices(shader, flags)
            ? .lineGradientPacked
            : lineUsesDataDrivenPipeline(flags)
            ? .lineGradientDataDriven
            : .lineGradient,
      ShaderType.linePattern =>
        lineUsesPackedFloatVertices(shader, flags)
            ? .linePatternPacked
            : lineUsesDataDrivenPipeline(flags)
            ? .linePatternDataDriven
            : .linePattern,
      ShaderType.circle =>
        circleUsesDataDrivenPipeline(flags) ? .circleDataDriven : .circle,
      ShaderType.heatmap =>
        heatmapUsesDataDrivenPipeline(flags) ? .heatmapDataDriven : .heatmap,
      ShaderType.heatmapTexture => .heatmapTexture,
      ShaderType.hillshadePrepare => .hillshadePrepare,
      ShaderType.hillshade => .hillshade,
      ShaderType.raster => .raster,
      ShaderType.backgroundPattern => .backgroundPattern,
      ShaderType.clippingMask => .clippingMask,
      ShaderType.globeDepth => .globeDepth,
      ShaderType.sky => .sky,
      ShaderType.atmosphere => .atmosphere,
      ShaderType.colorRelief => .colorRelief,
      ShaderType.fillExtrusion =>
        fillExtrusionUsesExpandedGpuLayout(flags)
            ? .fillExtrusionExpandedDataDriven
            : fillExtrusionUsesDataDrivenPipeline(flags)
            ? fillExtrusionUsesHeightLayout(flags)
                  ? .fillExtrusionHeight
                  : .fillExtrusionDataDriven
            : .fillExtrusion,
      _ =>
        drawCommandIsCrossTileMerged(flags)
            ? .fillMerged
            : shader == ShaderType.fill && fillUsesDataDrivenPipeline(flags)
            ? .fillDataDriven
            : .fill,
    };

/// Returns the candidate depth-prepass pipeline for a command.
///
/// Only fill extrusion has a depth-prepass pipeline. The planner separately
/// checks [fillExtrusionNeedsDepthPrepass] to decide whether to use it.
RenderPipelineKey? depthPipelineKeyFor({
  required int shader,
  required int flags,
}) => shader != ShaderType.fillExtrusion
    ? null
    : fillExtrusionUsesExpandedGpuLayout(flags)
    ? .fillExtrusionExpandedDataDrivenDepth
    : fillExtrusionUsesDataDrivenPipeline(flags)
    ? fillExtrusionUsesHeightLayout(flags)
          ? .fillExtrusionHeightDepth
          : .fillExtrusionDataDrivenDepth
    : .fillExtrusionDepth;
