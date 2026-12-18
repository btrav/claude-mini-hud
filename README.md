<h1 align="center">claude-mini-hud</h1>

<p align="center">
  Your terminal. Claude's context. No surprises.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/license-MIT-brightgreen" alt="MIT License">
  <img src="https://img.shields.io/badge/shell-bash-blue" alt="bash">
  <img src="https://img.shields.io/badge/platform-macOS%20%2F%20Linux-lightgrey" alt="macOS / Linux">
  <img src="https://img.shields.io/badge/requires-Claude%20Code-orange" alt="Claude Code">
</p>

---

```
┌──────────────────────────────────────────────────────────────────┐
│                                                                  │
│  ✦CC✦  ▓▓▓▓▓▓░░░░  61%  ·  ▮▮▮▮▯  ·  23m  ·  +142 -38  ·  ♨5d  │
│                                                                  │
└──────────────────────────────────────────────────────────────────┘
```

A live HUD for [Claude Code](https://claude.ai/code) that shows context window fill, rate limit battery, session time, lines changed, streak, and compaction count. Renders in Claude Code's native status bar. No extra panes. No config files to learn. One install.

---

## install

### as a plugin (recommended)

In Claude Code:

```
/plugin marketplace add btrav/claude-mini-hud
/plugin install mini-hud@mini-hud
/reload-plugins
/mini-hud:setup
```

The plugin brings the usage-logging hook. Plugins can't set the status line themselves, so `/mini-hud:setup` adds one `statusLine` entry to `~/.claude/settings.json` (the old file is kept as `settings.json.bak`). It points at a small launcher in `~/.claude/claude-mini-hud/` that always runs the installed version, so you only run setup once. The plugin is called `mini-hud` because plugin names can't start with `claude-`.

To update: `claude plugin update mini-hud@mini-hud`, or turn on auto-update for the `mini-hud` marketplace under `/plugin` > Marketplaces.

To uninstall: `/mini-hud:setup remove`, then `/plugin uninstall mini-hud@mini-hud`.

Coming from `install.sh`? Run the steps above. Setup removes the old Stop hook from `settings.json` so turns aren't logged twice, and tells you which old files you can delete.

### with install.sh

```bash
git clone https://github.com/btrav/claude-mini-hud.git && cd claude-mini-hud && ./install.sh
```

Either way, to run `claude-hud-report` in your terminal, add the CLI tools to your PATH:

```bash
echo 'export PATH="$HOME/.claude/bin:$PATH"' >> ~/.zshrc && source ~/.zshrc
```

### upgrading an install.sh setup

```bash
cd claude-mini-hud && git pull && ./install.sh
```

`git pull` alone changes nothing: the scripts are copied into `~/.claude`, not linked. No restart needed. Open sessions pick up the new scripts on their next refresh. Reinstalling leaves `~/.claude/settings.json` untouched when it is already set up. If the plugin is installed, `install.sh` stops and tells you how to update the plugin instead.

**0.7.0:** Installs as a Claude Code plugin (`mini-hud`). `install.sh` still works. The report and share commands moved from `bin/` to `scripts/` in the repo; their installed location, `~/.claude/bin`, is unchanged.

**0.6.1:** The context bar turns amber at 60% and red at 80% (was 70% and 90%), since Claude Code now reports context against the auto-compact window and compacts at about 92%.

**0.6.0:** Fixes a 2-3x token overcount and adds cache tokens to the report. Rows logged before 0.6.0 stay overcounted, so reports that cover them show a note until they age out.

---

## what you're looking at

```
  ✦CC✦  ▓▓▓▓▓▓░░░░  61%  ·  ▮▮▮▮▯  ·  23m  ·  +142 -38  ·  ♨5d  ·  ⟳2  ·  O4.8  ·  ▴hi  ·  ↯
  ────  ─────────────────  ─────────  ─────  ───────────  ────     ──     ────     ───    ─
  state    context bar       battery   time    code diff   streak  compacts model  effort fast
```

**Context bar.** Fills as the conversation grows, measured against your auto-compact window. On 1M-context models that window defaults to 400K tokens, so 100% means about 400K, not 1M. Amber from 60%, red from 80%. Claude Code auto-compacts at about 92%. Change the window with `/autocompact`, or compact early with `/compact`. Claude Code versions before 2.1.336 measured against the full window instead, so on those the bar reads lower.

**Battery.** Your 5-hour rate limit window. Drains over time. Goes amber at 24% remaining, red at 10%. Shows time until reset when low (`~1h 20m`).

**Code diff.** Lines added and removed in the current working directory since the session started.

**Streak.** Days in a row you've used Claude Code. Resets if you skip a day.

**Compaction counter.** Shows `⟳N` when Claude Code has auto-compacted the conversation to free up context. Useful signal for prompting style.

**Model.** The active model, abbreviated to tier and version (`O4.8` = Opus 4.8, `S4.6` = Sonnet 4.6, `H4.5` = Haiku 4.5). Set `CLAUDE_HUD_MODEL=0` to hide it.

**Effort.** The reasoning effort level: `▴lo`, `▴md`, `▴hi`, `▴xh`, `▴mx` (low / medium / high / xhigh / max). Tracks live `/effort` changes. Hidden when the model doesn't support the effort setting. Set `CLAUDE_HUD_EFFORT=0` to hide it.

**Fast mode.** Shows `↯` when fast mode is on (`/fast`). Hidden otherwise. Set `CLAUDE_HUD_FAST=0` to hide it.

**Callsign.** Reads session state at a glance:

```
  normal              warning             critical
  ✦CC✦                ◈CC◈                !CC!
  ▓▓░░░░░░░░  18%     ▓▓▓▓▓▓▓░░░  74%    ▓▓▓▓▓▓▓▓▓░  91%
  ▮▮▮▮▮               ▮▮▮▮▯ ~1h           ▮▮▮▯▯ ~22m
```

---

## themes

```bash
export CLAUDE_HUD_THEME=synthwave   # add to ~/.zshrc
```

```
  default    green, amber, red cascade
  synthwave  magenta, cyan, hot-pink
  ghost      all dim white/grey
  matrix     bright green, green, dim green
  blueprint  bright blue, blue, dim blue
  vaporwave  hot-pink, lavender, cyan
  lava-lamp  alternating magenta/green segments
```

### Custom colors

Override any theme's colors with ANSI escape codes:

```bash
export CLAUDE_HUD_C_LOW='\033[95m'
export CLAUDE_HUD_C_MID='\033[93m'
export CLAUDE_HUD_C_HIGH='\033[91m'
```

> `synthwave` and `vaporwave` use 256-color mode. Requires a terminal with 256-color support.

---

## flex your session

After a long session, run:

```bash
claude-hud-share
```

```
  ┌──────────────────────────────────┐
  │  ✦CC✦  claude-mini-hud           │
  ├──────────────────────────────────┤
  │  ctx   ▓▓▓▓▓▓▓░░░  74%          │
  │  time  1h 43m                    │
  │  lines +312 -47                  │
  │  ♨ 12 day streak                 │
  │  claude-opus-4-8                 │
  ├──────────────────────────────────┤
  │  github.com/btrav/claude-mini-hud│
  └──────────────────────────────────┘
```

The card shows your most recently active session: whichever window refreshed its status line last.

`claude-hud-share --copy` copies plain-text to clipboard. `claude-hud-share --markdown` outputs a formatted block for Twitter, LinkedIn, or Slack.

---

## notifications

Get a macOS notification when your rate limit drops below a threshold:

```bash
export CLAUDE_HUD_NOTIFY_PCT=15   # default is 10
export CLAUDE_HUD_NOTIFY=0        # disable entirely
```

---

## usage report

```bash
claude-hud-report            # last 7 days (default)
claude-hud-report --today
claude-hud-report --month
claude-hud-report --all
```

```
  ✦CC✦  claude-mini-hud · Last 7 days
  ─────────────────────────────
  Sessions:   12
  Tokens in:  41.1M  (1.4K new · 39.8M cache read · 1.3M cache write)
  Tokens out: 48.9K
  Peak ctx:   89%
  Models:     claude-opus-4-8 (11), claude-sonnet-4-6 (1)
  ─────────────────────────────
```

"New" is input sent without caching. "Cache read" is context re-read from the prompt cache each turn. It is usually most of the total and is billed at a fraction of the new-input rate. `--all` covers what is still in the log: once the log passes 10,000 rows it moves to `usage-log.jsonl.1`, so 10,000 to 20,000 rows are kept.

---

## does it add latency?

The status line runs after every Claude response, not during. It reads a JSON payload, does bash arithmetic, writes one line. Under 30ms on a modern Mac. You won't notice it.

---

## requirements

- [Claude Code](https://claude.ai/code)
- [jq](https://jqlang.github.io/jq/) (`brew install jq`)
- bash

---

## manual install

1. Copy `statusline.sh` → `~/.claude/statusline.sh` (executable)
2. Copy `hooks/log-usage.sh` → `~/.claude/hooks/log-usage.sh` (executable)
3. Copy `scripts/claude-hud-report` and `scripts/claude-hud-share` → `~/.claude/bin/` (executable)
4. Add to `~/.claude/settings.json`:

```json
{
  "statusLine": {
    "type": "command",
    "command": "/Users/yourname/.claude/statusline.sh"
  },
  "hooks": {
    "Stop": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "/Users/yourname/.claude/hooks/log-usage.sh"
          }
        ]
      }
    ]
  }
}
```

---

## debugging

If the usage log shows zero tokens, enable debug mode:

```bash
export CLAUDE_HUD_DEBUG=1
```

Raw Stop hook data appends to `~/.claude/hud-debug.jsonl`. Inspect with `cat ~/.claude/hud-debug.jsonl | jq .`

> The Claude Code Stop hook doesn't carry cost or context data, only session metadata. Token counts are parsed from the session transcript. Fields like `cost_usd` and `lines_added` are null in the log for this reason.

---

## uninstall

```bash
./uninstall.sh
```

Removes scripts and cleans `~/.claude/settings.json` without touching your other hooks or settings. Usage log at `~/.claude/usage-log.jsonl` is preserved.
