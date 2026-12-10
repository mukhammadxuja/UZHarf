#!/bin/bash
set -euo pipefail

project_dir="$(cd "$(dirname "$0")/.." && pwd)"
build_dir="$project_dir/.build"
app_name="UzbekAutoConverter"
output_app="$build_dir/$app_name.app"
build_lock="$build_dir/.build-lock"

mkdir -p "$build_dir"
if ! mkdir "$build_lock"; then
    echo "Another build is using $build_dir." >&2
    exit 1
fi

cleanup() {
    if [[ -d "$build_lock/previous.app" && ! -e "$output_app" ]]; then
        mv "$build_lock/previous.app" "$output_app"
    fi
    rm -rf "$build_lock"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

staged_app="$build_lock/$app_name.app"
mkdir -p "$staged_app/Contents/MacOS"
mkdir -p "$staged_app/Contents/Resources"
cp "$project_dir/Configuration/Info.plist" "$staged_app/Contents/Info.plist"
cp "$project_dir/Resources/AppIcon.icns" "$staged_app/Contents/Resources/AppIcon.icns"
cp "$project_dir/logo.png" "$staged_app/Contents/Resources/logo.png"
sdk="$(xcrun --sdk macosx --show-sdk-path)"

for architecture in arm64 x86_64; do
    xcrun --sdk macosx swiftc -O \
        -target "$architecture-apple-macosx13.0" \
        -sdk "$sdk" \
        -module-cache-path "$build_lock/ModuleCache" \
        "$project_dir"/Sources/*.swift \
        -o "$build_lock/$app_name-$architecture"
done

xcrun lipo -create \
    "$build_lock/$app_name-arm64" "$build_lock/$app_name-x86_64" \
    -output "$staged_app/Contents/MacOS/$app_name"

codesign --force --sign "${SIGN_IDENTITY:--}" \
    --entitlements "$project_dir/Configuration/UzbekAutoConverter.entitlements" "$staged_app"
codesign --verify --strict "$staged_app"

if [[ -d "$output_app" ]]; then
    mv "$output_app" "$build_lock/previous.app"
fi
mv "$staged_app" "$output_app"
printf 'Built %s\n' "$output_app"
