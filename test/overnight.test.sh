#!/usr/bin/env bash
# overnight.sh's PR lookups and prompt text. overnight.sh runs on load, so its
# functions are pulled out by name.
source "$(dirname "$0")/helpers.sh"
source "$NL/lib/task-source.sh"
source "$NL/lib/task-source-github.sh"
source "$NL/lib/git.sh"
for fn in task_branch_token find_orphan_branches load_task_prs find_task_pr resolve_base_branch stack_branch_is_live \
  gh_prompt_prs gh_prompt_pr_create test_cmd_prompt build_task_prompt build_housekeeping_prompt \
  out_of_scope only_order dry_run_repo pr_checks_on merged_open_tasks; do
  body="/^$fn() {/,/^}/p" # bash 3.2 brace-expands this inside $(...)
  eval "$(sed -n "$body" "$NL/overnight.sh")"
  declare -F "$fn" >/dev/null || { echo "can't load $fn from overnight.sh"; exit 1; }
done
GH_REPO_SLUG=acme/app
pulls() { route "GET repos/acme/app/pulls?state=all&per_page=100" "$@"; }
branch_prs() { route "GET repos/acme/app/pulls?state=all&head=$(gh_uri "acme:$1")&per_page=100" "$2"; }
P='overnight/2026-11-01/r1-01'

test_find_task_pr() {
  TASK_PR_CACHE="" TS_NUMERIC_IDS=1
  jq -n --arg p "$P" '[
    {number: 1, state: "closed", merged_at: null, head: {ref: "\($p)-i5-a"}},
    {number: 2, state: "closed", merged_at: "2026-11-02T00:00:00Z", head: {ref: "\($p)-i5-b"}},
    {number: 3, state: "open", merged_at: null, head: {ref: "\($p)-t7-c"}},
    {number: 4, state: "closed", merged_at: "2026-11-02T00:00:00Z", head: {ref: "\($p)-t8-d"}},
    {number: 5, state: "closed", merged_at: null, head: {ref: "\($p)-iENG-9-e"}}]' > "$TMP/p.json"
  pulls "$TMP/p.json"
  load_task_prs || fail "prime"
  eq "$(find_task_pr x 5)" "merged #2" "merged beats closed"
  eq "$(find_task_pr x 7)" "open #3" "open legacy -t PR counts"
  eq "$(find_task_pr x 8)" "" "merged legacy -t PR ignored for numeric ids"
  eq "$(find_task_pr x 6)" "" "no PR"
  TS_NUMERIC_IDS=0
  eq "$(find_task_pr x 8)" "merged #4" "opaque ids count legacy PRs in any state"
  eq "$(find_task_pr x eng-9)" "closed #5" "case-insensitive"
  eq "$(ncalls pulls)" 1 "listed once, cached across \$(...) calls"
}
test_find_task_pr_local() {
  TASK_PR_CACHE="" TS_NUMERIC_IDS=1 TASK_SOURCE=local
  jq -n --arg p "$P" '[
    {number: 1, state: "closed", merged_at: "2026-11-02T00:00:00Z", head: {ref: "\($p)-t12-ci"}},
    {number: 2, state: "open", merged_at: null, head: {ref: "\($p)-t13-zips"}},
    {number: 3, state: "closed", merged_at: "2026-11-02T00:00:00Z", head: {ref: "\($p)-i14-issue"}}]' > "$TMP/p.json"
  pulls "$TMP/p.json"
  load_task_prs || fail "prime"
  eq "$(find_task_pr x 12)" "merged #1" "local mode counts its own -t PRs, merged included"
  eq "$(find_task_pr x 13)" "open #2" "open -t PR"
  eq "$(find_task_pr x 14)" "" "a merged -i PR isn't a local task's PR"
  pr_checks_on || fail "local mode checks PRs once the list loaded"
  TASK_PR_CACHE=""; pr_checks_on && fail "local mode skips PR checks when the list didn't load"
  return 0
}
test_merged_open_tasks() {
  TASK_PR_CACHE="" TS_NUMERIC_IDS=1 TASK_SOURCE=local
  jq -n --arg p "$P" '[
    {number: 44, state: "closed", merged_at: "2026-12-01T00:00:00Z", head: {ref: "\($p)-t12-ci"}},
    {number: 45, state: "open", merged_at: null, head: {ref: "\($p)-t13-zips"}}]' > "$TMP/p.json"
  pulls "$TMP/p.json"; load_task_prs || fail "prime"
  local out; out="$(merged_open_tasks $'12\tlead-search\tf' $'13\tlead-search\tf' $'20\tlead-search\tf')"
  eq "$out" "- #12: PR #44 merged, but the task is still open in TASKS.md" "only the merged one"
  TASK_SOURCE=github; eq "$(merged_open_tasks $'12\tlead-search\tf')" "" "remote modes sweep issues themselves"
}
test_only_order_local_skips_merged_predecessor() {
  TASK_PR_CACHE="" TS_NUMERIC_IDS=1 TASK_SOURCE=local
  jq -n --arg p "$P" '[{number: 44, state: "closed", merged_at: "2026-12-01T00:00:00Z", head: {ref: "\($p)-t12-ci"}}]' > "$TMP/p.json"
  pulls "$TMP/p.json"; load_task_prs || fail "prime"
  ONLY=20; eq "$(only_order $'12\tlead-search\ta' $'20\tlead-search\tb' 2>/dev/null)" $'20\tlead-search\tb' "a merged earlier task doesn't block --only"
  TASK_PR_CACHE="[]"; only_order $'12\tlead-search\ta' $'20\tlead-search\tb' >/dev/null 2>&1 && fail "an open earlier task with no PR still blocks"
  return 0
}
test_find_task_pr_failure() {
  TASK_PR_CACHE="" TS_NUMERIC_IDS=1; pulls '!1 HTTP 401'
  find_task_pr x 5; eq "$?" 1 "gh failure"; eq "$TASK_PR_CACHE" "" "nothing cached"
}
test_find_task_pr_real_pages() {
  TASK_PR_CACHE="" TS_NUMERIC_IDS=1
  jq '.[0:50]' "$GH_STUB_FIXTURES/nl-pulls-all.json" > "$TMP/a.json"; jq '.[50:]' "$GH_STUB_FIXTURES/nl-pulls-all.json" > "$TMP/b.json"
  pulls "$TMP/a.json" "$TMP/b.json"
  local id n; read -r id n < <(jq -r '[.[] | select(.head.ref | test("^overnight/.*-t[0-9]+-")) | select(.merged_at)] | last | "\(.head.ref | capture("-t(?<n>[0-9]+)-").n) \(.number)"' "$GH_STUB_FIXTURES/nl-pulls-all.json" | tr -d '\r')
  TS_NUMERIC_IDS=0; eq "$(find_task_pr x "$id")" "merged #$n" "a merged task PR on the second page"
}
test_orphans_and_live() {
  local c; c="$(make_repo acme/app)"; TASK_SOURCE=local
  git -C "$c" branch -q "$P-t4-orphan"; git -C "$c" branch -q "$P-t4-haspr"; git -C "$c" branch -q "$P-t5-other"
  echo '[]' > "$TMP/none.json"; echo '[{"number": 9, "state": "open", "merged_at": null}]' > "$TMP/one.json"
  branch_prs "$P-t4-orphan" "$TMP/none.json"; branch_prs "$P-t4-haspr" "$TMP/one.json"
  eq "$(find_orphan_branches "$c" 4)" "$P-t4-orphan"
  stack_branch_is_live "$c" "$P-t4-orphan" || fail "existing branch is live"
  branch_prs gone "$TMP/none.json"; stack_branch_is_live "$c" gone && fail "no branch, no PR is not live"
  branch_prs merged-gone "$TMP/one.json"; stack_branch_is_live "$c" merged-gone || fail "a PR keeps it live"
  stack_branch_is_live "$c" unknown || fail "gh failure counts as live"
}
test_resolve_base_branch() {
  local c; c="$(make_repo acme/app)"; local map=""
  git -C "$c" branch -q prior; git -C "$c" push -q origin prior
  eq "$(resolve_base_branch "$c" solo main "$map")" main
  echo '[{"number": 2, "state": "open", "merged_at": null}]' > "$TMP/o.json"; branch_prs prior "$TMP/o.json"
  eq "$(resolve_base_branch "$c" s main "$map" $'## x\nBranch: prior')" prior "unmerged: chain"
  : > "$GH_STUB_DIR/routes"
  echo '[{"number": 2, "state": "closed", "merged_at": "2026-11-02T00:00:00Z"}]' > "$TMP/m.json"; branch_prs prior "$TMP/m.json"
  eq "$(resolve_base_branch "$c" s main "$map" $'## x\nBranch: prior' 2>"$TMP/e")" main "merged: re-root"
  has "$(cat "$TMP/e")" "already merged into main"
  map=$'s\told\nsolo-ish\tother\ns\tsame-run\n'; eq "$(resolve_base_branch "$c" s main "$map")" same-run
  map=$'2.10\tten\n'; eq "$(resolve_base_branch "$c" 2.1 main "$map" 2>/dev/null)" main "2.1 does not match 2.10"
  map=$'a\\tb\tesc\n'; eq "$(resolve_base_branch "$c" 'a\tb' main "$map")" esc "backslashes stay literal"
}

test_only_order() {
  TASK_SOURCE=local
  local -a r=($'3	solo	f3' $'4	auth	f4' $'5	auth	f5' $'6	solo	f6')
  ONLY='6, #3'; eq "$(only_order "${r[@]}")" $'6	solo	f6
3	solo	f3' "listed order, # and spaces ignored"
  ONLY='4,5,99,4'; eq "$(only_order "${r[@]}" 2>"$TMP/e")" $'4	auth	f4
5	auth	f5' "unknown and repeated ids dropped"
  has "$(cat "$TMP/e")" "99 is not an open task"
  ONLY='5,4'; only_order "${r[@]}" > "$TMP/o" 2>"$TMP/e" && fail "stack listed out of order"
  has "$(cat "$TMP/e")" "list 4 before it"; eq "$(cat "$TMP/o")" "" "nothing printed on failure"
  ONLY='5'; only_order "${r[@]}" >/dev/null 2>&1 && fail "open unlisted predecessor, local"
  TASK_SOURCE=github TS_NUMERIC_IDS=1 TASK_PR_CACHE=""
  jq -n --arg p "$P" '[{number: 8, state: "open", merged_at: null, head: {ref: "\($p)-i4-a"}}]' > "$TMP/p.json"; pulls "$TMP/p.json"
  eq "$(only_order "${r[@]}")" $'5	auth	f5' "predecessor with a PR is done for dispatch"
  TASK_SOURCE=linear ONLY='eng-2'; eq "$(only_order $'ENG-2	solo	f')" $'ENG-2	solo	f' "ids match case-insensitively"
}
test_dry_run_local() {
  local c; c="$(make_repo acme/app)"
  source "$NL/lib/task-source-local.sh"; TASK_SOURCE=local STACK="" STOP_AFTER="" LIMIT="" ONLY=""
  printf '%s
' '## Agent-Ready' '' '- [ ] #3 [stack: solo] **Fix login** - soon' '- [ ] #4 [stack: auth] Add rate limit' '  - sub'     '- [ ] #5 Second auth' '' '## Decisions (human only)' '- [ ] #9 decide' > "$c/TASKS.md"
  eq "$(dry_run_repo "$c" app)" $'app	3	solo	Fix login - soon
app	4	auth	Add rate limit
app	5	auth	Second auth'
  ONLY='4,5,3' LIMIT=2; eq "$(dry_run_repo "$c" app)" $'app	4	auth	Add rate limit
app	5	auth	Second auth' "--only order, then --limit"
  ONLY='' LIMIT='' STACK=auth; eq "$(dry_run_repo "$c" app | cut -f2 | tr '
' ' ')" "4 5 " "--stack"
  eq "$(git -C "$c" status --porcelain)" "?? TASKS.md" "repo untouched"
  printf '%s\n' '' '## Discovered' '- [ ] Try caching' >> "$c/TASKS.md"
  STACK=''; dry_run_repo "$c" app >/dev/null 2>"$TMP/e"; has "$(cat "$TMP/e")" "unplanned: app has 1 Discovered item(s)"
}

no_graphql() { [[ ! "$1" =~ gh\ (issue|pr|label|repo)\ (view|list|create|edit|close|comment|merge) ]] || fail "GraphQL gh command in prompt: ${BASH_REMATCH[0]}"; }
test_task_prompt_github() {
  TASK_SOURCE=github TS_GITHUB_REPO=acme/tracker TS_LABELS_JSON='{}' EXTRA_INSTRUCTIONS="" TS_NUMERIC_IDS=1
  NL_TEST_SRC=saved NL_TEST_CMD="pnpm test"
  local p; p="$(build_task_prompt "- [ ] #5 x" 5 solo main "" 01 1)"
  has "$p" 'test command is `pnpm test` (saved'
  NL_TEST_SRC=detected; has "$(build_task_prompt "- [ ] #5 x" 5 solo main "" 01 1)" "unless the target's CLAUDE.md names a different one"
  NL_TEST_SRC=""; has "$(build_task_prompt "- [ ] #5 x" 5 solo main "" 01 1)" "No test command is saved or detected"
  has "$p" "gh api -X POST repos/acme/app/pulls -f head=<branch> -f base=main"
  has "$p" "gh api repos/acme/tracker/issues/5 --jq"
  has "$p" "gh api 'repos/acme/app/pulls?state=all&head=acme:<branch>'"
  no_graphql "$p"
  p="$(build_task_prompt "- [ ] #6 y" 6 ui overnight/prev "## e" 02 1 "" 'issue #7, currently titled "stack-notes: ui"')"
  has "$p" "-f base=overnight/prev"; has "$p" "repos/acme/tracker/issues/<number>/comments"; no_graphql "$p"
}
test_housekeeping_prompts() {
  TS_GITHUB_REPO=acme/tracker TS_LABELS_JSON='{}' TS_LINEAR_TEAM_ID=ENG TS_LINEAR_STATUSES_JSON='{}'
  local p
  TASK_SOURCE=local; p="$(build_housekeeping_prompt "TASK_RESULT: #1" "" 2 " --keep a")"
  has "$p" "$NL/.claude/skills/housekeeping/SKILL.md"; has "$p" "run number R is 2"; has "$p" "extra arguments: --keep a."
  has "$p" "TASK_RESULT: #1"; has "$p" "NEEDS HUMAN: <exact steps>"; has "$p" "repos/acme/app/pulls/<number>"; no_graphql "$p"
  lacks "$p" "earlier run's housekeeping never ran"; lacks "$p" "nl:blocked"
  p="$(build_housekeeping_prompt "" "" 2 "" "- #12: PR #44 merged, but the task is still open in TASKS.md")"
  has "$p" "earlier run's housekeeping never ran"; has "$p" "- #12: PR #44 merged"; has "$p" "extra arguments: (none)"; no_graphql "$p"
  TASK_SOURCE=github; p="$(build_housekeeping_prompt "" "" 2)"
  has "$p" "repos/acme/tracker/issues/<n>/labels"; has "$p" "add the nl:blocked label"; lacks "$p" "TASKS.md"; no_graphql "$p"
  source "$NL/lib/task-source-linear.sh"
  echo '{"ENG-7": {"original": "Backlog", "set": "In Progress"}}' > "$TMP/ledger.json"
  TASK_SOURCE=linear LINEAR_LEDGER="$TMP/ledger.json"; p="$(build_housekeeping_prompt "" "" 2)"
  has "$p" '{"ENG-7":{"original":"Backlog","set":"In Progress"}}' "the ledger itself, not its path"; lacks "$p" "ledger.json"; has "$p" "\"In Progress\" (started)"; has "$p" "UpdateIssue's labels add operation"; no_graphql "$p"
  echo '{}' > "$TMP/ledger.json"; lacks "$(build_housekeeping_prompt "" "" 2)" "Part 3" "empty ledger"
  LINEAR_LEDGER=""; lacks "$(build_housekeeping_prompt "" "" 2)" "Part 3" "no ledger, nothing to restore"
}
# Every claude call in overnight.sh, with its continuation lines joined.
test_every_session_gets_the_rules_file() {
  local joined sessions
  joined="$(grep -vE '^[[:space:]]*#' "$NL/overnight.sh")"; joined="${joined//\\$'\n'/ }"
  sessions="$(grep -E '(^|[|;&(])[[:space:]]*claude[[:space:]]+-' <<< "$joined")"
  [[ -n "$sessions" ]] || fail "found no claude call"
  eq "$(grep -vF -e '--append-system-prompt-file "$NL_RULES"' <<< "$sessions")" "" "claude call without the rules file"
  has "$joined" 'NL_RULES="$(nl_rules_copy "$NL_RULES_DIR")"'
  has "$joined" 'rm -rf "$NL_RULES_DIR"' "cleaned up on exit"
}
test_rules_copy_survives_checkouts() {
  source "$NL/lib/paths.sh"
  local copy; copy="$(nl_rules_copy "$TMP")" || fail "copy"
  [[ "$copy" != "$NL/rules/"* ]] || fail "copy is inside the checkout: $copy"
  eq "$(cat "$copy")" "$(cat "$NL/rules/overnight.md")" "same content"
  # A checkout that lacks the rules: the copy is still there.
  local repo="$TMP/clone"; mkdir -p "$repo/rules"; echo x > "$repo/rules/overnight.md"
  (cd "$repo" && git init -q && git add . && git -c user.email=a@b -c user.name=n commit -qm c && git checkout -q -b old && git rm -q -r rules && git -c user.email=a@b -c user.name=n commit -qm d) || fail "fixture"
  [[ ! -e "$repo/rules/overnight.md" ]] || fail "fixture still has rules"
  [[ -s "$copy" ]] || fail "copy gone"
}
# The rules are in the system prompt: only the target repo's CLAUDE.md is named.
test_no_prompt_names_nightlights_claude_md() {
  TS_GITHUB_REPO=acme/tracker TS_LABELS_JSON='{}' TS_LINEAR_TEAM_ID=ENG TS_LINEAR_STATUSES_JSON='{}' EXTRA_INSTRUCTIONS="" NL_TEST_CMD="pnpm test"
  source "$NL/lib/task-source-linear.sh"
  local p own="target's CLAUDE.md" its="the one its CLAUDE.md names" rules='"Overnight Agent Workflow" rules in your system prompt'
  for TASK_SOURCE in local github linear; do
    for NL_TEST_SRC in saved detected ""; do
      for p in "$(build_task_prompt "- [ ] #5 x" 5 solo main "" 01 1)" \
        "$(build_task_prompt "- [ ] #5 x" 5 ui main "" 01 1 old-branch ref)" \
        "$(build_task_prompt "- [ ] #5 x" 5 ui prev "## e" 01 1 "" ref)"; do
        has "$p" "$rules" "$TASK_SOURCE task prompt"
        p="${p//"$own"/}"; lacks "${p//"$its"/}" "CLAUDE.md" "$TASK_SOURCE task prompt"
      done
    done
    p="$(build_housekeeping_prompt "TASK_RESULT: #1" "- #2" 2 " --keep a" "- #3")"
    has "$p" ".claude/skills/housekeeping/SKILL.md" "$TASK_SOURCE housekeeping prompt"; lacks "$p" "CLAUDE.md" "$TASK_SOURCE housekeeping prompt"
  done
}

for f in $(declare -F | awk '$3 ~ /^test_/ {print $3}'); do t "${f#test_}" "$f"; done
done_testing
