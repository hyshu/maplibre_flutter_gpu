import 'dart:math' as math;

import 'package:maplibre_flutter_gpu/maplibre_flutter_gpu.dart';
import 'package:maplibre_flutter_landmarks_example/globe_marker.dart';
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

  CameraPosition _overview(Size size, {CameraPosition? from}) {
    final target = from?.target ?? const LatLng(0, 155);
    // Native scales the globe by the inverse cosine of the center latitude.
    final latitude = target.latitude.clamp(-85.051129, 85.051129);
    final world =
        size.shortestSide *
        0.456 *
        2 *
        math.pi *
        math.cos(latitude * math.pi / 180);

    return CameraPosition(
      target: target,
      bearing: from?.bearing ?? 0,
      zoom: math.log(world / 512) / math.ln2,
    );
  }

  bool _fitsGlobe(CameraPosition camera, Size size) {
    final horizon = GlobeMarkerLayout(camera, size).horizon;

    return horizon != null &&
        horizon.left >= 0 &&
        horizon.top >= 0 &&
        horizon.right <= size.width &&
        horizon.bottom <= size.height;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    body: LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final home = _overview(size);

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
                final frame = map?.frameState;
                final camera = frame?.camera ?? home;

                return Stack(
                  fit: StackFit.expand,
                  children: [
                    StarField(camera: camera),
                    LandmarkPins(controller: map, child: child!),
                    if (map != null &&
                        frame != null &&
                        (!frame.isGlobeRendering || !_fitsGlobe(camera, size)))
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        child: SafeArea(
                          bottom: false,
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: FilledButton.icon(
                                icon: const Icon(Icons.public),
                                label: const Text('Go to Globe'),
                                onPressed: () => map.animateCamera(
                                  CameraUpdate.newCameraPosition(
                                    _overview(size, from: camera),
                                  ),
                                  duration: const Duration(milliseconds: 900),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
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
