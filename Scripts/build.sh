#!/bin/bash
# Builds the driver for Intel and Apple silicon into bin/.
set -euo pipefail
cd "$(dirname "$0")/.."

module="bin/Brother DS-720D.app"
label=ds720d-mac-driver.module
products=(ds720d-module ds720d-relay)
targets=(x86_64-apple-macosx10.15.4 arm64-apple-macosx11.0)

# SwiftPM cannot build for systems older than the ones Xcode recommends, so this calls the compiler directly.
slice() {
    local target="$1" output="$staging/$1"
    local options=(-O -swift-version 6 -warnings-as-errors -parse-as-library -target "$target" -I "$output")
    mkdir "$output"
    xcrun swiftc "${options[@]}" -emit-module -emit-library -static -module-name DS720D \
        -emit-module-path "$output/DS720D.swiftmodule" -o "$output/libDS720D.a" Sources/DS720D/*.swift
    for product in "${products[@]}"; do
        xcrun swiftc "${options[@]}" -L "$output" -lDS720D -module-name "${product//-/_}" \
            -o "$output/$product" "Sources/$product"/*.swift
    done
}

universal() {
    (cd "$staging" && xcrun lipo -create -output "$1" "${targets[@]/%//$1}")
    cp "$staging/$1" "$2"
}

staging="$(mktemp -d)"
trap 'rm -rf "$staging"' EXIT
rm -rf bin
mkdir -p "$module/Contents/MacOS" "$module/Contents/Resources"
cp Resources/Info.plist "$module/Contents/"
cp Resources/DeviceInfo.plist Resources/DeviceMatchingInfo.plist Installer/uninstall.sh "$module/Contents/Resources/"
for target in "${targets[@]}"; do slice "$target" & done
for job in $(jobs -p); do wait "$job"; done
universal ds720d-module "$module/Contents/MacOS/ds720d-module"
universal ds720d-relay bin/ds720d-relay

# Without a fixed identity, macOS asks for removable volume access again after every update.
codesign --force --sign - --identifier "$label" --requirements "=designated => identifier \"$label\"" "$module"
codesign --force --sign - bin/ds720d-relay
