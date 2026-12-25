.PHONY: help fmt fmt-check fmt-version lint lint-version test test-app test-package build run quit install uninstall clean ci generate hooks js js-install js-typecheck js-test coverage outdated

PROJECT := Noter.xcodeproj
SCHEME  := Noter
DEST    := platform=macOS
JS_DIR  := Packages/MarkdownEditor/JS
PACKAGE := Packages/MarkdownEditor
# Release builds go to a fixed place, so `run` and `install` know where the app
# is. They used to ask a second xcodebuild for the path, which once came back
# empty right after a good build and failed the install. A dot-directory, so
# Spotlight doesn't list this copy next to the installed one.
RELEASE_DIR := .build/xcode
APP         := $(RELEASE_DIR)/Build/Products/Release/Noter.app
BUNDLE_ID   := codes.ahmet.noter
SWIFTFORMAT_VERSION := $(shell tr -d '[:space:]' < .swiftformat-version)
SWIFTLINT_VERSION   := $(shell tr -d '[:space:]' < .swiftlint-version)

help:
	@echo "Targets:"
	@echo "  make generate     - Generate Noter.xcodeproj via xcodegen"
	@echo "  make hooks        - Install lefthook git hooks"
	@echo "  make fmt          - SwiftFormat all sources"
	@echo "  make fmt-check    - SwiftFormat in lint mode (no writes)"
	@echo "  make fmt-version  - Warn if local SwiftFormat differs from the pin"
	@echo "  make lint-version - Warn if local SwiftLint differs from the pin"
	@echo "  make lint         - SwiftLint --strict"
	@echo "  make test         - Run app + package tests"
	@echo "  make coverage     - Run app tests and print per-target coverage"
	@echo "  make build        - Release build"
	@echo "  make run          - Build and launch without installing"
	@echo "  make quit         - Quit Noter, letting it save first"
	@echo "  make install      - Build and install to /Applications (for daily use)"
	@echo "  make uninstall    - Remove /Applications/Noter.app"
	@echo "  make js           - Rebuild the CodeMirror bundle"
	@echo "  make js-typecheck - Typecheck the TypeScript sources"
	@echo "  make js-test      - Run the TypeScript unit tests (vitest)"
	@echo "  make outdated     - Show newer versions of pinned dependencies"
	@echo "  make ci           - Everything CI runs, in CI's order"
	@echo "  make clean        - Clean build artifacts"

generate:
	xcodegen generate

hooks:
	lefthook install

# SwiftFormat changes its default ruleset between releases, so a version that
# disagrees with CI's pin will either reformat code CI rejects, or pass code CI
# fails. Warn rather than block: the message is enough to explain a CI failure.
fmt-version:
	@installed="$$(swiftformat --version 2>/dev/null)"; \
	if [ -z "$$installed" ]; then \
		echo "⚠️  SwiftFormat is not installed. This repo pins $(SWIFTFORMAT_VERSION)."; \
	elif [ "$$installed" != "$(SWIFTFORMAT_VERSION)" ]; then \
		echo "⚠️  SwiftFormat $$installed is installed, but this repo pins $(SWIFTFORMAT_VERSION)."; \
		echo "    CI uses the pinned version, so formatting results may differ."; \
		echo "    Get it: https://github.com/nicklockwood/SwiftFormat/releases/tag/$(SWIFTFORMAT_VERSION)"; \
	fi

fmt: fmt-version
	swiftformat .

fmt-check: fmt-version
	swiftformat --lint .

# Same reasoning as fmt-version: SwiftLint's rule set moves between releases,
# and CI runs the pinned one.
lint-version:
	@installed="$$(swiftlint version 2>/dev/null)"; \
	if [ -z "$$installed" ]; then \
		echo "⚠️  SwiftLint is not installed. This repo pins $(SWIFTLINT_VERSION)."; \
	elif [ "$$installed" != "$(SWIFTLINT_VERSION)" ]; then \
		echo "⚠️  SwiftLint $$installed is installed, but this repo pins $(SWIFTLINT_VERSION)."; \
		echo "    CI uses the pinned version, so results may differ."; \
		echo "    Upgrade with: brew upgrade swiftlint"; \
	fi

lint: lint-version
	swiftlint --strict

js-install:
	cd $(JS_DIR) && npm install

js-typecheck:
	cd $(JS_DIR) && npm run typecheck

js-test:
	cd $(JS_DIR) && npm test

js:
	cd $(JS_DIR) && npm run build

# Dependencies are pinned exactly and Dependabot's version PRs are off, so
# upgrades are a deliberate act. This is how you find out what's available.
outdated:
	@echo "npm (Packages/MarkdownEditor/JS):"
	@cd $(JS_DIR) && npm outdated || true
	@echo ""
	@echo "SwiftPM (pinned in project.yml):"
	@grep -E 'exactVersion' project.yml | sed 's/^/  current:/'
	@printf '  latest:  '
	@gh api repos/sindresorhus/KeyboardShortcuts/releases/latest --jq '.tag_name' 2>/dev/null \
		|| echo '(gh unavailable)'

test-package:
	swift test --package-path $(PACKAGE)

test-app:
	set -o pipefail && xcodebuild test -project $(PROJECT) -scheme $(SCHEME) -destination '$(DEST)' | xcbeautify

test: test-package test-app

coverage:
	set -o pipefail && xcodebuild test -project $(PROJECT) -scheme $(SCHEME) -destination '$(DEST)' \
		-enableCodeCoverage YES -resultBundlePath TestResults.xcresult | xcbeautify
	@xcrun xccov view --report --only-targets TestResults.xcresult

build:
	set -o pipefail && xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Release -destination '$(DEST)' \
		-derivedDataPath $(RELEASE_DIR) build | xcbeautify

run: build
	open -n "$(APP)"

# Quits Noter the way its own menu does, so it saves first and can ask about text
# it couldn't save. Killing it lost whatever was typed in the last moment. Goes
# through AppKit because an AppleScript `quit` needs the Automation permission.
# If Noter stays open, stop: its prompt may be waiting, or the answer was Cancel.
RUNNING_APPS = ObjC.import("AppKit"); \
	var apps = $$.NSRunningApplication.runningApplicationsWithBundleIdentifier("$(BUNDLE_ID)").js;

quit:
	@osascript -l JavaScript -e '$(RUNNING_APPS) apps.forEach(app => app.terminate); ""' >/dev/null
	@for _ in $$(seq 40); do \
		[ "$$(osascript -l JavaScript -e '$(RUNNING_APPS) apps.length')" = 0 ] && exit 0; \
		sleep 0.25; \
	done; \
	echo "❌ Noter is still running. Answer its prompt or quit it, then try again."; exit 1

# Installs the app you actually use day to day.
#
# `make run` launches straight out of the build folder, which is fine for a quick
# check but a bad home for the copy you rely on: `make clean` deletes it and the
# next build replaces it. Copying to /Applications makes it a normal app —
# Spotlight finds it, Login Items can launch it, and rebuilding doesn't disturb
# it.
#
# The running instance is quit first: replacing a bundle underneath a live
# process leaves it running stale code with its resources pulled away.
install: build
	@if [ ! -d "$(APP)" ]; then echo "❌ build produced no app at $(APP)"; exit 1; fi
	@# On its own line: `make -n` really runs any line that mentions MAKE.
	@$(MAKE) --no-print-directory quit
	@rm -rf "/Applications/Noter.app"
	@cp -R "$(APP)" "/Applications/Noter.app"
	@echo "✅ Installed /Applications/Noter.app"
	@echo "   Preferences and the vault bookmark live in the sandbox container,"
	@echo "   keyed to the bundle id, so they survive reinstalls."

uninstall:
	@$(MAKE) --no-print-directory quit
	@rm -rf "/Applications/Noter.app"
	@echo "Removed /Applications/Noter.app (preferences and notes left alone)."

clean:
	xcodebuild clean -project $(PROJECT) -scheme $(SCHEME)
	rm -rf .build DerivedData TestResults.xcresult

# Mirrors .github/workflows/ci.yml so a green `make ci` means a green pipeline.
ci: js-typecheck js-test js fmt-check lint test build
