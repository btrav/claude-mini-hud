#!/usr/bin/env bash
# claude-mini-hud smoke tests
# Pipes known JSON fixtures into statusline.sh and checks output

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STATUS="$SCRIPT_DIR/statusline.sh"
PASS=0; FAIL=0

# Isolate tests from the real ~/.claude directory
TEST_HOME=$(mktemp -d)
mkdir -p "$TEST_HOME/.claude"
export HOME="$TEST_HOME"
export CLAUDE_HUD_NOTIFY=0

cleanup() {
  rm -rf "$TEST_HOME"
}
trap cleanup EXIT

assert_contains() {
  local label="$1" output="$2" expected="$3"
  # Strip ANSI codes for matching
  local plain
  plain=$(printf '%b' "$output" | sed 's/\x1b\[[0-9;]*m//g')
  if [[ "$plain" == *"$expected"* ]]; then
    echo "  PASS  $label"
    PASS=$(( PASS + 1 ))
  else
    echo "  FAIL  $label: expected '$expected' in: $plain"
    FAIL=$(( FAIL + 1 ))
  fi
}

assert_not_contains() {
  local label="$1" output="$2" unexpected="$3"
  local plain
  plain=$(printf '%b' "$output" | sed 's/\x1b\[[0-9;]*m//g')
  if [[ "$plain" != *"$unexpected"* ]]; then
    echo "  PASS  $label"
    PASS=$(( PASS + 1 ))
  else
    echo "  FAIL  $label: unexpected '$unexpected' in: $plain"
    FAIL=$(( FAIL + 1 ))
  fi
}

assert_eq() {
  local label="$1" actual="$2" expected="$3"
  if [[ "$actual" == "$expected" ]]; then
    echo "  PASS  $label"
    PASS=$(( PASS + 1 ))
  else
    echo "  FAIL  $label: expected '$expected', got '$actual'"
    FAIL=$(( FAIL + 1 ))
  fi
}

run_status() {
  # Reset compact/streak state before each run to avoid cross-test interference
  rm -f "$HOME/.claude/hud-compact" "$HOME/.claude/hud-streak"
  echo "$1" | CLAUDE_HUD_THEME="${2:-default}" bash "$STATUS" 2>/dev/null
}

echo "Running claude-mini-hud smoke tests..."
echo ""

# ── Test 1: Basic output with low context ────────────────────────────────────
fixture='{"context_window":{"used_percentage":25},"rate_limits":{"five_hour":{"used_percentage":10}},"cost":{"total_duration_ms":300000,"total_lines_added":5,"total_lines_removed":2},"model":{"display_name":"Claude Opus 4"}}'
out=$(run_status "$fixture")

assert_contains "callsign normal" "$out" "✦CC✦"
assert_contains "ctx percentage" "$out" "25%"
assert_contains "duration 5m" "$out" "5m"
assert_contains "lines added" "$out" "+5"
assert_contains "lines removed" "$out" "-2"

# ── Test 2: Warning state at 75% context ─────────────────────────────────────
fixture='{"context_window":{"used_percentage":75},"rate_limits":{"five_hour":{"used_percentage":5}},"cost":{"total_duration_ms":60000},"model":{"display_name":"Claude"}}'
out=$(run_status "$fixture")

assert_contains "callsign warning" "$out" "◈CC◈"
assert_contains "ctx 75%" "$out" "75%"

# ── Test 3: Critical state at 95% context ────────────────────────────────────
fixture='{"context_window":{"used_percentage":95},"rate_limits":{"five_hour":{"used_percentage":5}},"cost":{"total_duration_ms":60000},"model":{"display_name":"Claude"}}'
out=$(run_status "$fixture")

assert_contains "callsign critical" "$out" "!CC!"

# ── Test 3b: threshold edges (amber from 60%, red from 80%) ─────────────────
for pair in "59:✦CC✦" "60:◈CC◈" "79:◈CC◈" "80:!CC!"; do
  pct=${pair%%:*}; want=${pair#*:}
  fixture='{"context_window":{"used_percentage":'$pct'},"rate_limits":{"five_hour":{"used_percentage":5}},"cost":{"total_duration_ms":60000},"model":{"display_name":"Claude"}}'
  out=$(run_status "$fixture")
  assert_contains "callsign at ${pct}%" "$out" "$want"
done

# ── Test 4: Battery thresholds ───────────────────────────────────────────────
# 1% used = 99% remaining = 5 bars
fixture='{"context_window":{"used_percentage":10},"rate_limits":{"five_hour":{"used_percentage":1}},"cost":{"total_duration_ms":60000},"model":{"display_name":"Claude"}}'
out=$(run_status "$fixture")
assert_contains "battery 5 bars" "$out" "▮▮▮▮▮"

# 60% used = 40% remaining = 2 bars
fixture='{"context_window":{"used_percentage":10},"rate_limits":{"five_hour":{"used_percentage":60}},"cost":{"total_duration_ms":60000},"model":{"display_name":"Claude"}}'
out=$(run_status "$fixture")
assert_contains "battery 2 bars" "$out" "▮▮▯▯▯"

# 95% used = 5% remaining = 0 bars
fixture='{"context_window":{"used_percentage":10},"rate_limits":{"five_hour":{"used_percentage":95}},"cost":{"total_duration_ms":60000},"model":{"display_name":"Claude"}}'
out=$(run_status "$fixture")
assert_contains "battery 0 bars" "$out" "▯▯▯▯▯"

# ── Test 5: No diff when zero lines ──────────────────────────────────────────
fixture='{"context_window":{"used_percentage":10},"rate_limits":{"five_hour":{"used_percentage":5}},"cost":{"total_duration_ms":60000,"total_lines_added":0,"total_lines_removed":0},"model":{"display_name":"Claude"}}'
out=$(run_status "$fixture")
assert_not_contains "no diff at zero" "$out" "+0"

# ── Test 6: Duration formatting ──────────────────────────────────────────────
# 90 minutes = 1h 30m
fixture='{"context_window":{"used_percentage":10},"rate_limits":{"five_hour":{"used_percentage":5}},"cost":{"total_duration_ms":5400000},"model":{"display_name":"Claude"}}'
out=$(run_status "$fixture")
assert_contains "duration 1h30m" "$out" "1h 30m"

# ── Test 7: Empty/invalid input ──────────────────────────────────────────────
out=$(run_status "")
assert_eq "empty input prints nothing" "$out" ""

out=$(run_status "not json")
assert_eq "bad json prints nothing" "$out" ""

# ── Test 8: Themes produce output ────────────────────────────────────────────
fixture='{"context_window":{"used_percentage":50},"rate_limits":{"five_hour":{"used_percentage":20}},"cost":{"total_duration_ms":120000},"model":{"display_name":"Claude"}}'
for theme in default synthwave ghost matrix blueprint vaporwave lava-lamp; do
  out=$(run_status "$fixture" "$theme")
  assert_contains "theme $theme renders" "$out" "50%"
done

# ── Test 8b: Model tag abbreviation and toggle ───────────────────────────────
fixture='{"context_window":{"used_percentage":50},"rate_limits":{"five_hour":{"used_percentage":20}},"cost":{"total_duration_ms":120000},"model":{"display_name":"Opus 4.8"}}'
out=$(run_status "$fixture")
assert_contains "model tag Opus 4.8 → O4.8" "$out" "O4.8"

fixture='{"context_window":{"used_percentage":50},"rate_limits":{"five_hour":{"used_percentage":20}},"cost":{"total_duration_ms":120000},"model":{"display_name":"Sonnet 4.6"}}'
out=$(run_status "$fixture")
assert_contains "model tag Sonnet 4.6 → S4.6" "$out" "S4.6"

# Toggle off
rm -f "$HOME/.claude/hud-compact" "$HOME/.claude/hud-streak"
out=$(echo "$fixture" | CLAUDE_HUD_MODEL=0 bash "$STATUS" 2>/dev/null)
assert_not_contains "model tag hidden when CLAUDE_HUD_MODEL=0" "$out" "S4.6"

# ── Test 8c: Effort tag abbreviation and toggle ──────────────────────────────
fixture='{"context_window":{"used_percentage":50},"rate_limits":{"five_hour":{"used_percentage":20}},"cost":{"total_duration_ms":120000},"model":{"display_name":"Opus 4.8"},"effort":{"level":"high"}}'
out=$(run_status "$fixture")
assert_contains "effort high → ▴hi" "$out" "▴hi"

fixture='{"context_window":{"used_percentage":50},"rate_limits":{"five_hour":{"used_percentage":20}},"cost":{"total_duration_ms":120000},"model":{"display_name":"Opus 4.8"},"effort":{"level":"xhigh"}}'
out=$(run_status "$fixture")
assert_contains "effort xhigh → ▴xh" "$out" "▴xh"

# Absent effort field → no effort tag
fixture='{"context_window":{"used_percentage":50},"rate_limits":{"five_hour":{"used_percentage":20}},"cost":{"total_duration_ms":120000},"model":{"display_name":"Opus 4.8"}}'
out=$(run_status "$fixture")
assert_not_contains "no effort tag when field absent" "$out" "▴"

# Toggle off
rm -f "$HOME/.claude/hud-compact" "$HOME/.claude/hud-streak"
fixture='{"context_window":{"used_percentage":50},"rate_limits":{"five_hour":{"used_percentage":20}},"cost":{"total_duration_ms":120000},"model":{"display_name":"Opus 4.8"},"effort":{"level":"high"}}'
out=$(echo "$fixture" | CLAUDE_HUD_EFFORT=0 bash "$STATUS" 2>/dev/null)
assert_not_contains "effort tag hidden when CLAUDE_HUD_EFFORT=0" "$out" "▴hi"

# ── Test 8d: Fast mode badge and toggle ──────────────────────────────────────
fixture='{"context_window":{"used_percentage":50},"rate_limits":{"five_hour":{"used_percentage":20}},"cost":{"total_duration_ms":120000},"model":{"display_name":"Opus 4.8"},"fast_mode":true}'
out=$(run_status "$fixture")
assert_contains "fast mode on → ↯" "$out" "↯"

# Fast mode off → no badge
fixture='{"context_window":{"used_percentage":50},"rate_limits":{"five_hour":{"used_percentage":20}},"cost":{"total_duration_ms":120000},"model":{"display_name":"Opus 4.8"},"fast_mode":false}'
out=$(run_status "$fixture")
assert_not_contains "no fast badge when off" "$out" "↯"

# Fast mode absent → no badge
fixture='{"context_window":{"used_percentage":50},"rate_limits":{"five_hour":{"used_percentage":20}},"cost":{"total_duration_ms":120000},"model":{"display_name":"Opus 4.8"}}'
out=$(run_status "$fixture")
assert_not_contains "no fast badge when field absent" "$out" "↯"

# Toggle off
rm -f "$HOME/.claude/hud-compact" "$HOME/.claude/hud-streak"
fixture='{"context_window":{"used_percentage":50},"rate_limits":{"five_hour":{"used_percentage":20}},"cost":{"total_duration_ms":120000},"model":{"display_name":"Opus 4.8"},"fast_mode":true}'
out=$(echo "$fixture" | CLAUDE_HUD_FAST=0 bash "$STATUS" 2>/dev/null)
assert_not_contains "fast badge hidden when CLAUDE_HUD_FAST=0" "$out" "↯"

# ── Test 9: State file includes session_id (10th col) ────────────────────────
fixture='{"session_id":"abc-123","context_window":{"used_percentage":42},"rate_limits":{"five_hour":{"used_percentage":10}},"cost":{"total_duration_ms":300000},"model":{"display_name":"Claude"}}'
run_status "$fixture" >/dev/null
state=$(cat "$HOME/.claude/hud-state.tsv" 2>/dev/null)
assert_contains "state file persists session_id" "$state" "abc-123"

# ── Test 10: claude-hud-report aggregates per-session, not per-row ───────────
# Simulates the real bug: Stop hook fires N times per session with cumulative
# token counts. Summing all rows would over-count; max-per-session is correct.
REPORT="$SCRIPT_DIR/scripts/claude-hud-report"
LOG="$HOME/.claude/usage-log.jsonl"
now_ts=$(date +%s)

# Session A: 3 cumulative rows, peaks at 1000 in / 500 out / 80% ctx / 10min
# Session B: 2 cumulative rows, peaks at  400 in / 200 out / 50% ctx /  5min
cat > "$LOG" <<EOF
{"ts":$now_ts,"session_id":"A","tokens_in":300,"tokens_out":150,"ctx_pct":30,"duration_ms":120000,"model":"claude-opus-4-8"}
{"ts":$now_ts,"session_id":"A","tokens_in":700,"tokens_out":350,"ctx_pct":60,"duration_ms":360000,"model":"claude-opus-4-8"}
{"ts":$now_ts,"session_id":"A","tokens_in":1000,"tokens_out":500,"ctx_pct":80,"duration_ms":600000,"model":"claude-opus-4-8"}
{"ts":$now_ts,"session_id":"B","tokens_in":200,"tokens_out":100,"ctx_pct":25,"duration_ms":120000,"model":"claude-sonnet-4-6"}
{"ts":$now_ts,"session_id":"B","tokens_in":400,"tokens_out":200,"ctx_pct":50,"duration_ms":300000,"model":"claude-sonnet-4-6"}
EOF

out=$(bash "$REPORT" --today 2>/dev/null)
# Correct totals: 2 sessions, 1400 in (1000+400), 700 out (500+200), peak 80%, 15m total
assert_contains "report sessions count"    "$out" "Sessions:   2"
assert_contains "report tokens in (latest-then-sum)"  "$out" "Tokens in:  1.4K  (1.4K new · 0 cache read · 0 cache write)"
assert_contains "report tokens out (latest-then-sum)" "$out" "Tokens out: 700"
assert_contains "report peak ctx"           "$out" "Peak ctx:   80%"
assert_contains "report total time"         "$out" "Total time: 15m"
# Negative check: naive row-sum would give 2600 for tokens_in (300+700+1000+200+400)
assert_not_contains "report does not over-count tokens" "$out" "Tokens in:  2.6K"
assert_contains "report flags pre-0.6 rows" "$out" "before v0.6.0"

rm -f "$LOG"

# ── Test 11: report uses latest row, keeps peak ctx as max, reads .1 ─────────
# All rows share one ts, so "latest" must mean file order. Session A's ctx
# drops after a compaction; peak must still be 90. Session C lives in the
# rotated file. A garbled line (from an old rotation race) is skipped.
cat > "$LOG.1" <<EOF
{"ts":$now_ts,"session_id":"C","tokens_in":100,"tokens_out":100,"cache_read":0,"cache_create":0,"ctx_pct":10,"duration_ms":60000,"model":"m"}
EOF
cat > "$LOG" <<EOF
{"ts":$now_ts,"session_id":"A","tokens_in":300,"tokens_out":150,"cache_read":1000,"cache_create":100,"ctx_pct":30,"duration_ms":60000,"model":"m"}
{"ts":$now_ts,"session_id":"A","tokens_in":700,"tokens_out":350,"cache_read":3000,"cache_create":150,"ctx_pct":90,"duration_ms":120000,"model":"m"}
{"ts":$now_ts,"session_id":"A","tok
{"ts":$now_ts,"session_id":"A","tokens_in":1000,"tokens_out":500,"cache_read":5000,"cache_create":200,"ctx_pct":40,"duration_ms":180000,"model":"m"}
{"ts":$now_ts,"session_id":"B","tokens_in":400,"tokens_out":200,"ctx_pct":50,"duration_ms":60000,"model":"m"}
EOF
out=$(bash "$REPORT" --today 2>/dev/null)
# in: 1000+400+100 new, 5000 read, 200 write = 6700
assert_contains "report reads rotated log"       "$out" "Sessions:   3"
assert_contains "report latest row + cache"      "$out" "Tokens in:  6.7K  (1.5K new · 5K cache read · 200 cache write)"
assert_contains "report tokens out latest row"   "$out" "Tokens out: 800"
assert_contains "report peak ctx stays max"      "$out" "Peak ctx:   90%"

# New rows only: no pre-0.6 note
grep -v '"session_id":"B"' "$LOG" > "$LOG.tmp"; mv "$LOG.tmp" "$LOG"
out=$(bash "$REPORT" --today 2>/dev/null)
assert_not_contains "no pre-0.6 note on new rows" "$out" "before v0.6.0"
assert_contains "old ctx note on rows without ctx_basis" "$out" "before v0.6.1"
sed 's/"ctx_pct"/"ctx_basis":"autocompact","ctx_pct"/' "$LOG" > "$LOG.tmp"; mv "$LOG.tmp" "$LOG"
rm -f "$LOG.1"
out=$(bash "$REPORT" --today 2>/dev/null)
assert_not_contains "no old ctx note on new rows" "$out" "before v0.6.1"
rm -f "$LOG" "$LOG.1"

# ── Stop hook fixtures ───────────────────────────────────────────────────────
HOOK="$SCRIPT_DIR/hooks/log-usage.sh"
STATE_DIR="$HOME/.claude/hud-state"
FX="$TEST_HOME/fixtures"; mkdir -p "$FX"

run_hook() {
  # $1 session_id, $2 transcript path
  printf '{"session_id":"%s","transcript_path":"%s"}' "$1" "$2" | bash "$HOOK" 2>/dev/null
}
last_row() { tail -n 1 "$LOG" | jq -r "$1"; }

# ── Test 12: hook counts each message.id once and includes cache tokens ──────
# msg_b is written first with an older model; unique_by sorts by id, so the
# model has to come from file order. A record with no id is counted by uuid.
# A string token value counts as 0. A user record whose text contains the
# grep pattern must not count.
cat > "$FX/t1.jsonl" <<'EOF'
{"type":"user","uuid":"u0","toolUseResult":{"type":"assistant","message":{"id":"msg_x","usage":{"input_tokens":5000,"output_tokens":5000}}}}
{"type":"assistant","uuid":"r1","message":{"id":"msg_b","model":"model-old","usage":{"input_tokens":10,"output_tokens":100,"cache_read_input_tokens":1000,"cache_creation_input_tokens":50}}}
{"type":"assistant","uuid":"r2","message":{"id":"msg_b","model":"model-old","usage":{"input_tokens":10,"output_tokens":100,"cache_read_input_tokens":1000,"cache_creation_input_tokens":50}}}
{"type":"assistant","uuid":"r3","message":{"id":"msg_b","model":"model-old","usage":{"input_tokens":10,"output_tokens":100,"cache_read_input_tokens":1000,"cache_creation_input_tokens":50}}}
{"type":"assistant","uuid":"r4","message":{"id":"msg_c","model":"model-old","usage":{"input_tokens":"999","output_tokens":0}}}
{"type":"assistant","uuid":"r5","message":{"model":"model-old","usage":{"input_tokens":1,"output_tokens":1}}}
{"type":"assistant","uuid":"r6","message":{"id":"msg_a","model":"claude new model","usage":{"input_tokens":5,"output_tokens":20,"cache_read_input_tokens":2000,"cache_creation_input_tokens":0}}}
{"type":"assistant","uuid":"r7","message":{"id":"msg_a","model":"claude new model","usage":{"input_tokens":5,"output_tokens":20,"cache_read_input_tokens":2000,"cache_creation_input_tokens":0}}}
EOF
run_hook "sess-1" "$FX/t1.jsonl"
assert_eq "hook dedupes input tokens"    "$(last_row .tokens_in)"    "16"
assert_eq "hook dedupes output tokens"   "$(last_row .tokens_out)"   "121"
assert_eq "hook logs cache reads"        "$(last_row .cache_read)"   "3000"
assert_eq "hook logs cache writes"       "$(last_row .cache_create)" "50"
assert_eq "hook logs ctx basis"          "$(last_row .ctx_basis)"    "autocompact"
assert_eq "hook model from file order, spaces kept" "$(last_row .model)" "claude new model"

# ── Test 13: two sessions don't overwrite each other's state ─────────────────
s1='{"session_id":"sess-1","context_window":{"used_percentage":42},"rate_limits":{"five_hour":{"used_percentage":10}},"cost":{"total_duration_ms":300000,"total_lines_added":7,"total_lines_removed":3},"model":{"display_name":"Claude"}}'
s2='{"session_id":"sess-2","context_window":{"used_percentage":11},"rate_limits":{"five_hour":{"used_percentage":10}},"cost":{"total_duration_ms":60000},"model":{"display_name":"Claude"}}'
run_status "$s1" >/dev/null
run_status "$s2" >/dev/null
run_hook "sess-1" "$FX/t1.jsonl"
assert_eq "hook reads own session ctx"      "$(last_row .ctx_pct)"     "42"
assert_eq "hook reads own session duration" "$(last_row .duration_ms)" "300000"
assert_eq "hook reads own session lines"    "$(last_row .lines_added)" "7"
state=$(cat "$HOME/.claude/hud-state.tsv")
assert_contains "global state is last render" "$state" "sess-2"
mode=$(stat -f '%Lp' "$STATE_DIR" 2>/dev/null || stat -c '%a' "$STATE_DIR")
assert_eq "state dir is private" "$mode" "700"

# ── Test 14: compaction counter is per session ───────────────────────────────
# Alternating between a session at 80% and one at 20% used to count a
# compaction on every switch. A real drop in one session still counts.
mk() { printf '{"session_id":"%s","context_window":{"used_percentage":%s},"rate_limits":{"five_hour":{"used_percentage":10}},"cost":{"total_duration_ms":60000},"model":{"display_name":"Claude"}}' "$1" "$2"; }
run_status "$(mk cmp-a 80)" >/dev/null
run_status "$(mk cmp-b 20)" >/dev/null
out=$(run_status "$(mk cmp-a 80)")
assert_not_contains "no false compaction across sessions" "$out" "⟳"
out=$(run_status "$(mk cmp-a 30)")
assert_contains "real compaction counted" "$out" "⟳1"
out=$(run_status "$(mk cmp-b 20)")
assert_not_contains "other session's count unaffected" "$out" "⟳"

# ── Test 15: session_id is validated before it becomes a path ────────────────
state_before=$(find "$STATE_DIR" -type f | wc -l | tr -d ' ')
for bad in "../escape" "" "a/b" "$(printf 'x%.0s' $(seq 1 65))"; do
  run_status "$(mk "$bad" 50)" >/dev/null
  run_hook "$bad" "$FX/t1.jsonl"
done
if [[ -e "$HOME/.claude/escape.tsv" || -e "$STATE_DIR/a" ]]; then escaped=yes; else escaped=no; fi
assert_eq "bad session ids write nothing outside state dir" "$escaped" "no"
new_state=$(find "$STATE_DIR" -type f | wc -l | tr -d ' ')
assert_eq "bad session ids create no state files" "$new_state" "$state_before"

# ── Test 16: values in state files are never run as code ─────────────────────
# Bash arithmetic evaluates a variable's contents, so a value like a[$(cmd)]
# runs cmd. Every file the scripts read gets an injected value; the marker
# file must never appear.
MARK="$TEST_HOME/injected"
INJ='a[$(touch '"$MARK"')]'
printf '%s %s\n' "$(date +%Y-%m-%d)" "$INJ" > "$HOME/.claude/hud-streak"
printf '%s\n' "$INJ" > "$HOME/.claude/hud-notify-state"
printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$INJ" "$INJ" "$INJ" "$INJ" "$INJ" "$INJ" "$INJ" "m" "$INJ" "inj-1" "" > "$STATE_DIR/inj-1.tsv"
cp "$STATE_DIR/inj-1.tsv" "$HOME/.claude/hud-state.tsv"
cp "$STATE_DIR/inj-1.tsv" "$TEST_HOME/inj-state.tsv"
echo "$(mk inj-1 50)" | CLAUDE_HUD_NOTIFY=1 bash "$STATUS" >/dev/null 2>&1 || true
# The statusline just rewrote both files with clean values; put the injected
# ones back for the hook and share.
cp "$TEST_HOME/inj-state.tsv" "$STATE_DIR/inj-1.tsv"
cp "$TEST_HOME/inj-state.tsv" "$HOME/.claude/hud-state.tsv"
run_hook "inj-1" "$FX/t1.jsonl"
bash "$SCRIPT_DIR/scripts/claude-hud-share" >/dev/null 2>&1 || true
if [[ -e "$MARK" ]]; then ran=yes; else ran=no; fi
assert_eq "injected state values are not executed" "$ran" "no"
assert_eq "hook logs injected ctx as 0" "$(last_row .ctx_pct)" "0"

# ── Test 17: concurrent hooks rotating the log lose no rows ──────────────────
rm -f "$LOG" "$LOG.1"
for i in $(seq 1 50); do printf '{"ts":1,"session_id":"old","n":%d}\n' "$i" >> "$LOG"; done
for i in $(seq 1 10); do
  ( printf '{"session_id":"par-%d","transcript_path":"%s"}' "$i" "$FX/t1.jsonl" |
      CLAUDE_HUD_ROTATE_AT=50 bash "$HOOK" 2>/dev/null ) &
done
wait
# Either file can be missing: if the last hook rotates after every append
# has landed, there is no fresh usage-log.jsonl yet.
both_logs() { cat "$LOG" "$LOG.1" 2>/dev/null || true; }
total=$(both_logs | wc -l | tr -d ' ')
assert_eq "rotation keeps every row" "$total" "60"
bad=$(both_logs | jq -c . 2>&1 >/dev/null | wc -l | tr -d ' ')
assert_eq "rotated rows are all valid JSON" "$bad" "0"
if [[ -e "$LOG.lock" ]]; then lock=left; else lock=gone; fi
assert_eq "rotation lock released" "$lock" "gone"
rm -f "$LOG" "$LOG.1"

# ── Test 18: prune removes only old plain files in the state dir ─────────────
touch -t 202001010000 "$STATE_DIR/old-session.tsv" "$STATE_DIR/old-session.tsv.123.tmp"
mkdir -p "$STATE_DIR/subdir"; touch -t 202001010000 "$STATE_DIR/subdir/keep.tsv"
run_hook "sess-1" "$FX/t1.jsonl"
if [[ -e "$STATE_DIR/old-session.tsv" || -e "$STATE_DIR/old-session.tsv.123.tmp" ]]; then pruned=no; else pruned=yes; fi
assert_eq "prune removes old state and temp files" "$pruned" "yes"
if [[ -e "$STATE_DIR/subdir/keep.tsv" && -e "$STATE_DIR/sess-1.tsv" ]]; then kept=yes; else kept=no; fi
assert_eq "prune keeps subdirs and recent files" "$kept" "yes"
rm -f "$LOG"

# ── Test 19: install.sh leaves an up-to-date settings.json alone ─────────────
SETTINGS="$HOME/.claude/settings.json"
REAL_SETTINGS="$TEST_HOME/dotfiles-settings.json"
printf '{"statusLine":{"type":"command","command":"old","padding":2},"other":true}\n' > "$REAL_SETTINGS"
chmod 600 "$REAL_SETTINGS"
ln -s "$REAL_SETTINGS" "$SETTINGS"
bash "$SCRIPT_DIR/install.sh" >/dev/null 2>&1 || true
if [[ -L "$SETTINGS" ]]; then link=kept; else link=replaced; fi
assert_eq "install keeps settings symlink" "$link" "kept"
assert_eq "install keeps statusLine extras" "$(jq -r .statusLine.padding "$SETTINGS")" "2"
assert_eq "install keeps other settings" "$(jq -r .other "$SETTINGS")" "true"
assert_eq "install keeps settings permissions" "$(stat -f '%Lp' "$REAL_SETTINGS" 2>/dev/null || stat -c '%a' "$REAL_SETTINGS")" "600"
before=$(cksum < "$REAL_SETTINGS")
out=$(bash "$SCRIPT_DIR/install.sh" 2>&1 || true)
assert_contains "reinstall reports settings unchanged" "$out" "already up to date"
assert_eq "reinstall does not rewrite settings" "$(cksum < "$REAL_SETTINGS")" "$before"
hooks=$(jq '[.hooks.Stop[].hooks[] | select(.command | endswith("log-usage.sh"))] | length' "$SETTINGS")
assert_eq "reinstall does not duplicate Stop hook" "$hooks" "1"

# ── Test 20: plugin manifests ────────────────────────────────────────────────
assert_eq "plugin version matches VERSION" "$(jq -r .version "$SCRIPT_DIR/.claude-plugin/plugin.json")" "$(cat "$SCRIPT_DIR/VERSION")"
assert_eq "marketplace lists mini-hud" "$(jq -r '.plugins[0].name' "$SCRIPT_DIR/.claude-plugin/marketplace.json")" "mini-hud"
assert_eq "plugin Stop hook uses plugin root" "$(jq -r '.hooks.Stop[0].hooks[0].command' "$SCRIPT_DIR/hooks/hooks.json")" '"${CLAUDE_PLUGIN_ROOT}/hooks/log-usage.sh"'

# ── Test 21: plugin setup points the status line at the launcher ─────────────
# Settings still hold install.sh's entries from test 19, plus another Stop hook.
jq '.hooks.Stop += [{"hooks":[{"type":"command","command":"other-hook"}]}]' "$SETTINGS" > "$TEST_HOME/s.tmp" && cat "$TEST_HOME/s.tmp" > "$SETTINGS"
SETUP="$SCRIPT_DIR/plugin/setup.sh"
HUD_DIR="$HOME/.claude/claude-mini-hud"
bash "$SETUP" "$SCRIPT_DIR" >/dev/null 2>&1 || true
assert_eq "setup sets statusLine to launcher" "$(jq -r .statusLine.command "$SETTINGS")" "\"$HUD_DIR/run\" statusline.sh"
assert_eq "setup keeps statusLine extras" "$(jq -r .statusLine.padding "$SETTINGS")" "2"
assert_eq "setup drops install.sh Stop hook" "$(jq '[.hooks.Stop[].hooks[] | select(.command | endswith("hooks/log-usage.sh"))] | length' "$SETTINGS")" "0"
assert_eq "setup keeps other Stop hooks" "$(jq -r '[.hooks.Stop[].hooks[].command] | join(",")' "$SETTINGS")" "other-hook"
assert_eq "setup keeps settings symlink" "$([[ -L "$SETTINGS" ]] && echo kept)" "kept"
assert_eq "setup records plugin root" "$(cat "$HUD_DIR/plugin-root")" "$SCRIPT_DIR"
assert_eq "setup launcher is executable" "$([[ -x "$HUD_DIR/run" ]] && echo yes)" "yes"
out=$(bash "$SETUP" "$SCRIPT_DIR" 2>&1 || true)
assert_contains "setup again leaves settings alone" "$out" "already up to date"
out=$(bash "$SETUP" "/nonexistent" 2>&1 || true)
assert_contains "setup refuses a bad plugin root" "$out" "plugin files not found"

# ── Test 22: launcher renders, falls back, and runs nothing else ─────────────
fixture='{"context_window":{"used_percentage":25},"rate_limits":{"five_hour":{"used_percentage":10}},"cost":{"total_duration_ms":60000},"model":{"display_name":"Claude"}}'
out=$(echo "$fixture" | "$HUD_DIR/run" statusline.sh 2>/dev/null)
assert_contains "launcher renders the HUD" "$out" "25%"
CACHE="$HOME/.claude/plugins/cache/mini-hud/mini-hud/0.7.0"
mkdir -p "$CACHE" && cp -R "$SCRIPT_DIR/statusline.sh" "$SCRIPT_DIR/scripts" "$CACHE/"
echo "$TEST_HOME/gone" > "$HUD_DIR/plugin-root"
out=$(echo "$fixture" | "$HUD_DIR/run" statusline.sh 2>/dev/null)
assert_contains "launcher falls back to installed version" "$out" "25%"
out=$("$HUD_DIR/run" ../../etc/passwd 2>&1; echo "exit=$?")
assert_eq "launcher ignores other scripts" "$out" "exit=0"
out=$("$HOME/.claude/bin/claude-hud-report" --today 2>&1 || true)
assert_contains "report wrapper runs through launcher" "$out" "No usage log"

# ── Test 23: plugin hook follows updates and avoids double logging ───────────
rm -f "$LOG"
printf '{"session_id":"p-1","transcript_path":"%s"}' "$FX/t1.jsonl" | CLAUDE_PLUGIN_ROOT="$CACHE" bash "$HOOK" 2>/dev/null
assert_eq "plugin hook records current version folder" "$(cat "$HUD_DIR/plugin-root")" "$CACHE"
assert_eq "plugin hook logs a row" "$(wc -l < "$LOG" | tr -d ' ')" "1"
jq --arg h "$HOME/.claude/hooks/log-usage.sh" '.hooks.Stop += [{"hooks":[{"type":"command","command":$h}]}]' "$SETTINGS" > "$TEST_HOME/s.tmp" && cat "$TEST_HOME/s.tmp" > "$SETTINGS"
printf '{"session_id":"p-1","transcript_path":"%s"}' "$FX/t1.jsonl" | CLAUDE_PLUGIN_ROOT="$CACHE" bash "$HOOK" 2>/dev/null
assert_eq "plugin hook defers to install.sh hook" "$(wc -l < "$LOG" | tr -d ' ')" "1"

# ── Test 24: install.sh stops when the plugin is installed ───────────────────
mkdir -p "$HOME/.claude/plugins"
echo '{"version":2,"plugins":{"mini-hud@mini-hud":[{"scope":"user"}]}}' > "$HOME/.claude/plugins/installed_plugins.json"
before=$(cksum < "$REAL_SETTINGS")
out=$(bash "$SCRIPT_DIR/install.sh" 2>&1 || true)
assert_contains "install.sh points plugin users to update" "$out" "installed as the mini-hud plugin"
assert_eq "install.sh leaves settings alone with plugin" "$(cksum < "$REAL_SETTINGS")" "$before"

# ── Test 25: setup --remove undoes setup ─────────────────────────────────────
bash "$SETUP" "$SCRIPT_DIR" --remove >/dev/null 2>&1 || true
assert_eq "remove drops launcher statusLine" "$(jq -r '.statusLine // "none"' "$SETTINGS")" "none"
assert_eq "remove deletes launcher dir" "$([[ -e "$HUD_DIR" ]] && echo present || echo gone)" "gone"
assert_eq "remove deletes wrappers" "$([[ -e "$HOME/.claude/bin/claude-hud-report" ]] && echo present || echo gone)" "gone"

# ── Results ──────────────────────────────────────────────────────────────────
echo ""
echo "Results: ${PASS} passed, ${FAIL} failed"
(( FAIL > 0 )) && exit 1
exit 0
