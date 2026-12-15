#!/usr/bin/env bash
# usage: pnpm discover [repo] [--deep]
#   with repo: turn that one repo's known work (memory and docs/prd/) into
#              task candidates and propose additions to its TASKS.md; --deep
#              also scans its README, code, other docs and research
#   without:   same, but for every repo under PROJECT_REPOS_DIR -- discover
#              has no TASKS.md prerequisite (it can create one), so every
#              repo qualifies, no filtering needed
set -e

NL_CALLER_PWD="${NL_CALLER_PWD:-$PWD}"
cd "$(dirname "$0")"
source lib/paths.sh
git pull --quiet || echo "warn: could not pull latest nightlight rules, running with local copy"

source lib/setup.sh && nl_setup
source lib/settings.sh
NL="$(nl_abspath .)"

REPO=""
DEEP_FLAG=""
for arg in "$@"; do
  case "$arg" in
    --deep) DEEP_FLAG=" --deep" ;;
    --*) echo "unknown flag: $arg"; exit 1 ;;
    *) REPO="$arg" ;;
  esac
done

if [[ -n "$REPO" ]]; then
  REPO="$(nl_resolve_repo "$REPO")" || exit 1
  MSYS_NO_PATHCONV=1 claude "/nightlight:discover-tasks$DEEP_FLAG" --plugin-dir "$NL" --settings "$(nl_settings "$REPO")" --add-dir "$REPO"
else
  # No repo given and no filter exists for discover, so every repo under
  # PROJECT_REPOS_DIR is in scope -- attach the whole folder as one --add-dir
  # rather than building one flag per repo (identical access either way when
  # nothing gets excluded). The /nightlight:discover-tasks skill enumerates
  # the repo subdirectories itself once it's running.
  PROJECT_REPOS_DIR="$(nl_abspath "$PROJECT_REPOS_DIR")"
  MSYS_NO_PATHCONV=1 claude "/nightlight:discover-tasks$DEEP_FLAG" --plugin-dir "$NL" --settings "$(nl_settings "$PROJECT_REPOS_DIR")" --add-dir "$PROJECT_REPOS_DIR"
fi
