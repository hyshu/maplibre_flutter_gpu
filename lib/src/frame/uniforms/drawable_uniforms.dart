part of '../uniform_packer.dart';

/// Packs fields after the matrix, including renderer values in native padding.
void _packDrawableUniforms({
  required CommandPayloadReader payload,
  required Uint8List destination,
  required ByteData destinationData,
  required int shader,
  required int flags,
  required int drawableOffset,
  required int drawableLength,
  required double devicePixelRatio,
  required int textureWidth,
  required int textureHeight,
  int? sourceOffset,
  int? sourceSize,
  bool batched = false,
}) {
  // These drawables contain only the matrix, which the caller already copied.
  if (shader == ShaderType.raster ||
      shader == ShaderType.hillshadePrepare ||
      shader == ShaderType.hillshade) {
    return;
  }

  final isLine = isLineShader(shader);
  final isDataDrivenFill =
      shader == ShaderType.fill && fillUsesDataDrivenPipeline(flags);
  if (isLine ||
      isDataDrivenFill ||
      shader == ShaderType.circle ||
      shader == ShaderType.heatmap ||
      shader == ShaderType.heatmapTexture ||
      shader == ShaderType.fillExtrusion ||
      shader == ShaderType.fillOutlineTriangulated ||
      shader == ShaderType.backgroundPattern) {
    _copyDrawableTail(
      payload: payload,
      destination: destination,
      drawableOffset: drawableOffset,
      drawableLength: drawableLength,
      sourceOffset: sourceOffset ?? payload.drawableOffset,
      sourceSize: sourceSize ?? payload.drawableSize,
    );
  } else {
    // Fixed fill and background shaders consume no fields beyond the matrix.
    destination.fillRange(
      drawableOffset + RendererUboAbi.drawableMatrixBytes,
      drawableOffset + drawableLength,
      0,
    );
  }

  if (shader == ShaderType.fillExtrusion && payload.hasFillExtrusionFeatures) {
    destinationData.setFloat32(
      drawableOffset + RendererUboAbi.fillExtrusionMetersPerUnitOffset,
      fillExtrusionMetersPerUnit(
        payload.fillExtrusionTileZ,
        payload.fillExtrusionTileY,
      ),
      Endian.little,
    );
  }

  if (shader == ShaderType.backgroundPattern) {
    // Native drawable padding supplies atlas dimensions in place of global UBOs.
    destinationData.setFloat32(
      drawableOffset + RendererUboAbi.backgroundPatternAtlasWidthOffset,
      textureWidth.toDouble(),
      Endian.little,
    );
    destinationData.setFloat32(
      drawableOffset + RendererUboAbi.backgroundPatternAtlasHeightOffset,
      textureHeight.toDouble(),
      Endian.little,
    );
  } else if (shader == ShaderType.circle) {
    // The native globe scale shares byte 100 with the camera distance patch.
    if ((flags & DrawCommandFlags.globe) != 0) {
      destinationData.setFloat32(
        drawableOffset + RendererUboAbi.circleGlobeScaleOffset,
        destinationData.getFloat32(
          drawableOffset + RendererUboAbi.circleCameraDistanceOffset,
          Endian.little,
        ),
        Endian.little,
      );
    }
    destinationData.setFloat32(
      drawableOffset + RendererUboAbi.circleCameraDistanceOffset,
      payload.cameraDistance,
      Endian.little,
    );
    destinationData.setFloat32(
      drawableOffset + RendererUboAbi.circleDevicePixelRatioOffset,
      devicePixelRatio,
      Endian.little,
    );
  } else if (shader == ShaderType.fillExtrusion &&
      fillExtrusionUsesDataDrivenPipeline(flags)) {
    destinationData.setUint32(
      drawableOffset + RendererUboAbi.fillExtrusionDataDrivenMaskOffset,
      fillExtrusionDataDrivenMask(flags),
      Endian.little,
    );
  } else if (shader == ShaderType.line || shader == ShaderType.lineGradient) {
    destinationData.setFloat32(
      drawableOffset + RendererUboAbi.lineDevicePixelRatioOffset,
      devicePixelRatio,
      Endian.little,
    );
  } else if (shader == ShaderType.lineSDF) {
    destinationData.setFloat32(
      drawableOffset + RendererUboAbi.lineSdfDevicePixelRatioOffset,
      devicePixelRatio,
      Endian.little,
    );
  } else if (shader == ShaderType.fillOutlineTriangulated) {
    destinationData.setFloat32(
      drawableOffset + RendererUboAbi.fillOutlineDevicePixelRatioOffset,
      devicePixelRatio,
      Endian.little,
    );
  } else if (isDataDrivenFill) {
    // Batched members store the mask as a whole float because every backend
    // can upload float uniform arrays.
    if (batched) {
      destinationData.setFloat32(
        drawableOffset + RendererUboAbi.fillDataDrivenMaskOffset,
        fillDataDrivenMask(flags).toDouble(),
        Endian.little,
      );
    } else {
      destinationData.setUint32(
        drawableOffset + RendererUboAbi.fillDataDrivenMaskOffset,
        fillDataDrivenMask(flags),
        Endian.little,
      );
    }
  }
}
