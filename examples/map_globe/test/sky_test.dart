import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_flutter_map_globe_example/sky.dart';

void main() {
  test('glow straddles the horizon and fades from zoom 3 to 6', () async {
    const bounds = Rect.fromLTRB(20, 10, 180, 190);
    Future<int> rimAlpha(double zoom) async {
      final recorder = PictureRecorder();
      Atmosphere(bounds, zoom).paint(Canvas(recorder), const Size.square(200));
      final picture = recorder.endRecording();
      final image = await picture.toImage(200, 200);
      final pixels = (await image.toByteData())!;
      image.dispose();
      picture.dispose();
      int alpha(int x, int y) => pixels.getUint8((y * 200 + x) * 4 + 3);
      expect(alpha(100, 100), 0);
      expect(alpha(199, 100), 0);
      if (zoom < 6) {
        expect(alpha(180, 100), greaterThan(0));
        expect(alpha(100, 10), greaterThan(0));
      }

      return alpha(179, 100);
    }

    final full = await rimAlpha(3);
    expect(full, greaterThan(100));
    expect(await rimAlpha(4.5), closeTo(full / 2, 2));
    expect(await rimAlpha(6), 0);
  });
}
