#!/usr/bin/env bash
# Every script parses, and no script, skill, agent or rules file calls gh's
# GraphQL commands (or gh api graphql).
source "$(dirname "$0")/helpers.sh"
cd "$NL" || exit 1

test_bash_n() { local f; for f in *.sh lib/*.sh ../test/*.sh ../test/bin/gh cli/nightlight; do bash -n "$f" || fail "bash -n $f"; done; }
test_no_graphql_gh() {
  local hits
  hits="$(grep -nE 'gh (issue|pr|label|repo) (view|list|create|edit|close|comment|merge|delete)|gh api graphql' \
    *.sh lib/*.sh .claude/skills/*/SKILL.md .claude/agents/*.md CLAUDE.md rules/*.md)"
  eq "$hits" "" "GraphQL gh commands"
}
test_settings_json() {
  jq -e . .claude/settings.json >/dev/null || fail "settings.json invalid"
  eq "$(jq -r '.permissions.allow[] | select(test("gh (issue|pr|label) "))' .claude/settings.json)" "" "no GraphQL gh allows"
}
# plan-tasks and lib/prd.sh parse the PRD format write-prd defines, and dedupe
# on the reference plan-tasks writes: keep the pointer and the spelling in step.
test_prd_contract() {
  local ref='PRD: docs/prd/<file> <unit>' f
  grep -q '^## Format' .claude/skills/write-prd/SKILL.md || fail "write-prd has no Format section"
  has "$(cat .claude/skills/plan-tasks/SKILL.md)" '.claude/skills/write-prd/SKILL.md` (Format)' "plan points at the format"
  for f in plan-tasks write-prd; do has "$(cat ".claude/skills/$f/SKILL.md")" "$ref" "$f PRD reference"; done
}

# write-prd finishes the drafts plan skips; discover and plan only point at it.
test_write_prd_finishes_drafts() {
  local f
  has "$(cat .claude/skills/write-prd/SKILL.md)" '## Finishing a draft' "write-prd finishes drafts"
  for f in plan-tasks discover-tasks; do
    has "$(cat ".claude/skills/$f/SKILL.md")" '`/nightlight:write-prd` finishes them' "$f points drafts at write-prd"
  done
  eq "$(grep -c '## Draft PRDs' .claude/agents/task-scout.md)" 0 "the scout leaves drafts alone"
}

# Macs ship bash 3.2. CI runs the suite on it; this catches the common slips here.
test_no_bash_4_syntax() {
  eq "$(grep -nE '(^|[^a-z])(mapfile|readarray|coproc)[[:space:]]|(declare|local|typeset) -[a-zA-Z]*[An]|(,,?|\^\^?|@[QEPAKa])\}|\|&|&>>|wait -n|\[\[ -v ' *.sh lib/*.sh cli/nightlight | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#')" "" "needs bash 4"
}

# References use /nightlight:<skill> and `nightlight:<agent>`, since a bare name
# can belong to another skill. Paths (/nightlight/lib, /overnight.sh) are fine.
BARE='(^|[^:A-Za-z0-9_-])/(nightlight|plan-tasks|discover-tasks|migrate-tasks|tidy-issues|write-prd|review-prs|housekeeping|overnight|setup)([^A-Za-z0-9.:/_-]|[.:]([^A-Za-z]|$)|$)|`(task-scout|task-investigator|pr-fixer)`'
NAMED_FILES=(*.sh lib/*.sh cli/nightlight README.md ../README.md CLAUDE.md ../CLAUDE.md rules/*.md .claude/skills/*/SKILL.md .claude/agents/*.md)
test_no_bare_names() {
  eq "$(grep -nE "$BARE" "${NAMED_FILES[@]}" | grep -vE '^\.\./README\.md:[0-9]+:The bare names still work')" "" "bare skill or agent names"
  eq "$(grep -c '^The bare names still work' ../README.md)" 1 "the one README note"
}
test_bare_name_pattern() {
  local s
  for s in '/plan-tasks' 'run /nightlight.' '`/overnight [repo]`' '(/write-prd)' 'a `pr-fixer` fixes'; do
    grep -qE "$BARE" <<< "$s" || fail "missed: $s"
  done
  for s in '/nightlight:plan-tasks' '`nightlight:pr-fixer`' './overnight.sh x' '/nightlight/lib' 'docs/nightlight-meta.json' 'name: pr-fixer'; do
    ! grep -qE "$BARE" <<< "$s" || fail "false hit: $s"
  done
}

# A placeholder like /<skill> must carry the /nightlight: prefix too.
PLACEHOLDER='(^|[^:A-Za-z0-9_-])/<skill>'
test_no_bare_placeholder() {
  local s
  eq "$(grep -nE "$PLACEHOLDER" "${NAMED_FILES[@]}")" "" "bare /<skill> placeholder"
  for s in 'Run `/<skill>`' '(/<skill>)'; do
    grep -qE "$PLACEHOLDER" <<< "$s" || fail "missed: $s"
  done
  for s in '/nightlight:<skill>' '<nl>/.claude/skills/<skill>/SKILL.md'; do
    ! grep -qE "$PLACEHOLDER" <<< "$s" || fail "false hit: $s"
  done
}

for f in $(declare -F | awk '$3 ~ /^test_/ {print $3}'); do t "${f#test_}" "$f"; done
done_testing
