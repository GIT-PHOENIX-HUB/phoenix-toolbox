#!/bin/sh
# Starts the Service Fusion MCP server. Used by .mcp.json.
#   start-server.sh         start the server
#   start-server.sh check   SessionStart hook: warn if the server is missing
#
# The server is not in this repo. It is looked for in this order:
#   1. SERVICEFUSION_MCP_PATH, the full path of the server file itself
#   2. packages/servicefusion-mcp/dist/index.js in PHOENIX_AI_CORE_DIR
#   3. the same file in ~/GitHub/phoenix-ai-core-staging
# Test it with: bash tests/start-server.test.sh
set -u

setting=SERVICEFUSION_MCP_PATH
server="${SERVICEFUSION_MCP_PATH:-}"
if [ -z "$server" ]; then
  core="${PHOENIX_AI_CORE_DIR:-}"
  if [ -n "$core" ]; then setting=PHOENIX_AI_CORE_DIR; else core="${HOME:-}/GitHub/phoenix-ai-core-staging"; fi
  server="$core/packages/servicefusion-mcp/dist/index.js"
fi
# A quoted "~/" reaches this script as it is.
case "$server" in "~/"*) server="${HOME:-}/${server#??}" ;; esac

# Prints why the server cannot start, or nothing.
problem() {
  case "$server" in
    /*) ;;
    *) echo "The servicefusion server is not set up: $setting must be a full path, but the server path is \"$server\"."; return ;;
  esac
  if [ ! -f "$server" ]; then
    echo "The servicefusion server is not set up: $server is not a file. Set SERVICEFUSION_MCP_PATH to the full path of the built server file (index.js), or PHOENIX_AI_CORE_DIR to your phoenix-ai-core-staging folder, then restart Claude Code."
  elif ! command -v node > /dev/null 2>&1; then
    echo "The servicefusion server cannot start: node was not found."
  fi
}

why=$(problem)
case "${1:-}" in
  '')
    if [ -n "$why" ]; then echo "$why" >&2; exit 1; fi
    exec node --experimental-specifier-resolution=node "$server"
    ;;
  check)
    [ -n "$why" ] || exit 0
    # systemMessage is shown to the person, not only to the assistant.
    why=$(printf '%s' "$why" | tr '\n\t' '  ' | tr -d '\000-\037' | sed 's/\\/\\\\/g; s/"/\\"/g')
    printf '{"systemMessage": "%s"}\n' "$why"
    ;;
  *) echo "Usage: start-server.sh [check]" >&2; exit 2 ;;
esac
