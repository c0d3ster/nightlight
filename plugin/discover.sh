#!/usr/bin/env bash
# usage: pnpm discover [repo]
#   with repo: scan that one repo (its memory, README, code and docs) for work
#              nobody has written down, and propose additions to its TASKS.md.
#              PRDs don't need this: pnpm plan reads them itself
#   without:   same, but for every repo under the folder you run it from
#              (lib/paths.sh nl_repos_root: else PROJECT_REPOS_DIR) -- discover
#              has no TASKS.md prerequisite (it can create one), so every
#              repo qualifies, no filtering needed
set -e

NL_CALLER_PWD="${NL_CALLER_PWD:-$PWD}"
cd "$(dirname "$0")"
source lib/paths.sh
nl_pull

source lib/setup.sh && nl_setup
source lib/settings.sh
NL="$(nl_abspath .)"

REPO=""
for arg in "$@"; do
  case "$arg" in
    --*) echo "unknown flag: $arg"; exit 1 ;;
    *) REPO="$arg" ;;
  esac
done

if [[ -n "$REPO" ]]; then
  REPO="$(nl_resolve_repo "$REPO")" || exit 1
  MSYS_NO_PATHCONV=1 claude "/nightlight:discover-tasks" --plugin-dir "$NL" --settings "$(nl_settings "$REPO")" --add-dir "$REPO"
else
  # No repo given and no filter exists for discover, so every repo found is in
  # scope. One --add-dir per repo, never the scan root: that could be all of
  # ~/Documents, and the session would get access to everything in it.
  ROOT="$(nl_repos_root)" && REPOS="$(nl_find_repos "$ROOT")" || exit 1
  [[ -n "$REPOS" ]] || { echo "no git repos under $ROOT"; exit 1; }
  DIRS=(); while IFS= read -r d; do DIRS+=("$d"); done <<< "$REPOS"
  ADD_DIRS=()
  for d in "${DIRS[@]}"; do ADD_DIRS+=(--add-dir "$d"); done
  MSYS_NO_PATHCONV=1 claude "/nightlight:discover-tasks" --plugin-dir "$NL" --settings "$(nl_settings "${DIRS[@]}")" "${ADD_DIRS[@]}"
fi
