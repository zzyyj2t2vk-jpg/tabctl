APP       := TabCtl
BUNDLE_ID := dev.tabctl.TabCtl
BUNDLE    := dist/$(APP).app

# macOS ties the Accessibility grant to the code signature. Signed with a stable
# certificate, a rebuild keeps the grant. "TabCtl Dev" is a self-signed
# certificate in the login keychain of the development machine. Without it the
# build falls back to an ad-hoc signature ("-"), which changes with every build,
# so the grant has to be given again each time (see `reset-access`).
# To use another one: make app SIGN_IDENTITY="Apple Development: ..."
DEV_IDENTITY  := TabCtl Dev
SIGN_IDENTITY ?= $(shell security find-identity -p codesigning | grep -q '"$(DEV_IDENTITY)"' && echo "$(DEV_IDENTITY)" || echo -)

.PHONY: build app run install stop test preview screenshots reset-access clean

build:
	swift build -c release

# Assembles and signs dist/TabCtl.app from the release binary.
app: build
	rm -rf "$(BUNDLE)"
	mkdir -p "$(BUNDLE)/Contents/MacOS" "$(BUNDLE)/Contents/Resources"
	cp .build/release/$(APP) "$(BUNDLE)/Contents/MacOS/$(APP)"
	cp Support/Info.plist "$(BUNDLE)/Contents/Info.plist"
	cp Support/AppIcon.icns "$(BUNDLE)/Contents/Resources/AppIcon.icns"
	codesign --force --sign "$(SIGN_IDENTITY)" --identifier $(BUNDLE_ID) "$(BUNDLE)"

# Launch through the bundle, never the bare binary: started from a terminal,
# the binary would be judged by the terminal's permissions instead of its own.
run: app stop
	open "$(BUNDLE)"

# Installs the copy for everyday use and starts it. Turn on "Start at Login" in
# that copy: dist/ is a build folder and `make clean` deletes it. The build is
# moved, not copied, so that macOS only ever knows one TabCtl.app.
INSTALL_DIR ?= /Applications
install: app stop
	rm -rf "$(INSTALL_DIR)/$(APP).app"
	mv "$(BUNDLE)" "$(INSTALL_DIR)/$(APP).app"
	open "$(INSTALL_DIR)/$(APP).app"

stop:
	-pkill -x $(APP)

test:
	swift test

# Draws the switcher grid with sample windows into dist/preview-{light,dark}.png.
# Needs no permission; debug builds only.
preview:
	swift build
	mkdir -p dist
	.build/debug/$(APP) --render-preview dist/preview.png

# Photographs the real panel, material included, into dist/screenshots. Covers the
# screen for a few seconds and needs Screen Recording access; debug builds only.
screenshots:
	swift build
	.build/debug/$(APP) --capture-panel dist/screenshots

# Forgets the Accessibility grant, so macOS asks again on the next launch.
reset-access:
	tccutil reset Accessibility $(BUNDLE_ID)

clean:
	rm -rf .build dist
