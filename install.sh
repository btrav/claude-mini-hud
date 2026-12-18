#!/usr/bin/env bash
# claude-mini-hud installer
# Copies scripts to ~/.claude/ and patches ~/.claude/settings.json

set -euo pipefail

CLAUDE_DIR="$HOME/.claude"
SETTINGS="$CLAUDE_DIR/settings.json"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

VERSION=$(cat "$SCRIPT_DIR/VERSION" 2>/dev/null || echo "unknown")
echo "Installing claude-mini-hud v${VERSION}..."

# ── Check dependencies ────────────────────────────────────────────────────────
if ! command -v jq &>/dev/null; then
  echo "Error: jq is required but not installed."
  echo "Install it with: brew install jq"
  exit 1
fi

# ── Plugin install already present? ──────────────────────────────────────────
# Installed as the mini-hud plugin, the HUD updates through Claude Code. This
# script would point the status line at copies that never update.
PLUGINS_FILE="$CLAUDE_DIR/plugins/installed_plugins.json"
if [[ -f "$PLUGINS_FILE" ]] && jq -e '(.plugins // {}) | keys | any(startswith("mini-hud@"))' "$PLUGINS_FILE" >/dev/null 2>&1; then
  echo "claude-mini-hud is installed as the mini-hud plugin, so install.sh stopped."
  echo "  To update the plugin: claude plugin update mini-hud@mini-hud"
  echo "  To switch to install.sh: run /mini-hud:setup remove, then /plugin uninstall mini-hud@mini-hud"
  exit 1
fi

# ── Create dirs ───────────────────────────────────────────────────────────────
mkdir -p "$CLAUDE_DIR/hooks"
mkdir -p "$CLAUDE_DIR/bin"

# ── Copy scripts ──────────────────────────────────────────────────────────────
# Copy to a temp name and rename into place. bash reads a script while it
# runs it, so overwriting a hook or statusline that is mid-run in an open
# session could make it execute part of the new file. A rename leaves the
# running copy intact.
install_script() {
  local src="$1" dst="$2"
  cp "$src" "$dst.new.$$"
  chmod +x "$dst.new.$$"
  mv -f "$dst.new.$$" "$dst"
}
install_script "$SCRIPT_DIR/statusline.sh"          "$CLAUDE_DIR/statusline.sh"
install_script "$SCRIPT_DIR/hooks/log-usage.sh"     "$CLAUDE_DIR/hooks/log-usage.sh"
install_script "$SCRIPT_DIR/scripts/claude-hud-report"  "$CLAUDE_DIR/bin/claude-hud-report"
install_script "$SCRIPT_DIR/scripts/claude-hud-share"   "$CLAUDE_DIR/bin/claude-hud-share"

# Compaction state moved into ~/.claude/hud-state/ in v0.6.0.
rm -f "$CLAUDE_DIR/hud-compact"

echo "  Copied statusline.sh       → $CLAUDE_DIR/statusline.sh"
echo "  Copied log-usage.sh        → $CLAUDE_DIR/hooks/log-usage.sh"
echo "  Copied claude-hud-report   → $CLAUDE_DIR/bin/claude-hud-report"
echo "  Copied claude-hud-share    → $CLAUDE_DIR/bin/claude-hud-share"

# ── Patch settings.json ───────────────────────────────────────────────────────
statusline_cmd="$CLAUDE_DIR/statusline.sh"
hook_cmd="$CLAUDE_DIR/hooks/log-usage.sh"

if [[ ! -f "$SETTINGS" ]]; then
  echo "{}" > "$SETTINGS"
fi

# statusLine is merged, not replaced, so extra keys such as padding survive.
# The file is only written when the result differs from what is there, so a
# reinstall over a working setup leaves settings.json untouched. When it does
# change, the old file is kept as settings.json.bak, and the new content is
# written through the existing file so its permissions and any symlink
# (dotfiles setups) are kept.
SETTINGS_TMP="${SETTINGS}.hud.$$"
jq \
  --arg sl_cmd "$statusline_cmd" \
  --arg hook_cmd "$hook_cmd" \
  '
    .statusLine = (((.statusLine | objects) // {}) + {
      "type": "command",
      "command": $sl_cmd
    }) |
    if ([.hooks.Stop // [] | .[] | .hooks // [] | .[] | select(.command == $hook_cmd)] | length) == 0 then
      .hooks.Stop = (
        (.hooks.Stop // []) +
        [{
          "hooks": [{
            "type": "command",
            "command": $hook_cmd
          }]
        }]
      )
    else . end
  ' \
  "$SETTINGS" > "$SETTINGS_TMP"

if jq -e --slurpfile new "$SETTINGS_TMP" '. == $new[0]' "$SETTINGS" >/dev/null 2>&1; then
  rm -f "$SETTINGS_TMP"
  echo "  $SETTINGS already up to date, not changed"
else
  cp "$SETTINGS" "${SETTINGS}.bak"
  cat "$SETTINGS_TMP" > "$SETTINGS"
  rm -f "$SETTINGS_TMP"
  echo "  Patched $SETTINGS (previous version saved as ${SETTINGS}.bak)"
fi

# ── Add ~/.claude/bin to PATH hint ────────────────────────────────────────────
if [[ ":$PATH:" != *":$CLAUDE_DIR/bin:"* ]]; then
  case "${SHELL:-}" in
    */zsh)  rc="~/.zshrc" ;;
    */bash) rc="~/.bashrc" ;;
    *)      rc="your shell's rc file" ;;
  esac
  echo ""
  echo "  Tip: add claude-hud-report to your PATH:"
  echo "    echo 'export PATH=\"\$HOME/.claude/bin:\$PATH\"' >> $rc"
fi

echo ""
echo "Done. The HUD appears on the next status line refresh."
echo "Run 'claude-hud-report' for a usage summary."
