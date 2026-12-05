#!/bin/bash

# Debug build for development. It does not launch the app: ./run.sh builds and relaunches it.

set -e

PROJECT_NAME="MacStats"
SCHEME_NAME="MacStats"
CONFIGURATION="Debug"

# Colors for output
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

echo -e "${GREEN}🔧 Quick building MacStats for development...${NC}"

echo -e "${YELLOW}🏗️  Building...${NC}"
xcodebuild build \
    -project "${PROJECT_NAME}.xcodeproj" \
    -scheme "${SCHEME_NAME}" \
    -configuration "${CONFIGURATION}" \
    -destination "generic/platform=macOS" \
    -packageAuthorizationProvider netrc

echo -e "${GREEN}✅ Build completed! Run ./run.sh to launch it.${NC}"
