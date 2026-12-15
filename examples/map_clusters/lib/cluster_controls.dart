import 'package:material_ui/material_ui.dart';

import 'cluster_style.dart';

/// Controls commit slider values when the drag ends.
class ClusterControls extends StatelessWidget {
  const new({
    super.key,
    required this.settings,
    required this.enabled,
    required this.onChanged,
    required this.onCommitted,
  });

  final ClusterSettings settings;
  final bool enabled;
  final ValueChanged<ClusterSettings> onChanged;
  final ValueChanged<ClusterSettings> onCommitted;

  @override
  Widget build(context) => Column(
    crossAxisAlignment: .start,
    children: [
      const Text(
        'Tap a cluster to zoom in, or an earthquake to see its details.',
      ),
      const SizedBox(height: 12),
      _slider(
        'Cluster radius',
        '${settings.radius.round()} px',
        settings.radius,
        20,
        100,
        (value) => settings.copyWith(radius: value),
      ),
      _slider(
        'Minimum magnitude',
        settings.minMagnitude.toStringAsFixed(1),
        settings.minMagnitude,
        0,
        6,
        (value) => settings.copyWith(minMagnitude: value),
      ),
      SwitchListTile.adaptive(
        contentPadding: .zero,
        title: const Text('Flutter cluster markers'),
        subtitle: const Text('Build cluster bubbles as widgets'),
        value: settings.widgetMarkers,
        onChanged: enabled
            ? (value) => onCommitted(settings.copyWith(widgetMarkers: value))
            : null,
      ),
      const SizedBox(height: 12),
      SizedBox(
        height: 10,
        width: double.infinity,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [for (final (_, color) in magnitudeColors) Color(color)],
            ),
          ),
        ),
      ),
      const SizedBox(height: 4),
      Row(
        mainAxisAlignment: .spaceBetween,
        children: [
          for (final (magnitude, _) in magnitudeColors)
            Text('M${magnitude.toStringAsFixed(0)}'),
        ],
      ),
      const SizedBox(height: 12),
      Text(
        'Clusters take the color of their strongest earthquake.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ],
  );

  Widget _slider(
    String name,
    String label,
    double value,
    double min,
    double max,
    ClusterSettings Function(double) update,
  ) => Column(
    children: [
      Row(
        mainAxisAlignment: .spaceBetween,
        children: [Text(name), Text(label)],
      ),
      Slider(
        key: ValueKey(name),
        value: value,
        min: min,
        max: max,
        label: label,
        semanticFormatterCallback: (_) => '$name $label',
        onChanged: enabled ? (value) => onChanged(update(value)) : null,
        onChangeEnd: enabled ? (value) => onCommitted(update(value)) : null,
      ),
    ],
  );
}
