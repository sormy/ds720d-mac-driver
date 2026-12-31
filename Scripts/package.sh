#!/bin/bash
# Creates the archive that is attached to a GitHub release.
set -euo pipefail
cd "$(dirname "$0")/.."

name=ds720d-mac-driver
staging="$(mktemp -d)"
trap 'rm -rf "$staging"' EXIT

./Scripts/build.sh
mkdir -p "$staging/$name/Scripts"
cp -R bin install.sh README.md LICENSE "$staging/$name/"
cp Scripts/install-relay.sh Scripts/install-agent.sh "$staging/$name/Scripts/"
COPYFILE_DISABLE=1 tar -czf "$name.tar.gz" -C "$staging" "$name"
