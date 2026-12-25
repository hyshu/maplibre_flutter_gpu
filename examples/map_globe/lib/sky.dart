import 'dart:math' as math;

import 'package:maplibre_flutter_gpu/maplibre_flutter_gpu.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector_math/vector_math_64.dart' show Quaternion, Vector3;

/// A distant star field that moves gently as the user spins the globe.
class StarField extends StatefulWidget {
  const StarField({super.key, required this.camera});

  final CameraPosition camera;

  @override
  State<StarField> createState() => _StarFieldState();
}

class _StarFieldState extends State<StarField> {
  Quaternion _sky = Quaternion.identity();

  // Use Native's globe view rotation without translation. Zoom changes the
  // distance to Earth but leaves the directions of distant stars unchanged.
  static Quaternion _view(CameraPosition camera) {
    const radians = math.pi / 180;
    final view = Matrix4.identity()
      ..rotateX(-camera.tilt * radians)
      ..rotateZ(camera.bearing * radians)
      ..rotateX(camera.target.latitude * radians)
      ..rotateY(-camera.target.longitude * radians);

    return Quaternion.fromRotation(view.getRotation());
  }

  @override
  void didUpdateWidget(StarField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.camera == widget.camera) return;
    // Longitude and bearing can both flip by 180 degrees at a pole.
    // Measure the shortest rotation between the two complete views first.
    final delta = _view(widget.camera) * _view(oldWidget.camera).conjugated();
    final turn = delta.w < 0 ? -delta : delta;
    final axis = Vector3(turn.x, turn.y, turn.z);
    final length = axis.length;
    if (length < 1e-12) return;
    final angle = 2 * math.atan2(length, turn.w);
    // Most of the gesture spins Earth. Only a small fraction orbits the eye.
    final orbit = Quaternion.axisAngle(axis, angle * 0.04);
    _sky = (orbit * _sky).normalized();
  }

  @override
  Widget build(BuildContext context) =>
      RepaintBoundary(child: CustomPaint(painter: _StarPainter(_sky)));
}

class _StarPainter extends CustomPainter {
  _StarPainter(this.rotation);

  final Quaternion rotation;
  static final _stars = _generate();

  static List<Vector3> _generate() {
    final random = math.Random(24);

    return List.generate(6600, (_) {
      // Uniform height and azimuth give equal density over the unit sphere.
      final z = 2 * random.nextDouble() - 1;
      final radius = math.sqrt(1 - z * z);
      final angle = random.nextDouble() * 2 * math.pi;

      return Vector3(radius * math.cos(angle), radius * math.sin(angle), z);
    });
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final center = size.center(Offset.zero);
    final focal = size.longestSide;
    final matrix = rotation.asRotationMatrix();
    final paint = Paint();
    final bounds = (Offset.zero & size).inflate(1);
    // Stars outside the cone through the viewport corners cannot be visible.
    final minDepth =
        focal /
        math.sqrt(
          focal * focal + (center + const Offset(1, 1)).distanceSquared,
        );
    for (var i = 0; i < _stars.length; i++) {
      final star = _stars[i];
      final depth = -matrix.dotRow(2, star);
      if (depth < minDepth) continue;
      final scale = focal / depth;
      final offset = Offset(
        center.dx + matrix.dotRow(0, star) * scale,
        center.dy - matrix.dotRow(1, star) * scale,
      );
      if (!bounds.contains(offset)) continue;
      paint.color = Color.fromARGB(75 + i * 37 % 176, 241, 246, 255);
      canvas.drawCircle(offset, i % 8 == 0 ? 0.85 : 0.46, paint);
    }
  }

  @override
  bool shouldRepaint(_StarPainter old) => old.rotation != rotation;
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
