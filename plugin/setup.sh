#!/usr/bin/env bash
# claude-mini-hud plugin setup. Run by /mini-hud:setup.
#   setup.sh <plugin-root>            point the status line at the HUD
#   setup.sh <plugin-root> --remove   undo that, before /plugin uninstall
#
# A plugin can ship hooks but not a status line, so this writes the one
# statusLine entry into ~/.claude/settings.json. It points at a small
# launcher in ~/.claude/claude-mini-hud/ that finds the current plugin
# version, so updates don't need setup again.

set -euo pipefail

ROOT="${1:-}"
MODE="${2:-}"
CLAUDE_DIR="$HOME/.claude"
SETTINGS="$CLAUDE_DIR/settings.json"
HUD_DIR="$CLAUDE_DIR/claude-mini-hud"
LAUNCHER="$HUD_DIR/run"
MANUAL_HOOK="$CLAUDE_DIR/hooks/log-usage.sh"
WRAPPER_MARK="# claude-mini-hud plugin wrapper"

if ! command -v jq >/dev/null 2>&1; then
  echo "Error: jq is required. Install it with: brew install jq"
  exit 1
fi
if [[ ! -f "$ROOT/statusline.sh" || ! -f "$ROOT/plugin/run" ]]; then
  echo "Error: plugin files not found at '$ROOT'."
  exit 1
fi

# Writes settings.json only when the jq filter changes it. The old file is
# kept as settings.json.bak, and the new content goes through the existing
# file so its permissions and any symlink are kept.
update_settings() {
  local filter="$1"; shift
  [[ -f "$SETTINGS" ]] || echo "{}" > "$SETTINGS"
  local tmp="$SETTINGS.hud.$$"
  jq "$@" "$filter" "$SETTINGS" > "$tmp"
  if jq -e --slurpfile new "$tmp" '. == $new[0]' "$SETTINGS" >/dev/null 2>&1; then
    rm -f "$tmp"
    echo "  settings.json already up to date, not changed"
  else
    cp "$SETTINGS" "$SETTINGS.bak"
    cat "$tmp" > "$SETTINGS"
    rm -f "$tmp"
    echo "  Updated settings.json (previous version saved as settings.json.bak)"
  fi
}

write_file() { # dst, then content on stdin; atomic, executable
  cat > "$1.new.$$"
  chmod +x "$1.new.$$"
  mv -f "$1.new.$$" "$1"
}

if [[ "$MODE" == "--remove" ]]; then
  echo "Removing claude-mini-hud status line..."
  update_settings '
    if ((.statusLine.command? // "") | strings | contains($launcher)) then del(.statusLine) else . end
  ' --arg launcher "$LAUNCHER"
  for tool in claude-hud-report claude-hud-share; do
    f="$CLAUDE_DIR/bin/$tool"
    if [[ -f "$f" ]] && grep -qF "$WRAPPER_MARK" "$f"; then rm -f "$f"; fi
  done
  rm -rf "$HUD_DIR"
  echo ""
  echo "Done. To finish, run: /plugin uninstall mini-hud@mini-hud"
  echo "Your usage log (~/.claude/usage-log.jsonl) is kept."
  exit 0
fi

echo "Setting up claude-mini-hud $(cat "$ROOT/VERSION" 2>/dev/null || true)..."
mkdir -p "$HUD_DIR" "$CLAUDE_DIR/bin"
write_file "$LAUNCHER" < "$ROOT/plugin/run"
printf '%s\n' "$ROOT" > "$HUD_DIR/plugin-root.new.$$" && mv -f "$HUD_DIR/plugin-root.new.$$" "$HUD_DIR/plugin-root"
echo "  Launcher → $LAUNCHER"

# Terminal commands. Plugin bin/ is only on the PATH of Claude's own shell,
# so these small wrappers make the report work in your terminal too.
for tool in claude-hud-report claude-hud-share; do
  printf '#!/usr/bin/env bash\n%s\nexec "$HOME/.claude/claude-mini-hud/run" scripts/%s "$@"\n' "$WRAPPER_MARK" "$tool" \
    | write_file "$CLAUDE_DIR/bin/$tool"
done
echo "  Commands → $CLAUDE_DIR/bin/claude-hud-report, claude-hud-share"

# Point the status line at the launcher, keeping extra keys such as padding.
# If the HUD was installed with install.sh before, drop that copy's Stop hook:
# the plugin ships its own, and both would log every turn twice.
update_settings '
  .statusLine = (((.statusLine | objects) // {}) + {type: "command", command: $cmd}) |
  if .hooks.Stop then
    .hooks.Stop |= (map(.hooks |= map(select(.command != $manual))) | map(select((.hooks | length) > 0)))
    | if (.hooks.Stop | length) == 0 then del(.hooks.Stop) else . end
    | if (.hooks | length) == 0 then del(.hooks) else . end
  else . end
' --arg cmd "\"$LAUNCHER\" statusline.sh" --arg manual "$MANUAL_HOOK"

if [[ -f "$CLAUDE_DIR/statusline.sh" || -f "$MANUAL_HOOK" ]]; then
  echo ""
  echo "  Found files from an earlier install.sh setup. They're no longer used:"
  echo "    $CLAUDE_DIR/statusline.sh"
  echo "    $MANUAL_HOOK"
  echo "  You can delete them."
fi

if [[ ":$PATH:" != *":$CLAUDE_DIR/bin:"* ]]; then
  echo ""
  echo "  Tip: to run claude-hud-report in your terminal, add this to your shell config:"
  echo "    export PATH=\"\$HOME/.claude/bin:\$PATH\""
fi

echo ""
echo "Done. The HUD appears on the next status line refresh."
