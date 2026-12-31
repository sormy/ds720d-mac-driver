#!/bin/bash
# Installs the driver, or removes it with --uninstall.
set -euo pipefail
cd "$(dirname "$0")"

sudo ./Scripts/install-relay.sh "$@"
./Scripts/install-agent.sh "$@"
