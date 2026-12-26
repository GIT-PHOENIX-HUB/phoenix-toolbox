#!/usr/bin/env bash
# Phoenix Comms — write one heartbeat line for an agent.
# Usage: write-heartbeat.sh <echo|codex>   (task summary on stdin)
# Works with macOS bash 3.2 and with Linux.
set -u

GATEWAY="$HOME/Phoenix_Local/_GATEWAY"
agent="${1:-}"

case "$agent" in
  echo|codex) ;;
  *) echo "Usage: write-heartbeat.sh <echo|codex> (task summary on stdin)" >&2; exit 2 ;;
esac

if [ ! -d "$GATEWAY" ]; then
  echo "Heartbeat not written: gateway folder not found (~/Phoenix_Local/_GATEWAY)" >&2
  exit 1
fi

# One line, and no "|" inside the task because "|" separates the fields.
task=$(LC_ALL=C tr '\n\r\t|' '    ' | LC_ALL=C tr -d '\000-\037\177' \
  | LC_ALL=C awk '{
      gsub(/  +/, " "); sub(/^ /, ""); sub(/ $/, "")
      # Cut long text without leaving half of a multi-byte character.
      if (length($0) > 160) { $0 = substr($0, 1, 160); sub(/[\300-\377][\200-\277]*$/, "") }
      print; exit
    }')
[ -n "$task" ] || task="no task given"

line="$(date '+%Y-%m-%d %H:%M:%S %Z') | $agent | ALIVE | $task"
if ! printf '%s\n' "$line" > "$GATEWAY/HEARTBEAT.$agent"; then
  echo "Heartbeat not written: cannot write HEARTBEAT.$agent" >&2
  exit 1
fi
echo "HEARTBEAT.$agent: $line"
