part of '../map_controls.dart';

/// Builds the default dialog from attribution declared by the active style.
///
/// Source attribution links call the configured handler when one is available.
Widget buildDefaultAttributionDialog(BuildContext context) =>
    _DefaultAttributionDialog(
      controller: _AttributionControllerScope.maybeControllerOf(context),
      onLinkTap: _AttributionControllerScope.maybeOnLinkTapOf(context),
    );

class const _AttributionControllerScope({
  required final MapLibreMapController? controller,
  required final AttributionLinkCallback? onLinkTap,
  required super.child,
}) extends InheritedWidget {
  static MapLibreMapController? maybeControllerOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_AttributionControllerScope>()
          ?.controller;

  static AttributionLinkCallback? maybeOnLinkTapOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_AttributionControllerScope>()
          ?.onLinkTap;

  @override
  bool updateShouldNotify(_AttributionControllerScope oldWidget) =>
      controller != oldWidget.controller || onLinkTap != oldWidget.onLinkTap;
}

class const _DefaultAttributionDialog({
  required final MapLibreMapController? controller,
  required final AttributionLinkCallback? onLinkTap,
}) extends StatefulWidget {
  @override
  State<_DefaultAttributionDialog> createState() =>
      _DefaultAttributionDialogState();
}

class _DefaultAttributionDialogState extends State<_DefaultAttributionDialog> {
  late final _attributions = _loadAttributions();

  Future<List<({String label, String? url})>> _loadAttributions() async {
    final values = await widget.controller?.getSourceAttributions();

    return values == null ? const [] : parseStyleAttributions(values);
  }

  @override
  Widget build(context) {
    final dark = MediaQuery.platformBrightnessOf(context) == .dark;
    final foreground = dark ? const Color(0xFFF0F4F8) : const Color(0xFF263238);

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
        child: SizedBox(
          width: 408,
          child: PhysicalModel(
            color: dark ? const Color(0xFF24282C) : const Color(0xFFFFFFFF),
            elevation: 6,
            borderRadius: BorderRadius.circular(20),
            clipBehavior: .antiAlias,
            child: DefaultTextStyle(
              style: TextStyle(color: foreground, fontSize: 14, height: 1.4),
              child: DefaultSelectionStyle(
                selectionColor: const Color(0x663781B6),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: .min,
                    crossAxisAlignment: .stretch,
                    children: [
                      Semantics(
                        namesRoute: true,
                        header: true,
                        child: const Text(
                          'Map attribution',
                          style: TextStyle(fontSize: 22, fontWeight: .w600),
                        ),
                      ),
                      const SizedBox(height: 12),
                      _buildAttributions(foreground),
                      const SizedBox(height: 12),
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: _ControlButton(
                          onPressed: () => Navigator.of(context).pop(),
                          child: const Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            child: Text('Close'),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAttributions(Color foreground) => FutureBuilder(
    future: _attributions,
    builder: (context, snapshot) {
      if (snapshot.connectionState != .done) {
        return Semantics(
          liveRegion: true,
          child: const Text('Loading attribution…'),
        );
      }
      if (snapshot.hasError) {
        return const Text('Attribution is unavailable.');
      }
      final entries = snapshot.data ?? const [];
      if (entries.isEmpty) {
        return const Text('No attribution was provided by the active style.');
      }

      return Column(
        crossAxisAlignment: .stretch,
        children: [
          for (final entry in entries) _attributionRow(entry, foreground),
        ],
      );
    },
  );

  Widget _attributionRow(
    ({String label, String? url}) entry,
    Color foreground,
  ) {
    final url = entry.url;
    final uri = url == null ? null : Uri.tryParse(url);
    final onLinkTap = widget.onLinkTap;
    final canOpen = uri != null && uri.hasScheme && onLinkTap != null;
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: .start,
              children: [
                Text(entry.label),
                if (url != null)
                  SelectableRegion(
                    selectionControls: _attributionSelectionControls,
                    contextMenuBuilder: _buildAttributionSelectionMenu,
                    child: Text(url, style: const TextStyle(fontSize: 12)),
                  ),
              ],
            ),
          ),
          if (canOpen) ...[
            const SizedBox(width: 8),
            CustomPaint(
              size: const Size.square(20),
              painter: _ControlIconPainter(.externalLink, foreground),
            ),
          ],
        ],
      ),
    );

    return canOpen
        ? _ControlButton(onPressed: () => onLinkTap(uri), child: row)
        : row;
  }
}

final _attributionSelectionControls = _AttributionSelectionControls();

class _AttributionSelectionControls extends TextSelectionControls
    with TextSelectionHandleControls {
  static const _handleSize = 16.0;

  @override
  Size getHandleSize(double textLineHeight) => const Size.square(_handleSize);

  @override
  Offset getHandleAnchor(TextSelectionHandleType type, double textLineHeight) =>
      const Offset(_handleSize / 2, 0);

  @override
  Widget buildHandle(
    BuildContext context,
    TextSelectionHandleType type,
    double textLineHeight, [
    VoidCallback? onTap,
  ]) => const SizedBox.square(
    dimension: _handleSize,
    child: DecoratedBox(
      decoration: BoxDecoration(color: Color(0xFF2876B2), shape: .circle),
    ),
  );
}

Widget _buildAttributionSelectionMenu(
  BuildContext context,
  SelectableRegionState region,
) {
  final anchors = region.contextMenuAnchors;
  final localizations = WidgetsLocalizations.of(context);

  return CustomSingleChildLayout(
    delegate: TextSelectionToolbarLayoutDelegate(
      anchorAbove: anchors.primaryAnchor - const Offset(0, 8),
      anchorBelow:
          (anchors.secondaryAnchor ?? anchors.primaryAnchor) +
          const Offset(0, 16),
    ),
    child: PhysicalModel(
      color: const Color(0xFF24282C),
      elevation: 3,
      borderRadius: BorderRadius.circular(6),
      child: Wrap(
        children: [
          for (final item in region.contextMenuButtonItems)
            if (item.type == .copy || item.type == .selectAll)
              _ControlButton(
                onPressed: item.onPressed,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    item.type == .copy
                        ? localizations.copyButtonLabel
                        : localizations.selectAllButtonLabel,
                    style: const TextStyle(
                      inherit: false,
                      color: Color(0xFFFFFFFF),
                      fontSize: 14,
                    ),
                  ),
                ),
              ),
        ],
      ),
    ),
  );
}
