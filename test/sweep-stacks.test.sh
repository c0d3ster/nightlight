#!/usr/bin/env bash
# lib/sweep-stacks.sh: the tracker side (GitHub through the gh stub, Linear
# through a curl stub). The sweep itself is stack-notes.test.sh's.
source "$(dirname "$0")/helpers.sh"
source "$NL/lib/github.sh"
S="$NL/lib/sweep-stacks.sh" R=acme/app M='"2026-11-01T00:00:00Z"'

pr() { # pr <branch> <state> <merged_at|null>
  jq -cn --arg b "$1" --arg s "$2" --argjson m "$3" '[{number: 1, state: $s, merged_at: $m, head: {ref: $b}}]' > "$TMP/pr-${1//\//_}.json"
  route "GET repos/$R/pulls?state=all&head=$(gh_uri "acme:$1")&per_page=100" "$TMP/pr-${1//\//_}.json"
}
setup() { # setup <source json>
  C="$(make_repo $R)"; mkdir -p "$C/docs"; echo "$1" > "$C/docs/nightlight-meta.json"
  pr overnight/d/r1-01-i1-a closed "$M"; pr overnight/d/r1-02-i2-b closed "$M"
}
github() {
  setup '{"taskSource": "github"}'
  jq -n '[{number: 7, title: "stack-notes: ui", comments: 1}, {number: 8, title: "stack-notes: api", comments: 1}]' > "$TMP/notes.json"
  route "GET repos/$R/issues?state=all&per_page=100&labels=$(gh_uri nl:stack-notes)" "$TMP/notes.json"
  echo '[{"body": "Branch: overnight/d/r1-01-i1-a"}]' > "$TMP/c7.json"; route "GET repos/$R/issues/7/comments?per_page=100" "$TMP/c7.json"
  echo '[{"body": "Branch: overnight/d/r1-02-i2-b"}]' > "$TMP/c8.json"; route "GET repos/$R/issues/8/comments?per_page=100" "$TMP/c8.json"
  echo '[{"number": 3, "title": "ui", "state": "open"}, {"number": 4, "title": "api", "state": "open"}]' > "$TMP/ms.json"
  route "GET repos/$R/milestones?state=all&per_page=100" "$TMP/ms.json"
}

test_github_finishes_only_stacks_without_open_issues() {
  github
  echo '[{"number": 9, "labels": [{"name": "nl:stack:api"}, {"name": "nl:blocked"}]}]' > "$TMP/open.json"
  route "GET repos/$R/issues?state=open&per_page=100" "$TMP/open.json"
  local out; out="$(bash "$S" "$C")" || fail "exit status"
  has "$out" "finished ui"; has "$out" 'notes ui: issue #7, currently titled "stack-notes: ui"'
  has "$out" "kept api: still has open work" "a blocked issue keeps its stack"; lacks "$out" "notes api"
  has "$(calls)" "PATCH repos/$R/milestones/3 -f state=closed"; lacks "$(calls)" "PATCH repos/$R/milestones/4"
  has "$(bash "$S" "$C" --keep ui)" "kept ui: still has open work" "the caller's --keep"
}
test_github_lookup_failure_sweeps_nothing() {
  github; route "GET repos/$R/issues?state=open&per_page=100" '!1 HTTP 502'
  local out; out="$(bash "$S" "$C")" && fail "should fail"
  has "$out" "can't list open stacks, nothing swept"; lacks "$out" "finished"; eq "$(ncalls PATCH)" 0
}
test_linear() {
  setup '{"taskSource": "linear", "linear": {"teamId": "ENG"}}'
  mkdir -p "$TMP/state" "$TMP/bin"; echo 'LINEAR_API_KEY=k' > "$TMP/state/.env" # helpers.sh's state dir
  cat > "$TMP/bin/curl" <<'STUB'
#!/usr/bin/env bash
q="${!#}"
if [[ "$q" == *'documents(first'* ]]; then
  echo '{"data": {"documents": {"nodes": [
    {"id": "d1", "title": "stack-notes: ui", "content": "Branch: overnight/d/r1-01-i1-a", "team": {"key": "ENG"}},
    {"id": "d2", "title": "stack-notes: api", "content": "Branch: overnight/d/r1-02-i2-b", "team": {"key": "ENG"}}]}}}'
elif [[ "$q" == *'"after":"p2"'* ]]; then
  echo '{"data": {"issues": {"pageInfo": {"hasNextPage": false}, "nodes": [{"labels": {"nodes": [{"name": "nl:stack:api"}]}}]}}}'
else
  echo '{"data": {"issues": {"pageInfo": {"hasNextPage": true, "endCursor": "p2"}, "nodes": [{"labels": {"nodes": [{"name": "nl:stack:other"}]}}]}}}'
fi
STUB
  chmod +x "$TMP/bin/curl"
  local out; out="$(PATH="$TMP/bin:$PATH" bash "$S" "$C")" || fail "exit status"
  has "$out" 'notes ui: document d1, currently titled "stack-notes: ui"'; has "$out" "kept api: still has open work" "open issue on the second page"
}
test_local_is_the_plain_sweep() {
  C="$(make_repo $R)"; has "$(bash "$S" "$C")" "nothing to sweep"; eq "$(ncalls)" 0
}

test_sweep_reads_the_repo_without_path_conversion() {
  C="$(make_repo $R)"; mkdir -p "$C/docs/stack-notes"; echo "# x" > "$C/docs/stack-notes/ui.md"
  local out; out="$(MSYS_NO_PATHCONV=1 bash "$S" "$C")"
  lacks "$out" "gh could not read" "repo path survives"; lacks "$out" "can't read the GitHub repo slug"
}

for f in $(declare -F | awk '$3 ~ /^test_/ {print $3}'); do t "${f#test_}" "$f"; done
done_testing
