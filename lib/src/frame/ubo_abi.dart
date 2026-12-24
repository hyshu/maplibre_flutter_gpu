// Byte-level layout of the uniform buffers the renderer hands to Flutter GPU.
//
// The packer copies matching native uniform blocks and repacks fill properties
// into the layout expected by the Flutter shaders.
import '../native/abi_generated.dart';
import '../native/draw_command.dart';

/// Byte sizes of the uniform blocks exported for one shader.
typedef RendererUboLayout = ({
  int drawableBytes,
  int propsBytes,
  int tilePropsBytes,
});

/// MapLibre shader UBO ABI values used by the Flutter renderer.
abstract final class RendererUboAbi {
  static const noUniformBytes = 0;
  static const float32Bytes = 4;
  static const vec4Bytes = 16;
  static const fillColorComponentCount = 4;

  static const minimumUniformByteAlignment = 16;
  static const minimumUniformAllocationBytes = 16;

  static const drawableMatrixBytes = 64;
  static const drawableMatrixM11Offset = 20;

  static const fillDrawableBytes = 80;
  static const fillPropsBytes = 48;
  static const fillExtrusionDrawableBytes = 112;
  static const fillExtrusionPropsBytes = 80;
  static const lineDrawableBytes = 96;
  static const linePatternDrawableBytes = 112;
  static const lineSdfDrawableBytes = 128;
  static const linePropsBytes = 48;
  static const lineSdfTilePropsBytes = 16;
  static const linePatternTilePropsBytes = 64;
  static const circleDrawableBytes = 112;
  static const circlePropsBytes = 64;
  static const heatmapDrawableBytes = 80;
  static const heatmapPropsBytes = 16;
  static const heatmapTextureDrawableBytes = 80;
  static const hillshadeDrawableBytes = 64;
  static const hillshadePropsBytes = 176;
  static const hillshadeTilePropsBytes = 32;
  static const hillshadePrepareTilePropsBytes = 32;
  static const rasterDrawableBytes = 64;
  static const rasterPropsBytes = 64;

  /// The last padding float in RasterEvaluatedPropsUBO stores the array layer.
  static const rasterArraySliceOffset = 60;
  static const clippingMaskDrawableBytes = 64;
  static const skyBytes = 160;
  static const atmosphereBytes = 96;
  static const colorReliefPropsBytes = 16;
  static const colorReliefTilePropsBytes = 32;

  /// The clip reference a clipping mask writes into the tile mask texture.
  static const tileMaskIdBytes = 16;

  /// Most tiles one batched draw covers. Batched drawable and tile property
  /// ranges are sized for this many members so a changing member count
  /// never moves uniform ranges.
  static const tileBatchMembers = 8;

  /// Bytes per member table entry, holding the vertex start and clip reference.
  static const tileBatchTableEntryBytes = 8;

  /// Bytes in `TileBatchUBO`, which holds the mask size and member count
  /// followed by the starts and references.
  static const tileBatchBytes = 80;
  static const tileBatchMaskWidthOffset = 0;
  static const tileBatchMaskHeightOffset = 4;
  static const tileBatchMemberCountOffset = 8;
  static const tileBatchStartsOffset = 16;
  static const tileBatchIdsOffset = 48;
  static const backgroundPatternDrawableBytes = 96;
  static const backgroundPatternPropsBytes = 64;
  static const mapGlobalBytes = 16;

  static const backgroundPatternAtlasWidthOffset = 84;
  static const backgroundPatternAtlasHeightOffset = 88;
  static const circleCameraDistanceOffset = 100;
  static const circleDevicePixelRatioOffset = 104;
  static const circleGlobeScaleOffset = 108;
  static const circleDataDrivenMaskOffset = 60;
  static const heatmapDataDrivenMaskOffset = 12;
  static const fillExtrusionDataDrivenMaskOffset = 108;

  /// Ground meters per tile unit, written into native padding for materials.
  static const fillExtrusionMetersPerUnitOffset = 100;
  static const fillExtrusionOpacityOffset = 60;
  static const lineDevicePixelRatioOffset = 92;
  static const lineSdfDevicePixelRatioOffset = 120;
  static const lineDataDrivenMaskOffset = 40;
  static const lineOpacityOffset = 20;
  static const lineWidthOffset = 32;
  static const fillDataDrivenMaskOffset = 72;
  static const fillOutlineDevicePixelRatioOffset = 68;
  static const backgroundOpacityOffset = 16;
  static const fillColorOffset = 0;
  static const fillOutlineColorOffset = 16;
  static const fillOpacityOffset = 32;
  static const fillOutlineDataDrivenMaskOffset = 36;

  static const mapGlobalUnitsXOffset = 0;
  static const mapGlobalUnitsYOffset = 4;
  static const mapGlobalWorldWidthOffset = 8;
  static const mapGlobalWorldHeightOffset = 12;
}

/// Exact shader-to-UBO layout map shared by allocation and packing.
RendererUboLayout rendererUboLayoutForShader(int shader) => switch (shader) {
  ShaderType.fill ||
  ShaderType.fillOutline ||
  ShaderType.background ||
  ShaderType.fillOutlineTriangulated => (
    drawableBytes: RendererUboAbi.fillDrawableBytes,
    propsBytes: RendererUboAbi.fillPropsBytes,
    tilePropsBytes: RendererUboAbi.noUniformBytes,
  ),
  ShaderType.fillExtrusion => (
    drawableBytes: RendererUboAbi.fillExtrusionDrawableBytes,
    propsBytes: RendererUboAbi.fillExtrusionPropsBytes,
    tilePropsBytes: RendererUboAbi.noUniformBytes,
  ),
  ShaderType.line || ShaderType.lineGradient => (
    drawableBytes: RendererUboAbi.lineDrawableBytes,
    propsBytes: RendererUboAbi.linePropsBytes,
    tilePropsBytes: RendererUboAbi.noUniformBytes,
  ),
  ShaderType.lineSDF => (
    drawableBytes: RendererUboAbi.lineSdfDrawableBytes,
    propsBytes: RendererUboAbi.linePropsBytes,
    tilePropsBytes: RendererUboAbi.lineSdfTilePropsBytes,
  ),
  ShaderType.linePattern => (
    drawableBytes: RendererUboAbi.linePatternDrawableBytes,
    propsBytes: RendererUboAbi.linePropsBytes,
    tilePropsBytes: RendererUboAbi.linePatternTilePropsBytes,
  ),
  ShaderType.circle => (
    drawableBytes: RendererUboAbi.circleDrawableBytes,
    propsBytes: RendererUboAbi.circlePropsBytes,
    tilePropsBytes: RendererUboAbi.noUniformBytes,
  ),
  ShaderType.raster => (
    drawableBytes: RendererUboAbi.rasterDrawableBytes,
    propsBytes: RendererUboAbi.rasterPropsBytes,
    tilePropsBytes: RendererUboAbi.noUniformBytes,
  ),
  ShaderType.heatmap => (
    drawableBytes: RendererUboAbi.heatmapDrawableBytes,
    propsBytes: RendererUboAbi.heatmapPropsBytes,
    tilePropsBytes: RendererUboAbi.noUniformBytes,
  ),
  ShaderType.heatmapTexture => (
    drawableBytes: RendererUboAbi.heatmapTextureDrawableBytes,
    propsBytes: RendererUboAbi.noUniformBytes,
    tilePropsBytes: RendererUboAbi.noUniformBytes,
  ),
  ShaderType.hillshadePrepare => (
    drawableBytes: RendererUboAbi.hillshadeDrawableBytes,
    propsBytes: RendererUboAbi.noUniformBytes,
    tilePropsBytes: RendererUboAbi.hillshadePrepareTilePropsBytes,
  ),
  ShaderType.hillshade => (
    drawableBytes: RendererUboAbi.hillshadeDrawableBytes,
    propsBytes: RendererUboAbi.hillshadePropsBytes,
    tilePropsBytes: RendererUboAbi.hillshadeTilePropsBytes,
  ),
  ShaderType.colorRelief => (
    drawableBytes: RendererUboAbi.drawableMatrixBytes,
    propsBytes: RendererUboAbi.colorReliefPropsBytes,
    tilePropsBytes: RendererUboAbi.colorReliefTilePropsBytes,
  ),
  ShaderType.globeDepth => (
    drawableBytes: CommandProjectionAbi.size,
    propsBytes: RendererUboAbi.noUniformBytes,
    tilePropsBytes: RendererUboAbi.noUniformBytes,
  ),
  ShaderType.sky => (
    drawableBytes: RendererUboAbi.skyBytes,
    propsBytes: RendererUboAbi.noUniformBytes,
    tilePropsBytes: RendererUboAbi.noUniformBytes,
  ),
  ShaderType.atmosphere => (
    drawableBytes: RendererUboAbi.atmosphereBytes,
    propsBytes: RendererUboAbi.noUniformBytes,
    tilePropsBytes: RendererUboAbi.noUniformBytes,
  ),
  ShaderType.clippingMask => (
    drawableBytes: RendererUboAbi.clippingMaskDrawableBytes,
    propsBytes: RendererUboAbi.tileMaskIdBytes,
    tilePropsBytes: RendererUboAbi.noUniformBytes,
  ),
  ShaderType.backgroundPattern => (
    drawableBytes: RendererUboAbi.backgroundPatternDrawableBytes,
    propsBytes: RendererUboAbi.backgroundPatternPropsBytes,
    tilePropsBytes: RendererUboAbi.noUniformBytes,
  ),
  _ => throw ArgumentError.value(shader, 'shader', 'Unsupported shader type'),
};

/// Whether a byte range contains the complete float at [offset].
bool rendererUboContainsFloat32(int byteLength, int offset) =>
    byteLength >= offset + RendererUboAbi.float32Bytes;

/// Aligns a uniform-buffer offset to the backend's binding requirement.
int alignUniformOffset(int offset, int alignment) {
  assert(offset >= 0);
  assert(alignment > 0);

  return ((offset + alignment - 1) ~/ alignment) * alignment;
}

/// Where one frame's shared uniforms sit, and how large the block must be.
typedef FrameUniformLayout = ({int mapGlobalOffset, int totalBytes});

/// Places `GlobalPaintParamsUBO` after the per-draw uniforms and sizes the
/// frame's uniform block.
///
/// [drawableCursor] is the end of the per-draw uniform range. The returned size
/// is aligned and at least [RendererUboAbi.minimumUniformAllocationBytes].
FrameUniformLayout layoutFrameUniforms({
  required int drawableCursor,
  required int alignment,
  required bool hasMapGlobal,
}) {
  final mapGlobalOffset = hasMapGlobal
      ? alignUniformOffset(drawableCursor, alignment)
      : 0;
  final cursor = hasMapGlobal
      ? mapGlobalOffset + RendererUboAbi.mapGlobalBytes
      : drawableCursor;

  return (
    mapGlobalOffset: mapGlobalOffset,
    totalBytes: alignUniformOffset(
      cursor < RendererUboAbi.minimumUniformAllocationBytes
          ? RendererUboAbi.minimumUniformAllocationBytes
          : cursor,
      alignment,
    ),
  );
}
