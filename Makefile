# Deletemeplease: every command a contributor, an agent and CI run. The targets follow the build
# contract the j23n apps share (j23n/apple-ci); .apple-ci/apple.mk is a copy of its rules.

SHELL := /bin/bash

PROJECT_SPEC := project.yml
# A folder is newer once a file is added to it or removed, and the project lists every file.
PROJECT_INPUTS := App/Config/Project.xcconfig App/Config/Info.plist $(shell find App -type d)
XCODEPROJ := Deletemeplease.xcodeproj
SCHEME := Deletemeplease
PLATFORMS := ios mac
SWIFT_PACKAGES := .
# On the Mac, signed to run locally without the entitlements an app without a profile can't have.
TEST_APP_PLATFORMS := mac
TEST_APP_FLAGS := -only-testing:DeletemepleaseTests CODE_SIGN_ENTITLEMENTS= ENABLE_HARDENED_RUNTIME=NO

include .apple-ci/apple.mk

RESULTS ?= $(CURDIR)/.build/results
SCREENSHOTS ?= $(CURDIR)/.build/screenshots
SCREENSHOT_SCRIPT := .github/scripts/screenshots.py
SCREEN_TESTS := DeletemepleaseScreenTests

.PHONY: help bootstrap test test-mail check-strings screenshots website ci-linux ci-macos clean

help:
	@echo "make bootstrap    XcodeGen and the Xcode project"
	@echo "make signing TEAM=…   your team, in Signing.xcconfig (git ignores it)"
	@echo "make test         the package's tests (macOS and Linux)"
	@echo "make test-mail    the whole flow against a local mail server (needs Dovecot)"
	@echo "make website      the website, in .build/website"
	@echo "make build        the app for the iOS Simulator and the Mac, unsigned"
	@echo "make test-app     the app's own tests on the Mac"
	@echo "make screenshots  each screen on the Mac and the iPhone and iPad simulators, in .build/screenshots"
	@echo "make ci-linux | ci-macos   what CI runs"

bootstrap: tools project

test: swift-test

# Requests, replies, bounces and filing against a real IMAP server on this computer.
test-mail:
	tools/mail-server/run.sh $(SWIFT) test --filter MailServerTests

# Every text in the app has a German translation.
check-strings:
	python3 tools/check-strings.py

# The website that GitHub Pages serves. It stops if a link inside the site leads nowhere.
website:
	python3 tools/build-website.py $(WEBSITE_FLAGS)

ci-linux: check-strings website test test-mail

ci-macos: test build test-app

# The screen tests on the Mac and on the newest iPhone and iPad simulators. The iPhone boots while the
# Mac's run builds, and the iPad once the iPhone is off, so only one simulator runs at a time. On the
# Mac the app runs without its sandbox, so the tests can write their pictures. For German pictures:
# make screenshots SCREENSHOT_LANGUAGE=de SCREENSHOT_REGION=DE
SCREENSHOT_LANGUAGE ?= en
SCREENSHOT_REGION ?= GB
SCREEN_TEST = $(XCODEBUILD) $(XCODEBUILD_FLAGS) test -project $(XCODEPROJ) -scheme $(SCHEME) -only-testing:$(SCREEN_TESTS) \
	-derivedDataPath $(DERIVED_DATA) -destination-timeout 180 -testLanguage $(SCREENSHOT_LANGUAGE) -testRegion $(SCREENSHOT_REGION)

screenshots: project
	@mkdir -p $(RESULTS)
	@rm -rf $(RESULTS)/*.xcresult $(SCREENSHOTS) $(SCREENSHOTS).zip
	@status=0; \
	iphone=$$(python3 $(SCREENSHOT_SCRIPT) pick-iphone) && xcrun simctl boot "$$iphone" || true; \
	export TEST_RUNNER_SCREENSHOTS_DIR='$(SCREENSHOTS)'; \
	$(SCREEN_TEST) -destination 'platform=macOS' -resultBundlePath $(RESULTS)/mac.xcresult \
	  $(SIGNED_LOCALLY) CODE_SIGN_ENTITLEMENTS= ENABLE_HARDENED_RUNTIME=NO || status=1; \
	$(SCREEN_TEST) -destination "platform=iOS Simulator,id=$$iphone" -resultBundlePath $(RESULTS)/iphone.xcresult $(UNSIGNED) || status=1; \
	xcrun simctl shutdown "$$iphone" || true; \
	ipad=$$(python3 $(SCREENSHOT_SCRIPT) pick-ipad) && xcrun simctl bootstatus "$$ipad" -b || true; \
	$(SCREEN_TEST) -destination "platform=iOS Simulator,id=$$ipad" -resultBundlePath $(RESULTS)/ipad.xcresult $(UNSIGNED) || status=1; \
	[ -z "$$CI" ] || python3 $(SCREENSHOT_SCRIPT) print $(SCREENSHOTS) || status=1; \
	python3 $(SCREENSHOT_SCRIPT) failures $(RESULTS) || status=1; \
	(cd $(SCREENSHOTS) && zip -q -r ../screenshots.zip .) && echo "Pictures: .build/screenshots and .build/screenshots.zip"; \
	exit $$status

clean:
	rm -rf $(XCODEPROJ) .build
