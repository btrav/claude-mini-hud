---
name: setup
description: Point Claude Code's status line at claude-mini-hud, or remove it. Run after installing or to uninstall.
disable-model-invocation: true
argument-hint: "[remove]"
allowed-tools: Bash(bash "${CLAUDE_PLUGIN_ROOT}/plugin/setup.sh" *), Bash(bash "${CLAUDE_PLUGIN_ROOT}/plugin/setup.sh")
---

Run this command and nothing else. If the user's arguments are exactly `remove`, add `--remove` at the end:

```
bash "${CLAUDE_PLUGIN_ROOT}/plugin/setup.sh" "${CLAUDE_PLUGIN_ROOT}"
```

Arguments: $ARGUMENTS

Then show the user the script's output as it is. Don't edit settings.json or any other file yourself. If the script fails, show its error and stop.
