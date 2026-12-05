#!/usr/bin/env bash
# Claude Code status line: model | context | 5h | weekly
input=$(cat)

if ! command -v jq >/dev/null 2>&1; then
  echo "statusline: jq not installed"
  exit 0
fi

# Colors
RST=$'\e[0m'; DIM=$'\e[2m'; BOLD=$'\e[1m'
CYAN=$'\e[36m'; GREEN=$'\e[32m'; YELLOW=$'\e[33m'; RED=$'\e[31m'
SEP="${DIM} | ${RST}"

pct_color() {
  # green < 50, yellow < 80, red >= 80
  awk -v p="$1" -v g="$GREEN" -v y="$YELLOW" -v r="$RED" \
    'BEGIN{ if (p < 50) printf "%s", g; else if (p < 80) printf "%s", y; else printf "%s", r }'
}

fmt_tokens() {
  awk -v n="$1" 'BEGIN{
    if (n >= 1000000) printf "%.1fM", n/1000000;
    else if (n >= 1000) printf "%.0fk", n/1000;
    else printf "%d", n }'
}

fmt_reset() {
  # $1 = epoch seconds; prints "2h13m" or "3d4h"
  local now diff
  now=$(date +%s)
  diff=$(( $1 - now ))
  [ "$diff" -le 0 ] && { printf "now"; return; }
  if [ "$diff" -ge 86400 ]; then
    printf "%dd%dh" $((diff/86400)) $(((diff%86400)/3600))
  else
    printf "%dh%02dm" $((diff/3600)) $(((diff%3600)/60))
  fi
}

model=$(echo "$input" | jq -r '.model.display_name // "Claude"')

MAGENTA=$'\e[35m'
dir=$(echo "$input" | jq -r '.workspace.current_dir // .cwd // empty')
[ -z "$dir" ] && dir=$PWD
branch=$(git -C "$dir" --no-optional-locks symbolic-ref --short HEAD 2>/dev/null \
  || git -C "$dir" --no-optional-locks rev-parse --short HEAD 2>/dev/null)
BLUE=$'\e[34m'
dir_part="${SEP}${BLUE}${dir##*/}${RST}"
git_part=""
[ -n "$branch" ] && git_part="${SEP}${MAGENTA}⎇ ${branch}${RST}"

size=$(echo "$input" | jq -r '.context_window.context_window_size // empty')
pct=$(echo "$input" | jq -r '.context_window.used_percentage // empty')
used=$(echo "$input" | jq -r '.context_window.total_input_tokens // empty')

if [ -n "$size" ] && [ -n "$pct" ]; then
  if [ -z "$used" ]; then
    used=$(awk -v s="$size" -v p="$pct" 'BEGIN{printf "%d", s*p/100}')
  fi
  c=$(pct_color "$pct")
  ctx="${DIM}ctx${RST} ${c}$(fmt_tokens "$used")${RST}${DIM}/$(fmt_tokens "$size")${RST} ${c}($(printf '%.0f' "$pct")%)${RST}"
elif [ -n "$size" ]; then
  ctx="${DIM}ctx${RST} ${GREEN}0${RST}${DIM}/$(fmt_tokens "$size")${RST} ${GREEN}(0%)${RST}"
else
  ctx="${DIM}ctx --${RST}"
fi

limit_part() {
  # $1 label, $2 jq path prefix
  local p r out
  p=$(echo "$input" | jq -r "$2.used_percentage // empty")
  r=$(echo "$input" | jq -r "$2.resets_at // empty")
  if [ -z "$p" ]; then
    printf "%s" "${DIM}$1 --${RST}"
    return
  fi
  out="${DIM}$1${RST} $(pct_color "$p")$(printf '%.0f' "$p")%${RST}"
  [ -n "$r" ] && out="$out ${DIM}($(fmt_reset "$r"))${RST}"
  printf "%s" "$out"
}

five=$(limit_part "5h" ".rate_limits.five_hour")
week=$(limit_part "wk" ".rate_limits.seven_day")

printf '%s\n' "${BOLD}${CYAN}${model}${RST}${dir_part}${git_part}${SEP}${ctx}${SEP}${five}${SEP}${week}"
