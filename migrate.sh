#!/usr/bin/env bash
# usage: pnpm migrate <repo> --to github — opens an interactive, approval-gated
#   session that moves one repo's open TASKS.md items into GitHub issues, or,
#   for a repo with issues but no TASKS.md, reviews them (tidy) and flips taskSource.
#   Local-to-remote only; a repo argument is required (no no-arg fan-out,
#   since this rewrites a repo's task source).
set -e

NL_CALLER_PWD="${NL_CALLER_PWD:-$PWD}"
cd "$(dirname "$0")"
source lib/paths.sh
git pull --quiet || echo "warn: could not pull latest nightlight rules, running with local copy"

source lib/setup.sh && nl_setup
source lib/settings.sh
NL="$(nl_abspath .)"

REPO=""
TO=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --to) TO="$2"; shift 2 ;;
    --to=*) TO="${1#--to=}"; shift ;;
    *) REPO="$1"; shift ;;
  esac
done

[[ -n "$REPO" ]] || { echo "usage: pnpm migrate <repo> --to github|linear"; exit 1; }
[[ "$TO" == "github" || "$TO" == "linear" ]] || { echo "--to must be github or linear (local to remote, one direction)"; exit 1; }

REPO="$(nl_resolve_repo "$REPO")" || exit 1

if [[ "$TO" == "linear" ]]; then
  TEAM="$(jq -r '.linear.teamId // empty' 2>/dev/null < "$REPO/docs/nightlight-meta.json" || true)"
  echo "warn: Linear team ${TEAM:-<chosen in session>} must be dedicated to this repo; dedupe matches any issue on the team." >&2
fi

MSYS_NO_PATHCONV=1 claude "/nightlight:migrate-tasks --to $TO" --plugin-dir "$NL" --settings "$(nl_settings "$REPO")" --add-dir "$REPO"
