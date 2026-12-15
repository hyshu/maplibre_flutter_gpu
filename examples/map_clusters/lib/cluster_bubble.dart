import 'package:material_ui/material_ui.dart';

import 'cluster_style.dart';

/// A tappable Flutter marker for one cluster.
///
/// The diameter follows the same point-count steps as the circle layer, so
/// switching between the two keeps clusters the same size.
class ClusterBubble extends StatelessWidget {
  const new({
    super.key,
    required this.label,
    required this.count,
    required this.color,
    required this.onTap,
  });

  /// Abbreviated point count shown inside the bubble.
  final String label;

  /// Number of earthquakes in the cluster, used for sizing.
  final int count;

  /// Fill color, normally the color of the strongest earthquake.
  final Color color;

  final VoidCallback onTap;

  /// Diameter in logical pixels for a cluster of `count` points.
  static double diameterFor(int count) => switch (count) {
    < 50 => 32,
    < 250 => 44,
    _ => 60,
  };

  @override
  Widget build(context) {
    final diameter = diameterFor(count);

    return Semantics(
      button: true,
      label: '$label earthquakes, zoom in',
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: diameter,
          height: diameter,
          alignment: .center,
          decoration: BoxDecoration(
            color: color,
            shape: .circle,
            border: .all(color: Colors.white, width: 2),
            boxShadow: const [
              BoxShadow(
                color: Color(0x40000000),
                blurRadius: 6,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: Text(
            label,
            style: const TextStyle(
              color: clusterCountColor,
              fontWeight: .bold,
              fontSize: 13,
            ),
          ),
        ),
      ),
    );
  }
}
