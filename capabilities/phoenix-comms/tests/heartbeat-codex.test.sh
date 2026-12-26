#!/usr/bin/env bash
# Runs the two Codex hooks in a temporary home folder.
# Usage: bash tests/heartbeat-codex.test.sh
# It never touches the real gateway, and stops only processes that it started.
set -u

HOOKS="$(cd "$(dirname "$0")/.." && pwd)/codex-hooks"
TMP=$(mktemp -d "${TMPDIR:-/tmp}/codex-test.XXXXXX") || exit 1
export HOME="$TMP/ho me"
G="$HOME/Phoenix_Local/_GATEWAY"; C="$G/phoenix-comms"; PIDF="$C/.comms_heartbeat_codex.pid"
mkdir -p "$C" "$TMP/run"
# Copies in the temporary folder, so that only this test has these command lines.
cp "$HOOKS"/*.sh "$TMP/run/"
START="$TMP/run/heartbeat-codex.sh"; STOP="$TMP/run/comms-stop-codex.sh"
running() { ps -A -ww -o pid=,command= | WANT="bash $START" awk '{ p = $1; sub(/^ *[0-9]+ +/, ""); if ($0 == ENVIRON["WANT"]) print p }'; }
# shellcheck disable=SC2046
finish() { kill $(running) 2>/dev/null; rm -rf "${TMP:?}"; }
trap finish EXIT
pass=0; fail=0; OUT=""
yes() { local what="$1"; shift; if "$@"; then pass=$((pass + 1)); else fail=$((fail + 1)); printf 'FAIL: %s\n%s\n\n' "$what" "$OUT"; fi; }
count() { [ "$(running | wc -l | tr -d ' ')" = "$1" ]; }
has() { case "$OUT" in *"$1"*) return 0 ;; *) return 1 ;; esac; }
# Runs with output captured by a pipe. T is the time it took.
hook() { local t; t=$(date +%s); OUT=$(bash "$1" 2>&1 | cat); T=$(($(date +%s) - t)); }
echo 6 > "$C/.comms_interval"      # a hook that hangs then does so for a short time only

hook "$START"; yes "off: says so" has "inactive"; yes "off: nothing started" count 0

: > "$G/COMMS_ACTIVE"
# If the loop kept the pipe open, this would never return. End it after 8 seconds.
( sleep 8; echo late > "$TMP/late"; kill $(running) ) > /dev/null 2>&1 & GUARD=$!
hook "$START"
yes "returns while its output is captured" [ ! -e "$TMP/late" ]; yes "returns at once" [ "$T" -le 2 ]
kill "$GUARD" 2>/dev/null; wait "$GUARD" 2>/dev/null
if [ -e "$TMP/late" ]; then echo "The hook hangs. Not trying the rest."; echo "passed: $pass, failed: $fail"; exit 1; fi
yes "says started" has "Heartbeat started (PID: "; yes "one heartbeat" count 1
yes "the right number is saved" [ "$(cat "$PIDF")" = "$(running)" ]; yes "the right number is shown" has "PID: $(running),"
hook "$START"; yes "second start: says so" has "already running"; yes "two starts: one heartbeat" count 1
yes "says ALIVE" grep -q '| codex | ALIVE |' "$G/HEARTBEAT.codex"

echo 900 > "$C/.comms_interval"; hook "$STOP"; hook "$START"
nap=$(pgrep -P "$(running)" sleep)
hook "$STOP"; yes "stop: ends at once" count 0; yes "stop: quick" [ "$T" -le 3 ]
yes "stop: OFFLINE" grep -q '| codex | OFFLINE |' "$G/HEARTBEAT.codex"
yes "stop: no sleep left behind" [ -n "$nap" -a -z "$(ps -o pid= -p "$nap")" ]
yes "stop: no PID file" [ ! -e "$PIDF" ]

for v in "" abc 0; do
  echo "$v" > "$C/.comms_interval"; hook "$START"; yes "interval [$v]: 900 used" has "interval: 900s"; hook "$STOP"
done
yes "nothing left running" count 0
echo "passed: $pass, failed: $fail"
[ "$fail" = 0 ]
