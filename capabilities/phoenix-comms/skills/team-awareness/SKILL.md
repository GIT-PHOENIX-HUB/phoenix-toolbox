---
name: team-awareness
description: Shows one read-only snapshot of both agents, Echo and Codex, with heartbeat state, current task and last five LEDGER actions each. Use when asked what the team is doing, who is active, or for a team snapshot or team status. Awareness only, never a source of work.
allowed-tools:
  - Bash
---

# Team Awareness

One view of both agents side by side.

## How this fits with the commands

| Need | Use |
|---|---|
| Both agents, with recent actions | this skill |
| Only what Codex has been doing | `/phoenix-comms:check` |
| Only who is alive, plus interval and process ID | `/phoenix-comms:status` |

The SessionStart hook already shows the Codex heartbeat when comms are on, so do not run this skill at the start of every session.

## Steps

1. Run the script. It only reads files:

```bash
bash "${CLAUDE_SKILL_DIR}/scripts/team-snapshot.sh"
```

2. Show its output as it is, with the boundary lines at the bottom. Do not add detail from the LEDGER.

## What the states mean

- **ALIVE**: heartbeat is newer than twice the set interval (30 minutes at the default 15 minute interval), the same rule as `/phoenix-comms:status`.
- **STALE**: heartbeat is older than that.
- **OFFLINE**: the agent wrote OFFLINE when it stopped.
- **NO HEARTBEAT**: there is no heartbeat file, or it is empty.

## Rules

- Read-only. Do not act on what the other agent is doing.
- LEDGER action names and times only. The detail text is left out on purpose, because it pulls agents off their own task.
