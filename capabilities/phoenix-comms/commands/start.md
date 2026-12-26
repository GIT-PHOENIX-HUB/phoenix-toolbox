---
name: start
description: Start the phoenix-comms heartbeat — writes presence to HEARTBEAT.echo on a configurable interval
allowed-tools:
  - Bash
---

Launch the phoenix-comms heartbeat background process for Echo and switch comms on.

## Steps

1. Sum up the current task in one short sentence. No secrets and no customer details.

2. Run the script with the task between the two `TASK_END` lines. Keep the quotes around the first `TASK_END`, so the shell does not expand anything in the text:
```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/echo-heartbeat.sh" start <<'TASK_END'
<current task summary>
TASK_END
```

3. Report the lines it prints. If it says the heartbeat was not started, pass that on. Comms then stay as they were.

The script reads the interval from `.comms_interval` (15 to 900 seconds, otherwise 900), allows only one heartbeat at a time, and sets the `COMMS_ACTIVE` flag only after it has seen the heartbeat running. While the flag is set, each new session starts the heartbeat if it is not running. The heartbeat stops when the last Claude Code session that used it closes.
