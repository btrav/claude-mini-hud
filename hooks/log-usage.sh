#!/usr/bin/env bash
# claude-mini-hud Stop hook
# Fires after every assistant turn. Appends one row with the session's running
# totals to ~/.claude/usage-log.jsonl. claude-hud-report reads the latest row
# per session, so rows are cumulative on purpose.
#
# Note: The Stop hook payload contains session metadata but NOT cost, context,
# or rate limit data. Token counts are parsed from the session transcript.
#
# Debug mode: set CLAUDE_HUD_DEBUG=1 to dump raw stdin to ~/.claude/hud-debug.jsonl

LOG="$HOME/.claude/usage-log.jsonl"
DEBUG_LOG="$HOME/.claude/hud-debug.jsonl"
STATE_DIR="$HOME/.claude/hud-state"
GLOBAL_STATE="$HOME/.claude/hud-state.tsv"
SID_RE='^[A-Za-z0-9-]{1,64}$'
ROTATE_AT=${CLAUDE_HUD_ROTATE_AT:-10000}

# Values read from files or transcripts go into --argjson and bash arithmetic,
# so anything that is not a plain non-negative integer is replaced.
is_uint() { [[ $1 =~ ^[0-9]+$ ]]; }
is_uint "$ROTATE_AT" || ROTATE_AT=10000

input=$(cat 2>/dev/null)
[[ -z "$input" ]] && exit 0
echo "$input" | jq -e . >/dev/null 2>&1 || exit 0

# ── Plugin install ───────────────────────────────────────────────────────────
# When run as a plugin hook, record which version folder is current so the
# status line launcher follows updates. If install.sh's own Stop hook is also
# in settings.json, let that one log, so a turn isn't logged twice.
if [[ -n "${CLAUDE_PLUGIN_ROOT:-}" && -f "$CLAUDE_PLUGIN_ROOT/statusline.sh" ]]; then
  settings="$HOME/.claude/settings.json"
  if [[ -f "$settings" ]] && grep -qF "$HOME/.claude/hooks/log-usage.sh" "$settings" 2>/dev/null; then
    exit 0
  fi
  hud_dir="$HOME/.claude/claude-mini-hud"
  if [[ -d "$hud_dir" && ! -L "$hud_dir" ]]; then
    current=""
    [[ -r "$hud_dir/plugin-root" ]] && IFS= read -r current < "$hud_dir/plugin-root"
    if [[ "$current" != "$CLAUDE_PLUGIN_ROOT" ]]; then
      printf '%s\n' "$CLAUDE_PLUGIN_ROOT" > "$hud_dir/plugin-root.$$" 2>/dev/null \
        && mv -f "$hud_dir/plugin-root.$$" "$hud_dir/plugin-root" 2>/dev/null
    fi
  fi
fi

# ── Debug mode ───────────────────────────────────────────────────────────────
if [[ "${CLAUDE_HUD_DEBUG:-0}" == "1" ]]; then
  jq -c --arg ts "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '. + {_debug_ts: $ts}' <<< "$input" >> "$DEBUG_LOG" 2>/dev/null
fi

# ── Extract session metadata ──────────────────────────────────────────────────
session_id=$(jq -r '.session_id // "" | strings' <<< "$input" 2>/dev/null)
transcript=$(jq -r '.transcript_path // "" | strings' <<< "$input" 2>/dev/null)
valid_sid=0
[[ $session_id =~ $SID_RE ]] && valid_sid=1

# ── Parse token data from transcript ─────────────────────────────────────────
# One API reply is stored as several transcript records (one per content
# block) that repeat the same usage, so each message.id is counted once.
# A line filter narrows the transcript to assistant records before jq:
# transcripts can exceed 1 GB, almost all of it tool output, and slurping that
# every turn takes seconds and gigabytes. jq re-checks .type, so the filter
# only has to keep every assistant record, not reject every other line.
# perl is used when present: on a 1.1 GB transcript it took 0.5 s where macOS
# BSD grep took 7.4 s (BSD grep is slow on very long lines).
filter_assistant() {
  if command -v perl >/dev/null 2>&1; then
    perl -ne 'print if index($_, q{"type":"assistant"}) >= 0' "$1"
  else
    LC_ALL=C grep -F '"type":"assistant"' "$1"
  fi
}
tokens_in=0; tokens_out=0; cache_read=0; cache_create=0; model=""

if [[ -n "$transcript" && -f "$transcript" ]]; then
  IFS=$'\t' read -r tokens_in tokens_out cache_read cache_create model <<< "$(
    filter_assistant "$transcript" 2>/dev/null |
    jq -rs '
      def n: if type == "number" and . >= 0 then floor else 0 end;
      [.[] | select(type == "object" and .type == "assistant" and (.message | type) == "object")] as $a |
      # Model comes from the unsorted records: unique_by sorts by id.
      ([$a[] | .message.model | strings | select(. != "")] | last // "") as $m |
      [$a | unique_by(.message.id // .uuid)[] | .message.usage | objects] as $u |
      [
        ([$u[] | .input_tokens                | n] | add // 0),
        ([$u[] | .output_tokens               | n] | add // 0),
        ([$u[] | .cache_read_input_tokens     | n] | add // 0),
        ([$u[] | .cache_creation_input_tokens | n] | add // 0),
        ($m | explode | map(select(. >= 32 and . != 127)) | implode)
      ] | @tsv
    ' 2>/dev/null
  )"
fi

is_uint "$tokens_in"    || tokens_in=0
is_uint "$tokens_out"   || tokens_out=0
is_uint "$cache_read"   || cache_read=0
is_uint "$cache_create" || cache_create=0

# ── Pull ctx_pct, duration, and lines from statusline state ──────────────────
# The Stop hook payload doesn't carry these, but the statusline writes them
# after every render: per session in hud-state/<session_id>.tsv, and the most
# recent render in hud-state.tsv. The global file is the fallback for sessions
# that started before per-session state existed. Values are used only when
# the cached session_id matches this Stop event.
ctx_pct=0; duration_ms=0; lines_added=null; lines_removed=null
state_line=""
if (( valid_sid )) && [[ -f "$STATE_DIR/$session_id.tsv" ]]; then
  read -r state_line < "$STATE_DIR/$session_id.tsv" 2>/dev/null
elif [[ -f "$GLOBAL_STATE" ]]; then
  read -r state_line < "$GLOBAL_STATE" 2>/dev/null
fi
# Tabs are whitespace to `read`, so empty fields would collapse and shift the
# columns. A non-whitespace separator keeps them in place.
state_line=${state_line//$'\t'/$'\x1f'}
IFS=$'\x1f' read -r s_ctx _ s_dur s_la s_lr _ _ _ _ s_sid _ <<< "$state_line"
if [[ -n "$session_id" && "${s_sid:-}" == "$session_id" ]]; then
  is_uint "$s_ctx" && ctx_pct=$s_ctx
  is_uint "$s_dur" && duration_ms=$s_dur
  is_uint "$s_la"  && lines_added=$s_la
  is_uint "$s_lr"  && lines_removed=$s_lr
fi

# ── Append log record ─────────────────────────────────────────────────────────
# One short write in append mode, so concurrent hooks don't interleave rows.
jq -nc \
  --argjson ts "$(date +%s)" \
  --arg session_id "$session_id" \
  --argjson tokens_in "$tokens_in" \
  --argjson tokens_out "$tokens_out" \
  --argjson cache_read "$cache_read" \
  --argjson cache_create "$cache_create" \
  --argjson ctx_pct "$ctx_pct" \
  --argjson duration_ms "$duration_ms" \
  --argjson lines_added "$lines_added" \
  --argjson lines_removed "$lines_removed" \
  --arg model "$model" \
  '{
    ts:            $ts,
    session_id:    $session_id,
    tokens_in:     $tokens_in,
    tokens_out:    $tokens_out,
    cache_read:    $cache_read,
    cache_create:  $cache_create,
    cost_usd:      null,
    lines_added:   $lines_added,
    lines_removed: $lines_removed,
    ctx_pct:       $ctx_pct,
    ctx_basis:     "autocompact",
    duration_ms:   $duration_ms,
    model:         $model
  }' >> "$LOG" 2>/dev/null

# ── Rotate log past ROTATE_AT lines ──────────────────────────────────────────
# Rename instead of rewrite: mv is atomic, and a hook still appending to the
# old file lands in .1 instead of being lost. The mkdir lock stops two hooks
# from both rotating; the count is re-checked inside it so a second hook
# doesn't rename the fresh log over .1. A lock older than a minute was left
# by a killed hook and is cleared.
line_count=$(wc -l < "$LOG" 2>/dev/null)
line_count=${line_count//[^0-9]/}
if (( ${line_count:-0} > ROTATE_AT )); then
  LOCK="$LOG.lock"
  if [[ -d "$LOCK" && -n "$(find "$LOCK" -maxdepth 0 -mmin +1 2>/dev/null)" ]]; then
    rmdir "$LOCK" 2>/dev/null
  fi
  if mkdir "$LOCK" 2>/dev/null; then
    line_count=$(wc -l < "$LOG" 2>/dev/null)
    line_count=${line_count//[^0-9]/}
    if (( ${line_count:-0} > ROTATE_AT )); then
      mv -f "$LOG" "$LOG.1" 2>/dev/null
    fi
    rmdir "$LOCK" 2>/dev/null
  fi
fi

# ── Prune per-session state older than 7 days ────────────────────────────────
# -maxdepth 1 -type f: only plain files directly in the state dir, which also
# covers temp files left by an interrupted statusline write.
if [[ -d "$STATE_DIR" && ! -L "$STATE_DIR" ]]; then
  find "$STATE_DIR" -maxdepth 1 -type f -mtime +7 -delete 2>/dev/null
fi

exit 0
