#!/bin/zsh
# Notarized Developer ID disk image, for a Mac without Xcode: build/release/Dockline-<version>.dmg.
# Raise MARKETING_VERSION in project.yml first. NOTARY_PROFILE names a keychain profile of notarytool.
set -euo pipefail
cd "${0:A:h}/.."
: ${NOTARY_PROFILE:?name a notarytool keychain profile}

out=$PWD/build/release
team=A7Y33JZHW5
xcodegen=$(command -v xcodegen)
# Homebrew's rsync breaks xcodebuild's export with "Copy failed".
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
rm -rf "$out"
mkdir -p "$out/image"
$xcodegen generate

cat > "$out/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>method</key><string>developer-id</string>
	<key>signingStyle</key><string>automatic</string>
	<key>teamID</key><string>$team</string>
</dict>
</plist>
PLIST

# run <log> <command…>: the whole output goes to a file, and its end is shown on failure.
run() {
  local log=$out/$1.log; shift
  "$@" > "$log" 2>&1 || { grep "error:" "$log" || tail -n 40 "$log"; exit 1; }
}

echo "==> Archive"
run archive xcodebuild archive -project Dockline.xcodeproj -scheme Dockline -configuration Release \
  -destination "generic/platform=macOS" -archivePath "$out/Dockline.xcarchive" -derivedDataPath build -allowProvisioningUpdates
echo "==> Developer ID export"
run export xcodebuild -exportArchive -archivePath "$out/Dockline.xcarchive" -exportOptionsPlist "$out/ExportOptions.plist" \
  -exportPath "$out/export" -allowProvisioningUpdates
app=$out/export/Dockline.app
codesign --verify --deep --strict "$app"

echo "==> Disk image"
version=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$app/Contents/Info.plist")
dmg=$out/Dockline-$version.dmg
ditto "$app" "$out/image/Dockline.app"
ln -s /Applications "$out/image/Applications"
hdiutil create -quiet -volname Dockline -srcfolder "$out/image" -format UDZO -ov "$dmg"
identity=$(security find-identity -v -p codesigning | awk -v team="($team)" '/Developer ID Application/ && index($0, team) { print $2; exit }')
codesign --sign "$identity" --timestamp "$dmg"

echo "==> Notarization"
xcrun notarytool submit "$dmg" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$dmg"
spctl --assess --type open --context context:primary-signature -vv "$dmg"
echo "$dmg"
