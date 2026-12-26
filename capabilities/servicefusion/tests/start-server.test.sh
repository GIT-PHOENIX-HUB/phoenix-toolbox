#!/usr/bin/env bash
# Runs scripts/start-server.sh with a made-up home folder and a stand-in node.
# Usage: bash tests/start-server.test.sh
# It never starts a real server.
set -u
S="$(cd "$(dirname "$0")/.." && pwd)/scripts/start-server.sh"
TMP=$(mktemp -d "${TMPDIR:-/tmp}/sf-test.XXXXXX") || exit 1
trap 'rm -rf "${TMP:?}"' EXIT
pass=0; fail=0
ok() { if [ "$2" = 1 ]; then pass=$((pass + 1)); else fail=$((fail + 1)); printf 'FAIL: %s\n%s\n' "$1" "$OUT"; fi; }
has() { case "$OUT" in *"$2"*) ok "$1" 1 ;; *) ok "$1: expected [$2]" 0 ;; esac; }
mkdir -p "$TMP/bin" "$TMP/home"
printf '#!/bin/sh\necho "NODE $*"\n' > "$TMP/bin/node"; chmod +x "$TMP/bin/node"
build() { mkdir -p "$1/packages/servicefusion-mcp/dist"; : > "$1/packages/servicefusion-mcp/dist/index.js"; }
# run ARG [NAME=VALUE...]
run() { local arg="$1"; shift; OUT=$(env -u PHOENIX_AI_CORE_DIR -u SERVICEFUSION_MCP_PATH HOME="$TMP/home" PATH="$TMP/bin:/usr/bin:/bin" "$@" sh "$S" ${arg:+"$arg"} 2>"$TMP/err"); RC=$?; ERR=$(cat "$TMP/err"); }

F=packages/servicefusion-mcp/dist/index.js
N="NODE --experimental-specifier-resolution=node"
run ""; [ $RC = 1 ] && [ -z "$OUT" ]; ok "missing: fails, stdout empty" $((! $?))
OUT=$ERR; has "missing: names the file" "$TMP/home/GitHub/phoenix-ai-core-staging/$F"
has "missing: names both settings" "SERVICEFUSION_MCP_PATH"; has "missing: names both settings" "PHOENIX_AI_CORE_DIR"
run check; [ $RC = 0 ]; ok "check exits 0" $((! $?)); has "check: message for the person" '{"systemMessage": "The servicefusion server is not set up'

build "$TMP/home/GitHub/phoenix-ai-core-staging"
run ""; has "default folder" "$N $TMP/home/GitHub/phoenix-ai-core-staging/$F"
run check; [ -z "$OUT" ]; ok "check is silent when all is well" $((! $?))
run "" PHOENIX_AI_CORE_DIR= SERVICEFUSION_MCP_PATH=; has "empty settings are unset" "$N $TMP/home/GitHub"
# The own setting reaches any layout, and wins over the shared folder setting.
mkdir -p "$TMP/home/current/packages/mcp-server/dist"; : > "$TMP/home/current/packages/mcp-server/dist/index.js"; build "$TMP/core"
run "" PHOENIX_AI_CORE_DIR="$TMP/core"; has "shared setting still works" "$N $TMP/core/$F"
run "" PHOENIX_AI_CORE_DIR="$TMP/core" SERVICEFUSION_MCP_PATH="$TMP/home/current/packages/mcp-server/dist/index.js"; has "own setting" "$N $TMP/home/current/packages/mcp-server/dist/index.js"
# shellcheck disable=SC2088
run "" SERVICEFUSION_MCP_PATH="~/current/packages/mcp-server/dist/index.js"; has "leading ~" "$N $TMP/home/current"
run "" SERVICEFUSION_MCP_PATH="$TMP/home/current"; OUT=$ERR; has "a folder is not a file" "is not a file"
# shellcheck disable=SC2016
for d in 'a $HOME b' 'it'"'"'s (GIT) `id`' 'say "hi" \ $(id)'; do
  build "$TMP/$d"; run "" PHOENIX_AI_CORE_DIR="$TMP/$d"; has "folder name: $d" "$N $TMP/$d/packages/servicefusion"
  run check PHOENIX_AI_CORE_DIR="$TMP/$d/none"
  case "$OUT" in '{"systemMessage": "'*'"}') ok "message for: $d" 1 ;; *) ok "message for: $d" 0 ;; esac
  if command -v python3 > /dev/null 2>&1; then printf '%s' "$OUT" | python3 -c 'import json,sys; json.load(sys.stdin)' 2>/dev/null; ok "valid JSON for: $d" $((! $?)); fi
done
run "" PHOENIX_AI_CORE_DIR=some/folder; OUT=$ERR; has "relative path" "must be a full path"
# Only sh on this PATH, so a node installed in /bin cannot be found instead.
mkdir "$TMP/only-sh"; ln -s "$(command -v sh)" "$TMP/only-sh/sh"
run "" PATH="$TMP/only-sh"; OUT=$ERR; has "no node" "node was not found"

echo "passed: $pass, failed: $fail"
[ "$fail" = 0 ]
