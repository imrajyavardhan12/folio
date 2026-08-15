SHELL := /bin/zsh
DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer
CONFIGURATION ?= release
APP_NAME := Folio
BUNDLE_ID := com.rvs.folio
BUILD_DIR := .build/$(CONFIGURATION)
APP_DIR := $(APP_NAME).app

.PHONY: build debug test run clean install

build:
	DEVELOPER_DIR=$(DEVELOPER_DIR) swift build -c $(CONFIGURATION)
	@rm -rf $(APP_DIR)
	@mkdir -p $(APP_DIR)/Contents/MacOS $(APP_DIR)/Contents/Resources
	@cp $(BUILD_DIR)/$(APP_NAME) $(APP_DIR)/Contents/MacOS/$(APP_NAME)
	@cp Sources/Folio/Resources/Info.plist $(APP_DIR)/Contents/Info.plist
	@cp Sources/Folio/Resources/AppIcon.icns $(APP_DIR)/Contents/Resources/AppIcon.icns
	@codesign --force --deep --sign - $(APP_DIR) >/dev/null 2>&1 || true
	@echo "Built $(APP_DIR)"

debug:
	$(MAKE) CONFIGURATION=debug build

test:
	DEVELOPER_DIR=$(DEVELOPER_DIR) swift test

run: debug
	open -a "$(CURDIR)/$(APP_DIR)"

install: build
	@mkdir -p "$(HOME)/Applications"
	@rm -rf "$(HOME)/Applications/$(APP_DIR)"
	@cp -R "$(APP_DIR)" "$(HOME)/Applications/$(APP_DIR)"
	@echo "Installed to $(HOME)/Applications/$(APP_DIR)"

clean:
	DEVELOPER_DIR=$(DEVELOPER_DIR) swift package clean
	rm -rf $(APP_DIR)
