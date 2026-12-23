#!/usr/bin/env bash
# lib/prd.sh: which PRD units still need planning, and the scripts that ask.
source "$(dirname "$0")/helpers.sh"
source "$NL/lib/prd.sh"

R=""
prd() { mkdir -p "$R/docs/prd"; cat > "$R/docs/prd/$1"; }
units() { "$@" | tr '\t\n' ' ;'; }

test_units_by_status() {
  R="$TMP/r"
  prd a.md <<< $'# PRD: A\n\nStatus: active, 2026-12-01. Owner: x.\n\n## Milestones\n\nStacks: `a: M1 -> M2`\n\n### M1: One\n\nStatus: done\n\n### M2: Two\n\nStatus: todo\n\n## Open questions\n\n### M9: not a milestone'
  prd b.md <<< $'Status: draft, 2026-12-01.\n\n## Milestones\n\n### M1: x'
  prd c.md <<< $'Status: done, 2026-12-01.\n\n## Milestones\n\n### M1: x'
  prd d.md <<< $'# No status\r\n\r\n## Milestones\r\n\r\n### 3a: x\r'
  eq "$(units nl_prd_units "$R")" "a.md M2;d.md 3a;"
}
test_proposed_issues_win_over_milestones() {
  R="$TMP/r"
  prd a.md <<< $'Status: active.\n\n## Milestones\n\n### M1: x\n\nStatus: done\n\n### M2: y\n\nStatus: todo\n\n## Proposed issues\n\n- **M1.1 One.** Acceptance: a.\n- **M2.1 Two.** Acceptance: b. Status: done\n- **M2.2 Three.** Acceptance: c.'
  eq "$(units nl_prd_units "$R")" "a.md M2.2;"
}
test_unreadable_units_still_count_once() {
  R="$TMP/r"
  prd a.md <<< $'Status: active.\n\n## Plan\n\nwords'
  prd b.md <<< $'Status: active.\n\n## Milestones\n\n### First step\n\n### Second step'
  eq "$(units nl_prd_units "$R")" "a.md ?;b.md ?;"
  eq "$(units nl_prd_units "$TMP")" "" "no docs/prd"
}
test_example_in_a_fence_is_not_a_unit() {
  R="$TMP/r"
  prd a.md <<< $'Status: active.\n\n## Milestones\n\n```\n### M7: example\n```\n\n### M1: x'
  eq "$(units nl_prd_units "$R")" "a.md M1;"
}
test_local_drops_tracked_units() {
  R="$TMP/r" TASK_SOURCE=local
  prd a.md <<< $'Status: active.\n\n## Milestones\n\n### M1: a\n\n### M2: b\n\n### M3: c\n\n### M10: d'
  eq "$(units nl_prd_pending "$R")" "a.md M1;a.md M2;a.md M3;a.md M10;" "no TASKS.md"
  mkdir -p "$R/docs/tasks-archive"
  echo '- [ ] #4 [stack: a] Do d (PRD: docs/prd/a.md M10)' > "$R/TASKS.md"
  echo '- [x] #3 Do b. PRD: docs/prd/a.md M2' > "$R/docs/tasks-archive/2026-12-01.md"
  eq "$(units nl_prd_pending "$R")" "a.md M1;a.md M3;" "M10 doesn't track M1"
  TASK_SOURCE=linear; eq "$(units nl_prd_pending "$R" | tr -cd ';')" ";;;;" "a tracker isn't asked"
}
test_dry_run_note() {
  R="$(make_repo acme/app)"
  prd a.md <<< $'Status: active.\n\n## Milestones\n\n### M1: a\n\n### M2: b'
  local out; out="$(bash "$NL/overnight.sh" "$R" --dry-run 2>&1)"
  has "$out" "unplanned: $(basename "$R") has 2 PRD unit(s) needing planning (a.md)" "without a TASKS.md"
  TASK_SOURCE=github; has "$(nl_prd_note "$R" app 2>&1)" "prds: app has 2 PRD unit(s) to check against the tracker (a.md)"
}
# plan.sh with no repo attaches a repo whose only new work is a PRD.
test_plan_attaches_prd_repos() {
  mkdir -p "$TMP/bin" "$TMP/w/withprd/.git" "$TMP/w/draft/.git" "$TMP/w/tasks/.git"
  printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$@" > "%s/args"\n' "$TMP" > "$TMP/bin/claude"; chmod +x "$TMP/bin/claude"
  R="$TMP/w/withprd"; prd a.md <<< $'Status: active.\n\n## Milestones\n\n### M1: a'
  R="$TMP/w/draft"; prd a.md <<< $'Status: draft.\n\n## Milestones\n\n### M1: a'
  echo '- [ ] #1 x' > "$TMP/w/tasks/TASKS.md"
  PATH="$TMP/bin:$PATH" NL_CALLER_PWD="$TMP/w" bash "$NL/plan.sh" > "$TMP/o" 2>&1 || fail "plan.sh: $(cat "$TMP/o")"
  local a; a="$(grep -A1 -- '^--add-dir$' "$TMP/args" | grep "/w/" | sed 's#.*/##' | sort | tr '\n' ' ')"
  eq "$a" "tasks withprd "
  has "$(cat "$TMP/o")" "skip: draft"
}

for f in $(declare -F | awk '$3 ~ /^test_/ {print $3}'); do t "${f#test_}" "$f"; done
done_testing
