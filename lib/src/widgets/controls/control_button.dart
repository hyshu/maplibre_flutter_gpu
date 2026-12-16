part of '../map_controls.dart';

class const _ControlButton({
  required final VoidCallback? onPressed,
  required final Widget child,
  final String? tooltip,
  final OutlinedBorder shape = const RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(6)),
  ),
}) extends StatefulWidget {
  @override
  State<_ControlButton> createState() => _ControlButtonState();
}

class _ControlButtonState extends State<_ControlButton> {
  var _hovered = false;
  var _focused = false;

  @override
  Widget build(context) {
    final onPressed = widget.onPressed;
    final enabled = onPressed != null;
    final button = Semantics(
      button: true,
      enabled: enabled,
      onTap: onPressed,
      child: FocusableActionDetector(
        enabled: enabled,
        mouseCursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) => onPressed?.call(),
          ),
        },
        onShowHoverHighlight: (show) => setState(() => _hovered = show),
        onShowFocusHighlight: (show) => setState(() => _focused = show),
        child: GestureDetector(
          behavior: .opaque,
          excludeFromSemantics: true,
          onTap: onPressed,
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: enabled && _hovered ? const Color(0x1A547D9C) : null,
              shape: enabled && _focused
                  ? widget.shape.copyWith(
                      side: const BorderSide(
                        color: Color(0xFF2876B2),
                        width: 2,
                      ),
                    )
                  : widget.shape,
            ),
            child: widget.child,
          ),
        ),
      ),
    );
    final tooltip = widget.tooltip;
    if (tooltip == null) return button;

    return RawTooltip(
      semanticsTooltip: tooltip,
      ignorePointer: true,
      tooltipBuilder: (context, animation) => FadeTransition(
        opacity: animation,
        child: DecoratedBox(
          decoration: const BoxDecoration(
            color: Color(0xE6222222),
            borderRadius: BorderRadius.all(Radius.circular(4)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Text(
              tooltip,
              style: const TextStyle(
                inherit: false,
                color: Color(0xFFFFFFFF),
                fontSize: 12,
              ),
            ),
          ),
        ),
      ),
      child: button,
    );
  }
}
