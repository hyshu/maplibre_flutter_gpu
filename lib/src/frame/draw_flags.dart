// DrawCommand flag bits and the vertex-layout decisions derived from them.
//
// The bit values must match command_export::DrawCommand on the C++ side. The
// strides and masks must match the Flutter GPU shaders.

import '../native/draw_command.dart';

/// DrawCommand flag bits matching command_export::DrawCommand::Flags plus
/// bridge-owned transport flags that never reach the shader-facing masks.
///
/// Data-driven bits are grouped per layer type and the group masks are shifted
/// down to the shader-facing mask by the helpers below, so the shift amounts
/// and the bit positions can never drift apart.
abstract final class DrawCommandFlags {
  static const crossTileMerged = 1 << 0;
  static const fillExtrusionDataDriven = 1 << 1;
  static const fillColorDataDriven = 1 << 2;
  static const fillOpacityDataDriven = 1 << 3;
  static const fillExtrusionColorDataDriven = 1 << 4;
  static const circleColorDataDriven = 1 << 5;
  static const circleRadiusDataDriven = 1 << 6;
  static const circleBlurDataDriven = 1 << 7;
  static const circleOpacityDataDriven = 1 << 8;
  static const circleStrokeColorDataDriven = 1 << 9;
  static const circleStrokeWidthDataDriven = 1 << 10;
  static const circleStrokeOpacityDataDriven = 1 << 11;
  static const lineColorDataDriven = 1 << 12;
  static const lineBlurDataDriven = 1 << 13;
  static const lineOpacityDataDriven = 1 << 14;
  static const lineGapWidthDataDriven = 1 << 15;
  static const lineOffsetDataDriven = 1 << 16;
  static const lineWidthDataDriven = 1 << 17;
  static const lineFloorWidthDataDriven = 1 << 18;
  static const linePatternDataDriven = 1 << 19;
  static const fillOutlineColorDataDriven = 1 << 20;
  static const fillOutlineOpacityDataDriven = 1 << 21;
  static const depthTest = 1 << 22;
  static const depthWrite = 1 << 23;

  /// Marks a data-driven fill-extrusion vertex buffer that native expanded
  /// from the packed 44-byte layout to a 56-byte float layout.
  ///
  /// Commands with this flag use the expanded pipeline. Native builds from this
  /// repository leave the layout packed and never set it.
  static const fillExtrusionGpuReady = 1 << 24;

  /// Marks a line-family buffer whose packed prefix is expanded to float32.
  /// Its transport stride is 24 bytes for constant paint or 120 bytes for
  /// data-driven paint, and it is uploaded without repacking.
  static const lineGpuReady = 1 << 25;

  static const heatmapWeightDataDriven = 1 << 26;
  static const heatmapRadiusDataDriven = 1 << 27;

  /// A render-target command allocates normalized RGBA8 storage when set.
  static const renderTargetRgba8 = 1 << 28;

  /// Bridge-only marker for a draw covering several tiles of one layer.
  ///
  /// The command's drawable UBO bytes hold one drawable per member followed
  /// by eight-byte entries of vertex start and tile clip reference, and its
  /// fragments clip against the tile mask instead of the stencil attachment.
  static const tileBatched = 1 << 29;

  /// The command carries globe projection uniforms and requires a curved mesh.
  static const globe = 1 << 30;

  /// A second texture maps line progress or terrain elevation to a color.
  static const colorRamp = 1 << 31;

  /// Bit position of the lowest bit in each data-driven group. The helpers
  /// shift by these so a mask and its shift stay defined in one place.
  static const fillDataDrivenShift = 2;
  static const fillExtrusionColorDataDrivenShift = 4;
  static const circleDataDrivenShift = 5;
  static const lineDataDrivenShift = 12;
  static const fillOutlineDataDrivenShift = 20;
  static const heatmapDataDrivenShift = 26;

  static const heatmapDataDrivenMask =
      heatmapWeightDataDriven | heatmapRadiusDataDriven;

  static const fillDataDrivenMask = fillColorDataDriven | fillOpacityDataDriven;

  static const fillOutlineDataDrivenMask =
      fillOutlineColorDataDriven | fillOutlineOpacityDataDriven;

  static const circleDataDrivenMask =
      circleColorDataDriven |
      circleRadiusDataDriven |
      circleBlurDataDriven |
      circleOpacityDataDriven |
      circleStrokeColorDataDriven |
      circleStrokeWidthDataDriven |
      circleStrokeOpacityDataDriven;

  static const lineDataDrivenMask =
      lineColorDataDriven |
      lineBlurDataDriven |
      lineOpacityDataDriven |
      lineGapWidthDataDriven |
      lineOffsetDataDriven |
      lineWidthDataDriven |
      lineFloorWidthDataDriven |
      linePatternDataDriven;
}

/// Native vertex stride of a cross-tile merged buffer.
///
/// Merged geometry uses a plain `float x, y` vertex on both the native and
/// Flutter GPU sides, so no repacking is needed.
const mergedVertexStride = 8;

/// Whether the command draws a cross-tile merged buffer.
bool drawCommandIsCrossTileMerged(int flags) =>
    (flags & DrawCommandFlags.crossTileMerged) != 0;

/// Whether the command draws the concatenated tiles of one layer.
bool drawCommandIsTileBatched(int flags) =>
    (flags & DrawCommandFlags.tileBatched) != 0;

/// Whether the effective MapLibre depth state enables depth testing.
bool drawCommandUsesDepth(int flags) =>
    (flags & DrawCommandFlags.depthTest) != 0;

/// Whether the effective MapLibre depth state writes to the depth buffer.
bool drawCommandWritesDepth(int flags) =>
    (flags & DrawCommandFlags.depthWrite) != 0;

/// Whether the shader belongs to the supported line family.
bool isLineShader(int shader) =>
    shader == ShaderType.line ||
    shader == ShaderType.lineSDF ||
    shader == ShaderType.lineGradient ||
    shader == ShaderType.linePattern;

/// Whether a fill command needs the normalized 28-byte data-driven pipeline.
bool fillUsesDataDrivenPipeline(int flags) =>
    (flags & DrawCommandFlags.fillDataDrivenMask) != 0;

/// Two-bit mask consumed by FillDDVertex (bit0=color, bit1=opacity).
int fillDataDrivenMask(int flags) =>
    (flags & DrawCommandFlags.fillDataDrivenMask) >>
    DrawCommandFlags.fillDataDrivenShift;

/// Exported fill vertex stride for the command flags.
int fillVertexStride(int flags) => fillUsesDataDrivenPipeline(flags) ? 28 : 4;

/// Whether a triangulated fill-outline command carries normalized paint
/// attributes in addition to its native 8-byte line-layout vertex.
bool fillOutlineUsesDataDrivenPipeline(int flags) =>
    (flags & DrawCommandFlags.fillOutlineDataDrivenMask) != 0;

/// Two-bit mask consumed by FillOutlineTriangulatedDDVertex
/// (bit0=outline-color, bit1=opacity).
int fillOutlineDataDrivenMask(int flags) =>
    (flags & DrawCommandFlags.fillOutlineDataDrivenMask) >>
    DrawCommandFlags.fillOutlineDataDrivenShift;

/// Exported triangulated fill-outline stride. The DD layout appends the
/// outline-color and opacity ranges at byte offsets 8 and 24.
int fillOutlineVertexStride(int flags) =>
    fillOutlineUsesDataDrivenPipeline(flags) ? 32 : 8;

/// Whether a fill-extrusion command uses the normalized data-driven layout.
bool fillExtrusionUsesDataDrivenPipeline(int flags) =>
    (flags & DrawCommandFlags.fillExtrusionDataDriven) != 0;

/// Whether a fill-extrusion command uses the expanded 56-byte data-driven
/// layout marked by [DrawCommandFlags.fillExtrusionGpuReady].
bool fillExtrusionUsesExpandedGpuLayout(int flags) =>
    fillExtrusionUsesDataDrivenPipeline(flags) &&
    (flags & DrawCommandFlags.fillExtrusionGpuReady) != 0;

/// Whether the GPU can use the uniform color and omit vertex color ranges.
bool fillExtrusionUsesHeightLayout(int flags) =>
    fillExtrusionUsesDataDrivenPipeline(flags) &&
    !fillExtrusionUsesExpandedGpuLayout(flags) &&
    fillExtrusionDataDrivenMask(flags) == 0;

/// One-bit mask consumed by FillExtrusionDDVertex (bit0=color).
int fillExtrusionDataDrivenMask(int flags) =>
    (flags & DrawCommandFlags.fillExtrusionColorDataDriven) >>
    DrawCommandFlags.fillExtrusionColorDataDrivenShift;

/// Exported fill-extrusion stride. Command Export's normalized DD layout is 44
/// bytes. Older bridge artifacts can instead mark a 56-byte expanded layout.
int fillExtrusionVertexStride(int flags) {
  if (!fillExtrusionUsesDataDrivenPipeline(flags)) return 12;

  return fillExtrusionUsesExpandedGpuLayout(flags) ? 56 : 44;
}

/// Whether fill extrusion needs a depth prepass for [opacity].
///
/// An opacity below 1 or a NaN value requires the prepass.
bool fillExtrusionNeedsDepthPrepass(double opacity) => !(opacity >= 1.0);

/// Whether a circle command needs the normalized 76-byte pipeline.
bool circleUsesDataDrivenPipeline(int flags) =>
    (flags & DrawCommandFlags.circleDataDrivenMask) != 0;

/// Seven-bit mask consumed by CircleDD shaders. The order matches MapLibre's
/// shader attributes from color through stroke-opacity.
int circleDataDrivenMask(int flags) =>
    (flags & DrawCommandFlags.circleDataDrivenMask) >>
    DrawCommandFlags.circleDataDrivenShift;

/// Exported circle vertex stride for the command flags.
int circleVertexStride(int flags) =>
    circleUsesDataDrivenPipeline(flags) ? 76 : 4;

/// Whether a heatmap command carries weight or radius interpolation ranges.
bool heatmapUsesDataDrivenPipeline(int flags) =>
    (flags & DrawCommandFlags.heatmapDataDrivenMask) != 0;

/// Shader mask whose low two bits select weight and radius attributes.
int heatmapDataDrivenMask(int flags) =>
    (flags & DrawCommandFlags.heatmapDataDrivenMask) >>
    DrawCommandFlags.heatmapDataDrivenShift;

/// Native heatmap stride with packed position and optional float paint ranges.
int heatmapVertexStride(int flags) =>
    heatmapUsesDataDrivenPipeline(flags) ? 20 : 4;

/// Whether a line-family command needs the normalized data-driven pipeline.
bool lineUsesDataDrivenPipeline(int flags) =>
    (flags & DrawCommandFlags.lineDataDrivenMask) != 0;

/// Whether constant-paint lines and triangulated outlines upload the compact
/// 12-byte vertex layout. `MAPLIBRE_PACKED_LINE_VERTICES=false` restores the
/// expanded 24-byte floats.
const packedLineVerticesEnabled = bool.fromEnvironment(
  'MAPLIBRE_PACKED_LINE_VERTICES',
  defaultValue: true,
);

/// Whether a line or triangulated outline encodes eight bytes as three floats.
///
/// Each float holds an exact nonnegative integer of at most 24 bits. Expanded
/// bridge buffers and data-driven attributes retain their existing layouts.
bool lineUsesPackedFloatVertices(int shader, int flags) =>
    packedLineVerticesEnabled &&
    !drawCommandIsCrossTileMerged(flags) &&
    (flags & DrawCommandFlags.lineGpuReady) == 0 &&
    ((isLineShader(shader) && !lineUsesDataDrivenPipeline(flags)) ||
        (shader == ShaderType.fillOutlineTriangulated &&
            !fillOutlineUsesDataDrivenPipeline(flags)));

/// Eight-bit mask consumed by Line DD shaders, ordered color, blur, opacity,
/// gap-width, offset, width, floor-width, and pattern.
int lineDataDrivenMask(int flags) =>
    (flags & DrawCommandFlags.lineDataDrivenMask) >>
    DrawCommandFlags.lineDataDrivenShift;

/// Exported line-family stride. Command Export emits packed 8/88-byte layouts.
/// Bridge-expanded compatibility layouts remain 24/120 bytes when bit25 is set.
int lineVertexStride(int flags) {
  final dataDriven = lineUsesDataDrivenPipeline(flags);
  if ((flags & DrawCommandFlags.lineGpuReady) != 0) {
    return dataDriven ? 120 : 24;
  }
  return dataDriven ? 88 : 8;
}

/// Vertex stride consumed by the selected Flutter GPU shader layout.
int gpuVertexStride(int shader, int flags) {
  final usesMergedLayout =
      drawCommandIsCrossTileMerged(flags) &&
      (shader == ShaderType.background ||
          (shader == ShaderType.fill && !fillUsesDataDrivenPipeline(flags)));
  if (usesMergedLayout) return mergedVertexStride;
  if (lineUsesPackedFloatVertices(shader, flags)) return 12;

  return switch (shader) {
    ShaderType.fill => fillVertexStride(flags) + 4,
    ShaderType.fillOutline ||
    ShaderType.background ||
    ShaderType.clippingMask ||
    ShaderType.globeDepth ||
    ShaderType.sky ||
    ShaderType.atmosphere ||
    ShaderType.heatmapTexture ||
    ShaderType.backgroundPattern => 8,
    ShaderType.circle => circleVertexStride(flags) + 4,
    ShaderType.heatmap => heatmapVertexStride(flags) + 4,
    ShaderType.fillExtrusion =>
      fillExtrusionUsesHeightLayout(flags)
          ? 40
          : fillExtrusionUsesDataDrivenPipeline(flags)
          ? 56
          : 24,
    ShaderType.line ||
    ShaderType.lineSDF ||
    ShaderType.lineGradient ||
    ShaderType.linePattern => lineUsesDataDrivenPipeline(flags) ? 120 : 24,
    ShaderType.fillOutlineTriangulated =>
      fillOutlineUsesDataDrivenPipeline(flags) ? 48 : 24,
    ShaderType.colorRelief ||
    ShaderType.raster ||
    ShaderType.hillshadePrepare ||
    ShaderType.hillshade => 16,
    _ => throw ArgumentError.value(shader, 'shader', 'Unsupported shader type'),
  };
}
