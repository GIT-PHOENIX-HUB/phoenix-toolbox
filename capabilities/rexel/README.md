# Rexel

> Vendor purchase history, pricing lookup, margin analysis, and pricebook sync for Phoenix Electric.

## What It Does

Provides full visibility into Phoenix Electric's Rexel purchasing data -- 1,624 SKUs and $1M+ in tracked spend. Supports real-time pricing lookups, historical purchase analysis, margin calculations against pricebook rates, and automated pricebook synchronization.

## Components

| Type | Count | Details |
|------|-------|---------|
| Commands | 4 | rexel-lookup, rexel-history, rexel-margin, rexel-sync |
| Skills | 1 | rexel-operations (4 reference files: data sources, margin rules, SKU reference, future phases) |
| Agents | 1 | rexel-pricing-agent |
| Hooks | 1 | SessionStart: warns if a server file is missing |

## Commands

| Command | Description |
|---------|-------------|
| `/rexel-lookup` | Look up current Rexel pricing for a SKU or product |
| `/rexel-history` | Pull purchase history for a SKU, category, or date range |
| `/rexel-margin` | Analyze margins between Rexel cost and pricebook sell price |
| `/rexel-sync` | Sync Rexel pricing data into the pricebook |

## Installation

Symlink or copy this folder to `~/.claude/plugins/rexel/`

## Dependencies

- External `rexel` MCP server
- External `pricebook` MCP server

The server code is not in this repo. `.mcp.json` looks for a built copy in `~/GitHub/phoenix-ai-core-staging`. If yours is somewhere else, set `PHOENIX_AI_CORE_DIR` to that folder (full path) before starting Claude Code. A session-start check says so if a server file is missing. Apps opened from the Dock may not see settings made in a Terminal profile. Claude Code remembers a recent failure for a while: if a server still shows as failed after you fix the path, reconnect it with `/mcp`.

Test the start script with `bash tests/start-server.test.sh`. It starts no real server.

## Status

Active
