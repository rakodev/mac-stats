# Makefile for MacStats

.PHONY: all build dev test clean install run release help

# Default target
all: build

# Build, sign and notarize for distribution (ZIP + DMG in build/)
build:
	@echo "🚀 Building MacStats for release..."
	@./build.sh

# Build for development
dev:
	@echo "🔧 Building MacStats for development..."
	@./dev-build.sh

# Run the unit tests (Debug build, dev bundle id)
test:
	@xcodebuild test -project MacStats.xcodeproj -scheme MacStats -destination 'platform=macOS' -packageAuthorizationProvider netrc

# Clean build artifacts
clean:
	@echo "🧹 Cleaning build artifacts..."
	@rm -rf build/
	@rm -rf DerivedData/
	@rm -rf ~/Library/Developer/Xcode/DerivedData/MacStats-*
	@# Dev builds only. A bare `pkill -f MacStats` also killed an installed release copy, which
	@# make clean has no business stopping.
	@pkill -f "DerivedData/MacStats-.*/Contents/MacOS/MacStats" || true
	@echo "✅ Clean completed!"

# Build the dev app once and relaunch it; leaves build/ (the last release's artifacts) alone
run:
	@./run.sh

# Install dependencies (if needed)
install:
	@echo "📦 Checking dependencies..."
	@if ! command -v xcodebuild &> /dev/null; then \
		echo "❌ Xcode command line tools not found"; \
		echo "Please install with: xcode-select --install"; \
		exit 1; \
	fi
	@if ! command -v create-dmg &> /dev/null; then \
		echo "⚠️  create-dmg not found (required for releases)"; \
		echo "Install with: brew install create-dmg"; \
	fi
	@echo "✅ Dependencies check completed!"

# Preflight, build, notarize, validate, then tag, publish the GitHub release and update the tap
release:
	@echo "📦 Building and releasing MacStats..."
	@./build.sh release

# Show help
help:
	@echo "MacStats Build System"
	@echo ""
	@echo "Available targets:"
	@echo "  build    - Build, sign and notarize for distribution"
	@echo "  dev      - Build for development"
	@echo "  run      - Build the dev app and relaunch it"
	@echo "  test     - Run the unit tests"
	@echo "  release  - Preflight, build, notarize, validate, then publish (see DISTRIBUTION.md)"
	@echo "  clean    - Clean build artifacts (deletes build/, including the last release's ZIP and DMG)"
	@echo "  install  - Check and install dependencies"
	@echo "  help     - Show this help message"
	@echo ""
	@echo "Usage examples:"
	@echo "  make run     # Build and launch the dev app"
	@echo "  make test    # Run the tests"
	@echo "  make clean   # Clean all build files"
