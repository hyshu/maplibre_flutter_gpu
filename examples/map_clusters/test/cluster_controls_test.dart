import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_flutter_map_clusters_example/cluster_controls.dart';
import 'package:maplibre_flutter_map_clusters_example/cluster_style.dart';
import 'package:material_ui/material_ui.dart';

void main() => testWidgets(
  'sliders commit on release and switches commit at once',
  (tester) async {
    var settings = const ClusterSettings();
    final commits = <ClusterSettings>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SingleChildScrollView(
              child: ClusterControls(
                settings: settings,
                enabled: true,
                onChanged: (value) => setState(() => settings = value),
                onCommitted: (value) {
                  commits.add(value);
                  setState(() => settings = value);
                },
              ),
            ),
          ),
        ),
      ),
    );

    final magnitude = find.byKey(const ValueKey('Minimum magnitude'));
    final gesture = await tester.startGesture(tester.getCenter(magnitude));
    await gesture.moveBy(const Offset(40, 0));
    await tester.pump();
    expect(settings.minMagnitude, greaterThan(0));
    expect(commits, isEmpty);
    await gesture.up();
    await tester.pump();
    expect(commits.single.minMagnitude, settings.minMagnitude);
    expect(commits.single.radius, 50);

    await tester.tap(find.text('Flutter cluster markers'));
    await tester.pump();
    expect(commits.last.widgetMarkers, isTrue);
    expect(commits.last.minMagnitude, settings.minMagnitude);
  },
);
