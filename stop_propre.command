#!/bin/bash
# Stops ProPre2.0 and closes the fullscreen output window.
cd "$(dirname "$0")" || exit 1
PORT="${PROPRE_PORT:-3000}"
WATCH_PIDFILE="$PWD/.propre-watch.pid"

PIDS=$(lsof -ti tcp:$PORT -sTCP:LISTEN 2>/dev/null)
if [ -z "$PIDS" ]; then
  echo "ProPre2.0 is not running."
else
  kill $PIDS
  echo "ProPre2.0 stopped."
fi
# Stop the sleep/shutdown watcher too. Skip it when the watcher is the one calling this script,
# because it is still in the middle of stopping things.
if [ -f "$WATCH_PIDFILE" ]; then
  wpid="$(cat "$WATCH_PIDFILE" 2>/dev/null)"
  if [ -n "$wpid" ] && [ "$wpid" != "$PPID" ]; then
    kill "$wpid" 2>/dev/null
    # Wait until it is gone, so it cannot stop a ProPre2.0 that is started right after this
    for i in $(seq 1 30); do kill -0 "$wpid" 2>/dev/null || break; sleep 0.1; done
  fi
  rm -f "$WATCH_PIDFILE"
fi

# Output windows use a profile named propre-output.XXXX (or the older propre-output-profile)
pkill -f propre-output 2>/dev/null
exit 0
