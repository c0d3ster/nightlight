#!/usr/bin/env bash
# usage: bash install.sh --unlink
#   Removes the links an earlier install.sh made in ~/.claude/skills and
#   ~/.claude/agents, and only those that point into this checkout. With no flag
#   it prints how to install the plugin, which replaced the links.
#   Kept for one release: delete this file in the release after v1.0.0.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [[ "${1:-}" != --unlink ]]; then
  cat <<'MSG'
nightlight is now a Claude Code plugin. Install it with:
  claude plugin marketplace add c0d3ster/nightlight
  claude plugin install nightlight@nightlight
To remove links an earlier install.sh made: bash install.sh --unlink
MSG
  exit 0
fi

# Goes by the links, not this checkout's files, so a link to a skill that has
# since been removed goes too.
for kind in skills agents; do
  for target in "$HOME/.claude/$kind"/*; do
    [[ -L "$target" && "$(readlink "$target")" == "$REPO_DIR/.claude/$kind/"* ]] || continue
    rm "$target"
    echo "Unlinked: $(basename "$target")"
  done
done
echo "Done."
