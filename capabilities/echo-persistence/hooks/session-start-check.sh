#!/usr/bin/env bash
# Echo Persistence Plugin — Session Start Gateway Check
# Verifies core Gateway files exist on startup and injects status context.
#
# This runs at every session start, so it must never fail and must stay short:
# no "set -e", every step has a fallback, and the script always exits 0.
# Works with macOS bash 3.2 / BSD tools and with Linux / GNU tools.
# Test it with: bash tests/session-start-check.test.sh

GATEWAY="${GATEWAY_PATH:-${HOME:-}/Phoenix_Local/_GATEWAY}"
ECHO_FILE="${GATEWAY}/ECHO.md"
LEDGER_FILE="${GATEWAY}/LEDGER.md"
HANDOFF_FILE="${GATEWAY}/000_HANDOFF.md"
PRO_BUFFER="${GATEWAY}/LEDGER_QUEUE/PRO_BUFFER.md"
TODO_FILE="${GATEWAY}/MASTER_TODO.md"

MAX_TASKS=10              # task lines shown, P0 first
MAX_TODO_BYTES=5000000    # read at most this much of MASTER_TODO.md

# awk helper: cut to max bytes without leaving half of a multi-byte character.
# shellcheck disable=SC2016
AWK_CLIP='function clip(s, max) {
    if (length(s) <= max) return s
    s = substr(s, 1, max)
    sub(/[\300-\377][\200-\277]*$/, "", s)
    return s "..."
}'

# Drop control characters, except tab and newline.
clean() { LC_ALL=C tr -d '\000-\010\013-\037\177'; }

# Print open P0 and P1 tasks, P0 first. A task starts at a heading such as
# "### T-12: Title" and runs to the next heading of the same or a higher level.
# The colon may be missing, so that a typo does not hide an urgent task.
# Status and Priority may come in any order, anywhere in the task.
show_open_tasks() {
    [ -f "$TODO_FILE" ] || return 0
    if [ ! -r "$TODO_FILE" ]; then
        echo "Open P0/P1 tasks: MASTER_TODO.md cannot be read"
        return 0
    fi
    head -c "$MAX_TODO_BYTES" "$TODO_FILE" 2>/dev/null | clean \
        | LC_ALL=C awk -v max="$MAX_TASKS" "$AWK_CLIP"'
        function trim(s) { gsub(/^[ \t]+|[ \t]+$/, "", s); return s }
        function is_closed(s) {
            s = toupper(s)
            if (s ~ /[0-9] *%/ && s !~ /(^|[^0-9.])100 *%/) return 0
            sub(/^[^A-Z]+/, "", s)
            return s ~ /^(DONE|COMPLETE|COMPLETED|CLOSED|RESOLVED|CANCELLED|CANCELED)([^A-Z]|$)/
        }
        function finish(   p) {
            if (!in_task) return
            in_task = 0
            p = toupper(priority)
            if (p ~ /(^|[^A-Z0-9])P0([^A-Z0-9]|$)/) p = 0
            else if (p ~ /(^|[^A-Z0-9])P1([^A-Z0-9]|$)/) p = 1
            else return
            if (is_closed(status)) return
            line = "  P" p " " clip(title, 100) " [" (status == "" ? "no status" : clip(status, 30)) "]"
            if (p == 0) p0[++n0] = line; else p1[++n1] = line
        }
        /^[ \t]*(```|~~~)/ { fenced = !fenced; next }
        fenced { next }
        /^#+[ \t]/ {
            match($0, /^#+/); level = RLENGTH
            text = trim(substr($0, level + 1))
            gsub(/[*`]/, "", text)
            if (text ~ /^T-[0-9]+([: \t]|$)/) {
                finish()
                in_task = 1; task_level = level; tasks++
                title = text; status = ""; priority = ""
            } else if (in_task && level <= task_level) finish()
            next
        }
        in_task {
            count = split($0, part, "|")
            for (i = 1; i <= count; i++) {
                field = part[i]
                gsub(/[*_`]/, "", field)
                sub(/^[ \t>+-]+/, "", field)
                low = tolower(field)
                if (status == "" && low ~ /^status[ \t]*:/) {
                    sub(/^[^:]*:/, "", field); status = trim(field)
                } else if (priority == "" && low ~ /^priority[ \t]*:/) {
                    sub(/^[^:]*:/, "", field); priority = trim(field)
                }
            }
        }
        END {
            finish()
            total = n0 + n1
            if (!total) {
                if (NR && !tasks) print "Open P0/P1 tasks: no \"### T-<number>:\" headings found in MASTER_TODO.md"
                else print "Open P0/P1 tasks: none"
                exit
            }
            print "Open P0/P1 tasks (" total "):"
            for (i = 1; i <= total && i <= max; i++) print (i <= n0 ? p0[i] : p1[i - n0])
            if (total > max) print "  ...and " (total - max) " more in MASTER_TODO.md"
        }' 2>/dev/null
    return 0
}

# Check core files
ISSUES=""
for f in "$ECHO_FILE" "$LEDGER_FILE" "$HANDOFF_FILE" "$PRO_BUFFER"; do
    [ -f "$f" ] || ISSUES="${ISSUES} ${f##*/}"
done

# Get last 3 LEDGER entries for context
RECENT=""
if [ -f "$LEDGER_FILE" ]; then
    RECENT=$(tail -n 3 "$LEDGER_FILE" 2>/dev/null | clean \
        | LC_ALL=C awk "$AWK_CLIP"' { print clip($0, 300) }' 2>/dev/null)
fi

# Get ECHO.md last modified. GNU form first: on Linux "stat -f" means
# something else and prints junk.
ECHO_MOD=""
if [ -f "$ECHO_FILE" ]; then
    ECHO_MOD=$(stat -c %y "$ECHO_FILE" 2>/dev/null \
        || stat -f "%Sm" -t "%Y-%m-%d %H:%M" "$ECHO_FILE" 2>/dev/null)
    ECHO_MOD=${ECHO_MOD:0:16}
fi

# Build status message
if [ -n "$ISSUES" ]; then
    echo "=== GATEWAY STATUS: DEGRADED ==="
    echo "Missing:${ISSUES}"
    echo "Run /health for full diagnostics."
else
    echo "=== GATEWAY STATUS: HEALTHY ==="
fi

echo "ECHO.md last updated: ${ECHO_MOD:-unknown}"
echo "Recent LEDGER:"
echo "$RECENT"
show_open_tasks
echo "---"
echo "Commands: /echo (identity) | /status (quick look) | /health (full check) | /log (entry) | /wrapup (end session) | /scout (find plugins)"

exit 0
