#!/bin/bash
#
# Self-checks for the parts of install.sh that the app's Update item relies on: the version comparison,
# finding the app when it is the installer's own ancestor, and closing it only once no dictation is in progress.
# Uses a stand-in app in a temporary folder; touches nothing installed. Usage: tests/test-install.sh

set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/speak-to-paste-test.XXXXXX")"
FAILED=0
PIDS=()

finish() {
  local pid
  for pid in "${PIDS[@]+"${PIDS[@]}"}"; do kill "$pid" 2>/dev/null || true; done
  rm -rf "$WORK"
}
trap finish EXIT

pass() { printf '  ok    %s\n' "$1"; }
fail() { printf '  FAIL  %s\n' "$1"; FAILED=1; }
check() { local name="$1"; shift; if "$@"; then pass "$name"; else fail "$name"; fi; }

OSW_SETUP_NO_MAIN=1 source "$ROOT/install.sh"
set +e

APP_DIR="$WORK/Applications"
HOME="$WORK/home"
DATA_DIR="$WORK/data"
QUIT_REQUEST="$DATA_DIR/quit-request"
BUSY_WAIT_SECONDS=3
APP_BIN="$APP_DIR/$APP_NAME.app/Contents/MacOS/OpenSuperWhisper"
BUSY_FILE="$WORK/busy"
mkdir -p "$(dirname "$APP_BIN")" "$HOME" "$DATA_DIR"

# A stand-in for the app: closes when the quit request appears while it is not busy, as Updater does.
cat > "$APP_BIN" <<APP
#!/bin/bash
while :; do
  if [ -e "$QUIT_REQUEST" ] && [ ! -e "$BUSY_FILE" ]; then exit 0; fi
  sleep 0.2
done
APP
chmod +x "$APP_BIN"

set_app_version() {
  local plist="$APP_DIR/$APP_NAME.app/Contents/Info.plist"
  printf '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0"><dict>' > "$plist"
  printf '<key>CFBundleShortVersionString</key><string>%s</string></dict></plist>\n' "$1" >> "$plist"
  [ "$(app_version "$APP_DIR/$APP_NAME.app")" = "$1" ] || { echo "Could not set the stand-in's version."; exit 1; }
}

start_app() {
  "$APP_BIN" &
  APP_PID=$!
  PIDS+=("$APP_PID")
  sleep 0.3
}

# In a sandbox that hides the process list, pgrep cannot run; the checks then watch the stand-in by its pid.
pgrep -x speak-to-paste-no-such-process >/dev/null 2>&1
if [ $? -eq 3 ]; then
  PROCESS_LIST=0
  echo "(pgrep cannot list processes here: the ancestor check is skipped, the others watch the stand-in's pid)"
  app_is_running() { kill -0 "$APP_PID" 2>/dev/null; }
  pkill() { kill "$APP_PID" 2>/dev/null; }
else
  PROCESS_LIST=1
fi

echo "version_lt"
check "0.1.0.2 < 0.1.0.3" version_lt 0.1.0.2 0.1.0.3
check "0.1.0.9 < 0.1.0.10" version_lt 0.1.0.9 0.1.0.10
check "0.1.0.9 < 0.2" version_lt 0.1.0.9 0.2
check "not 0.1.0.3 < 0.1.0.3" eval '! version_lt 0.1.0.3 0.1.0.3'
check "not 0.1.0.4 < 0.1.0.3" eval '! version_lt 0.1.0.4 0.1.0.3'
check "not 0.1 < 0.1.0.0" eval '! version_lt 0.1 0.1.0.0'
check "0 < 0.1.0.2 (no app version)" version_lt 0 0.1.0.2
check "0.1.0.2 predates the quit request" version_lt 0.1.0.2 "$QUIT_REQUEST_SINCE"

set_app_version 0.1.0.3
if [ "$PROCESS_LIST" = "1" ]; then
echo "the installer sees the app when the app started it"
cat > "$WORK/child.sh" <<CHILD
#!/bin/bash
OSW_SETUP_NO_MAIN=1 source "$ROOT/install.sh"
app_is_running "$APP_NAME" && echo seen > "$WORK/child-result" || echo missed > "$WORK/child-result"
CHILD
cat > "$APP_BIN.parent" <<PARENT
#!/bin/bash
/bin/bash "$WORK/child.sh"
PARENT
chmod +x "$APP_BIN.parent"
"$APP_BIN.parent"
check "app_is_running finds its own ancestor" [ "$(cat "$WORK/child-result" 2>/dev/null)" = "seen" ]
fi

echo "closing for an update"
start_app
(quit_app_if_running) ; status=$?
check "an idle app closes" [ "$status" -eq 0 ]
check "it is gone" eval '! kill -0 "$APP_PID" 2>/dev/null'
check "the request is withdrawn" [ ! -e "$QUIT_REQUEST" ]

: > "$BUSY_FILE"
start_app
(quit_app_if_running 2>/dev/null) ; status=$?
check "a dictation that does not end leaves the app open, exit $BUSY" [ "$status" -eq "$BUSY" ]
check "the app still runs" kill -0 "$APP_PID"
check "the request is withdrawn" [ ! -e "$QUIT_REQUEST" ]
sleep 0.5
check "and the app stays open after it" kill -0 "$APP_PID"
kill "$APP_PID" 2>/dev/null; wait "$APP_PID" 2>/dev/null

start_app
(sleep 1.5; rm -f "$BUSY_FILE") &
(quit_app_if_running) ; status=$?
check "a dictation that ends in time: the app closes after it" [ "$status" -eq 0 ]
check "it is gone" eval '! kill -0 "$APP_PID" 2>/dev/null'

echo "older apps without the quit request"
set_app_version 0.1.0.2
osascript() { :; }
start_app
SECONDS=0
(quit_app_if_running) ; status=$?
check "0.1.0.2 is closed the old way (quit, then stop after 10 s)" [ "$status" -eq 0 ] && [ "$SECONDS" -ge 10 ]
check "it is gone" eval '! kill -0 "$APP_PID" 2>/dev/null'

echo
if [ "$FAILED" -ne 0 ]; then echo "Some checks failed."; exit 1; fi
echo "All checks passed."
