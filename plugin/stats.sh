#!/usr/bin/env bash
# usage: pnpm stats [repo] — cost/time totals from stats/*.json in the state dir
#   with repo: that repo's running totals (its name, or a path to it)
#   without:   summed across every repo worked from this nightlight instance
set -e
NL_CALLER_PWD="${NL_CALLER_PWD:-$PWD}"
cd "$(dirname "$0")"
command -v jq >/dev/null || { echo "jq is required (see README Requirements)"; exit 1; }
source lib/setup.sh && nl_state
[[ -f "$NL_STATE/.env" ]] && { source "$NL_STATE/.env"; export PROJECT_REPOS_DIR NIGHTLIGHT_MODEL; }
source lib/task-source.sh

# Where the repos are: the caller's folder, then PROJECT_REPOS_DIR.
REPOS="$(root="$(nl_repos_root 2>/dev/null)" && nl_find_repos "$root" || true)"
[[ -z "${PROJECT_REPOS_DIR:-}" ]] || REPOS+=$'\n'"$(nl_find_repos "$PROJECT_REPOS_DIR" || true)"

# repo_path <repo-name>: the repo's folder, or nothing when it isn't in REPOS.
repo_path() {
  local p
  while IFS= read -r p; do [[ "${p##*/}" != "$1" ]] || { printf '%s\n' "$p"; return 0; }; done <<< "$REPOS"
}

# task_counts <repo-name> [path]: prints the repo's task counts as one JSON object, or
# nothing when the repo dir or its tracker is unreachable (stats stay usable
# offline). Remote sources ask the tracker, local reads the meta file:
#   remote: {source, overnight, manual, blocked}   local: {source, completed, blocked}
# Linear counts that can't be read are "n/a", with the reason on stderr.
task_counts() {
  local name="$1" path="${2:-}"
  if [[ -n "$path" ]]; then :
  elif [[ "$name" == "$(basename "$PWD")" ]]; then path="."; else path="$(repo_path "$name")"; fi
  [[ -n "$path" && -d "$path" ]] || return 0
  (
    na() {
      echo "warn: $name: no Linear task counts: ${1#error: }" >&2
      echo '{"source": "linear", "overnight": "n/a", "manual": "n/a", "blocked": "n/a"}'
      exit 0
    }
    out="$(mktemp)"; trap 'rm -f "$out"' EXIT
    if ! load_task_source "$path" >"$out" 2>/dev/null; then
      [[ "$TASK_SOURCE" != linear ]] || na "$(head -n1 "$out")"
      exit 0
    fi
    if [[ "$TASK_SOURCE" == local ]]; then
      jq -c '{source: "local", completed: (.tasksCompleted // 0), blocked: (.tasksBlocked // 0)}' 2>/dev/null < "$path/docs/nightlight-meta.json"
      exit 0
    fi
    if ! counts="$(ts_stats_counts "$path" 2>"$out")"; then
      [[ "$TASK_SOURCE" != linear ]] || na "$(head -n1 "$out")"
      exit 0
    fi
    read -r ov man blk <<< "$(tr -d '\r' <<< "$counts")"
    [[ -n "${blk:-}" ]] || exit 0
    jq -cn --arg s "$TASK_SOURCE" --argjson o "$ov" --argjson m "$man" --argjson b "$blk" '{source: $s, overnight: $o, manual: $m, blocked: $b}'
  )
}

if [[ -n "$1" ]]; then
  name="$1" path=""
  if [[ "$1" == */* || "$1" == *\\* || "$1" == . || "$1" == .. ]]; then
    path="$(nl_resolve_repo "$1")" || exit 1
    name="$(basename "$path")"
    # Same key as nl_repo_key, without claiming the name: stats writes nothing.
    owner="$(cat "$NL_STATE/logs/$name/.repo-path" 2>/dev/null)" || owner=""
    [[ -z "$owner" || "$owner" == "$path" || ! -d "$owner" ]] || name="$name-$(cksum <<< "$path" | cut -d' ' -f1)"
  fi
  FILE="$NL_STATE/stats/$name.json"
  [[ -f "$FILE" ]] || { echo "no stats for $name"; exit 1; }
  counts="$(task_counts "$name" "$path")"
  if [[ -n "$counts" ]]; then jq --argjson t "$counts" '. + {tasks: $t}' < "$FILE"; else cat "$FILE"; fi
else
  # Tracker counts summed over every repo that has stats and is reachable.
  all_counts="[]"
  for f in "$NL_STATE"/stats/*.json; do
    [[ -e "$f" ]] || continue
    c="$(task_counts "$(basename "$f" .json)")"
    [[ -n "$c" && "$c" != *'"n/a"'* ]] && all_counts="$(jq -c --argjson c "$c" '. + [$c]' <<< "$all_counts")"
  done
  cat "$NL_STATE"/stats/*.json 2>/dev/null | jq -s --argjson tc "$all_counts" '{
    repos: length,
    sessions: (map(.sessions) | add // 0),
    total_cost_usd: (map(.total_cost_usd) | add // 0),
    total_duration_s: (map(.total_duration_s) | add // 0),
    total_turns: (map(.total_turns) | add // 0),
    total_cache_read_tokens: (map(.total_cache_read_tokens // 0) | add // 0),
    total_cache_creation_tokens: (map(.total_cache_creation_tokens // 0) | add // 0),
    total_input_tokens: (map(.total_input_tokens // 0) | add // 0),
    total_output_tokens: (map(.total_output_tokens // 0) | add // 0),
    tasks: {
      overnight: ($tc | map(.overnight // .completed // 0) | add // 0),
      manual: ($tc | map(.manual // 0) | add // 0),
      blocked: ($tc | map(.blocked // 0) | add // 0),
      repos_counted: ($tc | length)
    }
  }'
fi
