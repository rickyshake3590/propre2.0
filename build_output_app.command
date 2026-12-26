#!/bin/bash
# Rebuilds output-app/propre-output from the Swift files in output-app, for both Intel and Apple silicon Macs.
# Only needed after changing them. Needs Apple's command line tools (xcode-select --install).
cd "$(dirname "$0")/output-app" || exit 1
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
MIN=13.0   # keep in step with OUTPUT_APP_MIN_MACOS in start_propre.command

for arch in x86_64 arm64; do
  swiftc -O -target "$arch-apple-macosx$MIN" *.swift -o "$TMP/$arch" || { echo "Build failed for $arch."; exit 1; }
done
lipo -create "$TMP/x86_64" "$TMP/arm64" -output "$TMP/propre-output" \
  && codesign --force --sign - "$TMP/propre-output" \
  && mv "$TMP/propre-output" propre-output \
  && echo "Built output-app/propre-output ($(lipo -archs propre-output))"
