#!/usr/bin/env bash
# Runs the two hooks and the heartbeat commands with stand-ins.
# Usage: bash tests/echo-heartbeat.test.sh
# Uses a temporary home folder and a made-up heartbeat.sh. It never touches the
# real gateway, and stops only processes that it started.
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
S="$ROOT/scripts/echo-heartbeat.sh"
TMP=$(mktemp -d "${TMPDIR:-/tmp}/comms-test.XXXXXX") || exit 1
export HOME="$TMP/ho me"
export PHOENIX_COMMS_WATCH_SECONDS=600
G="$HOME/Phoenix_Local/_GATEWAY"; C="$G/phoenix-comms"; HB="$C/scripts/heartbeat.sh"
PIDF="$C/.comms_heartbeat_echo.pid"
mkdir -p "$C/scripts"
MINE=""      # stand-in processes started by this test
finish() {
  # shellcheck disable=SC2046,SC2086
  kill $MINE $(running) $(watchers) 2>/dev/null
  rm -rf "${TMP:?}"
}
trap finish EXIT
pass=0; fail=0; OUT=""
ok() { if [ "$2" = 1 ]; then pass=$((pass + 1)); else fail=$((fail + 1)); printf 'FAIL: %s\n%s\n\n' "$1" "$OUT"; fi; }
has() { case "$OUT" in *"$2"*) ok "$1" 1 ;; *) ok "$1: expected [$2]" 0 ;; esac; }
hasnt() { case "$OUT" in *"$2"*) ok "$1: did not expect [$2]" 0 ;; *) ok "$1" 1 ;; esac; }
yes() { local what="$1"; shift; if "$@"; then ok "$what" 1; else ok "$what" 0; fi; }
no() { local what="$1"; shift; if "$@"; then ok "$what" 0; else ok "$what" 1; fi; }
find_command() { ps -A -ww -o pid=,command= | WANT="$1" awk '{ p = $1; sub(/^ *[0-9]+ +/, ""); if ($0 == ENVIRON["WANT"] || index($0, ENVIRON["WANT"] " ") == 1) print p }'; }
running() { find_command "bash $HB"; }
watchers() { find_command "bash $S watch $G"; }
count() { [ "$(running | wc -l | tr -d ' ')" = "$1" ]; }
alive() { kill -0 "$1" 2>/dev/null; }
# A stand-in for something that keeps running. Sets P.
sleeper() { sleep 600 & P=$!; disown; MINE="$MINE $P"; }
start_hook() { OUT=$(PHOENIX_COMMS_SESSION_PID="$1" bash "$S" session-start 2>&1 < /dev/null); }
end_hook() { OUT=$(printf '{"reason":"%s"}' "${2:-other}" | PHOENIX_COMMS_SESSION_PID="$1" bash "$S" session-end 2>&1); }
cmd() { OUT=$(printf 'made-up | task\n' | PHOENIX_COMMS_SESSION_PID="$A" bash "$S" "$1" 2>&1); RC=$?; }
says_offline() { grep -q '| OFFLINE |' "$G/HEARTBEAT.echo"; }
on() { : > "$G/COMMS_ACTIVE"; }

# Modelled on codex-hooks/heartbeat-codex.sh.
good_heartbeat() { cat > "$HB" <<'T'
gateway="$HOME/Phoenix_Local/_GATEWAY"
echo $$ > "$gateway/phoenix-comms/.comms_heartbeat_echo.pid"
echo "$PHOENIX_COMMS_INTERVAL" > "$gateway/interval-used"
trap 'echo "t | echo | OFFLINE | own" > "$gateway/HEARTBEAT.echo"; rm -f "$gateway/phoenix-comms/.comms_heartbeat_echo.pid"; exit 0' TERM INT
while true; do echo "t | echo | ALIVE | $PHOENIX_COMMS_TASK" > "$gateway/HEARTBEAT.echo"; sleep "$PHOENIX_COMMS_INTERVAL"; done
T
}
good_heartbeat
sleeper; A=$P; sleeper; B=$P

# --- Off by default ---
before=$(find "$HOME" | sort)
start_hook "$A"; has "off" "inactive (no COMMS_ACTIVE flag)"; yes "off: nothing started" count 0
end_hook "$A"
yes "off: no file written" [ "$before" = "$(find "$HOME" | sort)" ]

# --- Sessions ---
on
start_hook "$A"; has "first session" "Heartbeat started (PID: "; yes "first session: one heartbeat" count 1
start_hook "$B"; has "second session" "already running"; yes "second session: still one" count 1
end_hook "$A"; yes "one of two closed: still running" count 1
end_hook "$B" clear; yes "/clear: still running" count 1
t=$(date +%s); end_hook "$B"; t=$(($(date +%s) - t))
yes "last one closed: stopped" count 0; yes "last one closed: OFFLINE" says_offline
yes "session end is quick" [ "$t" -le 1 ]
yes "flag stays for the next session" [ -f "$G/COMMS_ACTIVE" ]

pids=""
for i in 1 2 3 4 5 6 7 8; do PHOENIX_COMMS_SESSION_PID=$A bash "$S" session-start > "$TMP/o$i" 2>&1 < /dev/null & pids="$pids $!"; done
# shellcheck disable=SC2086
wait $pids
OUT=$(cat "$TMP"/o?); yes "8 at once: one heartbeat" count 1
yes "8 at once: one watcher" [ "$(watchers | wc -l | tr -d ' ')" = 1 ]
yes "8 at once: PID file is right" [ "$(cat "$PIDF")" = "$(running)" ]

cmd stop; has "stop" "Heartbeat stopped (was PID: "; yes "stop: none left" count 0
no "stop: flag gone" [ -e "$G/COMMS_ACTIVE" ]; yes "stop: OFFLINE" says_offline

# --- Crash: the session is gone and no SessionEnd hook ran ---
# shellcheck disable=SC2046
kill $(watchers) 2>/dev/null
end_hook "$A"; on; sleeper; X=$P      # A was still open until here
export PHOENIX_COMMS_WATCH_SECONDS=1
start_hook "$X"; sleep 2; yes "session open: watcher leaves it alone" count 1
kill -9 "$X"
i=0; while ! count 0 && [ $i -lt 60 ]; do sleep 0.1; i=$((i + 1)); done
yes "session killed: heartbeat stops" count 0; yes "session killed: OFFLINE" says_offline
sleep 1.5; yes "session killed: watcher ends too" [ -z "$(watchers)" ]

# --- PID file that is old or wrong ---
sleeper; OTHER=$P
for bad in "$OTHER" 0 1 -1 "" abc 99999999999999; do
  echo "$bad" > "$PIDF"; on
  cmd stop; has "stop with PID file [$bad]" "No heartbeat running"; yes "stop with PID file [$bad]: other program untouched" alive "$OTHER"
  echo "$bad" > "$PIDF"; on
  start_hook "$A"; has "start with PID file [$bad]" "Heartbeat started"; yes "start with PID file [$bad]" count 1
  cmd stop
done
tail -f "$HB" > /dev/null & LOOKALIKE=$!; disown; MINE="$MINE $LOOKALIKE"
echo "$LOOKALIKE" > "$PIDF"; cmd stop; yes "a program that only reads heartbeat.sh is untouched" alive "$LOOKALIKE"

# --- Heartbeats the PID file does not know, and one that belongs to Codex ---
for i in 1 2 3; do PHOENIX_COMMS_INTERVAL=600 PHOENIX_COMMS_TASK=x bash "$HB" & CODEX=$!; disown; done
sleep 0.3; echo "$CODEX" > "$C/.comms_heartbeat_codex.pid"
rm -f "$PIDF"; on
start_hook "$A"; has "lost PID file: found again" "already running"; yes "lost PID file: none added" count 3
cmd stop; yes "stop reaches all of ours" count 1; yes "stop leaves the Codex one" alive "$CODEX"
rm "$C/.comms_heartbeat_codex.pid"; cmd stop; yes "cleared" count 0

# --- stop always switches comms off ---
rm -f "$PIDF"; on; echo 't | echo | ALIVE | old' > "$G/HEARTBEAT.echo"
cmd stop; has "stop without heartbeat" "No heartbeat running"; no "stop without heartbeat: flag gone" [ -e "$G/COMMS_ACTIVE" ]
yes "stop corrects an old ALIVE" says_offline
echo 'trap "" TERM; while :; do sleep 600; done' > "$HB"
cmd start; yes "stubborn one runs" count 1; cmd stop; has "stubborn one" "Heartbeat stopped"; yes "stubborn one is stopped" count 0

# --- stop while start is still working ---
good_heartbeat; rm -f "$G/COMMS_ACTIVE"
printf 'x\n' | PHOENIX_COMMS_SESSION_PID=$A bash "$S" start > "$TMP/race" 2>&1 & RACE=$!
i=0; while count 0 && [ $i -lt 50 ]; do sleep 0.05; i=$((i + 1)); done
cmd stop; wait "$RACE"
no "stop during start: flag gone" [ -e "$G/COMMS_ACTIVE" ]; yes "stop during start: none left" count 0

# --- the flag cannot be written (a folder is in the way) ---
mkdir "$G/COMMS_ACTIVE"; cmd start
has "flag not written: said" "could NOT be set"; hasnt "flag not written" "COMMS_ACTIVE flag set"
yes "flag not written: exit 1" [ "$RC" = 1 ]; yes "flag not written: heartbeat stopped again" count 0
rmdir "$G/COMMS_ACTIVE"

# --- the phoenix-comms folder is gone, but its heartbeat still runs ---
cmd start; mv "$C" "$TMP/moved"; cmd stop
has "folder gone" "Heartbeat stopped (was PID: "; yes "folder gone: none left" count 0
cmd stop; has "folder gone, nothing running" "No heartbeat running"
mv "$TMP/moved" "$C"

# --- The folder is moved, or cannot be written, while the heartbeat runs ---
gone() { i=0; while ! count 0 && [ $i -lt 100 ]; do sleep 0.1; i=$((i + 1)); done; }
end_hook "$A"
# shellcheck disable=SC2046
kill $(watchers) 2>/dev/null
good_heartbeat; on; sleeper; X=$P; start_hook "$X"; mv "$C" "$TMP/moved"
sleep 2.5; yes "folder moved: runs on while the session is open" count 1
kill -9 "$X"; gone; yes "folder moved, session killed: heartbeat stops" count 0
sleep 1.5; yes "folder moved: watcher ends too" [ -z "$(watchers)" ]
mv "$TMP/moved" "$C"

lock_disk() { chmod a-w "$C" "$C/.comms_sessions_echo" "$G" "$G/HEARTBEAT.echo" "$PIDF"; }
free_disk() { chmod u+w "$C" "$C/.comms_sessions_echo" "$G" "$G/HEARTBEAT.echo" "$PIDF" 2>/dev/null; }
if [ "$(id -u)" != 0 ]; then
  on; sleeper; X=$P; start_hook "$X"; lock_disk
  sleep 2.5; yes "read-only: runs on while the session is open" count 1
  kill -9 "$X"; gone; yes "read-only, session killed: heartbeat stops" count 0; free_disk
  sleep 1.5
  on; sleeper; X=$P; start_hook "$X"; lock_disk; end_hook "$X"; yes "read-only, session closed: heartbeat stops" count 0; free_disk
  kill -9 "$X"      # the session ends right after its hook
  on; start_hook "$A"; lock_disk; cmd stop
  yes "read-only: stop still stops it" count 0; has "read-only: stop says so" "Heartbeat stopped (was PID: "
  has "read-only: failure is reported" "flag could NOT be removed"; hasnt "read-only" "flag removed"
  has "read-only: old ALIVE is reported" "could NOT be changed to OFFLINE"; hasnt "read-only" "says OFFLINE"
  hasnt "read-only" "Permission denied"; yes "read-only: exit 1" [ "$RC" = 1 ]
  start_hook "$A"; has "read-only: start says so" "cannot write in the phoenix-comms folder"; yes "read-only: nothing started" count 0
  free_disk; cmd stop; yes "writable again: stop works" [ "$RC" = 0 ]
  # A session record that cannot be written (as with a full disk).
  end_hook "$A"; chmod a-w "$C/.comms_sessions_echo"; on; sleeper; X=$P; start_hook "$X"
  yes "no record: started, with watcher" [ -n "$(watchers)" ]; sleep 2.5; yes "no record: runs on while open" count 1
  kill -9 "$X"; gone; yes "no record, session killed: heartbeat stops" count 0
  chmod u+w "$C/.comms_sessions_echo"; sleep 1.5
fi
# The record of a SECOND session cannot be written: it still counts.
if [ "$(id -u)" != 0 ]; then
  R="$C/.comms_sessions_echo"
  # The first session closes with its hook, then the second one is killed.
  on; sleeper; X=$P; sleeper; Y=$P; start_hook "$X"; chmod a-w "$R"; start_hook "$Y"
  has "second has no record" "already running"; no "second has no record: really none" [ -e "$R/$Y" ]
  start_hook "$Y"; yes "second has no record: one more watcher, not two" [ "$(watchers | wc -l | tr -d ' ')" = 2 ]
  chmod u+w "$R"; end_hook "$X"; kill -9 "$X"
  yes "second has no record, first closed: runs on" count 1; sleep 2.5; yes "second has no record, first closed: still runs" count 1
  kill -9 "$Y"; gone; yes "second has no record, both gone: stops" count 0; sleep 1.5; yes "second has no record: watchers end" [ -z "$(watchers)" ]
  # The first session crashes, then the second one closes with its hook.
  on; sleeper; X=$P; sleeper; Y=$P; start_hook "$X"; chmod a-w "$R"; start_hook "$Y"; chmod u+w "$R"
  kill -9 "$X"; sleep 2.5; yes "second has no record, first crashed: runs on" count 1
  end_hook "$Y"; yes "second has no record, closed last: stops" count 0; kill -9 "$Y"; sleep 1.5
fi
# Another process holds the lock: stop must not go ahead.
on; start_hook "$A"
printf 'sleep 600\n' > "$TMP/echo-heartbeat.sh"; bash "$TMP/echo-heartbeat.sh" & P=$!; disown; MINE="$MINE $P $(sleep 0.2; pgrep -P $P)"
ln -s "$P" "$C/.comms_lock_echo"; cmd stop; has "lock is held" "Heartbeat NOT stopped"; yes "lock is held: exit 1" [ "$RC" = 1 ]
rm "$C/.comms_lock_echo"; cmd stop; yes "lock is free: stopped" count 0

# --- The computer changes time zone ---
end_hook "$A"; R="$C/.comms_sessions_echo"; on
TZ=America/Los_Angeles start_hook "$A"; TZ=America/Los_Angeles start_hook "$B"
TZ=Asia/Tokyo end_hook "$B"; yes "other time zone: open session still counts" count 1; yes "other time zone: record kept" [ -s "$R/$A" ]
TZ=Asia/Tokyo end_hook "$A"; yes "other time zone: stops when closed" count 0
# A record from an earlier version is in local time, without "UTC".
sleeper; X=$P; start_hook "$B"
TZ=America/Los_Angeles LC_ALL=C ps -o lstart= -p "$A" > "$R/$A"; TZ=America/Los_Angeles LC_ALL=C ps -o lstart= -p "$X" > "$R/$X"
end_hook "$B"; yes "old record: open session still counts" count 1
kill -9 "$X"; end_hook "$A"; yes "old record: closed ones do not count" count 0; no "old record: cleared" [ -e "$R/$X" ]
on; start_hook "$B"; echo "UTC Thu Jan  1 00:00:00 1970" > "$R/$A"
end_hook "$B"; yes "number used again by another program does not count" count 0
cmd stop

# --- start reports what happened ---
echo 'exit 1' > "$HB"; on
start_hook "$A"; has "dies at once" "stopped straight away"; hasnt "dies at once" "Heartbeat started"
no "dies at once: no PID file" [ -e "$PIDF" ]
rm "$G/COMMS_ACTIVE"; cmd start; yes "failed start: exit 1" [ "$RC" = 1 ]; no "failed start: comms stay off" [ -e "$G/COMMS_ACTIVE" ]
rm "$HB"; on; start_hook "$A"; has "no heartbeat.sh" "is missing from the gateway folder"
good_heartbeat; rm "$G/COMMS_ACTIVE"
cmd start; has "start" "COMMS_ACTIVE flag set"; yes "start: flag" [ -f "$G/COMMS_ACTIVE" ]
yes "start: task is one field" grep -q '| made-up   task' "$G/HEARTBEAT.echo"
cmd status; has "status" "Comms: ON"; has "status" "Echo heartbeat PID: $(running)"; cmd stop

# --- ps does not work, so stop could not find the heartbeat ---
mkdir "$TMP/bin"
printf '#!/bin/sh\n[ -e "%s/ps-broken" ] && exit 1\nexec /bin/ps "$@"\n' "$TMP" > "$TMP/bin/ps"; chmod +x "$TMP/bin/ps"
: > "$TMP/ps-broken"; rm -f "$G/COMMS_ACTIVE"
PATH="$TMP/bin:$PATH" cmd start; yes "no ps: nothing left running" count 0; yes "no ps: exit 1" [ "$RC" = 1 ]
has "no ps: says why" "ps does not work"; no "no ps: comms stay off" [ -e "$G/COMMS_ACTIVE" ]; no "no ps: no PID file" [ -e "$PIDF" ]
on; PATH="$TMP/bin:$PATH" start_hook "$A"; yes "no ps, session start: nothing left running" count 0; has "no ps, session start: says why" "ps does not work"
# ps stops working just after the launch: the stand-in itself breaks it.
rm "$TMP/ps-broken" "$G/COMMS_ACTIVE"; sed "s|^while|: > \"$TMP/ps-broken\"; while|" "$HB" > "$TMP/hb"; cat "$TMP/hb" > "$HB"
sleeper; echo 733 > "$C/.comms_interval"
PATH="$TMP/bin:$PATH" cmd start; yes "ps fails after the launch: nothing left running" count 0; yes "ps fails after the launch: exit 1" [ "$RC" = 1 ]
has "ps fails after the launch: says so" "ended again"; hasnt "ps fails after the launch" "Killed"; no "ps fails after the launch: no PID file" [ -e "$PIDF" ]
yes "ps fails after the launch: OFFLINE" says_offline; yes "ps fails after the launch: other program untouched" alive "$P"
no "ps fails after the launch: no sleep left behind" pgrep -f '^sleep 733$'
# The same, with a heartbeat that ignores the request to end.
rm "$TMP/ps-broken"; echo "trap '' TERM; : > \"$TMP/ps-broken\"; echo 't | echo | ALIVE | x' > \"$G/HEARTBEAT.echo\"; while :; do sleep 600; done" > "$HB"
PATH="$TMP/bin:$PATH" cmd start; yes "stubborn, no ps: nothing left running" count 0; hasnt "stubborn, no ps" "Killed"; yes "stubborn, no ps: OFFLINE" says_offline
rm "$TMP/ps-broken" "$C/.comms_interval"; good_heartbeat; on; start_hook "$A"; yes "ps works again: starts" count 1
# ps stops working while a heartbeat runs: say so, and change nothing.
: > "$TMP/ps-broken"; saved=$(cat "$PIDF"); records=$(ls "$C/.comms_sessions_echo")
PATH="$TMP/bin:$PATH" cmd start; yes "running, no ps: no second one" count 1; yes "running, no ps: PID file kept" [ "$(cat "$PIDF")" = "$saved" ]
PATH="$TMP/bin:$PATH" cmd status; has "running, no ps: status" "unknown"
PATH="$TMP/bin:$PATH" end_hook 99999999; yes "running, no ps: session records kept" [ "$(ls "$C/.comms_sessions_echo")" = "$records" ]
PATH="$TMP/bin:$PATH" cmd stop; has "running, no ps: stop says so" "Heartbeat NOT stopped: ps"; yes "running, no ps: stop exit 1" [ "$RC" = 1 ]
no "running, no ps: no false OFFLINE" says_offline; yes "running, no ps: PID file still kept" [ "$(cat "$PIDF")" = "$saved" ]
rm "$TMP/ps-broken"; cmd stop; yes "ps works again: stopped" count 0

# --- Interval ---
for v in "" abc 5m 0 000 14 901 -30 +20 "30; id" 99999999 0000900; do
  printf '%s\n' "$v" > "$C/.comms_interval"; on
  start_hook "$A"; has "interval [$v]: said" "Using 900"; yes "interval [$v]: 900 used" [ "$(cat "$G/interval-used")" = 900 ]; cmd stop
done
for v in 15 060 900 " 60" 60$'\r'; do
  echo "$v" > "$C/.comms_interval"; on
  start_hook "$A"; hasnt "interval [$v]" "Using 900"; yes "interval [$v]: used" [ "$(cat "$G/interval-used")" = $((10#$(printf %s "$v" | tr -cd 0-9))) ]; cmd stop
done
rm "$C/.comms_interval"

# --- Old locks ---
sleeper
for owner in "$P" 99999 junk; do
  ln -s "$owner" "$C/.comms_lock_echo"; on
  start_hook "$A"; has "old lock [$owner]" "Heartbeat started"; cmd stop
done
no "no lock left behind" [ -L "$C/.comms_lock_echo" ]

# --- Text shown at session start ---
on
printf '%s\n' '2026-01-01 | Codex | Session-End | SECRET one' '2026-01-02 | Codex | PHASE_2 | SECRET two' '2026-01-03 | DEPLOY-1 | SECRET three | Codex' > "$G/LEDGER.md"
{ printf 't | codex | ALIVE | \033[31m'; head -c 10000000 /dev/zero | tr '\0' x; } > "$G/HEARTBEAT.codex"
start_hook "$A"
hasnt "no detail text" "SECRET"; hasnt "no mixed-case action" "Session-End"
has "action with a digit" "- PHASE_2 "; has "action with a hyphen" "- DEPLOY-1 "
yes "10 MB Codex heartbeat: short output" [ ${#OUT} -lt 1500 ]
no "no control characters" grep -q "$(printf '\033')" <<< "$OUT"
{ head -c 100000000 /dev/zero | tr '\0' x; echo; echo '2026-01-04 | Codex | LAST | z'; } >> "$G/LEDGER.md"
t=$(date +%s); start_hook "$A"; t=$(($(date +%s) - t)); has "100 MB line in the LEDGER" "- LAST "; yes "100 MB line: quick" [ "$t" -le 2 ]
cmd stop
busy() { awk -v n="$1" 'BEGIN { for (i = 0; i < n; i++) print "2026-01-05 09:00 | EDIT | some made-up detail text | Echo Pro" }'; }
{ echo '2026-01-04 | Codex | OLDER | z'; busy 20000; } > "$G/LEDGER.md"
on; t=$(date +%s); start_hook "$A"; t=$(($(date +%s) - t)); has "1 MB of Echo lines after the Codex one" "- OLDER "; yes "1 MB of Echo lines: quick" [ "$t" -le 3 ]
{ echo '2026-01-04 | Codex | OLDER | z'; busy 100000; } > "$G/LEDGER.md"
start_hook "$A"; has "over 5 MB of Echo lines: says how far it looked" "(none in the last 5 MB of the LEDGER)"
cmd stop
head -c 100 "$G/LEDGER.md" > "$TMP/short"; cat "$TMP/short" > "$G/LEDGER.md"
OUT=$(bash "$ROOT/skills/team-awareness/scripts/team-snapshot.sh"); has "full snapshot still works" "─── Echo ───"; has "full snapshot still works" "─── Codex ───"

yes "nothing left running" count 0
echo "passed: $pass, failed: $fail"
[ "$fail" = 0 ]
