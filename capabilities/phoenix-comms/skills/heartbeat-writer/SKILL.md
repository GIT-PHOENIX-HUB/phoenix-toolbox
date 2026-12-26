---
name: heartbeat-writer
description: Writes one heartbeat line for the current agent, so the other agent can see it is alive and what it is working on. Use when asked to update, refresh or write a heartbeat, or when the task has changed during a long session. For a heartbeat that keeps repeating on its own, use /phoenix-comms:start instead.
allowed-tools:
  - Bash
---

# Heartbeat Writer

Write a single heartbeat now, with an up-to-date task description.

## How this fits with the commands

- `/phoenix-comms:start` runs a background process that repeats a heartbeat on a timer. The task text is fixed when it starts.
- This skill writes once and stops. Use it when the background process is not running, or when the task has moved on and the heartbeat is out of date.
- If the background process is running, its next tick replaces this line with its own task text. To change the text for good, stop and start the background process.
- This skill does not turn comms on or off. It never touches the `COMMS_ACTIVE` flag or the PID files.

## Steps

1. Pick the agent name: `echo` in Claude Code, `codex` in Codex CLI.

2. Sum up the current task in one short sentence. No secrets and no customer details.

3. Run the script with the task between the two `TASK_END` lines. Keep the quotes around the first `TASK_END`, so the shell does not expand anything in the text.

   In Claude Code:

```bash
bash "${CLAUDE_SKILL_DIR}/scripts/write-heartbeat.sh" echo <<'TASK_END'
<current task summary>
TASK_END
```

   In Codex CLI, `CLAUDE_SKILL_DIR` is not set and the agent name is different. Use the full path of the folder this file is in:

```bash
bash "<full path to this skill folder>/scripts/write-heartbeat.sh" codex <<'TASK_END'
<current task summary>
TASK_END
```

4. Report the line the script prints. If it says the gateway folder is missing, pass that on and stop. Do not create the folder.

## Rules

- The file is one line and is overwritten every time, never appended to and never deleted.
- Format: `TIMESTAMP | AGENT | STATUS | TASK`, the same as the background heartbeat.
- Do not read the other agent's heartbeat here. That is `/phoenix-comms:check`.
