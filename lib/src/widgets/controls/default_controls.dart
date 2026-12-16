part of '../map_controls.dart';

/// Builds the default compass control.
///
/// The control rotates with `bearing`, fades out while facing north, and calls
/// `onPressed` when pressed.
Widget buildDefaultCompass(
  BuildContext context,
  double bearing,
  VoidCallback? onPressed,
) => _CompassButton(bearing: bearing, onPressed: onPressed);

/// Builds the default non-interactive MapLibre logo.
Widget buildDefaultMapLibreLogo(BuildContext context) =>
    const IgnorePointer(child: _MapLibreLogo());

/// Builds the default attribution button.
///
/// Pressing the button calls `onPressed`.
Widget buildDefaultAttributionButton(
  BuildContext context,
  VoidCallback onPressed,
) => _AttributionButton(onPressed: onPressed);

/// Builds the default non-interactive scale control.
Widget buildDefaultScaleControl(BuildContext context, ScaleBarValue value) =>
    IgnorePointer(child: _ScaleBar(value: value));

class const _CompassButton({
  required final double bearing,
  required final VoidCallback? onPressed,
}) extends StatelessWidget {
  @override
  Widget build(context) {
    final facingNorth = bearing.abs() < 0.01;

    return IgnorePointer(
      ignoring: facingNorth,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 150),
        opacity: facingNorth ? 0 : 1,
        child: PhysicalModel(
          color: const Color(0xE6FFFFFF),
          elevation: 2,
          shape: .circle,
          child: _ControlButton(
            shape: const CircleBorder(),
            tooltip: 'Reset bearing to north',
            onPressed: facingNorth ? null : onPressed,
            child: SizedBox.square(
              dimension: 48,
              child: Center(
                child: Transform.rotate(
                  angle: -bearing * math.pi / 180,
                  child: const CustomPaint(
                    size: Size.square(24),
                    painter: _ControlIconPainter(.compass, Color(0xFFE53935)),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class const _MapLibreLogo() extends StatelessWidget {
  @override
  Widget build(context) => const DecoratedBox(
    decoration: BoxDecoration(
      color: Color(0xE0FFFFFF),
      borderRadius: BorderRadius.all(Radius.circular(4)),
    ),
    child: Padding(
      padding: EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      child: Text(
        'MapLibre',
        style: TextStyle(
          inherit: false,
          color: Color(0xFF263238),
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );
}

class const _AttributionButton({required final VoidCallback onPressed})
    extends StatelessWidget {
  @override
  Widget build(context) => DecoratedBox(
    decoration: const BoxDecoration(color: Color(0xE0FFFFFF), shape: .circle),
    child: _ControlButton(
      shape: const CircleBorder(),
      tooltip: 'Map attribution',
      onPressed: onPressed,
      child: const SizedBox.square(
        dimension: 24,
        child: Center(
          child: CustomPaint(
            size: Size.square(15),
            painter: _ControlIconPainter(.attribution, Color(0xFF263238)),
          ),
        ),
      ),
    ),
  );
}

class const _ScaleBar({required final ScaleBarValue value})
    extends StatelessWidget {
  @override
  Widget build(context) => Semantics(
    label: 'Map scale ${value.label}',
    child: SizedBox(
      width: value.width,
      height: 25,
      child: Column(
        crossAxisAlignment: .start,
        children: [
          Text(
            value.label,
            maxLines: 1,
            style: const TextStyle(
              inherit: false,
              color: Color(0xFF000000),
              fontSize: 10,
              fontWeight: FontWeight.w600,
              shadows: [Shadow(color: Color(0xFFFFFFFF), blurRadius: 2)],
            ),
          ),
          Container(
            height: 6,
            decoration: const BoxDecoration(
              border: Border(
                left: BorderSide(color: Color(0xFF000000), width: 2),
                right: BorderSide(color: Color(0xFF000000), width: 2),
                bottom: BorderSide(color: Color(0xFF000000), width: 2),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

enum _ControlIcon { compass, attribution, externalLink }

class const _ControlIconPainter(final _ControlIcon icon, final Color color)
    extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    final paint = Paint()..color = color;
    final stroke = Paint()
      ..color = color
      ..style = .stroke
      ..strokeWidth = 2
      ..strokeCap = .round
      ..strokeJoin = .round;
    switch (icon) {
      case .compass:
        canvas.drawPath(
          Path()
            ..moveTo(12, 3)
            ..lineTo(19.5, 21)
            ..lineTo(12, 17.5)
            ..lineTo(4.5, 21)
            ..close(),
          paint,
        );
      case .attribution:
        canvas.drawCircle(const Offset(12, 12), 9, stroke);
        canvas.drawCircle(const Offset(12, 8), 1, paint);
        canvas.drawLine(const Offset(12, 12), const Offset(12, 16), stroke);
      case .externalLink:
        canvas.drawPath(
          Path()
            ..moveTo(18, 13)
            ..lineTo(18, 19)
            ..lineTo(5, 19)
            ..lineTo(5, 6)
            ..lineTo(11, 6)
            ..moveTo(14, 5)
            ..lineTo(19, 5)
            ..lineTo(19, 10)
            ..moveTo(19, 5)
            ..lineTo(11, 13),
          stroke,
        );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ControlIconPainter oldDelegate) =>
      icon != oldDelegate.icon || color != oldDelegate.color;
}
