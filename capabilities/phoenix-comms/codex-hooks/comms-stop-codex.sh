#!/usr/bin/env bash
# Phoenix Comms — Codex Heartbeat Stop Hook
# Drop this into ~/.codex/hooks/ and register as a SessionStop hook.
# Kills the Codex heartbeat on session end.
#
# INSTALL:
#   cp comms-stop-codex.sh ~/.codex/hooks/
#   chmod +x ~/.codex/hooks/comms-stop-codex.sh
#   Add to Codex SessionStop chain (before sessionstop-dual-log.sh)
set -u

GATEWAY="$HOME/Phoenix_Local/_GATEWAY"
PID_FILE="$GATEWAY/phoenix-comms/.comms_heartbeat_codex.pid"
HEARTBEAT_FILE="$GATEWAY/HEARTBEAT.codex"

# Start time of a process, in UTC. A number alone can belong to another program
# after a restart. Number and start time together prove which process it is.
is_pid() { case "$1" in ''|0*|1|*[!0-9]*) return 1 ;; esac; }
started_at() { is_pid "$1" && TZ=UTC0 LC_ALL=C ps -o lstart= -p "$1" 2>/dev/null | awk '{ $1 = $1; print }'; }

if [ -f "$PID_FILE" ]; then
  pid=""; at=""; keep=0
  { read -r pid; read -r at; } 2>/dev/null < "$PID_FILE"
  now=$(started_at "$pid")
  if ! is_pid "$pid" || ! kill -0 "$pid" 2>/dev/null; then
    echo "Codex heartbeat PID file existed but process was dead"
  elif [ -n "$at" ] && [ "$now" = "$at" ]; then
    kill "$pid" 2>/dev/null
    sleep 1
    echo "Codex heartbeat stopped (was PID: $pid)"
  elif [ -n "$at" ] && [ -n "$now" ]; then
    echo "Codex heartbeat was already gone. PID $pid is now another program, not the heartbeat, and was left alone"
  else
    # Saved by an earlier version without a start time, or ps does not work here.
    keep=1
    echo "Codex heartbeat NOT stopped: cannot tell if PID $pid is the heartbeat or another program."
    echo "Look with: ps -ww -p $pid -o command=   If it shows heartbeat-codex.sh, end it with: kill $pid"
  fi
  [ "$keep" = 1 ] || rm -f "$PID_FILE"
fi

# Write offline status (overwrite, never delete)
printf '%s | codex | OFFLINE | session ended\n' \
  "$(date '+%Y-%m-%d %H:%M:%S %Z')" > "$HEARTBEAT_FILE"
