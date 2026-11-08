/// Properties accepted by a MapLibre style layer.
abstract interface class LayerProperties {
  Map<String, dynamic> toJson({bool skipNulls = true});
}

/// Paint and layout properties for a `heatmap` layer.
///
/// Values accept constants and MapLibre style expressions. Weight and radius
/// can depend on feature properties. Color expressions use `heatmap-density`.
class const HeatmapLayerProperties({
  /// Kernel radius in logical pixels.
  final dynamic heatmapRadius,

  /// Contribution of each point to the accumulated density.
  final dynamic heatmapWeight,

  /// Multiplier applied to the accumulated density before color mapping.
  final dynamic heatmapIntensity,

  /// Color ramp evaluated from density values between zero and one.
  final dynamic heatmapColor,

  /// Opacity applied after the density has been mapped to color.
  final dynamic heatmapOpacity,

  /// Layout visibility, either `visible` or `none`.
  final dynamic visibility,
}) implements LayerProperties {
  /// Replaces properties whose values in `changes` are non-null.
  HeatmapLayerProperties copyWith(HeatmapLayerProperties changes) => .new(
    heatmapRadius: changes.heatmapRadius ?? heatmapRadius,
    heatmapWeight: changes.heatmapWeight ?? heatmapWeight,
    heatmapIntensity: changes.heatmapIntensity ?? heatmapIntensity,
    heatmapColor: changes.heatmapColor ?? heatmapColor,
    heatmapOpacity: changes.heatmapOpacity ?? heatmapOpacity,
    visibility: changes.visibility ?? visibility,
  );

  /// Encodes style property names, retaining reset values when `skipNulls`
  /// is false.
  @override
  Map<String, dynamic> toJson({bool skipNulls = true}) {
    final result = <String, dynamic>{};

    void add(String name, dynamic value) {
      if (value != null || !skipNulls) result[name] = value;
    }

    add('heatmap-radius', heatmapRadius);
    add('heatmap-weight', heatmapWeight);
    add('heatmap-intensity', heatmapIntensity);
    add('heatmap-color', heatmapColor);
    add('heatmap-opacity', heatmapOpacity);
    add('visibility', visibility);

    return result;
  }

  /// Reads style property names while leaving expression values unchanged.
  factory fromJson(Map<String, dynamic> json) => .new(
    heatmapRadius: json['heatmap-radius'],
    heatmapWeight: json['heatmap-weight'],
    heatmapIntensity: json['heatmap-intensity'],
    heatmapColor: json['heatmap-color'],
    heatmapOpacity: json['heatmap-opacity'],
    visibility: json['visibility'],
  );
}

/// Paint and layout properties for a `hillshade` layer.
///
/// Values accept constants and zoom expressions.
/// Multidirectional shading accepts arrays of light directions, altitudes,
/// highlight colors, and shadow colors for up to four lights. Shorter arrays
/// repeat their last value. Feature expressions are not supported.
class const HillshadeLayerProperties({
  /// Color applied to terrain accents by the `standard` method.
  final dynamic hillshadeAccentColor,

  /// Strength of the shading, between zero and one.
  final dynamic hillshadeExaggeration,

  /// Color or array of colors for slopes facing the lights.
  final dynamic hillshadeHighlightColor,

  /// Light altitude or array of altitudes from zero to 90 degrees above the
  /// horizon. Used by `basic`, `combined`, and `multidirectional` shading.
  final dynamic hillshadeIlluminationAltitude,

  /// Reference for light directions, either `map` or `viewport`.
  final dynamic hillshadeIlluminationAnchor,

  /// Light direction or array of directions from zero to 359 clockwise degrees
  /// from north.
  /// North is the top of the viewport when the anchor is `viewport`.
  final dynamic hillshadeIlluminationDirection,

  /// Shading algorithm, one of `standard`, `basic`, `combined`, `igor`, or
  /// `multidirectional`.
  final dynamic hillshadeMethod,

  /// Color or array of colors for slopes facing away from the lights.
  final dynamic hillshadeShadowColor,

  /// Layout visibility, either `visible` or `none`.
  final dynamic visibility,
}) implements LayerProperties {
  /// Replaces properties whose values in `changes` are non-null.
  HillshadeLayerProperties copyWith(HillshadeLayerProperties changes) => .new(
    hillshadeAccentColor: changes.hillshadeAccentColor ?? hillshadeAccentColor,
    hillshadeExaggeration:
        changes.hillshadeExaggeration ?? hillshadeExaggeration,
    hillshadeHighlightColor:
        changes.hillshadeHighlightColor ?? hillshadeHighlightColor,
    hillshadeIlluminationAltitude:
        changes.hillshadeIlluminationAltitude ?? hillshadeIlluminationAltitude,
    hillshadeIlluminationAnchor:
        changes.hillshadeIlluminationAnchor ?? hillshadeIlluminationAnchor,
    hillshadeIlluminationDirection:
        changes.hillshadeIlluminationDirection ??
        hillshadeIlluminationDirection,
    hillshadeMethod: changes.hillshadeMethod ?? hillshadeMethod,
    hillshadeShadowColor: changes.hillshadeShadowColor ?? hillshadeShadowColor,
    visibility: changes.visibility ?? visibility,
  );

  /// Encodes style property names, retaining reset values when `skipNulls`
  /// is false.
  @override
  Map<String, dynamic> toJson({bool skipNulls = true}) {
    final result = <String, dynamic>{};

    void add(String name, dynamic value) {
      if (value != null || !skipNulls) result[name] = value;
    }

    add('hillshade-accent-color', hillshadeAccentColor);
    add('hillshade-exaggeration', hillshadeExaggeration);
    add('hillshade-highlight-color', hillshadeHighlightColor);
    add('hillshade-illumination-altitude', hillshadeIlluminationAltitude);
    add('hillshade-illumination-anchor', hillshadeIlluminationAnchor);
    add('hillshade-illumination-direction', hillshadeIlluminationDirection);
    add('hillshade-method', hillshadeMethod);
    add('hillshade-shadow-color', hillshadeShadowColor);
    add('visibility', visibility);

    return result;
  }

  /// Reads style property names while leaving expression values unchanged.
  factory fromJson(Map<String, dynamic> json) => .new(
    hillshadeAccentColor: json['hillshade-accent-color'],
    hillshadeExaggeration: json['hillshade-exaggeration'],
    hillshadeHighlightColor: json['hillshade-highlight-color'],
    hillshadeIlluminationAltitude: json['hillshade-illumination-altitude'],
    hillshadeIlluminationAnchor: json['hillshade-illumination-anchor'],
    hillshadeIlluminationDirection: json['hillshade-illumination-direction'],
    hillshadeMethod: json['hillshade-method'],
    hillshadeShadowColor: json['hillshade-shadow-color'],
    visibility: json['visibility'],
  );
}

/// Paint and layout properties for a `fill-extrusion` layer.
///
/// Values are intentionally `dynamic`: MapLibre properties accept both
/// constants and style expressions such as `['get', 'height']`.
class const FillExtrusionLayerProperties({
  final dynamic fillExtrusionOpacity,
  final dynamic fillExtrusionColor,
  final dynamic fillExtrusionTranslate,
  final dynamic fillExtrusionTranslateAnchor,
  final dynamic fillExtrusionPattern,
  final dynamic fillExtrusionHeight,
  final dynamic fillExtrusionBase,
  final dynamic fillExtrusionVerticalGradient,
  final dynamic visibility,
}) implements LayerProperties {
  FillExtrusionLayerProperties copyWith(
    FillExtrusionLayerProperties changes,
  ) => .new(
    fillExtrusionOpacity: changes.fillExtrusionOpacity ?? fillExtrusionOpacity,
    fillExtrusionColor: changes.fillExtrusionColor ?? fillExtrusionColor,
    fillExtrusionTranslate:
        changes.fillExtrusionTranslate ?? fillExtrusionTranslate,
    fillExtrusionTranslateAnchor:
        changes.fillExtrusionTranslateAnchor ?? fillExtrusionTranslateAnchor,
    fillExtrusionPattern: changes.fillExtrusionPattern ?? fillExtrusionPattern,
    fillExtrusionHeight: changes.fillExtrusionHeight ?? fillExtrusionHeight,
    fillExtrusionBase: changes.fillExtrusionBase ?? fillExtrusionBase,
    fillExtrusionVerticalGradient:
        changes.fillExtrusionVerticalGradient ?? fillExtrusionVerticalGradient,
    visibility: changes.visibility ?? visibility,
  );

  @override
  Map<String, dynamic> toJson({bool skipNulls = true}) {
    final result = <String, dynamic>{};

    void add(String name, dynamic value) {
      if (value != null || !skipNulls) result[name] = value;
    }

    add('fill-extrusion-opacity', fillExtrusionOpacity);
    add('fill-extrusion-color', fillExtrusionColor);
    add('fill-extrusion-translate', fillExtrusionTranslate);
    add('fill-extrusion-translate-anchor', fillExtrusionTranslateAnchor);
    add('fill-extrusion-pattern', fillExtrusionPattern);
    add('fill-extrusion-height', fillExtrusionHeight);
    add('fill-extrusion-base', fillExtrusionBase);
    add('fill-extrusion-vertical-gradient', fillExtrusionVerticalGradient);
    add('visibility', visibility);

    return result;
  }

  factory fromJson(Map<String, dynamic> json) => .new(
    fillExtrusionOpacity: json['fill-extrusion-opacity'],
    fillExtrusionColor: json['fill-extrusion-color'],
    fillExtrusionTranslate: json['fill-extrusion-translate'],
    fillExtrusionTranslateAnchor: json['fill-extrusion-translate-anchor'],
    fillExtrusionPattern: json['fill-extrusion-pattern'],
    fillExtrusionHeight: json['fill-extrusion-height'],
    fillExtrusionBase: json['fill-extrusion-base'],
    fillExtrusionVerticalGradient: json['fill-extrusion-vertical-gradient'],
    visibility: json['visibility'],
  );
}

/// Paint and layout properties for a `circle` layer.
///
/// Values accept constants and MapLibre style expressions, including feature
/// expressions such as `['get', 'point_count']`.
class const CircleLayerProperties({
  /// Circle radius in logical pixels.
  final dynamic circleRadius,

  /// Fill color of the circle.
  final dynamic circleColor,

  /// Blur amount, where one blurs the circle to its center.
  final dynamic circleBlur,

  /// Fill opacity between zero and one.
  final dynamic circleOpacity,

  /// Offset `[x, y]` in logical pixels. Positive values move right and down.
  final dynamic circleTranslate,

  /// Frame of reference for [circleTranslate], either `map` or `viewport`.
  final dynamic circleTranslateAnchor,

  /// Whether circles scale with the map (`map`) or keep their size (`viewport`)
  /// when pitched.
  final dynamic circlePitchScale,

  /// Whether circles lie on the map plane (`map`) or face the viewer
  /// (`viewport`) when pitched.
  final dynamic circlePitchAlignment,

  /// Stroke width in logical pixels, drawn outside [circleRadius].
  final dynamic circleStrokeWidth,

  /// Stroke color.
  final dynamic circleStrokeColor,

  /// Stroke opacity between zero and one.
  final dynamic circleStrokeOpacity,

  /// Drawing order key. Features with a higher key draw above lower ones.
  final dynamic circleSortKey,

  /// Layout visibility, either `visible` or `none`.
  final dynamic visibility,
}) implements LayerProperties {
  /// Replaces properties whose values in `changes` are non-null.
  CircleLayerProperties copyWith(CircleLayerProperties changes) => .new(
    circleRadius: changes.circleRadius ?? circleRadius,
    circleColor: changes.circleColor ?? circleColor,
    circleBlur: changes.circleBlur ?? circleBlur,
    circleOpacity: changes.circleOpacity ?? circleOpacity,
    circleTranslate: changes.circleTranslate ?? circleTranslate,
    circleTranslateAnchor:
        changes.circleTranslateAnchor ?? circleTranslateAnchor,
    circlePitchScale: changes.circlePitchScale ?? circlePitchScale,
    circlePitchAlignment: changes.circlePitchAlignment ?? circlePitchAlignment,
    circleStrokeWidth: changes.circleStrokeWidth ?? circleStrokeWidth,
    circleStrokeColor: changes.circleStrokeColor ?? circleStrokeColor,
    circleStrokeOpacity: changes.circleStrokeOpacity ?? circleStrokeOpacity,
    circleSortKey: changes.circleSortKey ?? circleSortKey,
    visibility: changes.visibility ?? visibility,
  );

  /// Encodes style property names, retaining reset values when `skipNulls`
  /// is false.
  @override
  Map<String, dynamic> toJson({bool skipNulls = true}) {
    final result = <String, dynamic>{};

    void add(String name, dynamic value) {
      if (value != null || !skipNulls) result[name] = value;
    }

    add('circle-radius', circleRadius);
    add('circle-color', circleColor);
    add('circle-blur', circleBlur);
    add('circle-opacity', circleOpacity);
    add('circle-translate', circleTranslate);
    add('circle-translate-anchor', circleTranslateAnchor);
    add('circle-pitch-scale', circlePitchScale);
    add('circle-pitch-alignment', circlePitchAlignment);
    add('circle-stroke-width', circleStrokeWidth);
    add('circle-stroke-color', circleStrokeColor);
    add('circle-stroke-opacity', circleStrokeOpacity);
    add('circle-sort-key', circleSortKey);
    add('visibility', visibility);

    return result;
  }

  /// Reads style property names while leaving expression values unchanged.
  factory fromJson(Map<String, dynamic> json) => .new(
    circleRadius: json['circle-radius'],
    circleColor: json['circle-color'],
    circleBlur: json['circle-blur'],
    circleOpacity: json['circle-opacity'],
    circleTranslate: json['circle-translate'],
    circleTranslateAnchor: json['circle-translate-anchor'],
    circlePitchScale: json['circle-pitch-scale'],
    circlePitchAlignment: json['circle-pitch-alignment'],
    circleStrokeWidth: json['circle-stroke-width'],
    circleStrokeColor: json['circle-stroke-color'],
    circleStrokeOpacity: json['circle-stroke-opacity'],
    circleSortKey: json['circle-sort-key'],
    visibility: json['visibility'],
  );
}

/// Layout and paint properties for a `symbol` layer.
///
/// Values accept constants and MapLibre style expressions. Text needs glyphs
/// for every font stack in [textFont] from the style `glyphs` URL, and icons
/// need images from the style sprite. A tile whose glyphs fail to load draws
/// none of its layers.
class const SymbolLayerProperties({
  /// Placement relative to the geometry, either `point`, `line`, or
  /// `line-center`.
  final dynamic symbolPlacement,

  /// Distance between symbols along a line in logical pixels.
  final dynamic symbolSpacing,

  /// Whether symbols avoid crossing tile edges.
  final dynamic symbolAvoidEdges,

  /// Placement priority. Features with a lower key are placed first.
  final dynamic symbolSortKey,

  /// Drawing order of overlapping symbols, either `auto`, `viewport-y`, or
  /// `source`.
  final dynamic symbolZOrder,

  /// Whether the icon stays visible when it collides with other symbols.
  final dynamic iconAllowOverlap,

  /// Whether other symbols can be drawn over the icon.
  final dynamic iconIgnorePlacement,

  /// Whether text can be shown without the icon when the icon collides.
  final dynamic iconOptional,

  /// Rotation reference for the icon, either `map`, `viewport`, or `auto`.
  final dynamic iconRotationAlignment,

  /// Scale factor applied to the sprite image.
  final dynamic iconSize,

  /// How the icon stretches around the text, either `none`, `width`, `height`,
  /// or `both`.
  final dynamic iconTextFit,

  /// Padding `[top, right, bottom, left]` in logical pixels used by
  /// [iconTextFit].
  final dynamic iconTextFitPadding,

  /// Sprite image name, often an expression such as `['get', 'icon']`.
  final dynamic iconImage,

  /// Clockwise icon rotation in degrees.
  final dynamic iconRotate,

  /// Collision padding around the icon in logical pixels.
  final dynamic iconPadding,

  /// Whether line-placed icons may flip to stay upright.
  final dynamic iconKeepUpright,

  /// Icon offset `[x, y]` in multiples of the icon size.
  final dynamic iconOffset,

  /// Part of the icon placed at the anchor, such as `center` or `bottom`.
  final dynamic iconAnchor,

  /// Orientation of the icon when the map is pitched, either `map`, `viewport`,
  /// or `auto`.
  final dynamic iconPitchAlignment,

  /// Orientation of the text when the map is pitched, either `map`, `viewport`,
  /// or `auto`.
  final dynamic textPitchAlignment,

  /// Rotation reference for the text, either `map`, `viewport`, or `auto`.
  final dynamic textRotationAlignment,

  /// Displayed text, usually an expression such as `['get', 'name']`.
  final dynamic textField,

  /// Font stack, which the style glyph server must provide.
  final dynamic textFont,

  /// Font size in logical pixels.
  final dynamic textSize,

  /// Line wrapping width in ems.
  final dynamic textMaxWidth,

  /// Line height in ems.
  final dynamic textLineHeight,

  /// Additional letter spacing in ems.
  final dynamic textLetterSpacing,

  /// Alignment of multiline text, either `auto`, `left`, `center`, or `right`.
  final dynamic textJustify,

  /// Distance from the anchor in ems, used with [textVariableAnchor].
  final dynamic textRadialOffset,

  /// Candidate anchors tried in order during placement.
  final dynamic textVariableAnchor,

  /// Candidate anchors paired with offsets in ems.
  final dynamic textVariableAnchorOffset,

  /// Part of the text placed at the anchor, such as `center` or `top`.
  final dynamic textAnchor,

  /// Maximum angle change between adjacent characters on a line, in degrees.
  final dynamic textMaxAngle,

  /// Preferred writing modes, such as `['horizontal', 'vertical']`.
  final dynamic textWritingMode,

  /// Clockwise text rotation in degrees.
  final dynamic textRotate,

  /// Collision padding around the text in logical pixels.
  final dynamic textPadding,

  /// Whether line-placed text may flip to stay upright.
  final dynamic textKeepUpright,

  /// Case transformation, either `none`, `uppercase`, or `lowercase`.
  final dynamic textTransform,

  /// Text offset `[x, y]` in ems.
  final dynamic textOffset,

  /// Whether the text stays visible when it collides with other symbols.
  final dynamic textAllowOverlap,

  /// Whether other symbols can be drawn over the text.
  final dynamic textIgnorePlacement,

  /// Whether the icon can be shown without the text when the text collides.
  final dynamic textOptional,

  /// Layout visibility, either `visible` or `none`.
  final dynamic visibility,

  /// Icon opacity between zero and one.
  final dynamic iconOpacity,

  /// Color of SDF icons.
  final dynamic iconColor,

  /// Halo color of SDF icons.
  final dynamic iconHaloColor,

  /// Halo width of SDF icons in logical pixels.
  final dynamic iconHaloWidth,

  /// Halo blur of SDF icons in logical pixels.
  final dynamic iconHaloBlur,

  /// Icon offset `[x, y]` in logical pixels. Positive values move right and
  /// down.
  final dynamic iconTranslate,

  /// Frame of reference for [iconTranslate], either `map` or `viewport`.
  final dynamic iconTranslateAnchor,

  /// Text opacity between zero and one.
  final dynamic textOpacity,

  /// Text color.
  final dynamic textColor,

  /// Halo color around the text.
  final dynamic textHaloColor,

  /// Halo width in logical pixels.
  final dynamic textHaloWidth,

  /// Halo blur in logical pixels.
  final dynamic textHaloBlur,

  /// Text offset `[x, y]` in logical pixels. Positive values move right and
  /// down.
  final dynamic textTranslate,

  /// Frame of reference for [textTranslate], either `map` or `viewport`.
  final dynamic textTranslateAnchor,
}) implements LayerProperties {
  /// Replaces properties whose values in `changes` are non-null.
  SymbolLayerProperties copyWith(SymbolLayerProperties changes) => .new(
    symbolPlacement: changes.symbolPlacement ?? symbolPlacement,
    symbolSpacing: changes.symbolSpacing ?? symbolSpacing,
    symbolAvoidEdges: changes.symbolAvoidEdges ?? symbolAvoidEdges,
    symbolSortKey: changes.symbolSortKey ?? symbolSortKey,
    symbolZOrder: changes.symbolZOrder ?? symbolZOrder,
    iconAllowOverlap: changes.iconAllowOverlap ?? iconAllowOverlap,
    iconIgnorePlacement: changes.iconIgnorePlacement ?? iconIgnorePlacement,
    iconOptional: changes.iconOptional ?? iconOptional,
    iconRotationAlignment:
        changes.iconRotationAlignment ?? iconRotationAlignment,
    iconSize: changes.iconSize ?? iconSize,
    iconTextFit: changes.iconTextFit ?? iconTextFit,
    iconTextFitPadding: changes.iconTextFitPadding ?? iconTextFitPadding,
    iconImage: changes.iconImage ?? iconImage,
    iconRotate: changes.iconRotate ?? iconRotate,
    iconPadding: changes.iconPadding ?? iconPadding,
    iconKeepUpright: changes.iconKeepUpright ?? iconKeepUpright,
    iconOffset: changes.iconOffset ?? iconOffset,
    iconAnchor: changes.iconAnchor ?? iconAnchor,
    iconPitchAlignment: changes.iconPitchAlignment ?? iconPitchAlignment,
    textPitchAlignment: changes.textPitchAlignment ?? textPitchAlignment,
    textRotationAlignment:
        changes.textRotationAlignment ?? textRotationAlignment,
    textField: changes.textField ?? textField,
    textFont: changes.textFont ?? textFont,
    textSize: changes.textSize ?? textSize,
    textMaxWidth: changes.textMaxWidth ?? textMaxWidth,
    textLineHeight: changes.textLineHeight ?? textLineHeight,
    textLetterSpacing: changes.textLetterSpacing ?? textLetterSpacing,
    textJustify: changes.textJustify ?? textJustify,
    textRadialOffset: changes.textRadialOffset ?? textRadialOffset,
    textVariableAnchor: changes.textVariableAnchor ?? textVariableAnchor,
    textVariableAnchorOffset:
        changes.textVariableAnchorOffset ?? textVariableAnchorOffset,
    textAnchor: changes.textAnchor ?? textAnchor,
    textMaxAngle: changes.textMaxAngle ?? textMaxAngle,
    textWritingMode: changes.textWritingMode ?? textWritingMode,
    textRotate: changes.textRotate ?? textRotate,
    textPadding: changes.textPadding ?? textPadding,
    textKeepUpright: changes.textKeepUpright ?? textKeepUpright,
    textTransform: changes.textTransform ?? textTransform,
    textOffset: changes.textOffset ?? textOffset,
    textAllowOverlap: changes.textAllowOverlap ?? textAllowOverlap,
    textIgnorePlacement: changes.textIgnorePlacement ?? textIgnorePlacement,
    textOptional: changes.textOptional ?? textOptional,
    visibility: changes.visibility ?? visibility,
    iconOpacity: changes.iconOpacity ?? iconOpacity,
    iconColor: changes.iconColor ?? iconColor,
    iconHaloColor: changes.iconHaloColor ?? iconHaloColor,
    iconHaloWidth: changes.iconHaloWidth ?? iconHaloWidth,
    iconHaloBlur: changes.iconHaloBlur ?? iconHaloBlur,
    iconTranslate: changes.iconTranslate ?? iconTranslate,
    iconTranslateAnchor: changes.iconTranslateAnchor ?? iconTranslateAnchor,
    textOpacity: changes.textOpacity ?? textOpacity,
    textColor: changes.textColor ?? textColor,
    textHaloColor: changes.textHaloColor ?? textHaloColor,
    textHaloWidth: changes.textHaloWidth ?? textHaloWidth,
    textHaloBlur: changes.textHaloBlur ?? textHaloBlur,
    textTranslate: changes.textTranslate ?? textTranslate,
    textTranslateAnchor: changes.textTranslateAnchor ?? textTranslateAnchor,
  );

  /// Encodes style property names, retaining reset values when `skipNulls`
  /// is false.
  @override
  Map<String, dynamic> toJson({bool skipNulls = true}) {
    final result = <String, dynamic>{};

    void add(String name, dynamic value) {
      if (value != null || !skipNulls) result[name] = value;
    }

    add('symbol-placement', symbolPlacement);
    add('symbol-spacing', symbolSpacing);
    add('symbol-avoid-edges', symbolAvoidEdges);
    add('symbol-sort-key', symbolSortKey);
    add('symbol-z-order', symbolZOrder);
    add('icon-allow-overlap', iconAllowOverlap);
    add('icon-ignore-placement', iconIgnorePlacement);
    add('icon-optional', iconOptional);
    add('icon-rotation-alignment', iconRotationAlignment);
    add('icon-size', iconSize);
    add('icon-text-fit', iconTextFit);
    add('icon-text-fit-padding', iconTextFitPadding);
    add('icon-image', iconImage);
    add('icon-rotate', iconRotate);
    add('icon-padding', iconPadding);
    add('icon-keep-upright', iconKeepUpright);
    add('icon-offset', iconOffset);
    add('icon-anchor', iconAnchor);
    add('icon-pitch-alignment', iconPitchAlignment);
    add('text-pitch-alignment', textPitchAlignment);
    add('text-rotation-alignment', textRotationAlignment);
    add('text-field', textField);
    add('text-font', textFont);
    add('text-size', textSize);
    add('text-max-width', textMaxWidth);
    add('text-line-height', textLineHeight);
    add('text-letter-spacing', textLetterSpacing);
    add('text-justify', textJustify);
    add('text-radial-offset', textRadialOffset);
    add('text-variable-anchor', textVariableAnchor);
    add('text-variable-anchor-offset', textVariableAnchorOffset);
    add('text-anchor', textAnchor);
    add('text-max-angle', textMaxAngle);
    add('text-writing-mode', textWritingMode);
    add('text-rotate', textRotate);
    add('text-padding', textPadding);
    add('text-keep-upright', textKeepUpright);
    add('text-transform', textTransform);
    add('text-offset', textOffset);
    add('text-allow-overlap', textAllowOverlap);
    add('text-ignore-placement', textIgnorePlacement);
    add('text-optional', textOptional);
    add('visibility', visibility);
    add('icon-opacity', iconOpacity);
    add('icon-color', iconColor);
    add('icon-halo-color', iconHaloColor);
    add('icon-halo-width', iconHaloWidth);
    add('icon-halo-blur', iconHaloBlur);
    add('icon-translate', iconTranslate);
    add('icon-translate-anchor', iconTranslateAnchor);
    add('text-opacity', textOpacity);
    add('text-color', textColor);
    add('text-halo-color', textHaloColor);
    add('text-halo-width', textHaloWidth);
    add('text-halo-blur', textHaloBlur);
    add('text-translate', textTranslate);
    add('text-translate-anchor', textTranslateAnchor);

    return result;
  }

  /// Reads style property names while leaving expression values unchanged.
  factory fromJson(Map<String, dynamic> json) => .new(
    symbolPlacement: json['symbol-placement'],
    symbolSpacing: json['symbol-spacing'],
    symbolAvoidEdges: json['symbol-avoid-edges'],
    symbolSortKey: json['symbol-sort-key'],
    symbolZOrder: json['symbol-z-order'],
    iconAllowOverlap: json['icon-allow-overlap'],
    iconIgnorePlacement: json['icon-ignore-placement'],
    iconOptional: json['icon-optional'],
    iconRotationAlignment: json['icon-rotation-alignment'],
    iconSize: json['icon-size'],
    iconTextFit: json['icon-text-fit'],
    iconTextFitPadding: json['icon-text-fit-padding'],
    iconImage: json['icon-image'],
    iconRotate: json['icon-rotate'],
    iconPadding: json['icon-padding'],
    iconKeepUpright: json['icon-keep-upright'],
    iconOffset: json['icon-offset'],
    iconAnchor: json['icon-anchor'],
    iconPitchAlignment: json['icon-pitch-alignment'],
    textPitchAlignment: json['text-pitch-alignment'],
    textRotationAlignment: json['text-rotation-alignment'],
    textField: json['text-field'],
    textFont: json['text-font'],
    textSize: json['text-size'],
    textMaxWidth: json['text-max-width'],
    textLineHeight: json['text-line-height'],
    textLetterSpacing: json['text-letter-spacing'],
    textJustify: json['text-justify'],
    textRadialOffset: json['text-radial-offset'],
    textVariableAnchor: json['text-variable-anchor'],
    textVariableAnchorOffset: json['text-variable-anchor-offset'],
    textAnchor: json['text-anchor'],
    textMaxAngle: json['text-max-angle'],
    textWritingMode: json['text-writing-mode'],
    textRotate: json['text-rotate'],
    textPadding: json['text-padding'],
    textKeepUpright: json['text-keep-upright'],
    textTransform: json['text-transform'],
    textOffset: json['text-offset'],
    textAllowOverlap: json['text-allow-overlap'],
    textIgnorePlacement: json['text-ignore-placement'],
    textOptional: json['text-optional'],
    visibility: json['visibility'],
    iconOpacity: json['icon-opacity'],
    iconColor: json['icon-color'],
    iconHaloColor: json['icon-halo-color'],
    iconHaloWidth: json['icon-halo-width'],
    iconHaloBlur: json['icon-halo-blur'],
    iconTranslate: json['icon-translate'],
    iconTranslateAnchor: json['icon-translate-anchor'],
    textOpacity: json['text-opacity'],
    textColor: json['text-color'],
    textHaloColor: json['text-halo-color'],
    textHaloWidth: json['text-halo-width'],
    textHaloBlur: json['text-halo-blur'],
    textTranslate: json['text-translate'],
    textTranslateAnchor: json['text-translate-anchor'],
  );
}
