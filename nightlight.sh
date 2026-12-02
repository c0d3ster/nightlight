#!/usr/bin/env bash
# usage: pnpm nightlight [repo...] [stack] [discover|plan|execute|overnight] [--deep]
#   Opens an interactive session running /nightlight: migrates repos that have
#   never used nightlight, asks whether to discover, plan, or execute (and
#   chains from there), ranks open tasks by priority across repos for your
#   approval, then starts overnight.sh with that order (--only).
#   repos:   only these (names under PROJECT_REPOS_DIR, or paths); none means
#            every repo under PROJECT_REPOS_DIR
#   stack:   with one repo, check that stack is ready (plans, blocks,
#            decisions), then run just its runnable tasks
#   step:    start at that step instead of being asked (overnight = execute)
#   --deep:  passed to discover
set -e

NL_CALLER_PWD="${NL_CALLER_PWD:-$PWD}"
cd "$(dirname "$0")"
source lib/paths.sh
git pull --quiet || echo "warn: could not pull latest nightlight rules, running with local copy"

set -a; source .env; set +a
source lib/settings.sh
: "${PROJECT_REPOS_DIR:?PROJECT_REPOS_DIR not set in .env}"
command -v jq >/dev/null || { echo "jq is required (see README Requirements)"; exit 1; }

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

# No repo: the whole folder as one --add-dir (the skill enumerates it).
[[ ${#DIRS[@]} -gt 0 ]] || DIRS=("$(nl_abspath "$PROJECT_REPOS_DIR")")
ADD_DIRS=()
for d in "${DIRS[@]}"; do ADD_DIRS+=(--add-dir "$d"); done
MSYS_NO_PATHCONV=1 claude "/nightlight$ARGS" --settings "$(nl_settings "${DIRS[@]}")" "${ADD_DIRS[@]}"
