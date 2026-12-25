import 'dart:math' as math;

import 'package:maplibre_flutter_gpu/maplibre_flutter_gpu.dart';
import 'package:material_ui/material_ui.dart';

import 'pins.dart';
import 'sky.dart';
import 'style.dart';

void main() => runApp(const GlobeApp());

/// Interactive globe using the same camera for the map and its landmark pins.
class GlobeApp extends StatelessWidget {
  const GlobeApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Globe',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorSchemeSeed: const Color(0xff176b5b),
      useMaterial3: true,
    ),
    home: const _GlobePage(),
  );
}

class _GlobePage extends StatefulWidget {
  const _GlobePage();
  @override
  State<_GlobePage> createState() => _GlobePageState();
}

class _GlobePageState extends State<_GlobePage> {
  late Future<String> _style = _load();
  MapLibreMapController? _map;

  Future<String> _load() => loadStyle().timeout(const Duration(seconds: 20));

  CameraPosition _home(Size size) => CameraPosition(
    target: const LatLng(0, 155),
    zoom: math.log(size.shortestSide * 0.456 * 2 * math.pi / 512) / math.ln2,
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    body: LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final home = _home(size);

        return FutureBuilder<String>(
          future: _style,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(
                child: FilledButton.icon(
                  onPressed: () => setState(() => _style = _load()),
                  icon: const Icon(Icons.refresh),
                  label: const Text('地図を再読み込み'),
                ),
              );
            }
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final map = _map;

            return ListenableBuilder(
              listenable: map ?? const AlwaysStoppedAnimation(null),
              child: MapLibreMap(
                styleString: snapshot.requireData,
                initialCameraPosition: home,
                trackCameraPosition: true,
                compassEnabled: false,
                attributionButtonEnabled: false,
                onMapCreated: (controller) => setState(() => _map = controller),
              ),
              builder: (context, child) {
                final camera = map?.frameState?.camera ?? home;

                return Stack(
                  fit: StackFit.expand,
                  children: [
                    CustomPaint(
                      painter: StarField(
                        camera.target.longitude,
                        camera.target.latitude,
                        camera.bearing,
                      ),
                    ),
                    LandmarkPins(controller: map, child: child!),
                    const Positioned(
                      bottom: 6,
                      right: 9,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.black54,
                            borderRadius: BorderRadius.all(Radius.circular(4)),
                          ),
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 2,
                            ),
                            child: Text(
                              'OpenFreeMap · OpenMapTiles · © OpenStreetMap contributors',
                              style: TextStyle(
                                fontSize: 10,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    ),
  );
}
