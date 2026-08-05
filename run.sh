#!/bin/bash

set -euo pipefail

# Build the app if needed
make dev

# Get the latest Debug build path dynamically
BUILD_PATH=$(
    find "$HOME/Library/Developer/Xcode/DerivedData" -path "*/Build/Products/Debug/MacStats.app" -type d -print0 2>/dev/null |
    while IFS= read -r -d '' app; do
        printf '%s\t%s\n' "$(stat -f '%m' "$app")" "$app"
    done |
    sort -nr |
    head -n 1 |
    cut -f2-
)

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