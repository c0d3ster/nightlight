#!/usr/bin/env bash
# nl_settings [target-dir]...: prints .claude/settings.json as one JSON string for
# `claude --settings`, plus the rules that need this checkout's absolute path:
# - nightlight's own lib scripts, allowed by absolute path only. A `*/lib/...`
#   rule would also match a lib/ dir that a session wrote in the target repo.
# - a deny on edits to this checkout, so a session can't rewrite an allowed
#   script and then run it. Skipped when a target is, or holds, this checkout
#   (dogfooding).
# - the force-push and contents-API denies. They live here, not in the project
#   file, so script sessions can't rewrite history or write files over the API,
#   while an interactive session in this checkout can still push a rebased
#   branch and read files from other repos.
# Passed with --settings, the allowlist also holds in an untrusted checkout,
# where Claude Code ignores a project file's allow rules.
nl_settings() {
  local nl t self=false
  nl="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
  for t; do
    [[ "$t" == -* ]] && continue
    t="$(cd "$t" 2>/dev/null && pwd -P)" || continue
    [[ "$nl/" == "$t/"* ]] && self=true
  done
  jq -c --arg nl "$nl" --argjson self "$self" '
    .permissions.allow += ([
      "stack-notes.sh:*", "ensure-labels.sh:*", "github.sh slug:*",
      "merge-pr.sh * chore/tasks-discover-*", "merge-pr.sh * chore/tasks-plan-*", "merge-pr.sh * chore/tasks-migrate-*",
      "merge-pr.sh * docs/prd-*"
    ] | map("Bash(bash \($nl)/lib/\(.))"))
    | .permissions.deny += (["", "-C * "] | map("Bash(git \(.)push *--force*)", "Bash(git \(.)push -f*)", "Bash(git \(.)push * -f*)") + ["Bash(gh api *contents/*)"])
    | if $self then . else .permissions.deny += ["Edit(/\($nl)/**)"] end
  ' "$nl/.claude/settings.json"
}
