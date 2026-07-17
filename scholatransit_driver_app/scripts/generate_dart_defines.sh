#!/bin/bash
# Writes dart_defines.json (gitignored) from android/local.properties so that
# BOTH the manual `run_with_mapbox.sh` flow AND the VS Code launch configs
# (.vscode/launch.json, via preLaunchTask) get the same MAPBOX_ACCESS_TOKEN.
#
# Without this, AppConfig.mapboxToken defaults to an empty string, Mapbox
# Directions returns 401 for every request, and RoutingService.getRouteInfo
# silently returns null on every call — draining into the straight-line
# fallback and leaving the trip card's Remaining/Traveled distance wrong.

set -e
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
LOCAL_PROPS="$APP_DIR/android/local.properties"
DEFINES_FILE="$APP_DIR/dart_defines.json"

MAPBOX_TOKEN=""
if [ -f "$LOCAL_PROPS" ]; then
  MAPBOX_TOKEN=$(grep "^MAPBOX_ACCESS_TOKEN" "$LOCAL_PROPS" 2>/dev/null | cut -d= -f2- | tr -d ' \r')
fi

if [ -z "$MAPBOX_TOKEN" ]; then
  echo "⚠️  MAPBOX_ACCESS_TOKEN not found in $LOCAL_PROPS"
  echo "   Add: MAPBOX_ACCESS_TOKEN=pk.your_token_here"
  echo "   See: android/local.properties.example"
  echo "   Routing (ETA / remaining / traveled distance) will silently fail without it."
fi

echo "{\"MAPBOX_ACCESS_TOKEN\": \"$MAPBOX_TOKEN\"}" > "$DEFINES_FILE"

GITIGNORE="$APP_DIR/.gitignore"
if [ -f "$GITIGNORE" ] && ! grep -q "dart_defines.json" "$GITIGNORE"; then
  echo "dart_defines.json" >> "$GITIGNORE"
fi

echo "✅ Wrote $DEFINES_FILE"
