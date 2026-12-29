import 'dart:ui';

import 'package:flutter/widgets.dart' show CustomPaint;
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_flutter_gpu/maplibre_flutter_gpu.dart';
import 'package:maplibre_flutter_map_globe_example/sky.dart';

const _viewport = Size(402, 874);

Future<List<Offset>> _stars(WidgetTester tester, CameraPosition camera) async {
  await tester.pumpWidget(StarField(camera: camera));
  final canvas = TestRecordingCanvas();
  final widget = tester.widget<CustomPaint>(find.byType(CustomPaint));
  widget.painter!.paint(canvas, _viewport);

  return [
    for (final call in canvas.invocations)
      if (call.invocation.memberName == #drawCircle)
        call.invocation.positionalArguments.first as Offset,
  ];
}

void _expectDrift(List<Offset> before, List<Offset> after, Offset drift) {
  final interior = (Offset.zero & _viewport).deflate(5);
  final stars = before.where(interior.contains);
  expect(stars.length, greaterThan(100));
  for (final star in stars) {
    // Perspective stretches the motion slightly towards the corners.
    expect(after.any((p) => (p - star - drift).distance < 0.5), isTrue);
  }
}

void main() {
  testWidgets('crossing a pole moves the sky by only the small remaining arc', (
    tester,
  ) async {
    const start = CameraPosition(target: LatLng(89, 0), zoom: -2);
    const end = CameraPosition(target: LatLng(89, 180), bearing: 180, zoom: -2);
    final before = await _stars(tester, start);
    final after = await _stars(tester, end);
    _expectDrift(before, after, const Offset(0, -1.22));
    final reversed = await _stars(tester, start);
    expect(reversed.length, before.length);
    for (var i = 0; i < before.length; i++) {
      expect((reversed[i] - before[i]).distance, lessThan(1e-8));
    }
  });

  testWidgets(
    'crossing the date line takes the short arc and zoom has no parallax',
    (tester) async {
      final before = await _stars(
        tester,
        const CameraPosition(target: LatLng(0, 179), zoom: 1),
      );
      final after = await _stars(
        tester,
        const CameraPosition(target: LatLng(0, -179), zoom: 1),
      );
      _expectDrift(before, after, const Offset(1.22, 0));
      final zoomed = await _stars(
        tester,
        const CameraPosition(target: LatLng(0, -179), zoom: 3),
      );
      expect(zoomed, after);
    },
  );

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
