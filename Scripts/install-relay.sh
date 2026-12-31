#!/bin/bash
# Installs the root relay and lets the invoking user run it, and nothing else, without a password.
set -euo pipefail

relay=/Library/PrivilegedHelperTools/ds720d-relay
rule=/private/etc/sudoers.d/ds720d-relay
built="$(cd "$(dirname "$0")/.." && pwd)/bin/ds720d-relay"

if [[ $EUID -ne 0 || -z "${SUDO_USER:-}" || "$SUDO_USER" == root ]]; then
    echo "Usage: sudo $0 [--uninstall]" >&2
    exit 1
fi

if [[ "${1:-}" == --uninstall ]]; then
    rm -f "$rule" "$relay"
    echo "Removed $relay and $rule"
    exit
fi

draft="$(mktemp)"
trap 'rm -f "$draft"' EXIT
echo "$SUDO_USER ALL=(root) NOPASSWD: $relay \"\"" > "$draft"
visudo -cqf "$draft"

install -o root -g wheel -m 755 "$built" "$relay"
install -o root -g wheel -m 440 "$draft" "$rule"
echo "Installed $relay for $SUDO_USER"
