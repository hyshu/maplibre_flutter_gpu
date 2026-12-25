import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// A deterministic star field with slow parallax under camera movement.
class StarField extends CustomPainter {
  StarField(this.longitude, this.latitude, this.bearing);

  final double longitude;
  final double latitude;
  final double bearing;

  static final _stars = _generate();

  static List<Offset> _generate() {
    final random = math.Random(24);

    return List.generate(
      1050,
      (_) => Offset(random.nextDouble(), random.nextDouble()),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final span = size.longestSide * 1.5;
    final paint = Paint();
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-bearing * math.pi / 180);
    for (var i = 0; i < _stars.length; i++) {
      final star = _stars[i];
      final offset =
          Offset(
            (star.dx - longitude / 360) % 1 - 0.5,
            (star.dy + latitude / 360) % 1 - 0.5,
          ) *
          span;
      paint.color = Color.fromARGB(75 + i * 37 % 176, 241, 246, 255);
      canvas.drawCircle(offset, i % 8 == 0 ? 0.85 : 0.46, paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(StarField old) =>
      old.longitude != longitude ||
      old.latitude != latitude ||
      old.bearing != bearing;
}

/// A blue-white rim centered on the projected horizon.
class Atmosphere extends CustomPainter {
  const Atmosphere(this.horizon, this.zoom);

  final Rect horizon;
  final double zoom;

  @override
  void paint(Canvas canvas, Size size) {
    final opacity = ((6 - zoom) / 3).clamp(0.0, 1.0);
    final radius = horizon.width / 2;
    if (opacity == 0 || radius <= 0) return;
    final band = (radius * 0.12).clamp(0.0, 64.0);
    final extent = radius + band;
    final step = band / extent;
    final bounds = Rect.fromCircle(center: Offset.zero, radius: extent);
    final gradient = RadialGradient(
      colors: [
        const Color(0x0082caff),
        Color.fromRGBO(114, 196, 255, 0.22 * opacity),
        Color.fromRGBO(212, 241, 255, 0.66 * opacity),
        Color.fromRGBO(143, 208, 255, 0.36 * opacity),
        Color.fromRGBO(74, 159, 255, 0.1 * opacity),
        const Color(0x004a9fff),
      ],
      stops: [
        1 - 2 * step,
        1 - 1.4 * step,
        1 - 1.04 * step,
        1 - 0.96 * step,
        1 - 0.69 * step,
        1,
      ],
    );
    canvas.save();
    canvas.translate(horizon.center.dx, horizon.center.dy);
    canvas.scale(1, horizon.height / horizon.width);
    canvas.drawOval(bounds, Paint()..shader = gradient.createShader(bounds));
    canvas.restore();
  }

  @override
  bool shouldRepaint(Atmosphere old) =>
      old.horizon != horizon || old.zoom != zoom;
}
