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
# shellcheck disable=SC2046,SC2086
finish() { kill $(running) $MINE 2>/dev/null; rm -rf "${TMP:?}"; }
trap finish EXIT
pass=0; fail=0; OUT=""; MINE=""
yes() { local what="$1"; shift; if "$@"; then pass=$((pass + 1)); else fail=$((fail + 1)); printf 'FAIL: %s\n%s\n\n' "$what" "$OUT"; fi; }
count() { [ "$(running | wc -l | tr -d ' ')" = "$1" ]; }
has() { case "$OUT" in *"$1"*) return 0 ;; *) return 1 ;; esac; }
# Runs with output captured by a pipe. T is the time it took.
hook() { local t; t=$(date +%s); OUT=$(bash "$1" 2>&1 | cat); T=$(($(date +%s) - t)); }
echo 15 > "$C/.comms_interval"

hook "$START"; yes "off: says so" has "inactive"; yes "off: nothing started" count 0

: > "$G/COMMS_ACTIVE"
# If the loop kept the pipe open, this would never return. End it after 8 seconds.
( sleep 8; echo late > "$TMP/late"; kill $(running) ) > /dev/null 2>&1 & GUARD=$!
hook "$START"
yes "returns while its output is captured" [ ! -e "$TMP/late" ]; yes "returns at once" [ "$T" -le 2 ]
kill "$GUARD" 2>/dev/null; wait "$GUARD" 2>/dev/null
if [ -e "$TMP/late" ]; then echo "The hook hangs. Not trying the rest."; echo "passed: $pass, failed: $fail"; exit 1; fi
yes "says started" has "Heartbeat started (PID: "; yes "one heartbeat" count 1
yes "the right number is saved" [ "$(head -n 1 "$PIDF")" = "$(running)" ]; yes "the right number is shown" has "PID: $(running),"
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

# --- The saved number now belongs to another program ---
alive() { kill -0 "$1" 2>/dev/null; }
no() { ! "$@"; }
other() { sleep 600 & O=$!; disown; MINE="$MINE $O"; }
at() { TZ=UTC0 LC_ALL=C ps -o lstart= -p "$1"; }
other
printf '%s\n%s\n' "$O" "Thu Jan  1 00:00:00 1970" > "$PIDF"
hook "$STOP"; yes "other start time: stop leaves it alone" alive "$O"; yes "other start time: stop says so" has "not the heartbeat"
yes "other start time: number is cleared" [ ! -e "$PIDF" ]
other; printf '%s\n%s\n' "$O" "Thu Jan  1 00:00:00 1970" > "$PIDF"
hook "$START"; yes "other start time: a heartbeat starts" count 1; yes "other start time: says started" has "Heartbeat started"
hook "$STOP"; yes "other start time: ours is stopped" count 0; yes "other start time: other one still runs" alive "$O"
# A file from an earlier version: the number only.
other; echo "$O" > "$PIDF"
hook "$STOP"; yes "no start time: stop leaves it alone" alive "$O"
yes "no start time: stop says so" has "NOT stopped"; yes "no start time: names the number" has "$O"; yes "no start time: number is kept" [ "$(cat "$PIDF")" = "$O" ]
hook "$START"; yes "no start time: a heartbeat starts" count 1; yes "no start time: start says so" has "without a start time"
yes "no start time: start says what comes after" has "end it with: kill $O, then start a new session"
hook "$STOP"; yes "no start time: ours is stopped" count 0; yes "no start time: other one still runs" alive "$O"
( : ) & gone=$!; wait "$gone"; echo "$gone" > "$PIDF"; hook "$STOP"; yes "no start time, process gone" has "process was dead"
for bad in "" 0 -1 abc "-1 1"; do
  other; printf '%s\n' "$bad" > "$PIDF"; hook "$STOP"; yes "number [$bad]: nothing stopped" alive "$O"
  printf '%s\n' "$bad" > "$PIDF"; hook "$START"; yes "number [$bad]: starts" count 1; hook "$STOP"
done
TZ=Asia/Tokyo hook "$START"; TZ=America/Los_Angeles hook "$START"; yes "other time zone: still one" count 1; yes "other time zone: known" has "already running"
TZ=America/New_York hook "$STOP"; yes "other time zone: stopped" count 0

# --- The number cannot be saved ---
if [ "$(id -u)" != 0 ]; then
  chmod a-w "$C"; hook "$START"; sleep 0.5; chmod u+w "$C"
  yes "read-only folder: nothing left running" count 0; yes "read-only folder: says so" has "Heartbeat not started"; yes "read-only folder: no claim" no has "Heartbeat started"
fi
# ps does not work, as in a strict sandbox: never signal, and say so.
mkdir "$TMP/bin"; printf '#!/bin/sh\nexit 1\n' > "$TMP/bin/ps"; chmod +x "$TMP/bin/ps"
echo 900 > "$C/.comms_interval"; hook "$START"
before=$(cat "$PIDF"); PATH="$TMP/bin:$PATH" hook "$START"; sleep 0.5
yes "no ps: second start leaves the first alone" [ "$(cat "$PIDF" 2>/dev/null)" = "$before" ]; yes "no ps: still one" count 1
PATH="$TMP/bin:$PATH" hook "$STOP"; yes "no ps: not signalled" count 1; yes "no ps: says so" has "NOT stopped"
hook "$STOP"; yes "ps works again: stopped" count 0
PATH="$TMP/bin:$PATH" hook "$START"; sleep 0.5; yes "no ps: no heartbeat that cannot be stopped" count 0; yes "no ps: start says so" has "Heartbeat not started"

# --- The folder is moved while the heartbeat runs ---
HBF="$G/HEARTBEAT.codex"; echo 900 > "$C/.comms_interval"
# The PID of the loop, and an early end of its wait, so that no test waits 15 seconds.
begin() { hook "$START"; LOOP=$(head -n 1 "$PIDF"); sleep 0.5; }
next_beat() { kill "$(ps -A -o pid=,ppid=,comm= | awk -v p="$LOOP" '$2 == p && $3 ~ /sleep$/ { print $1; exit }')"; sleep 0.7; }
begin; next_beat; yes "folder in place: runs on" count 1
mv "$C" "$TMP/moved"; next_beat; yes "folder moved: ends by itself" count 0
yes "folder moved: OFFLINE" grep -q '| codex | OFFLINE |' "$HBF"
mv "$TMP/moved" "$C"
# Both start with a clock that stands still, so that their lines are the same.
mkdir "$TMP/date"; printf '#!/bin/sh\n[ "$1" != +%%s ] || exec /bin/date +%%s\necho "2026-01-01 00:00:00 UTC"\n' > "$TMP/date/date"; chmod +x "$TMP/date/date"
PATH="$TMP/date:$PATH" begin; mv "$C" "$TMP/moved"; sleep 0.3; mv "$TMP/moved" "$C"; next_beat
yes "moved and back during the wait: runs on" count 1; yes "moved and back: ALIVE" grep -q '| ALIVE |' "$HBF"
# A newer heartbeat was started in a new folder: the older loop ends and says nothing.
mv "$C" "$TMP/moved"; mkdir "$C"; old=$LOOP; PATH="$TMP/date:$PATH" begin; new=$LOOP; yes "new folder: a second one starts" count 2
LOOP=$old; next_beat; yes "new folder: the older one ends" [ "$(running)" = "$new" ]
yes "new folder: the clock stood still" grep -q '^2026-01-01 00:00:00 UTC | codex' "$HBF"
yes "new folder: ALIVE of the newer one stays" grep -q '| ALIVE |' "$HBF"; yes "new folder: its number stays" [ "$(head -n 1 "$PIDF")" = "$new" ]
hook "$STOP"; yes "new folder: stopped" count 0; hook "$START"; yes "stop, then start: ALIVE" grep -q '| ALIVE |' "$HBF"; hook "$STOP"
rm -rf "${TMP:?}/moved"
# A newer heartbeat has written ALIVE, but its number is not saved yet.
begin; mv "$C" "$TMP/moved"; echo 't | codex | ALIVE | session=newer' > "$HBF"; next_beat
yes "newer line: loop ends" count 0; yes "newer line: not overwritten" grep -q 'session=newer' "$HBF"
mv "$TMP/moved" "$C"
begin; mv "$G" "$TMP/gateway"; next_beat; yes "whole gateway moved: ends" count 0; yes "whole gateway moved: nothing new made" [ ! -e "$G" ]
mv "$TMP/gateway" "$G"

# --- Interval: the same rule as scripts/echo-heartbeat.sh ---
while read -r v want; do
  printf -- "$v\n" > "$C/.comms_interval"; hook "$START"; yes "interval [$v]: $want used" has "interval: ${want}s"
  if [ "$want" = 900 ] && [ "$v" != 900 ]; then yes "interval [$v]: said" has "Using 900"; else yes "interval [$v]: nothing to say" no has "Using 900"; fi
  yes "interval [$v]: no error text" no has "line "; hook "$STOP"
done <<'T'
0 900
000 900
14 900
15 15
060 60
089 89
900 900
901 900
0000900 900
99999999999999999999 900
+20 900
-20 900
5m 900
60\r 60
\04060 60
60\n30 60
T
rm "$C/.comms_interval"; hook "$START"; yes "no interval file: 900" has "interval: 900s"; yes "no interval file: nothing to say" no has "Using 900"; hook "$STOP"

yes "nothing left running" count 0
echo "passed: $pass, failed: $fail"
[ "$fail" = 0 ]
