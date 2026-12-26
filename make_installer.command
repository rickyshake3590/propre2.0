#!/bin/bash
# Makes "ProPre2.0 Installer" on the Desktop: a folder with a normal Mac installer and a page that explains how to open it.
# Give a folder to put it somewhere else:  ./make_installer.command /some/folder
cd "$(dirname "$0")" || exit 1
DEST="${1:-$HOME/Desktop}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
fail() { echo "$1"; [ -t 0 ] && read -r -p "Press Enter to close..."; exit 1; }

mkdir -p "$TMP/root" "$TMP/pages" "$TMP/out/ProPre2.0 Installer"
./make_desktop_app.command "$TMP/root" </dev/null || fail "Could not build the app."
VERSION="$(plutil -extract CFBundleShortVersionString raw app/Info.plist)"
cp installer/welcome.html installer/done.html "$TMP/pages/"

# Always install to Applications, even if another copy of the app is somewhere else on the Mac
pkgbuild --analyze --root "$TMP/root" "$TMP/parts.plist" >/dev/null || fail "Could not read the app."
plutil -replace 0.BundleIsRelocatable -bool NO "$TMP/parts.plist"
plutil -replace 0.BundleIsVersionChecked -bool NO "$TMP/parts.plist"
pkgbuild --root "$TMP/root" --component-plist "$TMP/parts.plist" --identifier com.propre.timers.pkg \
  --version "$VERSION" --install-location /Applications "$TMP/app.pkg" >/dev/null || fail "Could not pack the app."
productbuild --distribution installer/distribution.xml --package-path "$TMP" --resources "$TMP/pages" \
  "$TMP/out/ProPre2.0 Installer/Install ProPre2.0.pkg" >/dev/null || fail "Could not make the installer."
cp "installer/How to install.html" "$TMP/out/ProPre2.0 Installer/"

# An older installer folder is moved to the Trash, not deleted
if [ -e "$DEST/ProPre2.0 Installer" ]; then
  mv "$DEST/ProPre2.0 Installer" "$HOME/.Trash/ProPre2.0 Installer $(date +%Y-%m-%d\ %H.%M.%S)" || fail "Could not replace the older installer."
fi
ditto "$TMP/out/ProPre2.0 Installer" "$DEST/ProPre2.0 Installer" || fail "Could not copy the installer to $DEST."
echo "Created $DEST/ProPre2.0 Installer"
[ -t 0 ] && read -r -p "Press Enter to close..."
exit 0
