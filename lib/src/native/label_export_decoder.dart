import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Color;

import '../labels/label_data.dart';
import 'abi_generated.dart';

part 'labels/blob_decoder.dart';
part 'labels/placement_decoder.dart';
part 'labels/record_decoder.dart';
part 'labels/static_decoder.dart';

const _textPlacedFlag = 1 << 0;
const _iconPlacedFlag = 1 << 1;
const _textAlongLineFlag = 1 << 2;
const _iconAlongLineFlag = 1 << 3;
const _screenSpaceFlag = 1 << 4;
const _fontFaceBaselineFlag = 1 << 5;

// FreeType includes a three-pixel glyph border. MapLibre places its 24-pixel
// em at a shaping offset of -17 from the label center.
const _fontFaceBaseline = (24 + 3 - 17) / 24;

const _verticalFlag = 1 << 0;
const _iconSdfFlag = 1 << 1;
const _textPitchMapFlag = 1 << 2;
const _textRotationMapFlag = 1 << 3;
const _iconPitchMapFlag = 1 << 4;
const _iconRotationMapFlag = 1 << 5;
const _textKeepUprightFlag = 1 << 6;
const _iconKeepUprightFlag = 1 << 7;
const _textRtlFlag = 1 << 8;
const _featureIdNumericFlag = 1 << 9;

const _sectionColorFlag = 1 << 0;
const _sectionImageFlag = 1 << 1;
