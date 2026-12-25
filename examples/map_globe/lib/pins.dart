import 'package:maplibre_flutter_gpu/maplibre_flutter_gpu.dart';
import 'package:maplibre_flutter_landmarks_example/globe_marker.dart';
import 'package:maplibre_flutter_landmarks_example/landmarks.dart';
import 'package:material_ui/material_ui.dart';

import 'sky.dart';

/// Paints the landmark sample's badges on either side of the map surface.
class LandmarkPins extends StatefulWidget {
  const LandmarkPins({
    super.key,
    required this.controller,
    required this.child,
  });

  final MapLibreMapController? controller;
  final Widget child;

  @override
  State<LandmarkPins> createState() => _LandmarkPinsState();
}

class _LandmarkPinsState extends State<LandmarkPins> {
  WorldLandmark? _selected;

  @override
  Widget build(BuildContext context) {
    final map = widget.controller;
    final frame = map?.frameState;
    final front = <Widget>[];
    final rear = <Widget>[];
    final globe = frame != null && frame.isGlobeRendering
        ? GlobeMarkerLayout(frame.camera, frame.logicalSize)
        : null;
    if (map != null && frame != null) {
      final scale = landmarkMarkerScale(frame.camera.zoom);
      for (final landmark in globe?.landmarksInPaintOrder ?? worldLandmarks) {
        final selected = landmark == _selected;
        final size = (selected ? 54.0 : 46.0) * scale;
        for (final anchor in map.toScreenOffsets(
          landmark.location,
          includeOccluded: true,
          padding: const EdgeInsets.all(70),
        )) {
          final behind =
              globe != null && map.isCoordinateOccluded(landmark.location);
          final direction = globe == null
              ? const Offset(0, -1)
              : globe.direction(anchor, behind: behind, size: 54 * scale);
          if (direction == null) continue;
          final center = anchor + direction * (size / 2);
          final badge = Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              shape: BoxShape.circle,
              border: Border.all(
                color: landmark.color,
                width: selected ? 4 : 2,
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x33000000),
                  blurRadius: 5,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: Text(landmark.symbol, style: TextStyle(fontSize: size / 2)),
          );
          (behind ? rear : front).add(
            Positioned.fromRect(
              key: globe == null ? null : ValueKey(landmark),
              rect: Rect.fromCenter(center: center, width: size, height: size),
              child: behind
                  ? badge
                  : Tooltip(
                      message: '${landmark.country}・${landmark.name}',
                      child: InkResponse(
                        onTap: () {
                          setState(() => _selected = landmark);
                          map.animateCamera(
                            CameraUpdate.newLatLngZoom(
                              landmark.location,
                              landmark.zoom,
                            ),
                            duration: const Duration(milliseconds: 900),
                          );
                        },
                        child: badge,
                      ),
                    ),
            ),
          );
        }
      }
    }

    final horizon = globe?.horizon;

    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(
          child: IgnorePointer(child: Stack(children: rear)),
        ),
        widget.child,
        if (frame != null && frame.camera.zoom < 6 && horizon != null)
          IgnorePointer(
            child: CustomPaint(painter: Atmosphere(horizon, frame.camera.zoom)),
          ),
        ...front,
      ],
    );
  }
}
