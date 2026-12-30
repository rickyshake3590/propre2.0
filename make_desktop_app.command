#!/bin/bash
# Builds ProPre2.0.app, a Mac app with everything inside it, for both Intel and Apple silicon Macs (macOS 13 or newer).
# It is put on the Desktop. Copy it to any Mac: this folder is not needed there.
# Give a folder to put it somewhere else:  ./make_desktop_app.command /some/folder
# Needs Apple's command line tools on the Mac that builds it (xcode-select --install).
cd "$(dirname "$0")" || exit 1
DEST="${1:-$HOME/Desktop}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
APP="$TMP/ProPre2.0.app"
C="$APP/Contents"

fail() { echo "$1"; [ -t 0 ] && read -r -p "Press Enter to close..."; exit 1; }

mkdir -p "$C/MacOS" "$C/Helpers" "$C/Resources/fonts" "$C/Resources/js"
./build_output_app.command || fail "Could not build the output window. See the error above."
for arch in x86_64 arm64; do
  swiftc -O -target "$arch-apple-macosx13.0" app/*.swift -o "$TMP/$arch" || fail "Could not build the app. See the error above."
done
lipo -create "$TMP/x86_64" "$TMP/arm64" -output "$C/MacOS/ProPre2.0" || fail "Could not join the Intel and Apple silicon versions."

cp app/Info.plist "$C/Info.plist"
cp output-app/propre-output "$C/Helpers/"
cp server.pl index.html output.html remote.html phone-icon.png "$C/Resources/"
cp js/*.js "$C/Resources/js/"
cp CHANGELOG.md "$C/Resources/"
cp fonts/*.ttf "$C/Resources/fonts/"
# The timers a new user starts with. A Mac that already has ProPre2.0 timers keeps its own. use_my_setup.command makes both.
[ -f timers.json ] && cp timers.json "$C/Resources/"
[ -f starter-settings.json ] && cp starter-settings.json "$C/Resources/"

# Pictures of 1024 x 1024 become Mac icons: the app (logo.svg) and .proprev2 files (installer/art/bundle.svg)
make_icon() {
  local set="$TMP/$2.iconset" s
  mkdir "$set"
  for s in 16 32 128 256 512; do
    sips -z $s $s "$1" --out "$set/icon_${s}x${s}.png" >/dev/null
    sips -z $((s * 2)) $((s * 2)) "$1" --out "$set/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$set" -o "$C/Resources/$2.icns" || echo "Could not use $1 as an icon."
}
make_icon logo.png AppIcon
make_icon installer/art/bundle.png Bundle

xattr -cr "$APP"
codesign --force --sign - "$C/Helpers/propre-output" && codesign --force --sign - "$APP" \
  && codesign --verify --deep --strict "$APP" || fail "Could not sign the app."

# An older ProPre2.0.app is moved to the Trash, not deleted
if [ -e "$DEST/ProPre2.0.app" ]; then
  mv "$DEST/ProPre2.0.app" "$HOME/.Trash/ProPre2.0 $(date +%Y-%m-%d\ %H.%M.%S).app" || fail "Could not replace the older app."
fi
ditto "$APP" "$DEST/ProPre2.0.app" || fail "Could not copy the app to $DEST."
echo "Created $DEST/ProPre2.0.app"
[ -t 0 ] && read -r -p "Press Enter to close..."
exit 0
