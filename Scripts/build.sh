#!/bin/bash
# Builds the driver into bin/, where the install scripts expect it.
set -euo pipefail
cd "$(dirname "$0")/.."

for product in ds720d-relay ds720d-agent; do
    swift build -c release --product "$product"
done
mkdir -p bin
install -m 755 .build/release/ds720d-relay .build/release/ds720d-agent bin/
