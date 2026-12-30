#!/bin/bash
# Runs the tests on a copy of this folder, never on the app that is open and never on your own slides.
#   tests/run.sh               all of them, a few at a time
#   tests/run.sh undop livedit only these
#   tests/run.sh --update      real self-updates of a real app: builds it, and opens test copies on this Mac for a few minutes
# Needs Python 3 with Playwright once:  pip3 install playwright pillow && python3 -m playwright install chromium
# Every test needs its own ports, because they run side by side.
# Each file prints PASS or FAIL for every check. What a test wrote stays in the folder that is named at the end.
HERE="$(cd "$(dirname "$0")" && pwd)"
T="$(cd "$(mktemp -d)" && pwd -P)"; R="$T/repo2"; mkdir "$R"
ditto "$HERE/.." "$R"; rm -rf "$R/.git"
cp "$HERE"/data/*.json "$T/"
if [ "$1" = --update ]; then
  mkdir -p "$T/upd/base"; cd "$R" || exit 1
  ./make_desktop_app.command "$T/upd/base" </dev/null || exit 1
  swiftc installer/sign.swift -o "$T/upd/sign" && "$T/upd/sign" new "$T/upd/key" && "$T/upd/sign" new "$T/upd/wrong" || exit 1
  port=3510
  for c in ${2:-good quit rollback quitdead tampered cut wrongkey older macos nostart readonly cancel running}; do
    printf '%s %s\n' "$c" "$port"; port=$((port + 5))
  done | xargs -P 4 -L 1 python3 "$HERE/selfup.py" "$T" | tee "$T/results.txt"
  # Nothing that looks like ProPre2.0 may stay behind, or macOS could open it instead of the real one
  find "$T" -type d -name 'ProPre2.0.app' -prune | while read -r app; do
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$app" 2>/dev/null; rm -rf "$app"
  done
else
  [ $# -gt 0 ] && names="$*" || names="$(cd "$HERE" && ls *.py | grep -v "^selfup\|^pair" | sed 's/\.py$//')"
  printf '%s\n' $names | xargs -P 4 -I{} sh -c 'python3 "$1/$2.py" "$3" "$4" > "$4/r_$2.txt" 2>&1; echo "$2: $(tail -1 "$4/r_$2.txt")"; grep FAIL "$4/r_$2.txt"' sh "$HERE" {} "$R" "$T" | tee "$T/results.txt"
fi
echo "Files: $T"
if grep -q "FAIL\|fails [1-9]" "$T/results.txt"; then echo "SOMETHING FAILED"; exit 1; fi
echo "All good."
