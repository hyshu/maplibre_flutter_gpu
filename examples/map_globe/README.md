# Pacific globe

Use a MapLibreBridge built from this branch. Older iOS binaries can load the
style but display a flat map. Run `./native/scripts/package_darwin.sh all`
from the repository root to rebuild the Apple frameworks.

Run the macOS sample with `flutter pub get` and `flutter run -d macos` from
this directory. For an iPhone, select a signing team for Runner in
`ios/Runner.xcworkspace` and run `flutter run --release -d <device-id>`.

The example needs internet access for the OpenFreeMap Liberty
style, tiles, sprites and glyphs.

Drag to rotate the globe, pinch to zoom or tap a pin to visit a landmark.
The sample shares the [landmarks example](../../example/)'s locations and
horizon layout. It draws rear pins behind the map so they disappear gradually
at the horizon.

The star field follows a small fraction of the camera's 3D rotation.
Stars drift smoothly across the poles and stay fixed during a pure zoom.

A soft blue-white glow follows the globe's horizon beneath the front pins.
The glow and Native atmospheric scattering fade out between zooms 3 and 6
as the blue ocean and green land blend into Liberty's colors. The globe
blends into Mercator at zooms 11 through 12.
