#!/usr/bin/env bash
# usage: pnpm nightlight [repo...] [stack] [discover|plan|execute|overnight] [--deep]
#   Opens an interactive session running /nightlight:nightlight: migrates repos
#   that have never used nightlight, asks whether to discover, plan, or execute (and
#   chains from there), ranks open tasks by priority across repos for your
#   approval, then starts overnight.sh with that order (--only).
#   repos:   only these (names under PROJECT_REPOS_DIR, or paths); none means
#            every repo under the folder you run it from (lib/paths.sh
#            nl_repos_root: else PROJECT_REPOS_DIR)
#   stack:   with one repo, check that stack is ready (plans, blocks,
#            decisions), then run just its runnable tasks
#   step:    start at that step instead of being asked (overnight = execute)
#   --deep:  passed to discover
set -e

NL_CALLER_PWD="${NL_CALLER_PWD:-$PWD}"
cd "$(dirname "$0")"
source lib/paths.sh
nl_pull

source lib/setup.sh && nl_setup
source lib/settings.sh
NL="$(nl_abspath .)"

ARGS=""
DIRS=()
for arg in "$@"; do
  case "$arg" in
    --deep|discover|plan|execute|overnight) ARGS="$ARGS $arg" ;;
    --*) echo "unknown flag: $arg"; exit 1 ;;
    # Not a repo: a stack name, passed to the skill (which asks if it isn't one).
    *) if d="$(nl_resolve_repo "$arg" 2>/dev/null)"; then DIRS+=("$d"); else ARGS="$ARGS $arg"; fi ;;
  esac
done

# No repo: every repo found, one --add-dir each, never a parent folder (a deep
# scan root could be all of ~/Documents).
if [[ ${#DIRS[@]} -eq 0 ]]; then
  ROOT="$(nl_repos_root)" && REPOS="$(nl_find_repos "$ROOT")" || exit 1
  [[ -n "$REPOS" ]] || { echo "no git repos under $ROOT"; exit 1; }
  while IFS= read -r d; do DIRS+=("$d"); done <<< "$REPOS"
fi
ADD_DIRS=()
for d in "${DIRS[@]}"; do ADD_DIRS+=(--add-dir "$d"); done
MSYS_NO_PATHCONV=1 claude "/nightlight:nightlight$ARGS" --plugin-dir "$NL" --settings "$(nl_settings "${DIRS[@]}")" "${ADD_DIRS[@]}"
