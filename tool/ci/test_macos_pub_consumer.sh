#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."
./tool/ci/package_darwin_for_pub.sh
temp="$(mktemp -d)"
trap 'rm -rf "$temp"' EXIT
package="$temp/package"
mkdir "$package"

# Use an empty index so generated files are included. Follow links as pub
# does, without giving the app access to the source XCFramework.
git init -q "$temp/index"
git --git-dir="$temp/index/.git" --work-tree="$PWD" ls-files -z --others \
    --exclude-from=.pubignore -- pubspec.yaml lib assets hook shaders darwin |
    COPYFILE_DISABLE=1 tar -chf - --null -T - | tar -xf - -C "$package"

bridge="$package/darwin/maplibre_flutter_gpu/Frameworks/MapLibreBridge.xcframework"
test -s "$bridge.zip"
test ! -e "$bridge"

cd "$temp"
flutter create --empty --platforms=macos --no-pub pub_consumer
cd pub_consumer
sed -i '' -E 's/MACOSX_DEPLOYMENT_TARGET = [^;]+;/MACOSX_DEPLOYMENT_TARGET = 14.3;/' \
    macos/Runner.xcodeproj/project.pbxproj
flutter pub add 'maplibre_flutter_gpu:{"path":"../package"}'
flutter build macos --debug --no-pub

app=build/macos/Build/Products/Debug/pub_consumer.app
framework="$app/Contents/Frameworks/MapLibreBridge.framework"
test "$(readlink "$framework/Versions/Current")" = A
test -L "$framework/MapLibreBridge"
test -L "$framework/Resources"
codesign --verify --strict "$framework"
codesign --verify --deep --strict "$app"

# Local CocoaPods installs need an unpacked vendored framework.
pod ipc spec "$package/darwin/maplibre_flutter_gpu.podspec" >/dev/null
test "$(readlink "$bridge/macos-arm64_x86_64/MapLibreBridge.framework/Versions/Current")" = A
