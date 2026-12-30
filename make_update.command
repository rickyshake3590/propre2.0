#!/bin/bash
# Makes everything for a new version of ProPre2.0, in a folder on the Desktop: the installer for new Macs, and the .update
# file with which ProPre2.0 updates itself. First give the app a higher number in app/Info.plist (both numbers).
# The update file is signed with your own key. It is NOT in this folder, because everybody can see this folder on GitHub.
# Keep a copy of it, for example on a USB stick: without it, no Mac can update itself any more.
cd "$(dirname "$0")" || exit 1
KEYS="${PROPRE_KEYS:-$HOME/Library/Application Support/ProPre2.0 update key}"
KEY="$KEYS/update-key.txt"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
fail() { echo "$1"; [ -t 0 ] && read -r -p "Press Enter to close..."; exit 1; }
swiftc installer/sign.swift -o "$TMP/sign" || fail "Could not build the signing tool."
PUBLIC="$(plutil -extract ProPreUpdateKey raw app/Info.plist)"
if [ ! -f "$KEY" ]; then
  [ -z "$PUBLIC" ] || fail "Your update key is not on this Mac. Put your copy of it here: $KEY"
  mkdir -p "$KEYS" && chmod 700 "$KEYS" && "$TMP/sign" new "$KEY" || fail "Could not make the update key."
  PUBLIC="$("$TMP/sign" public "$KEY")" && sed -i "" "s|<key>ProPreUpdateKey</key><string></string>|<key>ProPreUpdateKey</key><string>$PUBLIC</string>|" app/Info.plist || fail "Could not write the key in Info.plist."
  echo "Made your update key. Keep a copy of it: $KEY"
fi
[ "$("$TMP/sign" public "$KEY")" = "$PUBLIC" ] || fail "This update key does not belong to the app (ProPreUpdateKey in app/Info.plist)."

VERSION="$(plutil -extract CFBundleShortVersionString raw app/Info.plist)"
NOTES="$TMP/notes.md"
awk -v v="$VERSION" '/^## /{on=($2==v);next} on' CHANGELOG.md > "$NOTES"
[ -s "$NOTES" ] || fail "CHANGELOG.md has no part for $VERSION. Write what is new first."
REPO="$(plutil -extract ProPreUpdateRepo raw app/Info.plist)"
OUT="${1:-$HOME/Desktop}/ProPre2.0 $VERSION release"
[ ! -e "$OUT" ] || fail "There is already a folder for $VERSION: $OUT. Give the app a higher number, or remove that folder."
./make_installer.command "$TMP/out" "$TMP/app" </dev/null || fail "Could not make the installer."
ditto -c -k --norsrc --keepParent "$TMP/app/ProPre2.0.app" "$TMP/app.zip" || fail "Could not pack the app."
FILE="ProPre2.0-$VERSION.update"
"$TMP/sign" make "$KEY" "$TMP/app.zip" "$TMP/out/$FILE" && "$TMP/sign" check "$PUBLIC" "$TMP/out/$FILE" || fail "Could not sign the update."
mkdir -p "$OUT" && cp "$TMP/out/"* "$OUT/" && cp "$NOTES" "$OUT/release-notes.md" || fail "Could not write $OUT."
echo
echo "Ready: $OUT"
echo "To publish: open https://github.com/$REPO/releases/new, type v$VERSION as the tag, choose the branch it was built from,"
echo "paste release-notes.md, add the .dmg and the .update file, and press Publish."
if [ -t 0 ] && command -v gh >/dev/null && [ "$(gh api "repos/$REPO" --jq .permissions.push 2>/dev/null)" = true ]; then
  [ -z "$(git status --porcelain -- . ':!.DS_Store' ':!installer/.DS_Store')" ] && git branch -r --contains HEAD | grep -q . || fail "To publish it from here, commit and push everything first."
  read -r -p "Publish it now? Every Mac with ProPre2.0 can then get it. Type yes: " yes
  [ "$yes" != yes ] || gh release create "v$VERSION" "$OUT"/*.dmg "$OUT"/*.update --repo "$REPO" --target "$(git rev-parse HEAD)" --title "ProPre2.0 $VERSION" --notes-file "$OUT/release-notes.md" || fail "Could not publish it."
fi
[ -t 0 ] && read -r -p "Press Enter to close..."
exit 0
