#!/bin/bash
# Builds Mantos.app, then packages it as build/Mantos.dmg with a drag-to-Applications shortcut.
set -euo pipefail
cd "$(dirname "$0")/.."
MANTOS_ADHOC=1 ./scripts/build_app.sh  # releases are signed ad-hoc, not with a local identity
STAGE=$(mktemp -d)
cp -R build/Mantos.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"
rm -f build/Mantos.dmg
hdiutil create -volname "Mantos" -srcfolder "$STAGE" -ov -format UDZO build/Mantos.dmg >/dev/null
rm -rf "$STAGE"
echo "Built build/Mantos.dmg"
