#!/bin/bash
# Removes the driver.
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
    echo "Run this with sudo" >&2
    exit 1
fi

rm -f /private/etc/sudoers.d/ds720d-relay /Library/PrivilegedHelperTools/ds720d-relay
rm -rf "/Library/Image Capture/Devices/Brother DS-720D.app"
pkgutil --forget ds720d-mac-driver
