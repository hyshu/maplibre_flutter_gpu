import 'dart:convert';
import 'dart:io';

import 'package:maplibre_flutter_gpu/maplibre_flutter_gpu.dart';

/// Fetches the same Liberty sources and street layers as the landmarks sample.
Future<String> loadStyle() async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final request = await client.getUrl(
      Uri.parse(MapLibreStyles.openfreemapLiberty),
    );
    final response = await request.close();
    if (response.statusCode != 200) throw HttpException('Style unavailable');
    final source = await utf8.decoder.bind(response).join();

    return globeStyle(source);
  } finally {
    client.close(force: true);
  }
}

/// Blends the overview palette into Liberty between zooms 3 and 6.
String globeStyle(String source) {
  final style = jsonDecode(source) as Map<String, dynamic>;
  style['projection'] = {'type': 'globe'};
  style['sky'] = {'atmosphere-blend': _fade(0.18, 0)};
  // Atmosphere and extruded buildings share a light. Restore Native's
  // default position once the atmosphere has faded out.
  style['light'] ??= {
    'position': [
      'step',
      ['zoom'],
      [
        'literal',
        [1.5, 315, 168],
      ],
      6,
      [
        'literal',
        [1.15, 210, 30],
      ],
    ],
  };

  final layers = (style['layers'] as List).cast<Map<String, dynamic>>();
  for (final layer in layers) {
    final paint = layer['paint'] as Map<String, dynamic>?;
    if (paint == null) continue;
    switch (layer['id']) {
      case 'water':
        _blendColor(paint, 'fill-color', '#0095e6');
      case 'background':
        _blendColor(paint, 'background-color', '#bdfa6b');
      case 'natural_earth':
        final opacity = paint['raster-opacity'];
        if (opacity is List &&
            opacity.length == 7 &&
            opacity[0] == 'interpolate' &&
            opacity[3] == 0 &&
            opacity[5] == 6) {
          paint['raster-opacity'] = _fade(0.2, opacity.last);
        }
    }
  }

  return jsonEncode(style);
}

List<Object> _fade(Object overview, Object detail) => [
  'interpolate',
  ['linear'],
  ['zoom'],
  3,
  overview,
  6,
  detail,
];

void _blendColor(Map<String, dynamic> paint, String key, String overview) {
  final original = paint[key];
  if (original is String) paint[key] = _fade(overview, original);
}
