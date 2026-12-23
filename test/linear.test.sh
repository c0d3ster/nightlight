#!/usr/bin/env bash
# Linear mode: the snapshot and its check, the short MCP sessions (a claude stub
# that plays back the server's text format), status writes and the runner around them.
source "$(dirname "$0")/helpers.sh"
source "$NL/lib/git.sh"
source "$NL/lib/task-source.sh"
source "$NL/lib/task-source-linear.sh"
eval "$(sed -n '/^queue_linear_tasks() {/,/^}/p' "$NL/overnight.sh")"
eval "$(sed -n '/^build_task_prompt() {/,/^}/p;/^gh_prompt_prs() {/,/^}/p;/^gh_prompt_pr_create() {/,/^}/p;/^task_branch_token() {/,/^}/p' "$NL/overnight.sh")"
test_cmd_prompt() { :; } # overnight.sh has a function by this name
T=d1ea3cd4-3c80-4c85-921f-fbc117d56820
TS_LABELS_JSON='{}' TS_LINEAR_STATUSES_JSON='{}' TS_LINEAR_TEAM_ID=ENG TASK_SOURCE=linear

# ---- the server's text format ----
issue() { # issue <n> <title> <status> <type> <priority> <created> <label>...
  local n="$1" l; printf ' -\n  id: 00000000-0000-4000-8000-%012d\n  createdAt: 2026-11-0%sT00:00:00.000Z\n  title: %s\n  identifier: ENG-%s\n  description: |\n   Do %s.\n   \n    status: Done\n   -\n  status: %s\n  statusType: %s\n  priority: %s\n  labels:\n' "$n" "$6" "$2" "$n" "$n" "$3" "$4" "$5"
  shift 6; for l; do printf '   -\n    id: x\n    name: %s\n' "$l"; done
  printf '  comments: []\n'
}
page() { printf 'generatedFilter: {"and":[]}\npage:\n offset: %s\n count: %s\n hasMore: %s\n%s:\n' "$1" "$2" "$3" "$4"; } # <offset> <count> <hasMore> <key>
USER_TEXT=$'user:\n id: u1\n name: Someone'
TEAM_TEXT=$'entities:\n -\n  id: '"$T"$'\n  type: Team\n  key: ENG\n  issueStates:\n   -\n    id: st-todo\n    name: Todo\n   -\n    id: st-prog\n    name: In Progress\n  entityName: Team'

# A claude stub that logs its arguments and prompt, then runs $TMP/play.
stub_claude() {
  mkdir -p "$TMP/bin" "$TMP/s"
  cat > "$TMP/bin/claude" <<'STUB'
#!/usr/bin/env bash
cat > "$TMP/prompt"; cat "$TMP/prompt" >> "$TMP/prompts"; printf '%s\n' "$*" >> "$TMP/args"
echo '{"type":"system","subtype":"init","mcp_servers":[{"name":"linear","status":"'"${MCP_STATUS:-connected}"'"}]}'
# ok <tool> <input json> <text> / bad ...: one call and its result
i=0
call() { i=$((i+1)); jq -cn --arg i "t$i" --arg n "mcp__linear__$1" --argjson in "$2" '{type:"assistant",message:{content:[{type:"tool_use",id:$i,name:$n,input:$in}]}}'
  jq -cn --arg i "t$i" --arg t "$3" --argjson e "$4" '{type:"user",message:{content:[{type:"tool_result",tool_use_id:$i,is_error:$e,content:[{type:"text",text:$t}]}]}}'; }
ok() { call "$1" "$2" "$3" false; }
bad() { call "$1" "$2" "$3" true; }
# The arguments the prompt gave for a tool, with the team id filled in.
given() { grep -o "$1 {.*" "$TMP/prompt" | sed "s/^$1 //; s/<team id>/$T/"; }
source "$TMP/play"
echo '{"type":"result","subtype":"success","is_error":false,"result":"done","total_cost_usd":0.01,"duration_ms":1000,"num_turns":2,"usage":{}}'
exit "${CLAUDE_EXIT:-0}"
STUB
  chmod +x "$TMP/bin/claude"; export TMP T USER_TEXT TEAM_TEXT; PATH="$TMP/bin:$PATH"
}
play() { cat > "$TMP/play"; }
# The usual session: signed in, the team, and $TMP/s/p<skip> as the issue pages.
play_issues() {
  play <<'P'
ok GetCurrentUser '{}' "$USER_TEXT"
ok RetrieveEntities "$(given RetrieveEntities)" "$TEAM_TEXT"
for f in "$TMP"/s/p*; do ok ListIssues "$(given ListIssues | jq -c --argjson s "${f##*/p}" '.skip = $s')" "$(cat "$f")"; done
P
}
backlog() {
  { page 0 4 true issues
    issue 1 'First: a title, with "quotes"' Backlog backlog 'No priority' 1 nl:agent-ready nl:stack:auth
    issue 2 'Inherits auth' Backlog backlog Low 2 nl:verify
    issue 3 'Urgent solo' Todo unstarted Urgent 3 'Kind › nl:agent-ready' nl:stack:solo
    issue 4 'Blocked' Backlog backlog Urgent 4 nl:agent-ready nl:blocked; } > "$TMP/s/p0"
  { page 4 3 false issues
    issue 5 'Found' Backlog backlog 'No priority' 5 nl:discovered
    issue 6 'Solo, no priority' Backlog backlog 'No priority' 6 nl:research nl:stack:solo
    issue 7 'Needs you' Backlog backlog High 7 nl:agent-ready nl:needs-human; } > "$TMP/s/p4"
}
ORDER=$'ENG-3 solo\nENG-1 auth\nENG-2 auth\nENG-6 solo'

test_mcp_snapshot_lists_in_order() {
  stub_claude; backlog; play_issues
  ts_is_eligible x || fail "eligible: $?"
  eq "$(ts_list_tasks x "$TMP/out" | cut -f1,2 | tr '\t' ' ')" "$ORDER"
  eq "$(ts_discovered_count x)" 1; eq "$(wc -l < "$TMP/args" | tr -d ' ')" 1 "one session per run"
  eq "$(cat "$TMP/out/0002-ENG-1.task")" $'- [ ] ENG-1 [stack: auth] First: a title, with "quotes"\n\nDo 1.\n\n status: Done\n-' "text verbatim, and fake fields inside it stay text"
}
test_mcp_json_results() { # the server also answers in plain JSON
  stub_claude; backlog; play_issues; local f
  for f in "$TMP"/s/p*; do
    jq -Rsc "$(cat "$NL/lib/linear-mcp.jq") parse_text | .page |= {offset: (.offset | tonumber), count: (.count | tonumber), hasMore: (.hasMore == \"true\")}" < "$f" > "$TMP/j" && mv "$TMP/j" "$f"
  done
  has "$(cat "$TMP/s/p4")" '"hasMore":false'
  eq "$(ts_list_tasks x "$TMP/out" | cut -f1,2 | tr '\t' ' ')" "$ORDER"
}
test_mcp_session_is_locked_down() {
  stub_claude; backlog; play_issues; ts_linear_fetch
  local a deny; a="$(cat "$TMP/args")"
  has "$a" "--permission-mode dontAsk"; has "$a" "--tools ToolSearch "; has "$a" "--allowedTools ToolSearch,mcp__linear__GetCurrentUser,mcp__linear__RetrieveEntities,mcp__linear__ListIssues --disallowedTools"
  deny="${a#*--disallowedTools }"; deny=",${deny%% *},"
  for t in UpdateIssue CreateIssue PostComment UpdateDocument DeleteIssue; do has "$deny" ",mcp__linear__$t,"; done
  lacks "$deny" ",mcp__linear__ListIssues,"
}
fails_with() { # fails_with <text>: the read fails with exit 2 and dispatches nothing
  local rc=0; TS_LINEAR_SNAPSHOT=""; ts_is_eligible x 2>"$TMP/e" || rc=$?
  eq "$rc" 2 "exit code"; has "$(cat "$TMP/e")" "$1"; eq "$(ts_list_tasks x "$TMP/o2" 2>/dev/null)" "" "nothing to dispatch"
}
test_incomplete_or_altered_reads_fail() {
  stub_claude; backlog; play_issues
  mv "$TMP/s/p4" "$TMP/p4"; fails_with "read only the first 4 tasks"
  head -n 40 "$TMP/p4" > "$TMP/s/p4"; fails_with "read only the first 4 tasks" # page cut off
  sed '$d' "$TMP/p4" > "$TMP/s/p4"; fails_with "ENG-7 came back without its comments" # inside the last issue
  sed 's/^ offset: 4/ offset: 5/' "$TMP/p4" > "$TMP/s/p4"; fails_with "read only the first 4 tasks" # a gap
  sed 's/^ hasMore: false/ hasMore: true/' "$TMP/p4" > "$TMP/s/p4"; fails_with "read only the first 7 tasks"
  sed 's/^ hasMore: false//' "$TMP/p4" > "$TMP/s/p4"; fails_with "read only the first 7 tasks"
  sed 's/^ offset: 4/ offset: 3/' "$TMP/p4" > "$TMP/s/p4"; fails_with "changed while"
  echo "result too large, saved to a file" > "$TMP/s/p4"; fails_with "read only the first 4 tasks"
  cp "$TMP/p4" "$TMP/s/p4"; TS_LINEAR_SNAPSHOT=""; ts_is_eligible x || fail "whole again"
  # A call with another filter or team doesn't count.
  sed -i.bak "s/'\.skip = \$s'/'.skip = \$s | .filter.labels = {\"\$any\": [\"x\"]}'/" "$TMP/play"; fails_with "couldn't read tasks"
  sed 's/^  key: ENG/  key: OPS/' <<< "$TEAM_TEXT" > "$TMP/t"; TEAM_TEXT="$(cat "$TMP/t")"; play_issues; fails_with "couldn't read team ENG"
}
test_bad_login_says_so_once() {
  stub_claude; play <<< "bad GetCurrentUser '{}' 'Unauthorized'"
  export MCP_STATUS=needs-auth; fails_with "sign in with /mcp"; eq "$(grep -c . "$TMP/e")" 1 "one message"
  MCP_STATUS=failed; fails_with "sign in with /mcp"
  MCP_STATUS=connected; fails_with "sign in with /mcp"
  printf '#!/usr/bin/env bash\necho "Not logged in" >&2; exit 1\n' > "$TMP/bin/claude"; fails_with "didn't start: Not logged in"
}
test_snapshot_check() {
  local good='{"complete":true,"states":[],"issues":[{"id":"a","identifier":"ENG-1","title":"t","description":null,"createdAt":"2026-11-01T00:00:00Z","priority":0,"state":{"name":"Todo","type":"unstarted"},"labels":["x"],"comments":[]}]}' f
  ts_linear_check_snapshot <<< "$good" || fail "good one"
  bad() { ts_linear_check_snapshot <<< "$1" 2>"$TMP/e" && fail "passed: $2"; has "$(cat "$TMP/e")" "$2"; }
  bad '{nope' "not valid JSON"; bad '' "not a snapshot"; bad '[]' "not a snapshot"; bad "$(jq -c '.complete = false' <<< "$good")" "complete is not true"
  for f in id title createdAt priority state labels comments identifier; do bad "$(jq -c --arg f "$f" 'del(.issues[0][$f])' <<< "$good")" ": $f"; done
  bad "$(jq -c '.issues += .issues' <<< "$good")" "listed twice"
}
find_task_pr() { return 0; }
test_mcp_queue_and_started() {
  stub_claude; backlog; play_issues; TS_LINEAR_STATUSES_JSON='{"queued": "Todo"}' STACK="" LIMIT=3
  ts_linear_fetch; local recs=(); while IFS= read -r r; do recs+=("$r"); done < <(ts_list_tasks x "$TMP/out")
  # ENG-3 is already in Todo. ENG-2's write fails.
  play <<'P'
n=0; while IFS= read -r c; do n=$((n+1)); if [[ $n == 1 ]]; then ok UpdateIssue "$c" ok; else bad UpdateIssue "$c" nope; fi; done < <(given UpdateIssue)
P
  queue_linear_tasks "$TMP/l/ledger.json" x "${recs[@]}" 2>"$TMP/e"
  eq "$(grep -o 'UpdateIssue {.*' "$TMP/prompt")" 'UpdateIssue {"issue":{"id":"00000000-0000-4000-8000-000000000001"},"state":{"id":"st-todo"}}
UpdateIssue {"issue":{"id":"00000000-0000-4000-8000-000000000002"},"state":{"id":"st-todo"}}'
  has "$(tail -n1 "$TMP/args")" "--allowedTools ToolSearch,mcp__linear__UpdateIssue --disallowedTools"
  eq "$(cat "$TMP/e")" "warn: couldn't move ENG-2 to \"Todo\""
  eq "$(jq -c . "$TMP/l/ledger.json")" '{"ENG-1":{"original":"Backlog","set":"Todo"},"ENG-2":{"original":"Backlog","set":"Todo"}}'
  # The session sets started itself, from exact ids; the ledger keeps the original.
  local p; EXTRA_INSTRUCTIONS="" GH_REPO_SLUG=a/b NL_TEST_SRC=""; p="$(build_task_prompt x ENG-1 solo main "" 01 1)"
  has "$p" '{"issue": {"id": "00000000-0000-4000-8000-000000000001"}, "state": {"id": "st-prog"}}'
  ts_linear_move "$TMP/l/ledger.json" ENG-1 started
  eq "$(jq -c '.["ENG-1"]' "$TMP/l/ledger.json")" '{"original":"Backlog","set":"In Progress"}'
  lacks "$(build_task_prompt x ENG-1 solo main "" 01 1)" "Before anything else, move" "already moved"
  TS_LINEAR_STATUSES_JSON='{"started": "Nope"}'; ts_linear_move "$TMP/l/x.json" ENG-6 started 2>"$TMP/e"
  has "$(cat "$TMP/e")" 'no status named "Nope"'; [[ ! -e "$TMP/l/x.json" ]] || fail "recorded a move that can't happen"
}
test_mcp_ledger_prune() {
  stub_claude; backlog; play_issues; TS_LINEAR_STATUSES_JSON='{"queued": "Todo"}'; ts_linear_fetch
  echo '{"ENG-3":{"original":"Backlog","set":"Todo"},"ENG-1":{"original":"Triage","set":"Todo"},"ENG-99":{"original":"Backlog","set":"Todo"}}' > "$TMP/l.json"
  ts_linear_ledger_prune "$TMP/l.json"; eq "$(jq -c keys "$TMP/l.json")" '["ENG-3"]' "still queued stays, moved and closed ones go"
}
test_mcp_stack_notes() {
  stub_claude
  play <<'P'
ok GetCurrentUser '{}' "$USER_TEXT"
ok ListDocuments "$(given ListDocuments)" "$(cat "$TMP/s/docs")"
ok RetrieveEntities '{"entities":[{"type":"Document","id":"d1"}],"selectByType":{"Document":{"title":true,"body":true}}}' $'entities:\n -\n  id: d1\n  type: Document\n  title: [done] stack-notes: ui\n  body: |\n   ## ENG-1 One\n   \n   Branch: overnight/a\n  headings:\n   - https://x/y#z\n  entityName: Document'
P
  { page 0 3 false documents; printf ' -\n  id: d1\n  title: [done] stack-notes: ui\n  parent:\n   id: p\n   type: Project\n   name: P\n   teams:\n    -\n     id: %s\n     key: ENG\n -\n  id: d2\n  title: stack-notes: ui\n  parent:\n   id: o\n   type: Team\n   key: OPS\n -\n  id: d3\n  title: Other\n  parent: null\n' "$T"; } > "$TMP/s/docs"
  ts_stack_notes_export x "$TMP/n" ui || fail "export"
  eq "$(cat "$TMP/n/ui.md")" $'## ENG-1 One\n\nBranch: overnight/a'; eq "$(cat "$TMP/n/ui.ref")" 'document d1, currently titled "[done] stack-notes: ui"'
  ts_stack_notes_export x "$TMP/n2" api || fail "no notes yet is fine"; eq "$(ls "$TMP/n2")" ""
  sed -i.bak '/^ok RetrieveEntities/d' "$TMP/play"
  ts_stack_notes_export x "$TMP/n3" ui 2>"$TMP/e" && fail "missing body passes"; has "$(cat "$TMP/e")" "couldn't read document"
}
test_mcp_waits_for_the_usage_window() {
  stub_claude; backlog; play_issues; cp "$TMP/play" "$TMP/good"; NL_LINEAR_WAIT=1 NL_LINEAR_USAGE="$TMP/usage"
  sleep() { echo slept >> "$TMP/slept"; }
  play <<'P'
if [[ ! -e "$TMP/second" ]]; then touch "$TMP/second"; CLAUDE_EXIT=1
  echo '{"type":"rate_limit_event","rate_limit_info":{"status":"rejected","rateLimitType":"five_hour","resetsAt":9999999999}}'
else source "$TMP/good"; fi
P
  ts_is_eligible x 2>/dev/null || fail "second try"; eq "$(cat "$TMP/slept")" slept; eq "$(grep -c total_cost_usd "$TMP/usage")" 2 "both counted"
}
test_stats() {
  stub_claude; mkdir -p "$TMP/repos/app/docs" "$TMP/state/stats"; git init -q "$TMP/repos/app"
  echo '{"taskSource": "linear", "linear": {"teamId": "ENG"}}' > "$TMP/repos/app/docs/nightlight-meta.json"
  echo '{"sessions": 1}' > "$TMP/state/stats/app.json"
  play <<'P'
ok GetCurrentUser '{}' "$USER_TEXT"
ok RetrieveEntities "$(given RetrieveEntities)" "$TEAM_TEXT"
n=0; while IFS= read -r c; do n=$((n+1)); t=$((n == 1 ? 56 : n == 2 ? 59 : 3))
  for ((s = 0; s < t; s += 50)); do
    ok ListIssues "$(jq -c --argjson s $s '.skip = $s' <<< "$c")" "$(jq -cn --argjson t $t --argjson s $s '[range($s; [$t, $s + 50] | min) | {id: "i\(.)"}] | {page: {offset: $s, count: length, hasMore: ($s + length < $t)}, issues: .}')"
  done
done < <(given ListIssues)
P
  eq "$(cd "$TMP/repos" && bash "$NL/stats.sh" app | jq -c .tasks)" '{"source":"linear","overnight":56,"manual":3,"blocked":3}'
  eq "$(cd "$TMP" && bash "$NL/stats.sh" "$TMP/repos/app" | jq -c '[.sessions, .tasks.overnight]')" '[1,56]' "by path"
  eq "$(cd "$TMP/repos/app" && bash "$NL/stats.sh" . | jq -c '[.sessions, .tasks.overnight]')" '[1,56]' "from inside it"
  play <<< "bad GetCurrentUser '{}' no"
  eq "$(cd "$TMP/repos" && bash "$NL/stats.sh" app 2>"$TMP/e" | jq -c .tasks.overnight)" '"n/a"'; has "$(cat "$TMP/e")" "warn: app: no Linear task counts: "
  eq "$(grep -c . "$TMP/e")" 1 "one line"; eq "$(cd "$TMP/repos" && bash "$NL/stats.sh" 2>/dev/null | jq -c '[.sessions, .tasks.repos_counted]')" "[1,0]" "the rest still prints"
}
test_sweep() {
  local c; c="$(make_repo acme/app)"; mkdir -p "$c/docs" "$TMP/t"
  echo '{"taskSource": "linear", "linear": {"teamId": "ENG"}}' > "$c/docs/nightlight-meta.json"
  has "$(bash "$NL/lib/sweep-stacks.sh" "$c")" "needs --tracker"
  echo '[{"number": 1, "state": "closed", "merged_at": "2026-11-01T00:00:00Z", "head": {"ref": "overnight/a"}}]' > "$TMP/pr.json"
  route "GET repos/acme/app/pulls?state=all&head=$(gh_uri "acme:overnight/a")&per_page=100" "$TMP/pr.json"
  for s in ui api; do echo 'Branch: overnight/a' > "$TMP/t/$s.md"; echo "document $s, currently titled \"stack-notes: $s\"" > "$TMP/t/$s.ref"; done
  local out; out="$(bash "$NL/lib/sweep-stacks.sh" "$c" --tracker "$TMP/t")" && fail "no open-stacks file must stop it"; lacks "$out" "finished"
  echo api > "$TMP/t/open-stacks"; out="$(cd "$TMP" && bash "$NL/lib/sweep-stacks.sh" "$c" --keep other --tracker t)" || fail "sweep: $out"
  has "$out" "notes ui: document ui"; has "$out" "kept api: still has open work"; [[ -e "$TMP/t/open-stacks" ]] || fail "deleted the caller's folder"
}
test_no_api_key_anywhere() {
  eq "$(grep -rnE 'LINEAR_API_KEY|api\.linear\.app|(^|[^a-z])curl ' "$NL")" "" "the plugin names a Linear key or calls its API"
  mkdir -p "$TMP/r/docs" "$TMP/state"; unset LINEAR_API_KEY
  echo '{"taskSource": "linear", "linear": {"teamId": "ENG"}}' > "$TMP/r/docs/nightlight-meta.json"
  printf 'LINEAR_API_KEY=old\nNIGHTLIGHT_MODEL=opus\n' > "$TMP/state/.env"
  source "$NL/lib/setup.sh"; nl_state; gh() { return 0; }; nl_setup
  load_task_source "$TMP/r" || fail "loads with just the team"
  eq "$(bash -c 'echo "${LINEAR_API_KEY-unset} $NIGHTLIGHT_MODEL"')" "unset opus" "an old key isn't passed on, the settings are"
}

for f in $(declare -F | awk '$3 ~ /^test_/ && $3 != "test_cmd_prompt" {print $3}'); do t "${f#test_}" "$f"; done
done_testing
