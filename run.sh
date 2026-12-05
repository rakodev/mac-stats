#!/bin/bash

set -euo pipefail

make dev

# This project's own Debug product: a newest-in-DerivedData search can pick up another checkout's build.
PRODUCTS_DIR=$(xcodebuild -project MacStats.xcodeproj -scheme MacStats -configuration Debug -showBuildSettings -packageAuthorizationProvider netrc 2>/dev/null |
    awk -F' = ' '!found && $1 ~ /^ *BUILT_PRODUCTS_DIR$/ { print $2; found = 1 }')
BUILD_PATH="${PRODUCTS_DIR}/MacStats.app"
[ -d "$BUILD_PATH" ] || BUILD_PATH=""

if [ -z "$BUILD_PATH" ]; then
    echo "❌ MacStats.app not found in DerivedData"
    echo "Please run 'make dev' first to build the app"
    exit 1
fi

echo "🚀 Starting MacStats from: $BUILD_PATH"

# Stop the previous dev build only, by its exact path. A broad `pkill -f MacStats` also killed an
# installed release copy running from /Applications, which is not ours to stop: a Debug build has
# its own bundle id (com.macstats.app.dev) precisely so the two can run side by side.
pkill -f "$BUILD_PATH/Contents/MacOS/" 2>/dev/null || true

# Open the app
open "$BUILD_PATH"

echo "✅ MacStats started! Check your menu bar for the enabled stats."
echo "If you don't see it immediately, it may take a few seconds to appear."