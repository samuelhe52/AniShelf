.DEFAULT_GOAL := help

# Configuration
PROJECT ?= MyAnimeList.xcodeproj
SCHEME ?= MyAnimeList
DEVICE_SCHEME ?= MyAnimeList-Release
APP_NAME ?= MyAnimeList
CONFIGURATION ?= Debug
DEVICE_CONFIGURATION ?= Release
RELEASE_TESTING_DIR ?= $(CURDIR)/.build/release-testing
RELEASE_TESTING_EXPORT_OPTIONS ?= scripts/ReleaseTestingExportOptions.plist
RELEASE_TESTING_MAC_EXPORT_OPTIONS ?= scripts/ReleaseTestingMacExportOptions.plist
INSTALLED_MAC_APP ?= /Applications/AniShelf.app
BUNDLE_ID ?= com.samuelhe.MyAnimeList
APP_TEST_ONLY ?= MyAnimeListTests
APP_TEST_SIM_TIMEOUT ?= 120
APP_TEST_SIM_OUTPUT ?= xcbeautify --disable-logging
DATAPROVIDER_TEST_FILTER ?=
SKIP_APP_TESTS ?= MyAnimeListTests/InfoFetcherLiveFetchTests
# Device and simulator lookups are memoized: each runs once, and only when a target reads its ID.
# Prefer a USB-connected device, then one available over the network.
CONNECTED_IOS_DEVICE_PROBE = xcrun xcdevice list | /usr/bin/python3 -c 'import json, sys; priority = {"usb": 0, "network": 1}; devices = [device for device in json.load(sys.stdin) if device.get("platform") == "com.apple.platform.iphoneos" and device.get("available") and not device.get("simulator")]; devices.sort(key=lambda device: (priority.get(device.get("interface"), 2), device.get("identifier", ""))); print(devices[0]["identifier"] if devices else "")'
BOOTED_SIMULATOR_PROBE = xcrun simctl list devices booted -j | /usr/bin/python3 -c 'import json, sys; devices = json.load(sys.stdin).get("devices", {}); print(next((device["udid"] for runtime_name, runtime_devices in devices.items() if "iOS" in runtime_name for device in runtime_devices if device.get("isAvailable") and device.get("state") == "Booted"), ""))'
CONNECTED_IOS_DEVICE_ID = $(or $(__connected_ios_device_id),$(eval __connected_ios_device_id := $(shell $(CONNECTED_IOS_DEVICE_PROBE)))$(__connected_ios_device_id))
BOOTED_SIMULATOR_ID = $(or $(__booted_simulator_id),$(eval __booted_simulator_id := $(shell $(BOOTED_SIMULATOR_PROBE)))$(__booted_simulator_id))
DEVICE_APP_PATH = $(shell xcodebuild -quiet -project $(PROJECT) -scheme $(DEVICE_SCHEME) -configuration $(DEVICE_CONFIGURATION) -destination "id=$(CONNECTED_IOS_DEVICE_ID)" -showBuildSettings -json | /usr/bin/python3 -c 'import json, sys; data = json.load(sys.stdin); item = next(entry for entry in data if entry.get("target") == "$(APP_NAME)"); settings = item["buildSettings"]; print(settings["TARGET_BUILD_DIR"] + "/" + settings["FULL_PRODUCT_NAME"])')
SIMULATOR_APP_PATH = $(shell if [ -n "$(BOOTED_SIMULATOR_ID)" ]; then xcodebuild -quiet -project $(PROJECT) -scheme $(SCHEME) -configuration $(CONFIGURATION) -destination "id=$(BOOTED_SIMULATOR_ID)" -showBuildSettings -json | /usr/bin/python3 -c 'import json, sys; data = json.load(sys.stdin); item = next(entry for entry in data if entry.get("target") == "$(APP_NAME)"); settings = item["buildSettings"]; print(settings["TARGET_BUILD_DIR"] + "/" + settings["FULL_PRODUCT_NAME"])'; fi)
MAC_DESTINATION ?= platform=macOS
MAC_APP_PATH = $(shell xcodebuild -quiet -project $(PROJECT) -scheme $(SCHEME) -configuration $(CONFIGURATION) -destination "$(MAC_DESTINATION)" -showBuildSettings -json | /usr/bin/python3 -c 'import json, sys; data = json.load(sys.stdin); item = next(entry for entry in data if entry.get("target") == "$(APP_NAME)"); settings = item["buildSettings"]; print(settings["TARGET_BUILD_DIR"] + "/" + settings["FULL_PRODUCT_NAME"])')
# AniShelf Lab is the Debug Mac app with its own identity and no iCloud or push entitlements (docs-ai 043).
LAB_DERIVED_DATA = $(CURDIR)/.build/lab
LAB_APP = $(LAB_DERIVED_DATA)/Build/Products/Debug/AniShelf.app
LAB_INFO_PLIST = $(LAB_DERIVED_DATA)/Lab-Info.plist
LAB_BUILD_SETTINGS = PRODUCT_BUNDLE_IDENTIFIER=com.samuelhe.MyAnimeList.lab EXCLUDED_SOURCE_FILE_NAMES="AniShelf.saver AniShelfWidgets.appex" ANISHELF_APP_INFO_PLIST="$(LAB_INFO_PLIST)" INFOPLIST_KEY_CFBundleDisplayName="AniShelf Lab" CODE_SIGN_ENTITLEMENTS=MyAnimeList/AniShelfLab-macOS.entitlements 'SWIFT_ACTIVE_COMPILATION_CONDITIONS=$$(inherited) ANISHELF_LAB'
DEVICE_PROCESS_LAUNCH_ARGS ?=
# Debug Mac launches boot a generated 800-entry library by default; pass MAC_LAUNCH_ARGS= for the real library.
MAC_LAUNCH_ARGS ?= -library-fixture 800
APP_ONLY_TESTING_ARGS = $(foreach test,$(APP_TEST_ONLY),-only-testing:$(test))
SKIP_ONLY_TESTING_ARGS = $(foreach test,$(SKIP_APP_TESTS),-skip-testing:$(test))
DATAPROVIDER_TEST_FILTER_ARG = $(if $(strip $(DATAPROVIDER_TEST_FILTER)),--filter "$(DATAPROVIDER_TEST_FILTER)",)
TEST_APP_MAKE_ARGS = APP_TEST_ONLY="$(APP_TEST_ONLY)"
TEST_DATAPROVIDER_MAKE_ARGS = DATAPROVIDER_TEST_FILTER="$(DATAPROVIDER_TEST_FILTER)"

# Testing
.PHONY: test-app
test-app: ## Run app tests on a connected iPhone
	@[ -n "$(CONNECTED_IOS_DEVICE_ID)" ] || { echo "No connected iPhone found."; exit 1; }
	@echo "Using device $(CONNECTED_IOS_DEVICE_ID)"
	@echo "Running MyAnimeList tests..."
	@set -o pipefail; NSUnbufferedIO=YES xcodebuild -project $(PROJECT) -scheme $(DEVICE_SCHEME) -configuration $(DEVICE_CONFIGURATION) -destination "id=$(CONNECTED_IOS_DEVICE_ID)" test $(APP_ONLY_TESTING_ARGS) $(SKIP_ONLY_TESTING_ARGS) -collect-test-diagnostics never 2>&1 | xcbeautify --disable-logging && echo "** TEST SUCCEEDED **"
	@echo "MyAnimeList tests completed."

.PHONY: test-dataprovider
test-dataprovider: ## Run DataProvider package tests (DATAPROVIDER_TEST_FILTER narrows them)
	@echo "Running DataProvider tests..."
	@set -o pipefail; swift test --quiet --package-path DataProvider -Xswiftc -gnone $(DATAPROVIDER_TEST_FILTER_ARG) 2>&1 | awk '$$0 != "CoreData: warning: Migration was completed by another client"'
	@echo "DataProvider tests completed."

.PHONY: test-app-sim
test-app-sim: ## Run app tests on the booted simulator
	@[ -n "$(BOOTED_SIMULATOR_ID)" ] || { echo "No booted simulator found."; exit 1; }
	@echo "Using simulator $(BOOTED_SIMULATOR_ID)"
	@echo "Running MyAnimeList tests..."
	@set -o pipefail; NSUnbufferedIO=YES xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration $(CONFIGURATION) -destination "id=$(BOOTED_SIMULATOR_ID)" test $(APP_ONLY_TESTING_ARGS) $(SKIP_ONLY_TESTING_ARGS) -test-timeouts-enabled YES -default-test-execution-time-allowance $(APP_TEST_SIM_TIMEOUT) -maximum-test-execution-time-allowance $(APP_TEST_SIM_TIMEOUT) -collect-test-diagnostics never 2>&1 | $(APP_TEST_SIM_OUTPUT) && echo "** TEST SUCCEEDED **"
	@echo "MyAnimeList tests completed."

.PHONY: test-app-mac
test-app-mac: ## Run app tests on native macOS
	@echo "Running MyAnimeList tests on native macOS..."
	@set -o pipefail; NSUnbufferedIO=YES xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration $(CONFIGURATION) -destination "$(MAC_DESTINATION)" -allowProvisioningUpdates test $(APP_ONLY_TESTING_ARGS) $(SKIP_ONLY_TESTING_ARGS) -collect-test-diagnostics never 2>&1 | xcbeautify --disable-logging && echo "** TEST SUCCEEDED **"
	@echo "MyAnimeList tests completed."

.PHONY: test-app-live-fetch
test-app-live-fetch: ## Run InfoFetcher live-fetch tests on a connected iPhone
	@[ -n "$(CONNECTED_IOS_DEVICE_ID)" ] || { echo "No connected iPhone found."; exit 1; }
	@echo "Using device $(CONNECTED_IOS_DEVICE_ID)"
	@echo "Running InfoFetcher live-fetch tests..."
	@set -o pipefail; NSUnbufferedIO=YES xcodebuild -project $(PROJECT) -scheme $(DEVICE_SCHEME) -configuration $(DEVICE_CONFIGURATION) -destination "id=$(CONNECTED_IOS_DEVICE_ID)" test -only-testing:MyAnimeListTests/InfoFetcherLiveFetchTests -collect-test-diagnostics never 2>&1 | xcbeautify --disable-logging && echo "** TEST SUCCEEDED **"
	@echo "InfoFetcher live-fetch tests completed."

.PHONY: test-app-sim-live-fetch
test-app-sim-live-fetch: ## Run InfoFetcher live-fetch tests on the booted simulator
	@[ -n "$(BOOTED_SIMULATOR_ID)" ] || { echo "No booted simulator found."; exit 1; }
	@echo "Using simulator $(BOOTED_SIMULATOR_ID)"
	@echo "Running InfoFetcher live-fetch tests..."
	@set -o pipefail; NSUnbufferedIO=YES xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration $(CONFIGURATION) -destination "id=$(BOOTED_SIMULATOR_ID)" test -only-testing:MyAnimeListTests/InfoFetcherLiveFetchTests -collect-test-diagnostics never 2>&1 | xcbeautify --disable-logging && echo "** TEST SUCCEEDED **"
	@echo "InfoFetcher live-fetch tests completed."

.PHONY: test
test: ## Run app tests on a connected iPhone, then DataProvider tests
	@$(MAKE) --no-print-directory test-app $(TEST_APP_MAKE_ARGS)
	@$(MAKE) --no-print-directory test-dataprovider $(TEST_DATAPROVIDER_MAKE_ARGS)
	@echo "All tests completed."

.PHONY: test-sim
test-sim: ## Run app and DataProvider tests on the booted simulator
	@$(MAKE) --no-print-directory test-app-sim $(TEST_APP_MAKE_ARGS)
	@$(MAKE) --no-print-directory test-dataprovider $(TEST_DATAPROVIDER_MAKE_ARGS)
	@echo "All tests completed."

.PHONY: test-mac
test-mac: ## Run app and DataProvider tests on native macOS
	@$(MAKE) --no-print-directory test-app-mac $(TEST_APP_MAKE_ARGS)
	@$(MAKE) --no-print-directory test-dataprovider $(TEST_DATAPROVIDER_MAKE_ARGS)
	@echo "All tests completed."

# Benchmarks (docs-ai 026): Release plus the fixture flag, in separate derived data.
# One size takes about 8.5 minutes. Check scaling with BENCH_SIZES='100 800 2000', or run
# part of the suite with BENCH_ONLY='testScrollList testCategorySwitchGrid'.
BENCH_SIZES ?= 800
BENCH_ONLY ?=
BENCH_DIR ?= $(CURDIR)/.build/benchmarks
BENCH_TESTS ?= $(if $(strip $(BENCH_ONLY)),$(foreach test,$(BENCH_ONLY),MyAnimeListUITests/LibraryBenchmarkTests/$(test)),MyAnimeListUITests/LibraryBenchmarkTests)
BENCH_SCHEME ?= MyAnimeList-Benchmarks
# `full` builds like the App Store (whole-module optimization) and runs 10 iterations.
# `quick` (`make bench-quick`) builds file by file for fast incremental rebuilds and runs 5,
# so its numbers go in their own baseline and are only compared with other quick runs.
BENCH_MODE ?= full
BENCH_ITERATIONS ?= $(if $(filter quick,$(BENCH_MODE)),5,10)
BENCH_SUFFIX = $(if $(filter quick,$(BENCH_MODE)),-quick)
BENCH_BASELINE = $(BENCH_DIR)/baseline$(BENCH_SUFFIX).json
BENCH_LATEST = $(BENCH_DIR)/latest$(BENCH_SUFFIX)
BENCH_XCODEBUILD_ARGS = -project $(PROJECT) -scheme $(BENCH_SCHEME) -configuration Release -destination "id=$(BOOTED_SIMULATOR_ID)" -derivedDataPath "$(BENCH_DIR)/DerivedData$(BENCH_SUFFIX)" 'SWIFT_ACTIVE_COMPILATION_CONDITIONS=$$(inherited) LIBRARY_FIXTURES' $(if $(filter quick,$(BENCH_MODE)),SWIFT_COMPILATION_MODE=singlefile)

.PHONY: bench-sim
bench-sim: ## Run the library benchmark suite on the booted simulator
	@[ -n "$(BOOTED_SIMULATOR_ID)" ] || { echo "No booted simulator found."; exit 1; }
	@echo "Using simulator $(BOOTED_SIMULATOR_ID) ($(BENCH_MODE) mode, $(BENCH_ITERATIONS) iterations)"
	@set -o pipefail; \
	run_dir="$(BENCH_DIR)/runs/$$(date +%Y%m%d-%H%M%S)$(BENCH_SUFFIX)"; \
	mkdir -p "$$run_dir"; \
	NSUnbufferedIO=YES xcodebuild $(BENCH_XCODEBUILD_ARGS) build-for-testing 2>&1 | xcbeautify --disable-logging || exit 1; \
	for size in $(BENCH_SIZES); do \
		echo "Benchmarking a $$size-entry library..."; \
		TEST_RUNNER_LIBRARY_FIXTURE_SIZE=$$size TEST_RUNNER_LIBRARY_BENCH_ITERATIONS=$(BENCH_ITERATIONS) NSUnbufferedIO=YES xcodebuild $(BENCH_XCODEBUILD_ARGS) test-without-building $(foreach test,$(BENCH_TESTS),-only-testing:$(test)) -resultBundlePath "$$run_dir/$$size.xcresult" -collect-test-diagnostics never 2>&1 | xcbeautify --disable-logging || exit 1; \
	done; \
	python3 scripts/library_benchmarks.py summarize "$$run_dir" $(BENCH_MODE) $(BENCH_ITERATIONS) || exit 1; \
	ln -sfn "$$run_dir" "$(BENCH_LATEST)"; \
	echo; \
	python3 scripts/library_benchmarks.py compare "$(BENCH_BASELINE)" "$$run_dir/summary.json"

.PHONY: bench-baseline
bench-baseline: ## Save the latest benchmark run as the baseline
	@[ -f "$(BENCH_LATEST)/summary.json" ] || { echo "No $(BENCH_MODE) benchmark run yet; run make bench-$(if $(filter quick,$(BENCH_MODE)),quick,sim) first."; exit 1; }
	@python3 scripts/library_benchmarks.py save-baseline "$(BENCH_BASELINE)" "$(BENCH_LATEST)/summary.json"

# Fast iteration loop: `make bench-quick BENCH_ONLY=testCategorySwitchGrid`, then
# `make bench-quick-baseline` to accept a result as the new reference.
.PHONY: bench-quick bench-quick-baseline
bench-quick: ## Run the benchmark suite in quick (incremental) mode
	@$(MAKE) --no-print-directory bench-sim BENCH_MODE=quick

bench-quick-baseline: ## Save the latest quick run as the quick baseline
	@$(MAKE) --no-print-directory bench-baseline BENCH_MODE=quick

# Build and Run
.PHONY: release-testing
release-testing: ## Archive and export a Release Testing IPA
	@/usr/bin/python3 scripts/release_testing.py "$(PROJECT)" "$(DEVICE_SCHEME)" "$(DEVICE_CONFIGURATION)" iOS \
		"$(RELEASE_TESTING_DIR)/$(APP_NAME).xcarchive" "$(RELEASE_TESTING_EXPORT_OPTIONS)"
	@echo "Release Testing IPA: $(RELEASE_TESTING_DIR)/export/$(APP_NAME).ipa"

.PHONY: release-testing-mac
release-testing-mac: ## Build a local macOS app with the production APS and iCloud environment
	@/usr/bin/python3 scripts/release_testing.py "$(PROJECT)" "$(DEVICE_SCHEME)" "$(DEVICE_CONFIGURATION)" macOS \
		"$(RELEASE_TESTING_DIR)/mac/$(APP_NAME).xcarchive" "$(RELEASE_TESTING_MAC_EXPORT_OPTIONS)"
	rm -rf "$(RELEASE_TESTING_DIR)/mac/app"
	@mkdir -p "$(RELEASE_TESTING_DIR)/mac/app"
	@app=$$(find "$(RELEASE_TESTING_DIR)/mac/export" -maxdepth 1 -type d -name '*.app' -print -quit); \
	[ -n "$$app" ] || { echo "No exported macOS app found."; exit 1; }; \
	codesign --verify --deep --strict "$$app" && \
	codesign -d --entitlements - --xml "$$app" > "$(RELEASE_TESTING_DIR)/mac/entitlements.plist" && \
	[ "$$(/usr/libexec/PlistBuddy -c 'Print :com.apple.developer.aps-environment' "$(RELEASE_TESTING_DIR)/mac/entitlements.plist")" = production ] && \
	[ "$$(/usr/libexec/PlistBuddy -c 'Print :com.apple.developer.icloud-container-environment' "$(RELEASE_TESTING_DIR)/mac/entitlements.plist")" = Production ] && \
	[ "$$(/usr/libexec/PlistBuddy -c 'Print :com.apple.security.app-sandbox' "$(RELEASE_TESTING_DIR)/mac/entitlements.plist")" = true ] && \
	ditto "$$app" "$(RELEASE_TESTING_DIR)/mac/app/$$(basename "$$app")" && \
	echo "Local macOS app: $(RELEASE_TESTING_DIR)/mac/app/$$(basename "$$app")" && \
	echo "If widgets go blank after replacing AniShelf, run make repair-mac-widgets."

.PHONY: repair-mac-widgets
repair-mac-widgets: ## Restore a missing local AniShelf widget registration without changing widget settings
	@/usr/bin/python3 scripts/repair_mac_widgets.py "$(INSTALLED_MAC_APP)"

.PHONY: build
build: ## Build the app for a generic iOS device
	@echo "Building $(SCHEME)..."
	@set -o pipefail; NSUnbufferedIO=YES xcodebuild -quiet -project $(PROJECT) -scheme $(SCHEME) -configuration $(CONFIGURATION) -destination 'generic/platform=iOS' build 2>&1 | xcbeautify --disable-logging
	@echo "Build completed."

.PHONY: build-mac
build-mac: ## Build the app for native macOS
	@echo "Building $(SCHEME) for native macOS..."
	@set -o pipefail; NSUnbufferedIO=YES xcodebuild -quiet -project $(PROJECT) -scheme $(SCHEME) -configuration $(CONFIGURATION) -destination "$(MAC_DESTINATION)" -allowProvisioningUpdates build 2>&1 | xcbeautify --disable-logging
	@echo "Build completed."

.PHONY: build-mac-lab run-mac-lab export-mac-defaults
build-mac-lab: ## Build AniShelf Lab, the Mac app that runs on a throwaway copy of your library
	@mkdir -p "$(LAB_DERIVED_DATA)"
	@plutil -remove CFBundleURLTypes -o "$(LAB_INFO_PLIST)" MyAnimeList/Resources/Info.plist
	@plutil -remove AniShelfWidgetGroup "$(LAB_INFO_PLIST)"
	@set -o pipefail; NSUnbufferedIO=YES xcodebuild -quiet -project $(PROJECT) -scheme $(SCHEME) -configuration Debug -destination "$(MAC_DESTINATION)" -derivedDataPath "$(LAB_DERIVED_DATA)" $(LAB_BUILD_SETTINGS) build 2>&1 | xcbeautify --disable-logging

run-mac-lab: build-mac-lab ## Build and open Lab on a fresh copy of the live library and preferences (LAB_LANG=ja overrides the UI language)
	@/usr/bin/python3 scripts/lab.py run "$(LAB_APP)" "$(LAB_LANG)"

export-mac-defaults: ## Export the live Mac app's preferences, with the app quit (OUT=path)
	@[ -n "$(OUT)" ] || { echo "Usage: make export-mac-defaults OUT=path/to/preferences.plist" >&2; exit 1; }
	@/usr/bin/python3 scripts/lab.py export-defaults "$(OUT)"

.PHONY: run-device
run-device: ## Build, install, and launch on a connected iPhone
	@[ -n "$(CONNECTED_IOS_DEVICE_ID)" ] || { echo "No connected iPhone found."; exit 1; }
	@echo "Using device $(CONNECTED_IOS_DEVICE_ID)"
	xcodebuild -project $(PROJECT) -scheme $(DEVICE_SCHEME) -configuration $(DEVICE_CONFIGURATION) -destination "id=$(CONNECTED_IOS_DEVICE_ID)" -allowProvisioningUpdates build
	xcrun devicectl device install app --device $(CONNECTED_IOS_DEVICE_ID) "$(DEVICE_APP_PATH)"
	xcrun devicectl device process launch --terminate-existing --device $(CONNECTED_IOS_DEVICE_ID) $(BUNDLE_ID) $(DEVICE_PROCESS_LAUNCH_ARGS)

.PHONY: run-sim
run-sim: ## Build, install, and launch on the booted simulator
	@[ -n "$(BOOTED_SIMULATOR_ID)" ] || { echo "No booted simulator found."; exit 1; }
	@echo "Using simulator $(BOOTED_SIMULATOR_ID)"
	@set -o pipefail; NSUnbufferedIO=YES xcodebuild -quiet -project $(PROJECT) -scheme $(SCHEME) -configuration $(CONFIGURATION) -destination "id=$(BOOTED_SIMULATOR_ID)" -allowProvisioningUpdates build 2>&1 | xcbeautify --disable-logging
	@$(MAKE) --no-print-directory launch-sim

.PHONY: launch-sim
launch-sim: ## Install and launch the last built app on the booted simulator, without building
	@[ -n "$(BOOTED_SIMULATOR_ID)" ] || { echo "No booted simulator found."; exit 1; }
	@app_path="$(SIMULATOR_APP_PATH)"; \
	[ -d "$$app_path" ] || { echo "No built simulator app at $$app_path. Run make run-sim first."; exit 1; }; \
	newer=$$(find MyAnimeList/Sources DataProvider/Sources -name '*.swift' -newer "$$app_path" | head -3); \
	[ -z "$$newer" ] || echo "Warning: sources are newer than the built app, e.g. $$newer"; \
	xcrun simctl install "$(BOOTED_SIMULATOR_ID)" "$$app_path" && \
	xcrun simctl launch --terminate-running-process "$(BOOTED_SIMULATOR_ID)" $(BUNDLE_ID) $(DEVICE_PROCESS_LAUNCH_ARGS)

.PHONY: run-mac-fixture
run-mac-fixture: build-mac ## Build and relaunch the native macOS app on the 800-entry fixture library (performance checks; use run-mac-lab for routine launches)
	@$(MAKE) --no-print-directory launch-mac-fixture

.PHONY: launch-mac-fixture
launch-mac-fixture: ## Relaunch the last built native macOS app on the fixture library, without building
	@app_path="$(MAC_APP_PATH)"; \
	[ -d "$$app_path" ] || { echo "No built app at $$app_path. Run make run-mac-fixture first."; exit 1; }; \
	newer=$$(find MyAnimeList/Sources DataProvider/Sources -name '*.swift' -newer "$$app_path/Contents/MacOS" | head -3); \
	[ -z "$$newer" ] || echo "Warning: sources are newer than the built app, e.g. $$newer"; \
	pkill -f "$$app_path/Contents/MacOS/" && sleep 1; \
	open -n "$$app_path" $(if $(strip $(MAC_LAUNCH_ARGS)),--args $(MAC_LAUNCH_ARGS),)

.PHONY: run-saver-demo
run-saver-demo: ## Open the Screen Saver Demo, which plays layouts over ~/Pictures/AniShelf Screen Saver
	@swift run --package-path ScreenSaverKit ScreenSaverDemo

# Maintenance
.PHONY: clean
clean: ## Clean the Xcode build products and local build artifacts
	xcodebuild clean -project MyAnimeList.xcodeproj -scheme MyAnimeList
	rm -rf "$(CURDIR)/.build"

.PHONY: refresh-packages
refresh-packages: ## Re-resolve Swift package dependencies
	rm MyAnimeList.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved
	xcodebuild -resolvePackageDependencies

.PHONY: format
format: ## Format Swift sources in place
	swift format -r -p -i .

.PHONY: lint
lint: ## Check Swift formatting
	swift format lint -r -p .

.PHONY: hooks
hooks: ## Enable pre-commit checks and the main history pre-push guard; run once per clone
	git config core.hooksPath scripts/hooks

# Help
.PHONY: help
help: ## List the available targets
	@awk 'BEGIN { FS = ":.*## " } /^[a-zA-Z0-9_.-]+:.*## / { printf "  %-26s %s\n", $$1, $$2 }' $(MAKEFILE_LIST)
