#!/usr/bin/env bash
# Runs scripts/start-server.sh with a made-up home folder and a stand-in node.
# Usage: bash tests/start-server.test.sh
# It never starts a real server.
set -u
S="$(cd "$(dirname "$0")/.." && pwd)/scripts/start-server.sh"
TMP=$(mktemp -d "${TMPDIR:-/tmp}/rexel-test.XXXXXX") || exit 1
trap 'rm -rf "${TMP:?}"' EXIT
pass=0; fail=0
ok() { if [ "$2" = 1 ]; then pass=$((pass + 1)); else fail=$((fail + 1)); printf 'FAIL: %s\n%s\n' "$1" "$OUT"; fi; }
has() { case "$OUT" in *"$2"*) ok "$1" 1 ;; *) ok "$1: expected [$2]" 0 ;; esac; }
mkdir -p "$TMP/bin" "$TMP/home"
printf '#!/bin/sh\necho "NODE $* | $REXEL_DATA_PATH"\n' > "$TMP/bin/node"; chmod +x "$TMP/bin/node"
build() { for s in rexel pricebook; do mkdir -p "$1/packages/$s-mcp-server/dist"; : > "$1/packages/$s-mcp-server/dist/index.js"; done; }
# run ARG [NAME=VALUE...]
run() { local arg="$1"; shift; OUT=$(env -u PHOENIX_AI_CORE_DIR HOME="$TMP/home" PATH="$TMP/bin:/usr/bin:/bin" "$@" sh "$S" "$arg" 2>"$TMP/err"); RC=$?; ERR=$(cat "$TMP/err"); }

for s in rexel pricebook; do
  run $s; [ $RC = 1 ] && [ -z "$OUT" ]; ok "$s missing: fails, stdout empty" $((! $?))
  OUT=$ERR; has "$s missing: names the folder" "$TMP/home/GitHub/phoenix-ai-core-staging/packages/$s-mcp-server"
  has "$s missing: names the setting" "PHOENIX_AI_CORE_DIR"
done
run check; [ $RC = 0 ]; ok "check exits 0" $((! $?))
has "check: message for the person" '{"systemMessage": "The rexel server is not set up'; has "check: both" "The pricebook server"

build "$TMP/home/GitHub/phoenix-ai-core-staging"
run rexel; has "default folder" "NODE $TMP/home/GitHub/phoenix-ai-core-staging/packages/rexel-mcp-server/dist/index.js | $TMP/home/GitHub/phoenix-ai-core-staging/packages/rexel-mcp-server/dist/data/rexel-skus.json"
run check; [ -z "$OUT" ]; ok "check is silent when all is well" $((! $?))
run pricebook PHOENIX_AI_CORE_DIR=; has "empty setting is unset" "NODE $TMP/home/GitHub"
# shellcheck disable=SC2088
run rexel PHOENIX_AI_CORE_DIR="~/GitHub/phoenix-ai-core-staging"; has "leading ~" "NODE $TMP/home/GitHub"

# shellcheck disable=SC2016
for d in 'a $HOME b' 'it'"'"'s (GIT) `id`' 'say "hi" \ $(id)'; do
  build "$TMP/$d"; run rexel PHOENIX_AI_CORE_DIR="$TMP/$d"; has "folder name: $d" "NODE $TMP/$d/packages/rexel"
  run check PHOENIX_AI_CORE_DIR="$TMP/$d/none"
  case "$OUT" in '{"systemMessage": "'*'"}') ok "message for: $d" 1 ;; *) ok "message for: $d" 0 ;; esac
  if command -v python3 > /dev/null 2>&1; then printf '%s' "$OUT" | python3 -c 'import json,sys; json.load(sys.stdin)' 2>/dev/null; ok "valid JSON for: $d" $((! $?)); fi
done
run rexel PHOENIX_AI_CORE_DIR=some/folder; OUT=$ERR; has "relative path" "must be a full path"
# Only sh on this PATH, so a node installed in /bin cannot be found instead.
mkdir "$TMP/only-sh"; ln -s "$(command -v sh)" "$TMP/only-sh/sh"
run rexel PATH="$TMP/only-sh"; OUT=$ERR; has "no node" "node was not found"

echo "passed: $pass, failed: $fail"
[ "$fail" = 0 ]
