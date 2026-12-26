---
name: stop
description: Stop the phoenix-comms heartbeat and switch comms off
allowed-tools:
  - Bash
---

Stop the running phoenix-comms heartbeat for Echo and switch comms off.

## Steps

1. Run the script:
```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/echo-heartbeat.sh" stop
```

2. Report the lines it prints. If it says something could NOT be done, say so.

The script always removes the `COMMS_ACTIVE` flag first, also when no heartbeat is running, so that the next session does not start it again. It stops only processes that really are the Echo heartbeat, whatever the PID file says, and checks that they are gone. Do not use `kill` with the number from the PID file: after a crash or restart it may belong to another program.

`HEARTBEAT.echo` is set to OFFLINE. Do NOT delete it: it gets overwritten, never deleted.
