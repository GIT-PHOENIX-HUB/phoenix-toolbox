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
| Hooks | 4 | SessionStart and SessionEnd (echo-side), codex hooks (2 codex-side) |

## Commands

| Command | Description |
|---------|-------------|
| `/comms:start` | Launch background heartbeat, set COMMS_ACTIVE flag |
| `/comms:stop` | Remove COMMS_ACTIVE flag, stop heartbeat |
| `/comms:check` | Read Codex heartbeat and recent LEDGER actions (names only) |
| `/comms:status` | Quick glance -- who is alive, heartbeat ages, comms state |
| `/comms:config` | Set heartbeat interval (15s-15m). Formats: 30s, 5m, 900 |

## Skills

| Skill | Description |
|-------|-------------|
| `heartbeat-writer` | Write one heartbeat now with an up-to-date task. Does not start the background process |
| `team-awareness` | Read-only snapshot of both agents: heartbeat state, task, last 5 LEDGER action names |

When this folder is loaded as a plugin, Claude Code names the commands and skills after the plugin, for example `/phoenix-comms:start` and `/phoenix-comms:team-awareness`.

## How the background heartbeat behaves

Comms are off until `/comms:start` sets the `COMMS_ACTIVE` flag. Without the flag the SessionStart hook prints one line and starts nothing. The flag stays set across sessions and restarts until `/comms:stop`.

`scripts/echo-heartbeat.sh` does the work for both hooks and for start, stop and status:

- One heartbeat at a time, also when several sessions open together.
- It stops when the last Claude Code session that used it closes. A session that was already open before comms were switched on is not counted. After a crash, a small watcher process stops it within about a minute.
- Only a process that runs exactly the gateway's `heartbeat.sh` is trusted or stopped. An old PID file does no harm.
- If the folder is moved, or the disk is full or read-only, nothing new starts, but a running heartbeat can still be stopped. Stop then says what it could not change.

Test it with `bash tests/echo-heartbeat.test.sh`. The test uses a temporary home folder and a made-up heartbeat, and takes about two minutes. `bash tests/heartbeat-codex.test.sh` tests the two Codex hooks. If you copied those to `~/.codex/hooks/` earlier, copy them again after an update.

## Installation

Symlink or copy this folder to `~/.claude/plugins/phoenix-comms/`

## Dependencies

- Gateway file system (`~/Phoenix_Local/_GATEWAY/`) for HEARTBEAT file read/write and COMMS_ACTIVE flag
- `~/Phoenix_Local/_GATEWAY/phoenix-comms/scripts/heartbeat.sh`, the background heartbeat script. It is not in this repo. Without it `/comms:start` and the SessionStart hook cannot start a heartbeat; the two skills still work
- Codex agent with matching heartbeat hooks on the OpenAI side (drop-in scripts in `codex-hooks/`)

## Status

Active.
