#!/bin/bash
# Creates the installer that is attached to a GitHub release.
set -euo pipefail
cd "$(dirname "$0")/.."

version="$(date -u +%Y.%m.%d)"
staging="$(mktemp -d)"
trap 'rm -rf "$staging"' EXIT

./Scripts/build.sh
mkdir -p "$staging/root/Library/Image Capture/Devices" "$staging/root/Library/PrivilegedHelperTools"
cp -R "bin/Brother DS-720D.app" "$staging/root/Library/Image Capture/Devices/"
cp bin/ds720d-relay "$staging/root/Library/PrivilegedHelperTools/"

# By default, the installer updates any copy of the app it finds, and keeps copies with the same version.
pkgbuild --analyze --root "$staging/root" "$staging/components.plist"
plutil -replace 0.BundleIsRelocatable -bool false "$staging/components.plist"
plutil -replace 0.BundleIsVersionChecked -bool false "$staging/components.plist"

pkgbuild --root "$staging/root" --component-plist "$staging/components.plist" --scripts Installer/scripts \
    --identifier ds720d-mac-driver --version "$version" --ownership recommended "$staging/driver.pkg"
productbuild --distribution Installer/distribution.xml --package-path "$staging" ds720d-mac-driver.pkg
