import 'dart:typed_data';

import 'abi_generated.dart';
import 'draw_command.dart';

/// Optional blocks in the native command payload, in their serialized order.
abstract final class CommandPayloadSections {
  static const texture = 1;
  static const stencil = 2;
  static const renderTarget = 4;
  static const camera = 8;
  static const fillExtrusionFeatures = 16;
  static const depthRange = 32;
  static const projection = 64;
  static const colorRamp = 128;
  static const all =
      texture |
      stencil |
      renderTarget |
      camera |
      fillExtrusionFeatures |
      depthRange |
      projection |
      colorRamp;
}

/// Reuses a checked cursor over one frame's borrowed command payload arena.
///
/// The arena must remain alive while this reader is used. Call [read] for each
/// command and only consume fields when it returns true. No native bytes are
/// retained by prepared graphs or copied into fixed-size command records.
final class CommandPayloadReader {
  CommandPayloadReader(this.bytes) : data = ByteData.sublistView(bytes);

  final Uint8List bytes;
  final ByteData data;
  var drawableOffset = 0;
  var drawableSize = 0;
  var propsOffset = 0;
  var propsSize = 0;
  var tilePropsOffset = 0;
  var tilePropsSize = 0;
  var _textureOffset = -1;
  var _rampOffset = -1;
  var _stencilOffset = -1;
  var _renderTargetOffset = -1;
  var _cameraOffset = -1;
  var _fillExtrusionFeaturesOffset = -1;
  var _depthRangeOffset = -1;

  /// Start of the per-tile globe uniforms, or -1 for planar draws.
  var projectionOffset = -1;

  /// Selects a command after validating every block against its payload range.
  ///
  /// Empty payloads are valid. Misaligned, truncated, unknown, or out-of-range
  /// blocks return false without reading beyond the borrowed arena.
  bool read(ByteData commands, int commandOffset) {
    drawableOffset = 0;
    drawableSize = 0;
    propsOffset = 0;
    propsSize = 0;
    tilePropsOffset = 0;
    tilePropsSize = 0;
    _textureOffset = -1;
    _rampOffset = -1;
    _stencilOffset = -1;
    _renderTargetOffset = -1;
    _cameraOffset = -1;
    _fillExtrusionFeaturesOffset = -1;
    _depthRangeOffset = -1;
    projectionOffset = -1;
    if (commandOffset < 0 ||
        commandOffset > commands.lengthInBytes - DrawCommandAbi.size) {
      return false;
    }
    final start = commands.getUint32(
      commandOffset + DrawCommandAbi.payloadOffset,
      Endian.little,
    );
    final size = commands.getUint32(
      commandOffset + DrawCommandAbi.payloadSize,
      Endian.little,
    );
    if (size == 0) return start == 0;
    if ((start & 7) != 0 ||
        (size & 7) != 0 ||
        size < CommandPayloadHeaderAbi.size ||
        start > bytes.lengthInBytes ||
        size > bytes.lengthInBytes - start) {
      return false;
    }
    final end = start + size;
    final sections = data.getUint16(
      start + CommandPayloadHeaderAbi.sections,
      Endian.little,
    );
    if ((sections & ~CommandPayloadSections.all) != 0) return false;
    drawableSize = data.getUint16(
      start + CommandPayloadHeaderAbi.drawableUBOSize,
      Endian.little,
    );
    propsSize = data.getUint16(
      start + CommandPayloadHeaderAbi.propsUBOSize,
      Endian.little,
    );
    tilePropsSize = data.getUint16(
      start + CommandPayloadHeaderAbi.tilePropsUBOSize,
      Endian.little,
    );
    drawableOffset = start + CommandPayloadHeaderAbi.size;
    propsOffset = (drawableOffset + drawableSize + 3) & ~3;
    tilePropsOffset = (propsOffset + propsSize + 3) & ~3;
    var cursor = tilePropsOffset + tilePropsSize;
    if ((sections & CommandPayloadSections.texture) != 0) {
      cursor = (cursor + 7) & ~7;
      _textureOffset = cursor;
      cursor += CommandTextureAbi.size;
    }
    if ((sections & CommandPayloadSections.stencil) != 0) {
      cursor = (cursor + 3) & ~3;
      _stencilOffset = cursor;
      cursor += CommandStencilAbi.size;
    }
    if ((sections & CommandPayloadSections.renderTarget) != 0) {
      cursor = (cursor + 3) & ~3;
      _renderTargetOffset = cursor;
      cursor += CommandRenderTargetAbi.size;
    }
    if ((sections & CommandPayloadSections.camera) != 0) {
      cursor = (cursor + 3) & ~3;
      _cameraOffset = cursor;
      cursor += 4;
    }
    if ((sections & CommandPayloadSections.fillExtrusionFeatures) != 0) {
      cursor = (cursor + 7) & ~7;
      _fillExtrusionFeaturesOffset = cursor;
      cursor += CommandFillExtrusionFeaturesAbi.size;
    }
    if ((sections & CommandPayloadSections.depthRange) != 0) {
      cursor = (cursor + 3) & ~3;
      _depthRangeOffset = cursor;
      cursor += CommandDepthRangeAbi.size;
    }
    if ((sections & CommandPayloadSections.projection) != 0) {
      cursor = (cursor + 3) & ~3;
      projectionOffset = cursor;
      cursor += CommandProjectionAbi.size;
    }
    if ((sections & CommandPayloadSections.colorRamp) != 0) {
      cursor = (cursor + 7) & ~7;
      _rampOffset = cursor;
      cursor += CommandTextureAbi.size;
    }

    return ((cursor + 7) & ~7) == end;
  }

  int _uint32(int block, int offset, [int absent = 0]) =>
      block < 0 ? absent : data.getUint32(block + offset, Endian.little);

  int get textureAddress => _textureOffset < 0
      ? 0
      : data.getUint64(_textureOffset + CommandTextureAbi.data, Endian.little);
  int get textureWidth => _uint32(_textureOffset, CommandTextureAbi.width);
  int get textureHeight => _uint32(_textureOffset, CommandTextureAbi.height);
  int get textureId => _uint32(_textureOffset, CommandTextureAbi.id);
  int get textureVersion => _uint32(_textureOffset, CommandTextureAbi.version);
  int get textureChannels =>
      _uint32(_textureOffset, CommandTextureAbi.channels);
  int get textureFilter => _uint32(
    _textureOffset,
    CommandTextureAbi.filter,
    TextureFilterType.linear,
  );

  /// The optional gradient texture is independent of the repeating dash atlas.
  int get rampAddress => _rampOffset < 0
      ? 0
      : data.getUint64(_rampOffset + CommandTextureAbi.data, Endian.little);
  int get rampWidth => _uint32(_rampOffset, CommandTextureAbi.width);
  int get rampHeight => _uint32(_rampOffset, CommandTextureAbi.height);
  int get rampId => _uint32(_rampOffset, CommandTextureAbi.id);
  int get rampVersion => _uint32(_rampOffset, CommandTextureAbi.version);
  int get rampChannels => _uint32(_rampOffset, CommandTextureAbi.channels);
  int get stencilReference =>
      _uint32(_stencilOffset, CommandStencilAbi.reference);
  int get stencilMode => _uint32(_stencilOffset, CommandStencilAbi.mode);
  int get renderTargetId =>
      _uint32(_renderTargetOffset, CommandRenderTargetAbi.id);
  int get renderTargetWidth =>
      _uint32(_renderTargetOffset, CommandRenderTargetAbi.width);
  int get renderTargetHeight =>
      _uint32(_renderTargetOffset, CommandRenderTargetAbi.height);
  double get cameraDistance =>
      _cameraOffset < 0 ? 0 : data.getFloat32(_cameraOffset, Endian.little);

  double _depth(int offset, double fallback) => _depthRangeOffset < 0
      ? fallback
      : data.getFloat32(_depthRangeOffset + offset, Endian.little);

  /// Normalized viewport depths. An omitted range spans the entire buffer.
  double get depthNear => _depth(CommandDepthRangeAbi.nearDepth, 0);
  double get depthFar => _depth(CommandDepthRangeAbi.farDepth, 1);

  /// Far viewport depth for custom 3D geometry sharing the map attachment.
  double get depthFar3D => _depth(CommandDepthRangeAbi.far3D, 1);

  /// Whether the selected command describes its fill-extrusion feature parts.
  bool get hasFillExtrusionFeatures => _fillExtrusionFeaturesOffset >= 0;

  /// The native address of the first part record, or zero.
  int get fillExtrusionPartsAddress => _fillExtrusionFeaturesOffset < 0
      ? 0
      : data.getUint64(
          _fillExtrusionFeaturesOffset + CommandFillExtrusionFeaturesAbi.parts,
          Endian.little,
        );

  /// The native address of the style layer ID's UTF-8 bytes, or zero.
  int get fillExtrusionLayerIdAddress => _fillExtrusionFeaturesOffset < 0
      ? 0
      : data.getUint64(
          _fillExtrusionFeaturesOffset +
              CommandFillExtrusionFeaturesAbi.layerId,
          Endian.little,
        );
  int get fillExtrusionLayerIdLength => _uint32(
    _fillExtrusionFeaturesOffset,
    CommandFillExtrusionFeaturesAbi.layerIdLength,
  );
  int get fillExtrusionPartCount => _uint32(
    _fillExtrusionFeaturesOffset,
    CommandFillExtrusionFeaturesAbi.partCount,
  );
  int get fillExtrusionPartStride => _uint32(
    _fillExtrusionFeaturesOffset,
    CommandFillExtrusionFeaturesAbi.partStride,
  );
  int get fillExtrusionTileWrap => _fillExtrusionFeaturesOffset < 0
      ? 0
      : data.getInt32(
          _fillExtrusionFeaturesOffset +
              CommandFillExtrusionFeaturesAbi.tileWrap,
          Endian.little,
        );
  int get fillExtrusionTileOverscaledZ => _uint32(
    _fillExtrusionFeaturesOffset,
    CommandFillExtrusionFeaturesAbi.tileOverscaledZ,
  );
  int get fillExtrusionTileZ => _uint32(
    _fillExtrusionFeaturesOffset,
    CommandFillExtrusionFeaturesAbi.tileZ,
  );
  int get fillExtrusionTileX => _uint32(
    _fillExtrusionFeaturesOffset,
    CommandFillExtrusionFeaturesAbi.tileX,
  );
  int get fillExtrusionTileY => _uint32(
    _fillExtrusionFeaturesOffset,
    CommandFillExtrusionFeaturesAbi.tileY,
  );
  int get fillExtrusionSegmentIndex => _uint32(
    _fillExtrusionFeaturesOffset,
    CommandFillExtrusionFeaturesAbi.segmentIndex,
  );

  /// The immutable native bucket's metadata identity, or zero.
  int get fillExtrusionMetadataId => _fillExtrusionFeaturesOffset < 0
      ? 0
      : data.getUint64(
          _fillExtrusionFeaturesOffset +
              CommandFillExtrusionFeaturesAbi.metadataId,
          Endian.little,
        );

  double get matrixM00 =>
      drawableSize < 64 ? 0 : data.getFloat32(drawableOffset, Endian.little);
  double get matrixM11 => drawableSize < 64
      ? 0
      : data.getFloat32(drawableOffset + 20, Endian.little);
}
