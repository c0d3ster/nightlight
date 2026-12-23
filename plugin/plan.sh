#!/usr/bin/env bash
# usage: pnpm plan [repo] — opens an interactive planning session
#   with repo: plans that one repo
#   without:   plans every repo with open work in its configured task source,
#              or a PRD with units to plan, under the folder you run it from
#              (lib/paths.sh nl_repos_root: else PROJECT_REPOS_DIR)
set -e

NL_CALLER_PWD="${NL_CALLER_PWD:-$PWD}"
cd "$(dirname "$0")"
source lib/paths.sh
nl_pull

source lib/setup.sh && nl_setup
source lib/settings.sh
source lib/task-source.sh
source lib/prd.sh
NL="$(nl_abspath .)"

REPO="$1"

if [[ -n "$REPO" ]]; then
  REPO="$(nl_resolve_repo "$REPO")" || exit 1
  MSYS_NO_PATHCONV=1 claude "/nightlight:plan-tasks" --plugin-dir "$NL" --settings "$(nl_settings "$REPO")" --add-dir "$REPO"
else
  # No repo given: only attach repos that may have something to plan -- a PRD
  # with unplanned units, or open work by overnight.sh's run_repo gate. Computed here in plain bash, before claude ever launches,
  # so repos without qualifying work are never attached at all.
  ROOT="$(nl_repos_root)" && REPOS="$(nl_find_repos "$ROOT")" || exit 1
  ADD_DIRS=()
  ERRORED=0
  while IFS= read -r d; do
    [[ -n "$d" ]] || continue
    name="$(basename "$d")"
    load_task_source "$d" || { echo "skip: $name (task source unavailable)"; continue; }
    if [[ -n "$(nl_prd_pending "$d")" ]]; then ADD_DIRS+=(--add-dir "$d"); continue; fi
    [[ "$TASK_SOURCE" != local || -f "$d/TASKS.md" ]] || { echo "skip: $name (no TASKS.md)"; continue; }
    rc=0; ts_is_eligible "$d" || rc=$?
    if [[ $rc -eq 1 ]]; then echo "skip: $name (no open tasks)"; continue; fi
    if [[ $rc -ne 0 ]]; then echo "skip: $name (task source error, see above)"; ERRORED=$((ERRORED+1)); continue; fi
    ADD_DIRS+=(--add-dir "$d")
  done <<< "$REPOS"
  if [[ ${#ADD_DIRS[@]} -eq 0 ]]; then
    [[ $ERRORED -eq 0 ]] || { echo "error: task source failed for $ERRORED repo(s); no repos could be checked"; exit 1; }
    echo "no repos under $ROOT have open tasks or PRDs to plan"; exit 0
  fi
  MSYS_NO_PATHCONV=1 claude "/nightlight:plan-tasks" --plugin-dir "$NL" --settings "$(nl_settings "${ADD_DIRS[@]}")" "${ADD_DIRS[@]}"
fi
