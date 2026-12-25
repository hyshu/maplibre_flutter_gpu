import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:maplibre_flutter_map_globe_example/main.dart';
import 'package:maplibre_flutter_map_globe_example/pins.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('tap a landmark to zoom in from the globe', (tester) async {
    await tester.pumpWidget(const GlobeApp());
    final pin = find.byTooltip('Japan・Mount Fuji');
    for (var i = 0; i < 200 && pin.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(pin, findsOneWidget);
    expect(find.byType(IconButton), findsNothing);
    expect(find.byType(TextField), findsNothing);
    final map = tester
        .widget<LandmarkPins>(find.byType(LandmarkPins))
        .controller!;
    expect(map.isGlobeRendering, isTrue);
    expect(map.frameState!.camera.zoom, lessThan(4));
    await tester.tap(pin);
    for (var i = 0; i < 60 && map.frameState!.camera.zoom < 8.99; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(map.frameState!.camera.zoom, closeTo(9, 0.02));
    expect(pin, findsOneWidget);
  });
}
