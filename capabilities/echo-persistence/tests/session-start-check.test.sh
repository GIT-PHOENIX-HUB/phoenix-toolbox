#!/usr/bin/env bash
# Runs hooks/session-start-check.sh against made-up gateway folders.
# Usage: bash tests/session-start-check.test.sh
# Uses a temporary folder only. It never reads or writes the real gateway.
set -u

HOOK="$(cd "$(dirname "$0")/.." && pwd)/hooks/session-start-check.sh"
TMP=$(mktemp -d "${TMPDIR:-/tmp}/echo-hook-test.XXXXXX") || exit 1
G="$TMP/gate way"
mkdir -p "$G/LEDGER_QUEUE"
trap 'rm -rf "${TMP:?}"' EXIT
pass=0; fail=0

run() { OUT=$(GATEWAY_PATH="$G" bash "$HOOK" 2>&1); RC=$?; }
ok() { if [ "$2" = 1 ]; then pass=$((pass + 1)); else fail=$((fail + 1)); printf 'FAIL: %s\n%s\n\n' "$1" "$OUT"; fi; }
has() { case "$OUT" in *"$2"*) ok "$1" 1 ;; *) ok "$1: expected [$2]" 0 ;; esac; }
hasnt() { case "$OUT" in *"$2"*) ok "$1: did not expect [$2]" 0 ;; *) ok "$1" 1 ;; esac; }
clean_exit() { if [ "$RC" = 0 ]; then ok "$1: exit 0" 1; else ok "$1: exit $RC" 0; fi; }
todo() { cat > "$G/MASTER_TODO.md"; run; clean_exit "$1"; }

run; clean_exit "no files"
has "no files" "DEGRADED"; hasnt "no MASTER_TODO" "P0/P1"

for f in ECHO.md LEDGER.md 000_HANDOFF.md LEDGER_QUEUE/PRO_BUFFER.md; do echo "x" > "$G/$f"; done
run; has "all files" "HEALTHY"
hasnt "ECHO.md date" "last updated: unknown"

todo "empty" < /dev/null
has "empty" "Open P0/P1 tasks: none"

todo "original order" <<'T'
### T-1: First task
- **Status:** OPEN
- **Owner:** Echo
- **Priority:** P0

### T-2: Second task
Status: DONE
Owner: Echo
Priority: P1
T
has "original order" "P0 T-1: First task [OPEN]"; hasnt "done is hidden" "T-2"

todo "any order" <<'T'
### T-3: Reordered

Some notes first.
* Priority: p1
* Owner: Codex
* Notes: a line in between
* Status: In progress
### T-4: One line
**Priority:** P0 | **Owner:** Echo | **Status:** BLOCKED
## T-5: No status
Priority: P0 (urgent)
### T-6: No priority
Status: OPEN
### T-7: Low
Priority: P2
Status: OPEN
### T-8: Not P1
Priority: P10
T
has "reordered" "P1 T-3: Reordered [In progress]"
has "one line" "P0 T-4: One line [BLOCKED]"
has "no status" "P0 T-5: No status [no status]"
hasnt "no priority" "T-6"; hasnt "P2" "T-7"; hasnt "P10" "T-8"
has "count" "tasks (3):"
case "$OUT" in *T-4*T-3*) ok "P0 before P1" 1 ;; *) ok "P0 before P1" 0 ;; esac

todo "status words" <<'T'
### T-10: a
Status: INCOMPLETE
Priority: P0
### T-11: b
Status: ✅ Done 2026-01-01
Priority: P0
### T-12: c
Status: 80% complete
Priority: P0
### T-13: d
Status: 100% complete
Priority: P0
### T-14: e
Status: cancelled
Priority: P1
### T-15: f
Status: OPEN
#### Notes
Priority: P1
## Another section
Priority: P0
T
has "incomplete is open" "T-10"; hasnt "tick done" "T-11"; has "80% is open" "T-12"
hasnt "100% is closed" "T-13"; hasnt "cancelled" "T-14"
has "field under a sub-heading" "P1 T-15"; has "status words count" "tasks (3):"

todo "no matches" <<'T'
### T-20: a
Priority: P3
Status: OPEN
T
has "no matches" "Open P0/P1 tasks: none"

todo "other format" <<'T'
# My list
- [ ] something
T
has "other format" "headings found"

todo "heading forms" <<'T'
### T-25foo: not a task number
Priority: P0
### T-26 No colon
Priority: P0
### T-27
Priority: P1
T
hasnt "letters after the number" "T-25"; has "missing colon" "P0 T-26 No colon"
has "number only" "P1 T-27"; has "heading forms count" "tasks (2):"

todo "only malformed headings" <<'T'
### T-28foo: not a task number
Priority: P0
T
has "only malformed headings" "headings found"

todo "code block" <<'T'
```
### T-30: example only
Priority: P0
```
### T-31: real
Priority: P0
T
hasnt "code block" "T-30"; has "after code block" "T-31"

# Text that looks like shell code must be shown as it is, never run.
# shellcheck disable=SC2016
{ printf '### T-40: Caf\303\251 \342\232\241 $(touch "%s/PWNED") `id` %%s \\n "q" & <b>\033[31m\007\r\n' "$TMP"
  printf 'Status: OPEN\r\nPriority: P0\r\n### T-41: '
  i=0; while [ $i -lt 100 ]; do printf '\342\232\241'; i=$((i + 1)); done
  printf '\nPriority: P0\n### T-42: bad \377\376 bytes\nPriority: P1'; } > "$G/MASTER_TODO.md"
run; clean_exit "odd characters"
# shellcheck disable=SC2016
has "odd characters" 'T-40: Café ⚡ $(touch'; has "odd characters" "[OPEN]"
has "no newline at end of file" "T-42"
if [ -e "$TMP/PWNED" ]; then ok "nothing is executed" 0; else ok "nothing is executed" 1; fi
if printf '%s' "$OUT" | LC_ALL=C grep "$(printf '[\033\007\r]')" > /dev/null; then ok "control characters removed" 0; else ok "control characters removed" 1; fi
if command -v iconv > /dev/null 2>&1; then
  if printf '%s\n' "$OUT" | grep -a 'T-41' | iconv -f UTF-8 -t UTF-8 > /dev/null 2>&1; then ok "long title cut cleanly" 1; else ok "long title cut cleanly" 0; fi
fi

awk 'BEGIN { for (i = 1; i <= 60000; i++) printf "### T-%d: Task number %d\nPriority: P%d\nOwner: Echo\nStatus: OPEN\nSome notes about it.\n\n", i, i, i % 4 }' > "$G/MASTER_TODO.md"
awk 'BEGIN { for (i = 0; i < 20000; i++) printf "long line "; print "" }' >> "$G/LEDGER.md"
start=$(date +%s); run; took=$(($(date +%s) - start))
clean_exit "very long"
has "very long" "more in MASTER_TODO.md"
lines=$(printf '%s\n' "$OUT" | wc -l); bytes=$(printf '%s\n' "$OUT" | wc -c)
if [ "$lines" -le 22 ] && [ "$bytes" -le 3000 ]; then ok "very long: output is short" 1; else ok "very long: $lines lines, $bytes bytes" 0; fi
if [ "$took" -le 3 ]; then ok "very long: quick" 1; else ok "very long: took ${took}s" 0; fi

mv "$G/MASTER_TODO.md" "$G/old.md"; mkdir "$G/MASTER_TODO.md"; run
clean_exit "folder named MASTER_TODO.md"; hasnt "folder named MASTER_TODO.md" "P0/P1"

OUT=$(env -u HOME -u GATEWAY_PATH bash "$HOOK" 2>&1); RC=$?; clean_exit "HOME not set"

echo "passed: $pass, failed: $fail"
[ "$fail" = 0 ]
