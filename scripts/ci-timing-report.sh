#!/usr/bin/env bash
# CI timing report: how long did CI take per merged PR, and how long from CI done → merge?
# Usage: ./scripts/ci-timing-report.sh [--count N] [--csv]
#
# Requires: gh (GitHub CLI), jq
# Expects gh to be authenticated and run from inside any GitHub repo,
# or set GH_REPO=owner/repo to target a specific repo.
set -euo pipefail

COUNT=30
CSV=false
for arg in "$@"; do
  case $arg in
    --count=*) COUNT="${arg#*=}" ;;
    --csv) CSV=true ;;
  esac
done

hr() { printf '%0.s─' $(seq 1 95); echo; }

to_epoch() { date -j -f "%Y-%m-%dT%H:%M:%SZ" "$1" "+%s" 2>/dev/null || date -d "$1" "+%s"; }

fmt_dur() {
  local secs=$1
  if   (( secs < 60 ));   then echo "${secs}s"
  elif (( secs < 3600 )); then printf "%dm%02ds" $((secs/60)) $((secs%60))
  else                         printf "%dh%02dm" $((secs/3600)) $(( (secs%3600)/60 ))
  fi
}

repo=$(gh api repos/:owner/:repo --jq '.full_name')

echo ""
echo "CI Timing Report  ─  $repo"
echo "Last $COUNT merged PRs into development"
hr

if $CSV; then
  echo "pr,title,created_at,ci_start,ci_end,merged_at,open_to_ci_s,ci_duration_s,ci_done_to_merge_s,total_s"
else
  printf "%-6s %-56s  %8s  %8s  %10s  %8s\n" "PR" "Title" "Open→CI" "CI dur" "CI→Merge" "Total"
  hr
fi

total_open_to_ci=0; total_ci_dur=0; total_ci_to_merge=0; total_overall=0; n=0

while IFS= read -r pr_json; do
  number=$(echo "$pr_json" | jq -r '.number')
  title=$(echo "$pr_json"  | jq -r '.title')
  created=$(echo "$pr_json" | jq -r '.created_at')
  merged=$(echo "$pr_json"  | jq -r '.merged_at')
  head_sha=$(echo "$pr_json" | jq -r '.head_sha')

  merged_ep=$(to_epoch "$merged")
  created_ep=$(to_epoch "$created")
  total=$((merged_ep - created_ep))

  checks=$(gh api "repos/:owner/:repo/commits/${head_sha}/check-runs" --paginate \
    --jq "[.check_runs[] | select(.conclusion != null and .conclusion != \"skipped\" and .started_at != null and .completed_at != null)]" 2>/dev/null \
    | jq -s --arg merged "$merged" \
      'add // [] | [.[] | select(.completed_at <= $merged)]')

  ci_start=$(echo "$checks" | jq -r '[.[].started_at]   | sort | first // empty')
  ci_end=$(echo "$checks"   | jq -r '[.[].completed_at] | sort | last  // empty')

  if [[ -z "$ci_start" || -z "$ci_end" ]]; then
    if $CSV; then
      echo "$number,\"$title\",$created,,,,$total,,,$total"
    else
      printf "%-6s %-56s  %8s  %8s  %10s  %8s\n" "#$number" "$title" "n/a" "n/a" "n/a" "$(fmt_dur $total)"
    fi
    continue
  fi

  ci_start_ep=$(to_epoch "$ci_start")
  ci_end_ep=$(to_epoch "$ci_end")

  open_to_ci=$(( ci_start_ep > created_ep ? ci_start_ep - created_ep : 0 ))
  ci_dur=$((ci_end_ep - ci_start_ep))
  ci_to_merge=$((merged_ep - ci_end_ep))

  total_open_to_ci=$((total_open_to_ci + open_to_ci))
  total_ci_dur=$((total_ci_dur + ci_dur))
  total_ci_to_merge=$((total_ci_to_merge + ci_to_merge))
  total_overall=$((total_overall + total))
  n=$((n + 1))

  if $CSV; then
    echo "$number,\"$title\",$created,$ci_start,$ci_end,$merged,$open_to_ci,$ci_dur,$ci_to_merge,$total"
  else
    printf "%-6s %-56s  %8s  %8s  %10s  %8s\n" \
      "#$number" "$title" \
      "$(fmt_dur $open_to_ci)" \
      "$(fmt_dur $ci_dur)" \
      "$(fmt_dur $ci_to_merge)" \
      "$(fmt_dur $total)"
  fi
done < <(
  gh api "repos/:owner/:repo/pulls" \
    --method GET \
    -f state=closed \
    -f base=development \
    -f per_page="$COUNT" \
    --jq '.[] | select(.merged_at != null) | {number, title: (.title | .[0:55]), created_at, merged_at, head_sha: .head.sha}' \
)

if ! $CSV && (( n > 0 )); then
  hr
  avg_open_to_ci=$((total_open_to_ci / n))
  avg_ci_dur=$((total_ci_dur / n))
  avg_ci_to_merge=$((total_ci_to_merge / n))
  avg_total=$((total_overall / n))
  printf "%-6s %-56s  %8s  %8s  %10s  %8s\n" \
    "AVG" "(over $n PRs)" \
    "$(fmt_dur $avg_open_to_ci)" \
    "$(fmt_dur $avg_ci_dur)" \
    "$(fmt_dur $avg_ci_to_merge)" \
    "$(fmt_dur $avg_total)"
  hr
  echo ""
  echo "Columns:"
  echo "  Open→CI    PR opened → first CI check started (0s = CI started before PR was formally opened)"
  echo "  CI dur     First CI check started → last CI check completed (pre-merge checks only)"
  echo "  CI→Merge   Last CI check done → PR merged (review approval + any queue wait)"
  echo "  Total      PR opened → merged"
  echo ""
fi
