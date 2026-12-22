# Deletemeplease: every command a contributor, an agent and CI run. The targets follow the build
# contract the j23n apps share (j23n/apple-ci); .apple-ci/apple.mk is a copy of its rules.

SHELL := /bin/bash

PROJECT_SPEC := project.yml
PROJECT_INPUTS := App/Config/Project.xcconfig App/Config/Info.plist
XCODEPROJ := Deletemeplease.xcodeproj
SCHEME := Deletemeplease
PLATFORMS := ios mac
SWIFT_PACKAGES := .
# On the Mac, signed to run locally without the entitlements an app without a profile can't have.
TEST_APP_PLATFORMS := mac
TEST_APP_FLAGS := CODE_SIGN_ENTITLEMENTS= ENABLE_HARDENED_RUNTIME=NO

include .apple-ci/apple.mk

.PHONY: help bootstrap test test-mail check-strings website ci-linux ci-macos clean

help:
	@echo "make bootstrap    XcodeGen and the Xcode project"
	@echo "make signing TEAM=…   your team, in Signing.xcconfig (git ignores it)"
	@echo "make test         the package's tests (macOS and Linux)"
	@echo "make test-mail    the whole flow against a local mail server (needs Dovecot)"
	@echo "make website      the website, in .build/website"
	@echo "make build        the app for the iOS Simulator and the Mac, unsigned"
	@echo "make test-app     the app's own tests on the Mac"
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

clean:
	rm -rf $(XCODEPROJ) .build
