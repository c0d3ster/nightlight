#!/usr/bin/env bash
# nl_settings [target-dir]...: prints .claude/settings.json as one JSON string for
# `claude --settings`, plus the rules that need this checkout's absolute path:
# - nightlight's own lib scripts, allowed by absolute path only. A `*/lib/...`
#   rule would also match a lib/ dir that a session wrote in the target repo.
#   On Windows each is allowed in both spellings: the C:/ form the runner's
#   prompts use (Claude Code's path checks reject /c/ paths), and the /c/ form
#   a skill's `pwd` prints.
# - a deny on edits to this checkout, so a session can't rewrite an allowed
#   script and then run it. Skipped when a target is, or holds, this checkout
#   (dogfooding).
# - a deny on reading the state dir's env files, when NL_STATE is set (nl_setup
#   does). The project file's Read(.env) only covers the working folder.
# - the force-push denies. They live here, not in the project file, so script
#   sessions can't rewrite history while an interactive session in this
#   checkout can still push a rebased branch.
# - enabledPlugins turning off an installed nightlight plugin (marketplace or
#   directory copy) for this session only, so the checkout's copy, loaded with
#   --plugin-dir, is the one that runs.
# Passed with --settings, the allowlist also holds in an untrusted checkout,
# where Claude Code ignores a project file's allow rules.
source "$(dirname "${BASH_SOURCE[0]}")/paths.sh"
source "$(dirname "${BASH_SOURCE[0]}")/jq.sh"

nl_settings() {
  local nl nlw t self=false state=""
  nl="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
  nlw="$(nl_abspath "$nl")"
  [[ -z "${NL_STATE:-}" ]] || state="$(cd "$NL_STATE" && pwd -P)"
  for t; do
    [[ "$t" == -* ]] && continue
    t="$(cd "$t" 2>/dev/null && pwd -P)" || continue
    [[ "$nl/" == "$t/"* ]] && self=true
  done
  # MSYS2_ARG_CONV_EXCL keeps Git Bash from rewriting /c/... to C:/... on the
  # way to jq.exe, which made every rule C:/ only and the Edit deny invalid
  # (Windows rules use //c/...). The file goes in on stdin for the same reason.
  MSYS2_ARG_CONV_EXCL='*' jq -c --arg nl "$nl" --arg nlw "$nlw" --arg state "$state" --argjson self "$self" '
    .permissions.allow += ([$nl, $nlw] | unique | map(. as $p | [
      "stack-notes.sh:*", "sweep-stacks.sh:*", "pr-review.sh task-prs:*", "ensure-labels.sh:*", "github.sh slug:*",
      "merge-pr.sh * chore/tasks-discover-*", "merge-pr.sh * chore/tasks-plan-*", "merge-pr.sh * chore/tasks-migrate-*",
      "merge-pr.sh * docs/prd-*"
    ] | map("Bash(bash \($p)/lib/\(.))")) | add)
    | .permissions.deny += (["", "-C * "] | map("Bash(git \(.)push *--force*)", "Bash(git \(.)push -f*)", "Bash(git \(.)push * -f*)", "Bash(git \(.)push * +*)"))
    | if $self then . else .permissions.deny += ["Edit(/\($nl)/**)"] end
    | if $state == "" then . else .permissions.deny += ["Read(/\($state)/.env)", "Read(/\($state)/.env.*)", "Edit(/\($state)/**)"] end
    | .enabledPlugins += {"nightlight@nightlight": false, "nightlight@synced": false}
  ' < "$nl/.claude/settings.json"
}
