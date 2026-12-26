#!/bin/sh
# Starts one of the two MCP servers of this plugin. Used by .mcp.json.
#   start-server.sh rexel | pricebook   start that server
#   start-server.sh check               SessionStart hook: warn if one is missing
#
# The servers are not in this repo. They are looked for in PHOENIX_AI_CORE_DIR
# (full path), or in ~/GitHub/phoenix-ai-core-staging if that is not set.
# Test it with: bash tests/start-server.test.sh
set -u

core="${PHOENIX_AI_CORE_DIR:-}"
[ -n "$core" ] || core="${HOME:-}/GitHub/phoenix-ai-core-staging"
# A quoted "~/" reaches this script as it is.
case "$core" in "~/"*) core="${HOME:-}/${core#??}" ;; esac
packages="$core/packages"

server_file() { echo "$packages/$1-mcp-server/dist/index.js"; }

# Prints why server $1 cannot start, or nothing.
problem() {
  case "$core" in
    /*) ;;
    *) echo "The $1 server is not set up: PHOENIX_AI_CORE_DIR must be a full path, but it is \"$core\"."; return ;;
  esac
  if [ ! -f "$(server_file "$1")" ]; then
    echo "The $1 server is not set up: $(server_file "$1") does not exist. Set PHOENIX_AI_CORE_DIR to the full path of your built phoenix-ai-core-staging folder, then restart Claude Code."
  elif ! command -v node > /dev/null 2>&1; then
    echo "The $1 server cannot start: node was not found."
  fi
}

case "${1:-}" in
  rexel|pricebook)
    why=$(problem "$1")
    if [ -n "$why" ]; then echo "$why" >&2; exit 1; fi
    if [ "$1" = rexel ]; then
      export REXEL_DATA_PATH="$packages/rexel-mcp-server/dist/data/rexel-skus.json"
      export PRICEBOOK_DATA_PATH="$packages/pricebook-mcp-server/dist/data/all-tiers.json"
    fi
    exec node "$(server_file "$1")"
    ;;
  check)
    why="$(problem rexel) $(problem pricebook)"
    [ "$why" != " " ] || exit 0
    # systemMessage is shown to the person, not only to the assistant.
    why=$(printf '%s' "$why" | tr '\n\t' '  ' | tr -d '\000-\037' | sed 's/\\/\\\\/g; s/"/\\"/g; s/^ //; s/ $//')
    printf '{"systemMessage": "%s"}\n' "$why"
    ;;
  *) echo "Usage: start-server.sh rexel|pricebook|check" >&2; exit 2 ;;
esac
