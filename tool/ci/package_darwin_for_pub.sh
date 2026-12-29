#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."
./tool/ci/verify_darwin_artifact.sh full
cd darwin/maplibre_flutter_gpu/Frameworks

# Never update an existing ZIP. It may contain slices from another build.
framework=MapLibreBridge.xcframework
temp="$(mktemp -d)"
trap 'rm -rf "$temp"' EXIT
/usr/bin/zip -qry "$temp/$framework.zip" "$framework"
mv -f "$temp/$framework.zip" "$framework.zip"
