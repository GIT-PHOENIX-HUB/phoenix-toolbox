#!/usr/bin/env bash
# Phoenix Comms — read-only snapshot of both agents.
# Prints heartbeat state plus the last 5 LEDGER action names per agent.
# Works with macOS bash 3.2 / BSD tools and with Linux / GNU tools.
set -u

GATEWAY="$HOME/Phoenix_Local/_GATEWAY"
LEDGER="$GATEWAY/LEDGER.md"
NOW=$(date +%s)

interval=$(head -n 1 "$GATEWAY/phoenix-comms/.comms_interval" 2>/dev/null | tr -cd '0-9' | cut -c1-6)
[ -n "$interval" ] || interval=900
interval=$((10#$interval))
[ "$interval" -gt 0 ] || interval=900

# GNU form first: on Linux "stat -f" means something else and prints junk.
file_mtime() { stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null || echo 0; }

show_heartbeat() {
  local file="$GATEWAY/HEARTBEAT.$1" line status task age state
  if [ ! -s "$file" ]; then
    echo "Heartbeat: NO HEARTBEAT"
    return
  fi
  line=$(head -n 1 "$file" | LC_ALL=C tr -d '\000-\037\177')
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

# LEDGER lines are "TIME | ACTION | DETAIL | AGENT". Some older lines are
# "TIME | AGENT | ACTION | DETAIL", with or without an outer "|".
# The whole file is read, so a busy agent cannot push the other one out of view.
# Only the last 5 entries are kept in memory.
show_actions() {
  echo "Recent LEDGER actions:"
  if [ ! -f "$LEDGER" ]; then
    echo "  (no LEDGER file)"
    return
  fi
  LC_ALL=C tr -d '\000-\010\013-\037\177' < "$LEDGER" | LC_ALL=C awk -v who="$1" '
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
      if (!c) { print "  (none in the LEDGER)"; exit }
      for (i = (c > 5 ? c - 4 : 1); i <= c; i++) print found[i % 5]
    }'
}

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
