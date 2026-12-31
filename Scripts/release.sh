#!/bin/bash
# Publishes the package as a GitHub release named after today: 2027-01-31, then 2027-01-31-v2, -v3 and so on.
set -euo pipefail

today="$(date -u +%F)"
name="$today"
number=1
while gh release view "$name" &>/dev/null; do
    number=$((number + 1))
    name="$today-v$number"
done

gh release create "$name" ds720d-mac-driver.pkg \
    --title "$name" --target "$GITHUB_SHA" --notes-file .github/release-notes.md
