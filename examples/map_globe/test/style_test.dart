import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_flutter_map_globe_example/style.dart';

void main() {
  final original = {
    'version': 8,
    'sources': {
      'tiles': {'type': 'vector'},
    },
    'layers': [
      {
        'id': 'background',
        'paint': {'background-color': '#f8f4f0'},
      },
      {
        'id': 'natural_earth',
        'paint': {
          'raster-opacity': [
            'interpolate',
            ['exponential', 1.5],
            ['zoom'],
            0,
            0.6,
            6,
            0.1,
          ],
        },
      },
      {
        'id': 'water',
        'paint': {'fill-color': 'rgb(158,189,255)'},
      },
      {
        'id': 'building-3d',
        'paint': {'fill-extrusion-opacity': 0.8},
      },
    ],
  };
  final style = jsonDecode(globeStyle(jsonEncode(original)));
  final layers = style['layers'] as List;
  test('overview colors and light return to Liberty at zoom 6', () {
    expect(style['projection']['type'], 'globe');
    expect(style['sky']['atmosphere-blend'].last, 0);
    expect(style['light']['position'].sublist(3), [
      6,
      [
        'literal',
        [1.15, 210, 30],
      ],
    ]);
    expect(layers[0]['paint']['background-color'].sublist(3), [
      3,
      '#bdfa6b',
      6,
      '#f8f4f0',
    ]);
    expect(layers[1]['paint']['raster-opacity'].sublist(3), [3, 0.2, 6, 0.1]);
    expect(layers[2]['paint']['fill-color'].sublist(3), [
      3,
      '#0095e6',
      6,
      'rgb(158,189,255)',
    ]);
    expect(layers.last, (original['layers'] as List).last);
  });
  test('atmosphere fades without adding coastal sources or layers', () {
    expect(style['sky']['atmosphere-blend'].sublist(3), [3, 0.18, 6, 0]);
    expect(style['sources'], original['sources']);
    expect(layers.length, (original['layers'] as List).length);
  });
  test('preserves an explicit basemap light', () {
    final light = {
      'anchor': 'map',
      'position': [1, 45, 60],
    };
    final result = jsonDecode(
      globeStyle(jsonEncode({...original, 'light': light})),
    );
    expect(result['light'], light);
  });
}
