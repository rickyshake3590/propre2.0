#!/bin/bash
# Makes "ProPre2.0 Installer.dmg" on the Desktop: one file to share, with a normal Mac installer and a page that explains
# how to open it. The pictures are in installer/art.
# Give a folder to put it somewhere else:  ./make_installer.command /some/folder
# A second folder also gets the app itself (make_update.command uses that).
cd "$(dirname "$0")" || exit 1
DEST="${1:-$HOME/Desktop}"
TMP="$(mktemp -d)"
trap 'hdiutil detach -quiet -force "$TMP/disk" 2>/dev/null; rm -rf "$TMP"' EXIT
fail() { echo "$1"; [ -t 0 ] && read -r -p "Press Enter to close..."; exit 1; }

mkdir -p "$TMP/root" "$TMP/pages" "$TMP/out" "$TMP/disk"
./make_desktop_app.command "$TMP/root" </dev/null || fail "Could not build the app."
VERSION="$(plutil -extract CFBundleShortVersionString raw app/Info.plist)"
for page in welcome.html done.html; do sed "s/VERSION/$VERSION/g" "installer/$page" > "$TMP/pages/$page"; done
ART=installer/art
tiffutil -cathidpicheck "$ART/installer-side.png" "$ART/installer-side@2x.png" -out "$TMP/pages/side.tiff" 2>/dev/null || fail "Could not read the pictures."

# Always install to Applications, even if another copy of the app is somewhere else on the Mac
pkgbuild --analyze --root "$TMP/root" "$TMP/parts.plist" >/dev/null || fail "Could not read the app."
plutil -replace 0.BundleIsRelocatable -bool NO "$TMP/parts.plist"
plutil -replace 0.BundleIsVersionChecked -bool NO "$TMP/parts.plist"
pkgbuild --root "$TMP/root" --component-plist "$TMP/parts.plist" --scripts installer/scripts --identifier com.propre.timers.pkg \
  --version "$VERSION" --install-location /Applications "$TMP/app.pkg" >/dev/null || fail "Could not pack the app."
productbuild --distribution installer/distribution.xml --package-path "$TMP" --resources "$TMP/pages" \
  "$TMP/out/Install ProPre2.0.pkg" >/dev/null || fail "Could not make the installer."
sips -Z 256 logo.png --out "$TMP/icon.png" >/dev/null
sed -e "s/VERSION/$VERSION/g" -e "s|ICON|data:image/png;base64,$(base64 -i "$TMP/icon.png" | tr -d '\n')|" "installer/How to install.html" > "$TMP/out/How to install.html"

# The disk image. disk-layout says where the icons go and which picture is behind them.
ICON="$TMP/root/ProPre2.0.app/Contents/Resources/AppIcon.icns"
swiftc installer/finish.swift -o "$TMP/finish" || fail "Could not build the icon tool."
hdiutil create -quiet -size 40m -fs HFS+ -volname "ProPre2.0" "$TMP/disk.dmg" \
  && hdiutil attach -quiet -nobrowse -noautoopen -mountpoint "$TMP/disk" "$TMP/disk.dmg" || fail "Could not make the disk image."
cp "$TMP/out/Install ProPre2.0.pkg" "$TMP/out/How to install.html" "$TMP/disk/"
mkdir "$TMP/disk/.background"
tiffutil -cathidpicheck "$ART/disk.png" "$ART/disk@2x.png" -out "$TMP/disk/.background/disk.tiff" 2>/dev/null
cp "$ART/disk-layout" "$TMP/disk/.DS_Store"
cp "$ICON" "$TMP/disk/.VolumeIcon.icns"
"$TMP/finish" "$ICON" "$TMP/disk/Install ProPre2.0.pkg"
sips -Z 512 "$ART/guide.png" --out "$TMP/guide.png" >/dev/null
"$TMP/finish" "$TMP/guide.png" "$TMP/disk/How to install.html"
xcrun SetFile -a C "$TMP/disk" 2>/dev/null
rm -rf "$TMP/disk/.fseventsd" "$TMP/disk/.Trashes"
sync
for try in 1 2 3 4 5; do hdiutil detach -quiet "$TMP/disk" && break; sleep 1; done
FILE="ProPre2.0 Installer.dmg"
hdiutil convert -quiet "$TMP/disk.dmg" -format UDZO -imagekey zlib-level=9 -o "$TMP/out/$FILE" || fail "Could not finish the disk image."

# An older installer is moved to the Trash, not deleted
if [ -e "$DEST/$FILE" ]; then
  mv "$DEST/$FILE" "$HOME/.Trash/ProPre2.0 Installer $(date +%Y-%m-%d\ %H.%M.%S).dmg" || fail "Could not replace the older installer."
fi
[ -z "$2" ] || { mkdir -p "$2" && ditto "$TMP/root/ProPre2.0.app" "$2/ProPre2.0.app"; } || fail "Could not copy the app."
mkdir -p "$DEST" && cp "$TMP/out/$FILE" "$DEST/$FILE" || fail "Could not copy the installer to $DEST."
"$TMP/finish" "$ICON" "$DEST/$FILE"
echo "Created $DEST/$FILE"
[ -t 0 ] && read -r -p "Press Enter to close..."
exit 0
