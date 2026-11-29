#!/usr/bin/env bash
# usage: pnpm prd <repo> [topic...] — opens an interactive /write-prd session
#   that drafts a PRD in the repo's docs/prd/ with you, then opens and merges a PR for it.
#   The topic (free text, e.g. "lead map") seeds the draft; without one, the
#   skill asks. A repo argument is required (no no-arg fan-out).
set -e

cd "$(dirname "$0")"
git pull --quiet || echo "warn: could not pull latest nightlight rules, running with local copy"

set -a; source .env; set +a
source lib/settings.sh
: "${PROJECT_REPOS_DIR:?PROJECT_REPOS_DIR not set in .env}"

REPO="${1:-}"
[[ -n "$REPO" ]] || { echo "usage: pnpm prd <repo> [topic...]"; exit 1; }
shift
TOPIC="$*"

# same repo resolution as plan.sh / discover.sh / tidy.sh
[[ "$REPO" != "$(basename "$PWD")" ]] || REPO="."
[[ -d "$REPO" ]] || REPO="$PROJECT_REPOS_DIR/$REPO"
REPO="$(cd "$REPO" && pwd -W)"

MSYS_NO_PATHCONV=1 claude "/write-prd${TOPIC:+ $TOPIC}" --settings "$(nl_settings "$REPO")" --add-dir "$REPO"
