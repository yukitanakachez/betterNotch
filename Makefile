# Release by default: optimized and much lighter on CPU and memory.
# `make run CONFIG=Debug` for a debug build (needed for --render-previews).
CONFIG ?= Release
APP := build/Build/Products/$(CONFIG)/betterNotch.app
# Sign with your first Apple Development certificate if you have one, so macOS
# keeps permissions (Accessibility, camera) across rebuilds. Ad-hoc otherwise.
SIGN_ID := $(shell security find-identity -v -p codesigning 2>/dev/null | awk '/Apple Development/ {print $$2; exit}')
SIGN_FLAGS := $(if $(SIGN_ID),CODE_SIGN_IDENTITY=$(SIGN_ID),)

.PHONY: project build run debug install clean

project:
	xcodegen generate

build: project
	xcodebuild -project betterNotch.xcodeproj -scheme betterNotch -configuration $(CONFIG) -derivedDataPath build -quiet build $(SIGN_FLAGS)

run: build
	-pkill -x betterNotch
	open $(APP)

debug:
	$(MAKE) run CONFIG=Debug

# Build Release, copy it to /Applications and launch that copy.
install:
	$(MAKE) build CONFIG=Release
	-pkill -x betterNotch
	rm -rf /Applications/betterNotch.app
	ditto build/Build/Products/Release/betterNotch.app /Applications/betterNotch.app
	open /Applications/betterNotch.app

clean:
	rm -rf build betterNotch.xcodeproj
