#!/usr/bin/env bash
# Phoenix Comms — read-only snapshot of both agents.
# Prints heartbeat state plus the last 5 LEDGER action names per agent.
# With "echo" or "codex" as argument: that agent only, from the end of the
# LEDGER only, so it stays quick. The SessionStart hook uses this.
# Works with macOS bash 3.2 / BSD tools and with Linux / GNU tools.
set -u

GATEWAY="$HOME/Phoenix_Local/_GATEWAY"
LEDGER="$GATEWAY/LEDGER.md"
NOW=$(date +%s)
ONE="${1:-}"
case "$ONE" in ''|echo|codex) ;; *) echo "Usage: team-snapshot.sh [echo|codex]" >&2; exit 2 ;; esac

# Seconds from 15 to 900, as /phoenix-comms:config writes it. Otherwise 900.
interval=$(head -c 64 "$GATEWAY/phoenix-comms/.comms_interval" 2>/dev/null | head -n 1 | tr -d ' \t\r')
case "$interval" in ''|*[!0-9]*|???????*) interval=900 ;; esac
interval=$((10#$interval))
if [ "$interval" -lt 15 ] || [ "$interval" -gt 900 ]; then interval=900; fi

# GNU form first: on Linux "stat -f" means something else and prints junk.
file_mtime() { stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null || echo 0; }

show_heartbeat() {
  local file="$GATEWAY/HEARTBEAT.$1" line status task age state
  if [ ! -s "$file" ]; then
    echo "Heartbeat: NO HEARTBEAT"
    return
  fi
  line=$(head -c 4096 "$file" | head -n 1 | LC_ALL=C tr -d '\000-\037\177')
  status=$(printf '%s\n' "$line" | awk -F' *[|] *' '{ print toupper($3) }')
  task=$(printf '%s\n' "$line" | LC_ALL=C awk -F' *[|] *' '{
    # Cut long text without leaving half of a multi-byte character.
    if (length($4) > 160) { $4 = substr($4, 1, 160); sub(/[\300-\377][\200-\277]*$/, "", $4) }
    print $4
  }')
  age=$((NOW - $(file_mtime "$file")))
  [ "$age" -ge 0 ] || age=0
  if [ "$status" = "OFFLINE" ]; then state=OFFLINE
  elif [ "$age" -lt $((interval * 2)) ]; then state=ALIVE
  else state=STALE
  fi
  echo "Heartbeat: $state (age: $((age / 60))m)"
  echo "Task: ${task:-unknown}"
}

# read_ledger BYTES: the end of the LEDGER, from the first whole line on.
# Without BYTES, or if the LEDGER is shorter: all of it.
read_ledger() {
  if [ -n "$1" ] && [ "$LEDGER_SIZE" -gt "$1" ]; then
    tail -c "$1" "$LEDGER" | LC_ALL=C sed 1d
  else
    cat "$LEDGER"
  fi
}

# LEDGER lines are "TIME | ACTION | DETAIL | AGENT". Some older lines are
# "TIME | AGENT | ACTION | DETAIL", with or without an outer "|".
# For both agents the whole file is read, so a busy agent cannot push the other one out of view.
# Only the last 5 entries are kept in memory.
# For one agent: the last 200 KB, and the last 5 MB if that has fewer than 5.
show_actions() {
  local found
  echo "Recent LEDGER actions:"
  if [ ! -f "$LEDGER" ]; then
    echo "  (no LEDGER file)"
    return
  fi
  LEDGER_SIZE=$(wc -c < "$LEDGER" | tr -d ' ')
  if [ -z "$ONE" ]; then
    found=$(last_actions "$1" "")
  else
    found=$(last_actions "$1" 200000)
    if [ "$LEDGER_SIZE" -gt 200000 ] && [ "$(printf '%s\n' "$found" | wc -l)" -lt 5 ]; then
      found=$(last_actions "$1" 5000000)
    fi
  fi
  if [ -n "$found" ]; then printf '%s\n' "$found"
  elif [ -n "$ONE" ] && [ "$LEDGER_SIZE" -gt 5000000 ]; then echo "  (none in the last 5 MB of the LEDGER)"
  else echo "  (none in the LEDGER)"
  fi
}

# last_actions AGENT BYTES
last_actions() {
  read_ledger "$2" | LC_ALL=C tr -d '\000-\010\013-\037\177' | LC_ALL=C awk -v who="$1" '
    function is_agent(s) { s = tolower(s); return s ~ ("^(phoenix[ _]+)?" who "([ _].*)?$") }
    {
      sub(/^[ \t]*[|][ \t]*/, ""); sub(/[ \t]*[|]?[ \t]*$/, "")
      n = split($0, f, /[ \t]*[|][ \t]*/)
      if (n < 3) next
      if (is_agent(f[2])) action = f[3]
      else if (is_agent(f[n])) action = f[2]
      else next
      if (action !~ /^[A-Z][A-Z0-9_-]*$/ || length(action) > 40) action = "(no action name)"
      found[++c % 5] = "  - " action " (" substr(f[1], 1, 20) ")"
    }
    END {
      for (i = (c > 5 ? c - 4 : 1); i <= c; i++) print found[i % 5]
    }'
}

if [ -n "$ONE" ]; then
  if [ "$ONE" = codex ]; then echo "Codex"; else echo "Echo"; fi
  show_heartbeat "$ONE"
  show_actions "$ONE"
  exit 0
fi

echo "══════════════════════════════════════════════════════"
echo "  PHOENIX TEAM AWARENESS"
echo "══════════════════════════════════════════════════════"
if [ ! -d "$GATEWAY" ]; then
  echo "Gateway folder not found (~/Phoenix_Local/_GATEWAY). Nothing to show."
  exit 0
fi
if [ -f "$GATEWAY/COMMS_ACTIVE" ]; then echo "Comms: ON"; else echo "Comms: OFF"; fi
for pair in "echo:Echo" "codex:Codex"; do
  echo
  echo "─── ${pair#*:} ───"
  show_heartbeat "${pair%%:*}"
  show_actions "${pair%%:*}"
done
echo
echo "══════════════════════════════════════════════════════"
echo "  AWARENESS ONLY. DO NOT ACT ON THIS. STAY ON YOUR TASK."
echo "══════════════════════════════════════════════════════"
