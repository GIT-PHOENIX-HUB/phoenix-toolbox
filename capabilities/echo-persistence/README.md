# Echo Persistence

> Identity, session logging, and context survival for Phoenix Echo.

## What It Does

Echo Persistence is the core system that maintains Phoenix Echo's identity, memory, and operational continuity across sessions and compactions. It handles session startup verification, ledger logging, health checks, and pre-compaction safeguards to ensure nothing critical is lost between context windows.

## Components

| Type | Count | Details |
|------|-------|---------|
| Commands | 7 | echo, health, log, scout, status, swarm, wrapup |
| Skills | 1 | echo-leadership |
| Agents | 5 | context-reader, gateway-health-check, handoff-generator, ledger-logger, skill-scout |
| Hooks | 3 | session-start-check, stop-reminder, pre-compact-log |

## Commands

| Command | Description |
|---------|-------------|
| `/echo` | Load Echo identity from ECHO.md and confirm operational state |
| `/health` | Run gateway health check against critical path files, plugins, MCP, hooks, disk, VPS |
| `/log` | Append a formatted entry to the session ledger |
| `/scout` | Scan marketplaces for available plugins not yet installed |
| `/status` | Quick status snapshot -- current mission, recent LEDGER, buffer state |
| `/swarm` | Delegate a task to a subagent swarm |
| `/wrapup` | Full session-end process: update ECHO.md, LEDGER, PRO_BUFFER, and generate handoff |

## Session start output

`hooks/session-start-check.sh` prints the gateway status, the last 3 LEDGER entries, and up to 10 open P0 and P1 tasks from `MASTER_TODO.md` in the gateway folder, P0 first.

A task is a heading such as `### T-12: Title` with `Status:` and `Priority:` lines below it, in any order. `T-7a`, `T-8.1`, `[T-10]`, a missing colon and emoji before a label are accepted.

The hook is built so that an urgent task is never left out silently:

- **Hidden:** only a task whose status is clearly finished: done, complete, closed, resolved, cancelled, shipped, merged, fixed, archived, wontfix, finished, superseded, `[x]` or a tick. A date, a PR or commit number, or `(was 80%)` beside the word is fine. Any other words, such as `DONE pending sign-off`, keep the task in the list.
- **Two `Status:` lines:** the task is hidden only if all of them are finished. Otherwise it shows both, as `[OPEN, later DONE]`.
- **Priority:** `P2 (was P0)` counts as P2. A lower priority with HIGH or IMMEDIATE beside it, such as `P2, now HIGH`, is shown as not understood, but `P2 (was HIGH)` and `P2, high voltage work` are not. `CRITICAL` and `URGENT` are listed with P0, and `HIGH` with P1.
- **Not understood:** other lines that look urgent, such as table rows, check boxes, headings or a note under a finished task, are counted, and the first 3 are shown with their line numbers. A line looks urgent if it has P0 or P1, or the words CRITICAL, URGENT, EMERGENCY or ASAP in capitals. In small letters these words count only as a label, such as `Urgent: ...`, `Urgent!`, `[urgent]` or a table cell of their own, so "critical path" and "not urgent" are left alone. HIGH and IMMEDIATE count as such a label too, and in capitals at the start or end of an item, but not in "high voltage" or "immediately after". Outside a Priority line, looser wording in small letters is not recognised: `- [ ] High priority fix panel`, `- [ ] Urgent, fix panel` or a table cell `Very high`. A note under a finished task that ends in "Fixed." or similar is left out.
- **Never a false "none":** the hook also says when a code block is never closed, when a code block has an urgent line, when a line is too long to read (over 20,000 characters), when open tasks have no priority, and when the file is longer than the 5 MB it reads.

Text from the LEDGER and the task list is printed between START and END lines that say it is information, not instructions. Both lines carry a number that changes every time, and text that imitates them is taken out.

If there is no `MASTER_TODO.md`, the hook says so in one line. It says nothing about tasks if the whole gateway folder is missing and `GATEWAY_PATH` is not set.

The hook looks in `~/Phoenix_Local/_GATEWAY`. Set `GATEWAY_PATH` to use another folder.

Test it on any machine with `bash tests/session-start-check.test.sh`. The test uses made-up files in a temporary folder.

## Installation

Symlink or copy this folder to `~/.claude/plugins/echo-persistence/`

## Dependencies

- Gateway file system (`~/Phoenix_Local/_GATEWAY/`) for ECHO.md, LEDGER.md, 000_HANDOFF.md
- EMERGENCE.md in the Phoenix-ECHO repo for identity verification

## Status

Active -- core system. This capability is foundational to all other Phoenix Echo operations.
