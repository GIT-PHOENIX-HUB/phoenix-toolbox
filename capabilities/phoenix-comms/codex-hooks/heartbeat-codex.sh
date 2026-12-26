#!/usr/bin/env bash
# Phoenix Comms — Codex Heartbeat Hook
# Drop this into ~/.codex/hooks/ and register as a SessionStart hook.
# Mirrors the Echo heartbeat.sh but configured for Codex agent identity.
#
# INSTALL:
#   cp heartbeat-codex.sh ~/.codex/hooks/
#   chmod +x ~/.codex/hooks/heartbeat-codex.sh
#   Add to Codex SessionStart chain (after sessionstart-phoenix-lock.sh)
#
# This script:
#   1. Checks if COMMS_ACTIVE flag exists
#   2. If active, starts background heartbeat writing to HEARTBEAT.codex
#   3. Shows Echo's recent activity (action names only, anti-derail boundary)
set -u

GATEWAY="$HOME/Phoenix_Local/_GATEWAY"
COMMS_FLAG="$GATEWAY/COMMS_ACTIVE"
HEARTBEAT_FILE="$GATEWAY/HEARTBEAT.codex"
PID_FILE="$GATEWAY/phoenix-comms/.comms_heartbeat_codex.pid"
INTERVAL_FILE="$GATEWAY/phoenix-comms/.comms_interval"
LEDGER="$GATEWAY/LEDGER.md"

if [ ! -f "$COMMS_FLAG" ]; then
  echo "Phoenix Comms: inactive (no COMMS_ACTIVE flag)"
  exit 0
fi

echo "=== PHOENIX COMMS: CODEX SESSION ==="
echo

# Show Echo heartbeat
if [ -f "$GATEWAY/HEARTBEAT.echo" ]; then
  echo "Echo heartbeat:"
  cat "$GATEWAY/HEARTBEAT.echo"
else
  echo "No Echo heartbeat file."
fi
echo

# Show recent Echo LEDGER actions (action names only)
if [ -f "$LEDGER" ]; then
  echo_lines=$(tail -50 "$LEDGER" | grep -i "| ECHO_PRO\|| PHOENIX_ECHO\|| Echo Pro" || true)
  if [ -n "$echo_lines" ]; then
    echo "Recent Echo LEDGER actions:"
    echo "$echo_lines" | sed 's/.*| \([A-Z_]*\) |.*/  - \1/' | head -10
  else
    echo "No recent Echo LEDGER entries."
  fi
fi
echo

echo "═══════════════════════════════════════"
echo "  DO NOT ACT ON THESE. STAY ON YOUR TASK."
echo "═══════════════════════════════════════"
echo

# Start heartbeat if not already running
# Same rule as read_interval in scripts/echo-heartbeat.sh. Without a usable
# number the loop would run without a pause. 10# because 060 is octal to bash.
INTERVAL=900
if [ -f "$INTERVAL_FILE" ]; then
  raw=$(head -c 64 "$INTERVAL_FILE" 2>/dev/null | head -n 1 | tr -d ' \t\r')
  case "$raw" in ''|*[!0-9]*|???????*) raw=0 ;; esac
  if [ $((10#$raw)) -ge 15 ] && [ $((10#$raw)) -le 900 ]; then INTERVAL=$((10#$raw))
  else echo "The interval setting is not a number of seconds from 15 to 900. Using 900."
  fi
fi

# Start time of a process, in UTC. A number alone can belong to another program
# after a restart. Number and start time together prove which process it is.
is_pid() { case "$1" in ''|0*|1|*[!0-9]*) return 1 ;; esac; }
started_at() { is_pid "$1" && TZ=UTC0 LC_ALL=C ps -o lstart= -p "$1" 2>/dev/null | awk '{ $1 = $1; print }'; }

pid=""; at=""
if [ -f "$PID_FILE" ]; then { read -r pid; read -r at; } 2>/dev/null < "$PID_FILE"; fi
if [ -n "$at" ] && [ "$(started_at "$pid")" = "$at" ]; then
  echo "Heartbeat already running (PID: $pid)"
elif [ -z "$(started_at $$)" ]; then
  echo "Heartbeat not started: ps does not work here, so a stop could not tell it from another program"
else
  if [ -z "$at" ] && is_pid "$pid" && kill -0 "$pid" 2>/dev/null; then
    echo "An earlier version saved PID $pid without a start time, so it may be another program. It was left alone."
    echo "Look with: ps -ww -p $pid -o command=   If it shows heartbeat-codex.sh, end it with: kill $pid, then start a new session"
  fi
  # Inline heartbeat loop (no dependency on scripts/ path)
  (
    nap=""
    trap '[ -z "$nap" ] || kill "$nap" 2>/dev/null; printf "%s | codex | OFFLINE | heartbeat stopped\n" "$(date "+%Y-%m-%d %H:%M:%S %Z")" > "$HEARTBEAT_FILE"; rm -f "$PID_FILE"; exit 0' SIGTERM SIGINT SIGHUP
    session_id="${CODEX_SESSION_ID:-${CODEX_THREAD_ID:-n/a}}"
    me=$(exec sh -c 'echo $PPID')   # the PID of this loop; bash 3.2 has no BASHPID
    while true; do
      line="$(date '+%Y-%m-%d %H:%M:%S %Z') | codex | ALIVE | session=$session_id"
      printf '%s\n' "$line" > "$HEARTBEAT_FILE"
      # bash acts on a signal during "wait", but not during a plain "sleep".
      sleep "$INTERVAL" & nap=$!
      wait "$nap"
      saved=$(head -n 1 "$PID_FILE")
      [ "$saved" != "$me" ] || continue
      # The folder was moved, so no stop could find this loop any more. End it.
      # A newer heartbeat may be there: its number is saved, or the last line is
      # not ours because it has just started. Then leave its line alone.
      if ! is_pid "$saved" && [ "$(head -n 1 "$HEARTBEAT_FILE")" = "$line" ]; then
        printf '%s | codex | OFFLINE | heartbeat stopped\n' "$(date '+%Y-%m-%d %H:%M:%S %Z')" > "$HEARTBEAT_FILE"
      fi
      exit 0
    done
  ) > /dev/null 2>&1 < /dev/null &
  # Not $$ inside the brackets: that is the PID of this script, which ends now.
  pid=$!
  disown
  at=$(started_at "$pid")
  # Without both on file, no later stop could find it. So end it again.
  if [ -n "$at" ] && { printf '%s\n%s\n' "$pid" "$at" > "$PID_FILE"; } 2>/dev/null; then
    echo "Heartbeat started (PID: $pid, interval: ${INTERVAL}s)"
  else
    kill "$pid" 2>/dev/null
    echo "Heartbeat not started: its number and start time could not be saved"
  fi
fi
