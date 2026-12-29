# Compare globe rendering on macOS

The reference program links to a separate checkout of MapLibre Native and
renders through Metal. It uses continuous map mode and waits for a loaded,
idle frame, just like the Flutter app. No Flutter command export code runs in
the reference process.

## Prepare both renderers

Build the macOS bridge from this branch. The packaging script retains the iOS
slices from the existing XCFramework. If you already have the current bridge,
skip the first command.

```sh
native/scripts/package_darwin.sh macos
(cd e2e/visual/gpu_app && flutter pub get)
work=$(mktemp -d)
python3 -m venv "$work/venv"
"$work/venv/bin/python" -m pip install numpy pillow
git clone --branch ios-v2026.10.19-globe --depth 1 --recurse-submodules \
  https://github.com/maplibre/maplibre-native.git "$work/native"
```

The [globe prerelease](https://github.com/maplibre/maplibre-native/releases/tag/ios-v2026.10.19-globe)
points to `7fcdd1e98f2b5ecd656248a7d50a95fb118b3f53`. The tag names the iOS
release. These commands build its source for macOS.

```sh
build_reference() {
  cmake -G Ninja -S "$1" -B "$2" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_PROJECT_INCLUDE="$PWD/e2e/visual/globe/reference.cmake" \
    -DMLN_WITH_GLOBE=ON -DMLN_WITH_METAL=ON -DMLN_WITH_OPENGL=OFF \
    -DMLN_WITH_GLFW=OFF -DMLN_WITH_NODE=OFF -DMLN_DARWIN_USE_LIBUV=OFF \
    -DMLN_WITH_WERROR=OFF -DMLN_USE_UNORDERED_DENSE=ON -DBUILD_TESTING=OFF
  cmake --build "$2" --target globe-reference --parallel 5
}
build_reference "$work/native" "$work/metal"
```

## Capture and inspect

Run from the package root. The Flutter capture checks the embedded macOS
bridge UUID, the camera, the output dimensions, and the set of scene names.
If Xcode retained a stale bridge, run `flutter clean` and `flutter pub get`
in `e2e/visual/gpu_app` before retrying.

```sh
report=e2e/visual/report-macos-globe
"$work/venv/bin/python" e2e/visual/globe/compare.py \
  --source "$work/native" --build "$work/metal" --output "$report/tag"
open "$report/tag/index.html"
```

This runs 70 regular map styles from `metrics/integration/render-tests/projection/globe`.
The debug tile border and tile output modes are outside the widget's map mode.
Each pair uses a common 512 × 512 logical viewport at pixel ratio 1, the same
camera and the same local resources. Symbol scenes use the macOS Arial font
on both sides. Native rasterizes glyphs through its SDF pipeline and Flutter
lays out widgets, so glyph edges and spacing can differ.

Add `--pixel-ratio 2` and choose a separate output directory for 1024 × 1024
captures of the same logical viewport. Where a fixture lacks an `@2x`
sprite, both renderers get the original 1x image and metadata under both
resource names.

The HTML report places Native, Flutter and a grayscale difference image side
by side. Each pixel in the difference image shows the largest absolute channel
difference in premultiplied RGBA. The percentages count pixels with a channel
difference above 16 out of 255. `comparison.json` also records every nonzero
difference, the mean absolute channel error and the maximum. A zero percentage
can still include small differences.

Use `--stage reference`, `--stage capture` or `--stage compare` to repeat one
step. Keep the Native checkout available when repeating the capture because
the generated styles contain local file URLs.

## Check additional upstream scenes

For the sky, atmosphere and unbuffered seam cases added in
[PR 4533](https://github.com/maplibre/maplibre-native/pull/4533), prepare a
second reference with its own build and report directories.

```sh
git clone --no-checkout https://github.com/maplibre/maplibre-native.git "$work/pr"
git -C "$work/pr" fetch origin pull/4533/head
git -C "$work/pr" checkout --detach 69fd22c898f44557dd890efa35bf9d67194c4e77
git -C "$work/pr" submodule update --init --recursive
build_reference "$work/pr" "$work/metal-pr"
"$work/venv/bin/python" e2e/visual/globe/compare.py \
  --source "$work/pr" --build "$work/metal-pr" --extras --output "$report/pr"
```

For a quick projection, gesture and style-switching check without reference
images, run the integration test directly.

```sh
(cd e2e/visual/gpu_app && flutter test integration_test/globe_test.dart -d macos)
```
