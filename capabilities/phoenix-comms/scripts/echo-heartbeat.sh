#!/usr/bin/env bash
# Phoenix Comms — start, stop and look after the Echo background heartbeat.
#
#   echo-heartbeat.sh session-start   SessionStart hook
#   echo-heartbeat.sh session-end     SessionEnd hook (hook JSON on stdin)
#   echo-heartbeat.sh start           /phoenix-comms:start (task on stdin)
#   echo-heartbeat.sh stop            /phoenix-comms:stop
#   echo-heartbeat.sh status          /phoenix-comms:status
#   echo-heartbeat.sh watch GATEWAY PID [MARK]   started by this script, not by hand
#
# Comms are off until "start" creates the COMMS_ACTIVE flag. Without the flag
# the SessionStart hook prints one line and starts nothing.
#
# The heartbeat itself is scripts/heartbeat.sh in the gateway folder, which is
# not part of this repo. A process is treated as the heartbeat, and stopped,
# only if its command line is a shell running exactly that file.
#
# Works with macOS bash 3.2 / BSD tools and with Linux / GNU tools.
# Test it with: bash tests/echo-heartbeat.test.sh
set -u

GATEWAY="${HOME:-}/Phoenix_Local/_GATEWAY"
COMMS="$GATEWAY/phoenix-comms"
FLAG="$GATEWAY/COMMS_ACTIVE"
HEARTBEAT="$COMMS/scripts/heartbeat.sh"
HEARTBEAT_FILE="$GATEWAY/HEARTBEAT.echo"
PID_FILE="$COMMS/.comms_heartbeat_echo.pid"
CODEX_PID_FILE="$COMMS/.comms_heartbeat_codex.pid"
SESSIONS="$COMMS/.comms_sessions_echo"      # one file per open Claude Code process
LOCK="$COMMS/.comms_lock_echo"              # a link whose target is the owner's PID
HERE="$(cd "$(dirname "$0")" && pwd)"
SELF="$HERE/${0##*/}"
WATCH_SECONDS="${PHOENIX_COMMS_WATCH_SECONDS:-60}"

is_pid() {
  case "$1" in ''|0*|1|*[!0-9]*|???????????*) return 1 ;; esac
  return 0
}

read_pid() { head -c 64 "$1" 2>/dev/null | head -n 1 | tr -d ' \t\r'; }

# Print "PID PPID" of each process that is a shell running exactly "$1".
running_script() {
  ps -A -ww -o pid=,ppid=,command= 2>/dev/null | WANT="$1" LC_ALL=C awk '
    {
      pid = $1; ppid = $2; line = $0
      sub(/^[ \t]*[0-9]+[ \t]+[0-9]+[ \t]+/, "", line)
      space = index(line, " "); if (!space) next
      shell = substr(line, 1, space - 1); sub(/^.*\//, "", shell); sub(/^-/, "", shell)
      if (shell !~ /^(ba|z|da)?sh$/) next
      line = substr(line, space + 1)
      if (line == ENVIRON["WANT"] || index(line, ENVIRON["WANT"] " ") == 1) print pid, ppid
    }'
}

# PIDs of every Echo heartbeat, also ones the PID file does not know about.
heartbeats() {
  local codex pid ppid
  codex=$(read_pid "$CODEX_PID_FILE")
  running_script "$HEARTBEAT" | while read -r pid ppid; do
    if [ "$pid" != "$codex" ] && [ "$ppid" != "$codex" ]; then echo "$pid"; fi
  done
}

# --- Lock: one start or stop at a time ---

lock_is_old() {
  is_pid "$1" || return 0
  kill -0 "$1" 2>/dev/null || return 0
  case "$(ps -ww -o command= -p "$1" 2>/dev/null)" in *"${SELF##*/}"*) return 1 ;; esac
  return 0
}

unlock() { if [ "$(readlink "$LOCK" 2>/dev/null)" = "$$" ]; then rm -f "$LOCK"; fi; }

# lock TENTHS: wait up to about that many tenths of a second.
# Returns 1 if another process holds the lock, and 2 if no lock can be made at
# all: the folder is gone or cannot be written, or the disk is full. Nothing can
# be started then, but a heartbeat that runs can and must still be stopped.
lock() {
  local left="$1" owner absent=0
  trap unlock EXIT
  while ! ln -sn "$$" "$LOCK" 2>/dev/null; do
    owner=$(readlink "$LOCK" 2>/dev/null)
    if [ -n "$owner" ]; then absent=0; else absent=$((absent + 1)); fi
    [ "$absent" -lt 4 ] || return 2
    if [ -n "$owner" ] && lock_is_old "$owner"; then
      # Only one process may clear an old lock, and it looks again first.
      if mkdir "$LOCK.clear" 2>/dev/null; then
        if [ "$(readlink "$LOCK" 2>/dev/null)" = "$owner" ]; then rm -f "$LOCK"; fi
        rmdir "$LOCK.clear"
      elif [ ! -w "$COMMS" ]; then
        return 2
      else
        find "$LOCK.clear" -maxdepth 0 -mmin +1 -exec rmdir {} \; 2>/dev/null
      fi
    fi
    left=$((left - 1))
    if [ "$left" -le 0 ]; then
      if [ -n "$owner" ] && ! lock_is_old "$owner"; then return 1; else return 2; fi
    fi
    sleep 0.1
  done
  return 0
}

# --- Which Claude Code processes are open ---

# Start time of a process, or nothing if it is gone. In UTC, so that it stays
# the same when the computer changes time zone.
started_at() {
  local at
  at=$(TZ=UTC0 LC_ALL=C ps -o lstart= -p "$1" 2>/dev/null)
  [ -z "$at" ] || echo "UTC $at"
}

# Without ps no heartbeat can be found, which must not look like "none running".
ps_works() { [ -n "$(started_at $$)" ]; }

# The Claude Code process is the nearest parent that is not a shell.
session_pid() {
  local pid="${PHOENIX_COMMS_SESSION_PID:-}" name i=0
  if [ -n "$pid" ]; then echo "$pid"; return; fi
  pid=$PPID
  while is_pid "$pid" && [ $i -lt 10 ]; do
    name=$(ps -o comm= -p "$pid" 2>/dev/null); name=${name##*/}
    case "${name#-}" in
      sh|bash|zsh|dash|fish|env|nohup) pid=$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ') ;;
      '') return ;;
      *) echo "$pid"; return ;;
    esac
    i=$((i + 1))
  done
}

# Names a session, with its start time, in one word. Nothing if it is gone.
session_mark() {
  local at
  at=$(started_at "$1" | tr -s ' \n' '__')
  [ -z "$at" ] || echo "no-record:$1:$at"
}

# Records this session. Sets SESSION to its PID, or to nothing if not found.
# If the record cannot be written, sets MARK: a watcher then carries it instead.
add_session() {
  MARK=""
  SESSION=$(session_pid)
  is_pid "$SESSION" || { SESSION=""; return; }
  { mkdir -p "$SESSIONS" && started_at "$SESSION" > "$SESSIONS/$SESSION"; } 2>/dev/null || MARK=$(session_mark "$SESSION")
}

# sessions_open [PID]: true if a session, other than PID, that has a record or
# a watcher with its mark is still open. Clears the records of closed ones.
sessions_open() {
  local file now saved mark pid found=1
  ps_works || return 0
  for file in "$SESSIONS"/*; do
    [ -f "$file" ] || continue
    [ "${file##*/}" != "${1:-}" ] || continue
    now=$(started_at "${file##*/}")
    saved=$(cat "$file" 2>/dev/null)
    # A record without "UTC" is from an earlier version, in local time, or was
    # cut off by a full disk. Its time proves nothing, so a live process counts.
    case "$saved" in "UTC "*) ;; *) saved=$now ;; esac
    if [ -n "$now" ] && [ "$now" = "$saved" ]; then found=0; else rm -f "$file" 2>/dev/null; fi
  done
  # No here-string: that needs a temporary file, and the disk may be full.
  for pid in $(running_script "$SELF watch $GATEWAY" | cut -d ' ' -f 1); do
    mark=$(ps -ww -o command= -p "$pid" 2>/dev/null); mark=${mark##* }
    case "$mark" in "no-record:${1:-}:"*) continue ;; no-record:*) ;; *) continue ;; esac
    pid=${mark#no-record:}
    [ "$mark" != "$(session_mark "${pid%%:*}")" ] || found=0
  done
  return $found
}

# Sets INTERVAL: seconds from 15 to 900, as /phoenix-comms:config writes it.
read_interval() {
  local raw
  INTERVAL=900
  [ -f "$COMMS/.comms_interval" ] || return 0
  raw=$(read_pid "$COMMS/.comms_interval")
  case "$raw" in
    ''|*[!0-9]*|???????*) ;;
    *) if [ $((10#$raw)) -ge 15 ] && [ $((10#$raw)) -le 900 ]; then INTERVAL=$((10#$raw)); return 0; fi ;;
  esac
  echo "The interval setting is not a number of seconds from 15 to 900. Using 900. Set it with /phoenix-comms:config"
}

# --- Start and stop. Call these only while holding the lock ---

# Watches for sessions that end without a SessionEnd hook, such as a crash.
# One is enough, but a session without a record needs its own.
start_watch() {
  [ -z "$(running_script "$SELF watch $GATEWAY${MARK:+ $SESSION $MARK}")" ] || return 0
  nohup bash "$SELF" watch "$GATEWAY" "$SESSION" ${MARK:+"$MARK"} > /dev/null 2>&1 < /dev/null &
}

# start_heartbeat TASK. Sets STARTED to 1 if it started a new one.
start_heartbeat() {
  local pid i=0
  STARTED=0
  if ! ps_works; then
    echo "Heartbeat not started: ps does not work here, so a stop could not find it"
    return 1
  fi
  add_session
  read_interval
  pid=$(heartbeats | head -n 1)
  if [ -n "$pid" ]; then
    # Keep a PID that is right. Repair one that is missing or wrong.
    heartbeats | grep -qx "$(read_pid "$PID_FILE")" || echo "$pid" > "$PID_FILE"
    echo "Heartbeat already running (PID: $(read_pid "$PID_FILE"))"
  elif [ ! -f "$HEARTBEAT" ]; then
    echo "Heartbeat not started: phoenix-comms/scripts/heartbeat.sh is missing from the gateway folder"
    return 1
  else
    PHOENIX_COMMS_AGENT=echo PHOENIX_COMMS_INTERVAL=$INTERVAL PHOENIX_COMMS_TASK="$1" \
      nohup bash "$HEARTBEAT" > /dev/null 2>&1 < /dev/null &
    pid=$!
    echo "$pid" > "$PID_FILE"
    # Give it a second to fail before saying that it runs.
    while [ $i -lt 10 ] && kill -0 "$pid" 2>/dev/null; do sleep 0.1; i=$((i + 1)); done
    if ! heartbeats | grep -qx "$pid"; then
      if kill -0 "$pid" 2>/dev/null; then
        end_own "$pid"
        echo "Heartbeat not started: it could not be found with ps, so it was ended again"
      else
        echo "Heartbeat not started: heartbeat.sh stopped straight away"
      fi
      if [ "$(read_pid "$PID_FILE")" = "$pid" ]; then rm -f "$PID_FILE"; fi
      return 1
    fi
    STARTED=1
    echo "Heartbeat started (PID: $pid, interval: ${INTERVAL}s)"
  fi
  [ -z "$SESSION" ] || start_watch
  return 0
}

# end_own PID: ends a heartbeat that this script has just started, without ps.
end_own() {
  local i=0
  disown "$1" 2>/dev/null      # or bash reports "Killed"
  # Ask first, and end its "sleep", so that it can tidy up. Then force.
  while [ $i -lt 20 ] && kill -0 "$1" 2>/dev/null; do
    if [ $i -lt 10 ]; then kill -TERM "$1" 2>/dev/null; else kill -KILL "$1" 2>/dev/null; fi
    pkill -TERM -P "$1" -x sleep 2>/dev/null
    sleep 0.1; i=$((i + 1))
  done
  make_offline
}

make_offline() {
  if [ -f "$HEARTBEAT_FILE" ] && ! says_offline; then
    { printf '%s | echo | OFFLINE | heartbeat stopped\n' "$(date '+%Y-%m-%d %H:%M:%S %Z')" > "$HEARTBEAT_FILE"; } 2>/dev/null
  fi
}

# stop_heartbeats TENTHS: ask, wait up to about that long, then force.
# Sets STOPPED to the PIDs. Fails if one is still there.
stop_heartbeats() {
  local left="$1" pids pid child
  STOPPED=""
  while pids=$(heartbeats) && [ -n "$pids" ]; do
    [ "$left" -gt -10 ] || return 1
    for pid in $pids; do
      case " $STOPPED " in *" $pid "*) ;; *) STOPPED="${STOPPED:+$STOPPED }$pid" ;; esac
      # bash acts on a signal only after its current "sleep" ends, so end that too.
      child=$(ps -A -o pid=,ppid=,comm= | awk -v p="$pid" '$2 == p && $3 ~ /(^|\/)sleep$/ { print $1 }')
      if [ "$left" -gt 0 ]; then kill -TERM "$pid" 2>/dev/null; else kill -KILL "$pid" 2>/dev/null; fi
      # shellcheck disable=SC2086
      [ -z "$child" ] || kill -TERM $child 2>/dev/null
    done
    left=$((left - 1))
    sleep 0.1
  done
  ps_works || return 1
  rm -f "$PID_FILE" 2>/dev/null
  # heartbeat.sh normally writes this itself. Make sure of it.
  make_offline
  return 0
}

says_offline() { head -c 4096 "$HEARTBEAT_FILE" 2>/dev/null | head -n 1 | grep -qi '^[^|]*|[^|]*| *OFFLINE *|'; }

case "${1:-}" in
  session-start)
    if [ ! -f "$FLAG" ]; then
      echo "Phoenix Comms: inactive (no COMMS_ACTIVE flag)"
      exit 0
    fi
    echo "=== PHOENIX COMMS: AUTO-START ==="
    echo
    bash "$HERE/../skills/team-awareness/scripts/team-snapshot.sh" codex
    echo
    echo "═══════════════════════════════════════"
    echo "  DO NOT ACT ON THESE. STAY ON YOUR TASK."
    echo "═══════════════════════════════════════"
    echo
    if [ ! -d "$COMMS" ]; then
      echo "Heartbeat not started: phoenix-comms/scripts/heartbeat.sh is missing from the gateway folder"
    else
      lock 50
      case $? in
        # It may have been switched off while waiting.
        0) if [ -f "$FLAG" ]; then start_heartbeat "session starting"; else echo "Phoenix Comms: switched off"; fi ;;
        1) echo "Heartbeat not checked: another session is still starting or stopping it" ;;
        *) echo "Heartbeat not checked: cannot write in the phoenix-comms folder" ;;
      esac
    fi
    exit 0
    ;;

  session-end)
    # /clear and /resume end a session, but Claude Code stays open.
    if head -c 65536 | grep -qE '"reason"[[:space:]]*:[[:space:]]*"(clear|resume)"'; then exit 0; fi
    [ -d "$SESSIONS" ] || exit 0
    pid=$(session_pid)
    if is_pid "$pid"; then rm -f "$SESSIONS/$pid" 2>/dev/null; fi
    # Claude Code allows only a short time here. If this is cut short, the
    # watcher stops the heartbeat about a minute later.
    lock 5
    [ $? != 1 ] || exit 0
    sessions_open "$pid" || stop_heartbeats 6
    exit 0
    ;;

  start)
    if [ ! -d "$COMMS" ]; then
      echo "Heartbeat not started: ~/Phoenix_Local/_GATEWAY/phoenix-comms not found"; exit 1
    fi
    task=""
    [ -t 0 ] || task=$(head -c 1000 | LC_ALL=C tr '\n\r\t|' '    ' | LC_ALL=C tr -d '\000-\037\177')
    lock 50
    case $? in
      0) ;;
      1) echo "Heartbeat not started: another session is still starting or stopping it"; exit 1 ;;
      *) echo "Heartbeat not started: cannot write in the phoenix-comms folder"; exit 1 ;;
    esac
    start_heartbeat "${task:-no task given}" || exit 1
    if ! { : >> "$FLAG"; } 2>/dev/null; then
      echo "COMMS_ACTIVE flag could NOT be set, so comms are not on"
      # Do not leave a heartbeat running that new sessions know nothing about.
      if [ "$STARTED" = 1 ] && stop_heartbeats 30; then echo "Heartbeat stopped again"; fi
      exit 1
    fi
    echo "COMMS_ACTIVE flag set"
    echo "Writing to: _GATEWAY/HEARTBEAT.echo"
    ;;

  stop)
    # The flag goes first, so that no new session starts the heartbeat again.
    # If that fails, still stop the heartbeat, and report the failure at the end.
    failed=0
    if [ -f "$FLAG" ]; then
      if rm -f "$FLAG" 2>/dev/null; then echo "COMMS_ACTIVE flag removed"; fi
    else
      echo "COMMS_ACTIVE flag was not set"
    fi
    lock 50
    if [ $? = 1 ]; then
      echo "Heartbeat NOT stopped: another session is still starting or stopping it. Try again."
      failed=1
    else
      # A "start" that held the lock until now has set the flag again.
      rm -f "$FLAG" 2>/dev/null
      if ! ps_works; then
        echo "Heartbeat NOT stopped: ps does not work here, so it cannot be found"; failed=1
      elif ! stop_heartbeats 30; then echo "Heartbeat could NOT be stopped (PID: $STOPPED)"; failed=1
      elif [ -n "$STOPPED" ]; then echo "Heartbeat stopped (was PID: $STOPPED)"
      else echo "No heartbeat running"
      fi
      if [ -f "$HEARTBEAT_FILE" ]; then
        if says_offline; then echo "HEARTBEAT.echo says OFFLINE"
        else echo "HEARTBEAT.echo could NOT be changed to OFFLINE"; failed=1
        fi
      fi
    fi
    if [ -f "$FLAG" ]; then
      echo "COMMS_ACTIVE flag could NOT be removed. Comms are still on: the next session starts the heartbeat again."
      failed=1
    fi
    exit $failed
    ;;

  status)
    if [ -f "$FLAG" ]; then echo "Comms: ON"; else echo "Comms: OFF"; fi
    read_interval
    echo "Interval: ${INTERVAL}s"
    pids=$(heartbeats | tr '\n' ' ')
    if ps_works; then echo "Echo heartbeat PID: ${pids:-not running}"
    else echo "Echo heartbeat PID: unknown, ps does not work here"
    fi
    ;;

  watch)
    [ "${2:-}" = "$GATEWAY" ] || exit 2
    # The session that started the watcher is also remembered here, in case its
    # record could not be written or the folder goes away.
    first="${3:-}"; first_at=$(started_at "$first")
    anyone_open() {
      if [ -n "$first_at" ] && [ "$(started_at "$first")" = "$first_at" ]; then return 0; fi
      sessions_open
    }
    while sleep "$WATCH_SECONDS"; do
      [ -n "$(heartbeats)" ] || exit 0
      if anyone_open; then continue; fi
      lock 50
      [ $? != 1 ] || continue
      anyone_open || stop_heartbeats 30
      unlock
    done
    ;;

  *)
    echo "Usage: echo-heartbeat.sh session-start|session-end|start|stop|status" >&2
    exit 2
    ;;
esac
