#!/bin/bash
# Installs the scanner service for the current user and starts it now and at every login.
set -euo pipefail

label=ds720d-mac-driver.agent
binary="$HOME/Library/Application Support/ds720d-mac-driver/ds720d-agent"
plist="$HOME/Library/LaunchAgents/$label.plist"
domain="gui/$(id -u)"
root="$(cd "$(dirname "$0")/.." && pwd)"

launchctl bootout "$domain/$label" 2>/dev/null || true
while launchctl print "$domain/$label" &>/dev/null; do sleep 0.2; done

if [[ "${1:-}" == --uninstall ]]; then
    rm -f "$plist" "$binary"
    lpadmin -x Brother_DS_720D 2>/dev/null || true
    echo "Removed $label"
    exit
fi

mkdir -p "$(dirname "$binary")" "$(dirname "$plist")"
install -m 755 "$root/bin/ds720d-agent" "$binary"
# Without a fixed identity, macOS asks for removable volume access again after every build.
codesign --force --sign - --identifier "$label" --requirements "=designated => identifier \"$label\"" "$binary"

plutil -create xml1 "$plist"
plutil -insert Label -string "$label" "$plist"
plutil -insert ProgramArguments -array "$plist"
plutil -insert ProgramArguments.0 -string "$binary" "$plist"
plutil -insert RunAtLoad -bool true "$plist"
plutil -insert KeepAlive -bool true "$plist"
# Background throttling would delay image collection and make the scanner pause.
plutil -insert ProcessType -string Interactive "$plist"

launchctl bootstrap "$domain" "$plist"
echo "Started $label"
