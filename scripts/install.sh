#!/bin/zsh
# Builds Dockline from this checkout and installs it in /Applications. Safe to run again to update.
# Needs Xcode signed in to the team (Settings › Accounts) and xcodegen.
set -euo pipefail
cd "${0:A:h}/.."

xcodegen generate
xcodebuild build -project Dockline.xcodeproj -scheme Dockline -configuration Release \
  -derivedDataPath build -allowProvisioningUpdates | grep -E "error:|warning:|BUILD"

app=/Applications/Dockline.app
# Asked to quit, not killed: it writes the last minutes of its history.
osascript -l JavaScript -e 'ObjC.import("AppKit"); $.NSRunningApplication
  .runningApplicationsWithBundleIdentifier("com.vkarcher.dockline").js.forEach(app => app.terminate)' > /dev/null
for _ in {1..20}; do pgrep -xf "$app/Contents/MacOS/Dockline" > /dev/null || break; sleep 0.5; done
if pgrep -xf "$app/Contents/MacOS/Dockline" > /dev/null; then print -u2 "Dockline is still running: quit it, then run this again."; exit 1; fi
# Copied over the old version, files the new one no longer has would break the signature.
if [[ -e $app ]]; then trash "$app"; fi
ditto build/Build/Products/Release/Dockline.app "$app"
open -g "$app"
print "Dockline installed."
