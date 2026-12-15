#!/usr/bin/env bash
# usage: pnpm prd <repo> [topic...] — opens an interactive /nightlight:write-prd session
#   that drafts a PRD in the repo's docs/prd/ with you, then opens and merges a PR for it.
#   The topic (free text, e.g. "lead map") seeds the draft; without one, the
#   skill asks. A repo argument is required (no no-arg fan-out).
set -e

NL_CALLER_PWD="${NL_CALLER_PWD:-$PWD}"
cd "$(dirname "$0")"
source lib/paths.sh
git pull --quiet || echo "warn: could not pull latest nightlight rules, running with local copy"

source lib/setup.sh && nl_setup
source lib/settings.sh
NL="$(nl_abspath .)"

REPO="${1:-}"
[[ -n "$REPO" ]] || { echo "usage: pnpm prd <repo> [topic...]"; exit 1; }
shift
TOPIC="$*"

REPO="$(nl_resolve_repo "$REPO")" || exit 1

MSYS_NO_PATHCONV=1 claude "/nightlight:write-prd${TOPIC:+ $TOPIC}" --plugin-dir "$NL" --settings "$(nl_settings "$REPO")" --add-dir "$REPO"
