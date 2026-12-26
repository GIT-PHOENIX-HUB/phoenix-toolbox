# Phoenix Comms

> Cross-agent heartbeat communication between Echo (Claude) and Codex (OpenAI).

## What It Does

Phoenix Comms manages the heartbeat protocol that keeps Echo and Codex aware of each other's operational state. Each agent writes a heartbeat file on a configurable interval. Each agent can check the other's heartbeat and see recent LEDGER actions (action names only, not full details). Hard anti-derail boundaries prevent cross-contamination of task focus.

## Components

| Type | Count | Details |
|------|-------|---------|
| Commands | 5 | start, stop, check, status, config |
| Skills | 2 | heartbeat-writer, team-awareness |
| Agents | 0 | -- |
| Hooks | 3 | SessionStart (1 echo-side), codex hooks (2 codex-side) |

## Commands

| Command | Description |
|---------|-------------|
| `/comms:start` | Launch background heartbeat, set COMMS_ACTIVE flag |
| `/comms:stop` | Kill heartbeat, remove COMMS_ACTIVE flag |
| `/comms:check` | Read Codex heartbeat and recent LEDGER actions (names only) |
| `/comms:status` | Quick glance -- who is alive, heartbeat ages, comms state |
| `/comms:config` | Set heartbeat interval (15s-15m). Formats: 30s, 5m, 900 |

## Skills

| Skill | Description |
|-------|-------------|
| `heartbeat-writer` | Write one heartbeat now with an up-to-date task. Does not start the background process |
| `team-awareness` | Read-only snapshot of both agents: heartbeat state, task, last 5 LEDGER action names |

When this folder is loaded as a plugin, Claude Code names the commands and skills after the plugin, for example `/phoenix-comms:start` and `/phoenix-comms:team-awareness`.

## Installation

Symlink or copy this folder to `~/.claude/plugins/phoenix-comms/`

## Dependencies

- Gateway file system (`~/Phoenix_Local/_GATEWAY/`) for HEARTBEAT file read/write and COMMS_ACTIVE flag
- `~/Phoenix_Local/_GATEWAY/phoenix-comms/scripts/heartbeat.sh`, the background heartbeat script. It is not in this repo. Without it `/comms:start` and the SessionStart hook cannot start a heartbeat; the two skills still work
- Codex agent with matching heartbeat hooks on the OpenAI side (drop-in scripts in `codex-hooks/`)

## Status

Active.
