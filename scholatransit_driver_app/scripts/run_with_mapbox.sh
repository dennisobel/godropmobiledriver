#!/bin/bash
# Run the Flutter app with Mapbox token from local.properties.
# Add MAPBOX_ACCESS_TOKEN to android/local.properties, then run: ./scripts/run_with_mapbox.sh
#
# NOTE: the VS Code launch configs (.vscode/launch.json) also need this same
# token — they get it via a "Generate Mapbox dart-defines" preLaunchTask that
# runs scripts/generate_dart_defines.sh, the same generator this uses below.

set -e
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
DEFINES_FILE="$APP_DIR/dart_defines.json"

"$SCRIPT_DIR/generate_dart_defines.sh"

if grep -q '"MAPBOX_ACCESS_TOKEN": ""' "$DEFINES_FILE" 2>/dev/null; then
  exit 1
fi

cd "$APP_DIR"
exec flutter run --dart-define-from-file="$DEFINES_FILE" "$@"
