#!/usr/bin/env bash
# claude-mini-hud statusline script
# Reads Claude Code session JSON from stdin, outputs a formatted HUD line

# ── Fail silently on bad input ──────────────────────────────────────────────
input=$(cat 2>/dev/null)
[[ -z "$input" ]] && exit 0
echo "$input" | jq -e . >/dev/null 2>&1 || exit 0

# ── Theme ────────────────────────────────────────────────────────────────────
# Set CLAUDE_HUD_THEME: default | synthwave | ghost | matrix | blueprint | vaporwave | lava-lamp
THEME="${CLAUDE_HUD_THEME:-default}"
case "$THEME" in
  synthwave)
    C_LOW='\033[35m'; C_MID='\033[36m'; C_HIGH='\033[38;5;201m' ;;
  ghost)
    C_LOW='\033[2;37m'; C_MID='\033[2;37m'; C_HIGH='\033[37m' ;;
  matrix)
    C_LOW='\033[92m'; C_MID='\033[32m'; C_HIGH='\033[2;32m' ;;
  blueprint)
    C_LOW='\033[94m'; C_MID='\033[34m'; C_HIGH='\033[2;34m' ;;
  vaporwave)
    C_LOW='\033[38;5;201m'; C_MID='\033[38;5;183m'; C_HIGH='\033[38;5;51m' ;;
  lava-lamp)
    C_LOW='\033[35m'; C_MID='\033[32m'; C_HIGH='\033[35m' ;;
  *)
    C_LOW='\033[32m'; C_MID='\033[33m'; C_HIGH='\033[31m' ;;
esac
# Custom color overrides (e.g. CLAUDE_HUD_C_LOW='\033[95m')
[[ -n "${CLAUDE_HUD_C_LOW:-}"  ]] && C_LOW="$CLAUDE_HUD_C_LOW"
[[ -n "${CLAUDE_HUD_C_MID:-}"  ]] && C_MID="$CLAUDE_HUD_C_MID"
[[ -n "${CLAUDE_HUD_C_HIGH:-}" ]] && C_HIGH="$CLAUDE_HUD_C_HIGH"
C_DIM='\033[2m'
C_RESET='\033[0m'

# Lava-lamp bypasses the standard cascade: bar alternates, other elements use fixed colors
LAVA=0; [[ "$THEME" == "lava-lamp" ]] && LAVA=1

# Values from stdin and from state files end up in bash arithmetic, which
# evaluates a variable's contents as an expression (a value like a[$(cmd)]
# runs cmd). Anything that is not a plain non-negative integer is replaced.
is_uint() { [[ $1 =~ ^[0-9]+$ ]]; }

# ── Extract all values in a single jq call ───────────────────────────────────
# Fields are joined with \x1f, not tabs: tabs are whitespace to `read`, so an
# empty field (no model name, no effort) would collapse and shift the columns.
# Strings lose control characters so they can't break the state file's lines.
IFS=$'\x1f' read -r ctx_pct rate_used duration_ms lines_added lines_removed rate_resets_at model_name session_id effort_level fast_mode <<< "$(
  echo "$input" | jq -r '
    def num(f): (try f catch null) | if type == "number" and . >= 0 then floor else 0 end;
    def str(f): (try f catch null) | if type == "string" then (explode | map(select(. >= 32 and . != 127)) | implode) else "" end;
    [
      num(.context_window.used_percentage),
      num(.rate_limits.five_hour.used_percentage),
      num(.cost.total_duration_ms),
      num(.cost.total_lines_added),
      num(.cost.total_lines_removed),
      num(.rate_limits.five_hour.resets_at),
      str(.model.display_name),
      str(.session_id),
      str(.effort.level),
      ((try .fast_mode catch null) == true)
    ] | map(tostring) | join("\u001f")' 2>/dev/null
)"
is_uint "$ctx_pct"        || ctx_pct=0
is_uint "$rate_used"      || rate_used=0
is_uint "$duration_ms"    || duration_ms=0
is_uint "$lines_added"    || lines_added=0
is_uint "$lines_removed"  || lines_removed=0
is_uint "$rate_resets_at" || rate_resets_at=0
model_name=${model_name:-""}; session_id=${session_id:-""}
effort_level=${effort_level:-""}; fast_mode=${fast_mode:-false}

# ── Per-session state file ───────────────────────────────────────────────────
# Each session keeps its own copy of the state line so concurrent sessions
# don't overwrite each other. The id must match SID_RE before it goes into a
# path; otherwise per-session state is skipped entirely.
STATE_DIR="$HOME/.claude/hud-state"
SID_RE='^[A-Za-z0-9-]{1,64}$'
sess_file=""
if [[ $session_id =~ $SID_RE ]]; then
  [[ -d "$STATE_DIR" ]] || mkdir -m 700 -p "$STATE_DIR" 2>/dev/null
  [[ -d "$STATE_DIR" && ! -L "$STATE_DIR" ]] && sess_file="$STATE_DIR/$session_id.tsv"
fi

# ── Derived values ───────────────────────────────────────────────────────────
rate_remaining=$(( 100 - rate_used ))
(( rate_remaining < 0 )) && rate_remaining=0
now=$(date +%s)

# ── State-aware callsign ─────────────────────────────────────────────────────
if   (( ctx_pct >= 80 || rate_remaining <= 5 )); then
  callsign_str="${C_HIGH}!CC!${C_RESET}"
elif (( ctx_pct >= 60 )); then
  callsign_str="${C_MID}◈CC◈${C_RESET}"
else
  callsign_str="${C_DIM}✦CC✦${C_RESET}"
fi

# ── Context bar with color cascade (10 segments, fills up) ───────────────────
# used_percentage is measured against the auto-compact window (Claude Code
# 2.1.336+), and auto-compact fires at about 92%, so red starts at 80%.
# Segment i fills at i*10%. Segments 1-5: C_LOW, 6-7: C_MID, 8-10: C_HIGH
ctx_filled=$(( ctx_pct * 10 / 100 ))
ctx_bar=""
for (( i=1; i<=10; i++ )); do
  if (( i <= ctx_filled )); then
    if   (( LAVA ));      then (( i % 2 == 1 )) && ctx_bar+="${C_LOW}▓${C_RESET}" || ctx_bar+="${C_MID}▓${C_RESET}"
    elif (( i <= 5 )); then ctx_bar+="${C_LOW}▓${C_RESET}"
    elif (( i <= 7 )); then ctx_bar+="${C_MID}▓${C_RESET}"
    else                    ctx_bar+="${C_HIGH}▓${C_RESET}"
    fi
  else
    ctx_bar+="${C_DIM}░${C_RESET}"
  fi
done

# Percentage label color matches cascade frontier
if   (( LAVA ));               then ctx_num_color="$C_LOW"
elif (( ctx_pct >= 80 )); then ctx_num_color="$C_HIGH"
elif (( ctx_pct >= 60 )); then ctx_num_color="$C_MID"
else                           ctx_num_color="$C_LOW"
fi
printf -v ctx_pct_str '%3d%%' "$ctx_pct"

# ── Session rate limit battery (5 segments, drains) ──────────────────────────
if   (( rate_remaining >= 85 )); then battery_filled=5
elif (( rate_remaining >= 65 )); then battery_filled=4
elif (( rate_remaining >= 45 )); then battery_filled=3
elif (( rate_remaining >= 25 )); then battery_filled=2
elif (( rate_remaining >= 11 )); then battery_filled=1
else                                  battery_filled=0
fi
battery=""
for (( i=1; i<=5; i++ )); do
  (( i <= battery_filled )) && battery+="▮" || battery+="▯"
done

if   (( LAVA )); then                 bat_color="$C_MID"
elif (( rate_remaining <= 10 )); then bat_color="$C_HIGH"
elif (( rate_remaining <= 24 )); then bat_color="$C_MID"
else                                  bat_color="$C_LOW"
fi

# Show ETA when amber/red, fall back to remaining % if resets_at unavailable
bat_pct_str=""
if (( rate_remaining <= 24 )); then
  if (( rate_resets_at > 0 )); then
    secs_left=$(( rate_resets_at - now ))
    if (( secs_left > 0 )); then
      mins_left=$(( secs_left / 60 ))
      if   (( mins_left >= 60 )); then bat_pct_str=" ~$((mins_left/60))h$((mins_left%60))m"
      elif (( mins_left > 0  )); then bat_pct_str=" ~${mins_left}m"
      else                            bat_pct_str=" <1m"
      fi
    else
      bat_pct_str=" soon"
    fi
  else
    bat_pct_str=" ${rate_remaining}%"
  fi
fi

# ── Session duration ──────────────────────────────────────────────────────────
total_mins=$(( duration_ms / 60000 ))
if   (( total_mins <= 0  )); then duration_str="<1m"
elif (( total_mins >= 60 )); then duration_str="$((total_mins/60))h $((total_mins%60))m"
else                              duration_str="${total_mins}m"
fi

# ── Lines changed (only shown when non-zero) ─────────────────────────────────
diff_str=""
if (( lines_added > 0 || lines_removed > 0 )); then
  if (( LAVA )); then
    diff_str=" ${C_DIM}·${C_RESET} ${C_MID}+${lines_added}${C_RESET} ${C_LOW}-${lines_removed}${C_RESET}"
  else
    diff_str=" ${C_DIM}·${C_RESET} ${C_LOW}+${lines_added}${C_RESET} ${C_HIGH}-${lines_removed}${C_RESET}"
  fi
fi

# ── Streak counter ────────────────────────────────────────────────────────────
STREAK_FILE="$HOME/.claude/hud-streak"
today=$(date +%Y-%m-%d)
yesterday=$(date -v-1d +%Y-%m-%d 2>/dev/null || date -d "yesterday" +%Y-%m-%d 2>/dev/null)

if [[ -f "$STREAK_FILE" ]]; then
  read -r s_date s_count < "$STREAK_FILE" 2>/dev/null
  is_uint "$s_count" || s_count=0
  if   [[ "$s_date" == "$today"     ]]; then : # same day, no change
  elif [[ "$s_date" == "$yesterday" ]]; then
    s_count=$(( s_count + 1 ))
    printf '%s %d\n' "$today" "$s_count" > "$STREAK_FILE"
  else
    s_count=1
    printf '%s 1\n' "$today" > "$STREAK_FILE"
  fi
else
  s_count=1
  printf '%s 1\n' "$today" > "$STREAK_FILE"
fi

streak_str=""
(( s_count > 1 )) && streak_str=" ${C_DIM}·${C_RESET} ${C_DIM}♨${s_count}d${C_RESET}"

# ── Compaction counter ────────────────────────────────────────────────────────
# Detects ctx_pct dropping 30+ points since this session's previous render,
# read from its own state file (ctx is column 1, compact count column 9).
# Comparing only against the same session means another open window with a
# different context level can't trigger a false count. No session id, no count.
compact_count=0
if [[ -n "$sess_file" && -f "$sess_file" ]]; then
  prev_line=""
  read -r prev_line < "$sess_file" 2>/dev/null
  prev_line=${prev_line//$'\t'/$'\x1f'}
  IFS=$'\x1f' read -r prev_ctx _ _ _ _ _ _ _ prev_count _ <<< "$prev_line"
  is_uint "$prev_ctx"   || prev_ctx=0
  is_uint "$prev_count" || prev_count=0
  compact_count=$prev_count
  if (( prev_ctx - ctx_pct >= 30 )); then
    compact_count=$(( prev_count + 1 ))
  fi
fi

compact_str=""
(( compact_count > 0 )) && compact_str=" ${C_DIM}·${C_RESET} ${C_DIM}⟳${compact_count}${C_RESET}"

# ── Model tag ─────────────────────────────────────────────────────────────────
# Abbreviates display_name to tier-letter + version (e.g. "Opus 4.8" → "O4.8").
# Set CLAUDE_HUD_MODEL=0 to hide.
model_str=""
if [[ "${CLAUDE_HUD_MODEL:-1}" == "1" && -n "$model_name" ]]; then
  case "$model_name" in
    *[Oo]pus*)   model_tier="O" ;;
    *[Ss]onnet*) model_tier="S" ;;
    *[Hh]aiku*)  model_tier="H" ;;
    *)           model_tier="${model_name:0:1}" ;;
  esac
  model_ver=""
  if   [[ "$model_name" =~ ([0-9]+\.[0-9]+) ]]; then model_ver="${BASH_REMATCH[1]}"
  elif [[ "$model_name" =~ ([0-9]+)          ]]; then model_ver="${BASH_REMATCH[1]}"
  fi
  model_str=" ${C_DIM}·${C_RESET} ${C_DIM}${model_tier}${model_ver}${C_RESET}"
fi

# ── Effort tag ────────────────────────────────────────────────────────────────
# Shows reasoning effort level (low/medium/high/xhigh/max). The effort field is
# absent when the current model doesn't support it. Set CLAUDE_HUD_EFFORT=0 to hide.
effort_str=""
if [[ "${CLAUDE_HUD_EFFORT:-1}" == "1" && -n "$effort_level" ]]; then
  case "$effort_level" in
    low)    effort_abbr="lo" ;;
    medium) effort_abbr="md" ;;
    high)   effort_abbr="hi" ;;
    xhigh)  effort_abbr="xh" ;;
    max)    effort_abbr="mx" ;;
    *)      effort_abbr="${effort_level:0:2}" ;;
  esac
  effort_str=" ${C_DIM}·${C_RESET} ${C_DIM}▴${effort_abbr}${C_RESET}"
fi

# ── Fast mode tag ─────────────────────────────────────────────────────────────
# Shows ↯ when fast mode is on (.fast_mode). Set CLAUDE_HUD_FAST=0 to hide.
fast_str=""
if [[ "${CLAUDE_HUD_FAST:-1}" == "1" && "$fast_mode" == "true" ]]; then
  fast_str=" ${C_DIM}·${C_RESET} ${C_DIM}↯${C_RESET}"
fi

# ── Cache state for claude-hud-share and Stop hook ───────────────────────────
# Same 11 columns in both files. The per-session file is written to a temp
# name and renamed so the Stop hook never reads it half-written. The global
# file is the most recent render from any session, for claude-hud-share.
printf -v state_line '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s' \
  "$ctx_pct" "$rate_remaining" "$duration_ms" \
  "$lines_added" "$lines_removed" "$s_count" \
  "$now" "${model_name}" "$compact_count" "$session_id" "$effort_level"
if [[ -n "$sess_file" ]]; then
  printf '%s\n' "$state_line" > "$sess_file.$$.tmp" 2>/dev/null &&
    mv -f "$sess_file.$$.tmp" "$sess_file" 2>/dev/null
fi
printf '%s\n' "$state_line" > "$HOME/.claude/hud-state.tsv" 2>/dev/null

# ── Rate limit notification ──────────────────────────────────────────────────
# Fires once per threshold crossing. Set CLAUDE_HUD_NOTIFY=0 to disable.
if [[ "${CLAUDE_HUD_NOTIFY:-1}" == "1" ]]; then
  NOTIFY_FILE="$HOME/.claude/hud-notify-state"
  notify_threshold=${CLAUDE_HUD_NOTIFY_PCT:-10}
  notified_already=0
  [[ -f "$NOTIFY_FILE" ]] && read -r notified_already < "$NOTIFY_FILE" 2>/dev/null
  is_uint "$notified_already" || notified_already=0
  is_uint "$notify_threshold" || notify_threshold=10
  if (( rate_remaining <= notify_threshold && notified_already == 0 )); then
    echo 1 > "$NOTIFY_FILE" 2>/dev/null
    if [[ "$(uname)" == "Darwin" ]]; then
      osascript -e "display notification \"Rate limit at ${rate_remaining}%${bat_pct_str:+, resets${bat_pct_str}}\" with title \"✦CC✦ claude-mini-hud\"" 2>/dev/null &
    fi
  elif (( rate_remaining > notify_threshold && notified_already == 1 )); then
    echo 0 > "$NOTIFY_FILE" 2>/dev/null
  fi
fi

# ── Output ────────────────────────────────────────────────────────────────────
out="${callsign_str} ${ctx_bar} ${ctx_num_color}${ctx_pct_str}${C_RESET} ${C_DIM}·${C_RESET} ${bat_color}${battery}${bat_pct_str}${C_RESET} ${C_DIM}·${C_RESET} ${C_DIM}${duration_str}${C_RESET}${diff_str}${streak_str}${compact_str}${model_str}${effort_str}${fast_str}"
printf '%b\n' "$out"
