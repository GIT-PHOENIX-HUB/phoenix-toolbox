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
INTERVAL=$(head -n 1 "$INTERVAL_FILE" 2>/dev/null)
# Without a usable number the loop would run without a pause.
case "$INTERVAL" in ''|0*|*[!0-9]*) INTERVAL=900 ;; esac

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
    echo "Look with: ps -ww -p $pid -o command=   If it shows heartbeat-codex.sh, end it with: kill $pid"
  fi
  # Inline heartbeat loop (no dependency on scripts/ path)
  (
    nap=""
    trap '[ -z "$nap" ] || kill "$nap" 2>/dev/null; printf "%s | codex | OFFLINE | heartbeat stopped\n" "$(date "+%Y-%m-%d %H:%M:%S %Z")" > "$HEARTBEAT_FILE"; rm -f "$PID_FILE"; exit 0' SIGTERM SIGINT SIGHUP
    session_id="${CODEX_SESSION_ID:-${CODEX_THREAD_ID:-n/a}}"
    while true; do
      printf '%s | codex | ALIVE | session=%s\n' \
        "$(date '+%Y-%m-%d %H:%M:%S %Z')" \
        "$session_id" > "$HEARTBEAT_FILE"
      # bash acts on a signal during "wait", but not during a plain "sleep".
      sleep "$INTERVAL" & nap=$!
      wait "$nap"
      # The folder was moved, so no stop could find this loop any more.
      [ -f "$PID_FILE" ] || exit 0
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
