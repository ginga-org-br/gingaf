MAKEFLAGS += -s --no-print-directory
.DEFAULT_GOAL := help
$(if $(filter Windows_NT,$(OS)),$(if $(shell where printf 2>nul),,$(error coreutils is not installed. Please run: winget install coreutils)))

.PHONY: help deps deps-js deps-host deps-android format build build-web build-js build-android release release-web release-android publish publish-npm-dry-run publish-npm package-js test test-js test-linux-distros dartdoc clean run-example run-playground-web serve-cdn run-playground-desktop deploy-folder integration_test

BASE_HREF ?= /
CDN_PORT ?= 5174

VERSION ?= $(firstword $(subst +, ,$(patsubst version:%,%,$(filter version:%,$(subst version: ,version:,$(file <pubspec.yaml))))))

define package-zip
	$(if $(wildcard $(2)/*),cd $(2) && tar -a -cf $(CURDIR)/$(1) *)
endef

ifeq ($(OS),Windows_NT)
CURRENT_OS := windows
DEPS_HOST_CMD := powershell -ExecutionPolicy Bypass -File windows/install-host-deps-windows.ps1
DEPS_ANDROID_CMD := powershell -ExecutionPolicy Bypass -File android/install-host-deps-android.ps1
RELEASE_DEPS := build
RELEASE_CMD = $(call package-zip,gingaf-v$(VERSION)-windows-x64.zip,build/windows/x64/runner/Release)
else ifneq ($(wildcard /System/Library),)
CURRENT_OS := macos
DEPS_HOST_CMD := bash macos/install-host-deps-macos.sh
DEPS_ANDROID_CMD := bash android/install-host-deps-android.sh
RELEASE_DEPS := build
RELEASE_CMD = $(call package-zip,gingaf-v$(VERSION)-macos.zip,build/macos/Build/Products/Release)
else
CURRENT_OS := linux
DEPS_HOST_CMD := bash linux/install-host-deps-ubuntu.sh
DEPS_ANDROID_CMD := bash android/install-host-deps-android.sh
RELEASE_DEPS := deps
RELEASE_CMD = bash linux/release-linux-deb.sh $(VERSION)
endif

DEVICE = $(if $(d),$(d),$(CURRENT_OS))

help:
	@printf "%s\n" \
		"Usage: make [target]" \
		"" \
		"Targets:" \
		"  deps                                         Install dependencies for Flutter workspace" \
		"  deps-js                                      Install Node.js dependencies for npm/jsDelivr bundle" \
		"  deps-host                                    Install host OS dependencies" \
		"  deps-android                                 Install Android SDK and emulator dependencies" \
		"  format                                       Format Dart code across workspace" \
		"  build                                        Build application for current host OS" \
		"  build-web                                    Build application for web" \
		"  build-js                                     Build npm and jsDelivr web distribution in dist/" \
		"  build-android                                Build application for Android" \
		"  release                                      Build and package release for current host OS" \
		"  release-web                                  Build and package release for web" \
		"  release-android                              Build and package release for Android" \
		"  package-js                                   Build, test, and pack @ginga-org-br/gingaf tarball" \
		"  publish                                      Publish release to GitHub" \
		"  publish-npm-dry-run                          Verify @ginga-org-br/gingaf npm publish without uploading" \
		"  publish-npm                                  Publish @ginga-org-br/gingaf to npm" \
		"  run-playground-web                           Serve web player and playground" \
		"  serve-cdn                                    Serve local dist/ as a simulated jsDelivr CDN" \
		"  run-playground-desktop                       Run playground on current desktop OS" \
		"  test                                         Run tests for Flutter workspace" \
		"  test-js                                      Run Node.js and package tests" \
		"  test-linux-distros                           Test Linux release across Ubuntu 22.04, 24.04, 26.04" \
		"  dartdoc                                      Generate Dart documentation" \
		"  clean                                        Clean build artifacts" \
		"  run-example                                  Run one application at examples/ (e.g. make run-example app=video.ncl)" \
		"  integration_test                             Run integration tests"

.dart_tool/package_config.json: pubspec.yaml $(wildcard packages/*/pubspec.yaml)
	flutter pub get
	@touch -c .dart_tool/package_config.json

deps: .dart_tool/package_config.json

deps-js:
	npm install --no-audit --no-fund

deps-host:
	$(DEPS_HOST_CMD)

deps-android:
	$(DEPS_ANDROID_CMD)

WEB_SOURCES = $(wildcard lib/*.dart lib/*/*.dart packages/*/lib/*.dart packages/*/lib/*/*.dart web/* web/*/*)

build/web/main.dart.js: .dart_tool/package_config.json $(WEB_SOURCES)
	flutter build web --no-pub --release
	@touch -c build/web/main.dart.js

build: deps
	flutter build $(CURRENT_OS) --no-pub --release

build-web: deps
	flutter build web --no-pub --release
	@touch -c build/web/main.dart.js

build-js: deps-js build/web/main.dart.js
	npm run build

test-js: build-js
	npm test

package-js: test-js
	rm -f *.tgz
	npm pack

publish-npm-dry-run: package-js
	npm publish --dry-run --access public

publish-npm: package-js
	npm publish --access public

build-android: deps
	flutter build apk --no-pub --release

release: $(RELEASE_DEPS)
	$(RELEASE_CMD)

release-web: build-web
	$(call package-zip,gingaf-v$(VERSION)-web.zip,build/web)

release-android: build-android
	cp build/app/outputs/flutter-apk/app-release.apk gingaf-v$(VERSION)-android.apk

test-linux-distros:
	bash linux/test-linux-distros.sh

test:
	flutter test test packages/gingacc/test packages/ginga_app/test packages/ginga_appui/test packages/plugins/test packages/playground/test packages/testbed_mqtt/test --no-pub

format:
	dart format .

integration_test:
	flutter test --no-pub integration_test -d $(DEVICE)

dartdoc:
	d2 dartdoc/architecture.d2 dartdoc/architecture.svg
	chmod 644 dartdoc/architecture.svg
	dart doc -o dartdoc/api
	touch dartdoc/api/.nojekyll
	mkdir -p dartdoc/api/dartdoc
	cp dartdoc/architecture.svg dartdoc/api/dartdoc/architecture.svg
	npx serve dartdoc/api

RELEASE_FILES = $(sort $(wildcard gingaf-v$(VERSION)-*.zip gingaf-v$(VERSION)-*.deb gingaf-v$(VERSION)-*.apk))

publish:
	$(if $(strip $(RELEASE_FILES)),,$(error No release artifacts found to publish for v$(VERSION)))
	gh release upload v$(VERSION) $(strip $(RELEASE_FILES)) --clobber || gh release create v$(VERSION) $(strip $(RELEASE_FILES)) --generate-notes

run-playground-web: build-js
	@printf "\n   playground alone:        http://localhost:5173/gingaf/playground/\n"
	@printf "   playground with app:     http://localhost:5173/gingaf/playground/?app=https://raw.githubusercontent.com/ginga-org-br/gingaf/refs/heads/main/examples/video.ncl\n"
	@printf "   player with app:         http://localhost:5173/gingaf/?app=https://raw.githubusercontent.com/ginga-org-br/gingaf/refs/heads/main/examples/video.ncl\n"
	@printf "   local jsDelivr CDN:      http://localhost:$(CDN_PORT)/gingaf.min.js\n\n"
	node scripts/serve-playground.mjs --cdn-port $(CDN_PORT)

serve-cdn: build-js
	@printf "   local jsDelivr CDN:      http://127.0.0.1:$(CDN_PORT)/gingaf.min.js\n"
	node scripts/serve-playground.mjs --cdn-only --cdn-port $(CDN_PORT)

run-playground-desktop: deps
	flutter run --release --no-pub -d $(DEVICE) --dart-define='GINGA_CONFIG={playground:true}' || true

deploy-folder: build-web
	$(if $(strip $(GINGA_ORG_DEPLOY)),,$(error GINGA_ORG_DEPLOY environment variable is not set))
	mkdir -p $(GINGA_ORG_DEPLOY)/gingaf
	rsync -av --delete --delete-excluded --exclude='examples' --exclude='catalog.json' build/web/ $(GINGA_ORG_DEPLOY)/gingaf/
	rm -rf $(GINGA_ORG_DEPLOY)/gingaf/examples $(GINGA_ORG_DEPLOY)/gingaf/catalog.json

clean:
	flutter clean
	rm -rf build/web dartdoc/api dist *.tgz

define check-app
	$(if $(app),,$(error Please specify app (e.g. app=video.ncl)))
	$(if $(filter http://% https://%,$(app)), \
		$(eval APP_TARGET := $(app)), \
		$(eval APP_EXAMPLE := $(if $(findstring examples/,$(app)),$(subst examples/,,$(app)),$(app))) \
		$(if $(wildcard examples/$(APP_EXAMPLE)),,$(error File examples/$(APP_EXAMPLE) does not exist)) \
		$(eval APP_TARGET := examples/$(APP_EXAMPLE)))
endef

run-example: deps
	$(call check-app)
	$(info ======================================================================)
	$(info Running Example: $(APP_TARGET))
	$(info ======================================================================)
	flutter run $(if $(filter linux windows macos,$(DEVICE)),--release,) --no-pub -d $(DEVICE) --dart-define="GINGA_APP=$(APP_TARGET)" || true
