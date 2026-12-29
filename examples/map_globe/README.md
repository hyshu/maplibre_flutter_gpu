# Pacific globe

Build the native bridge from this branch before running the example. Older
binaries can load the style but display a flat map. Run the commands for
your target from the repository root.

| Target | Build command |
|---|---|
| Android | `./native/scripts/build_android.sh arm64-v8a` and `./native/scripts/build_android.sh x86_64` |
| iOS and macOS | `./native/scripts/package_darwin.sh all` |
| Linux | `./native/scripts/build_linux.sh` |
| Windows | `.\native\scripts\build_windows.ps1` |

From this directory, run `flutter pub get` and `flutter run -d <device-id>`.
Use `flutter devices` to find the device ID. For an iPhone, select a signing
team for Runner in `ios/Runner.xcworkspace` before running the app.

The example needs internet access for the OpenFreeMap Liberty
style, tiles, sprites and glyphs.

Drag to rotate the globe, pinch to zoom or tap a pin to visit a landmark.
Tap **Go to Globe** to zoom back out while keeping the current location centered.
The sample shares the [landmarks example](../../example/)'s locations and
horizon layout. It draws rear pins behind the map so they disappear gradually
at the horizon.

The star field follows a small fraction of the camera's 3D rotation.
Stars drift smoothly across the poles and stay fixed during a pure zoom.

A soft blue-white glow follows the globe's horizon beneath the front pins.
The glow and Native atmospheric scattering fade out between zooms 3 and 6
as the blue ocean and green land blend into Liberty's colors. The globe
blends into Mercator at zooms 11 through 12.
