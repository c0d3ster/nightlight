#!/usr/bin/env bash
# The state dir: .env, logs/ and stats/ live outside nightlight's own folder.
source "$(dirname "$0")/helpers.sh"
source "$NL/lib/task-source.sh"
source "$NL/lib/setup.sh"

# Tracked files only, so never a real .env, logs/ or stats/.
copy_nightlight() { mkdir -p "$1" && (cd "$NL" && git ls-files -z | tar --null -T - -cf -) | tar -xf - -C "$1"; }
snapshot() { (cd "$1" && find . | sort && find . -type f -exec cksum {} + | sort); }

test_run_from_a_read_only_copy() {
  local app copy="$TMP/install/nightlight" before out
  app="$(make_repo acme/app)"
  printf '## Agent-Ready\n\n- [ ] #1 [stack: solo] **Fix login**\n' > "$app/TASKS.md"
  git -C "$app" add TASKS.md && git -C "$app" commit -q -m tasks && git -C "$app" push -q origin main
  echo '[]' > "$TMP/none.json"; route "GET repos/acme/app/pulls?state=all&per_page=100" "$TMP/none.json"
  copy_nightlight "$copy"; [[ -f "$copy/overnight.sh" && ! -e "$copy/.git" ]] || fail "copy"
  rm "$copy/CLAUDE.md" # sessions get their rules from rules/overnight.md alone
  mkdir -p "$TMP/state"; echo "PROJECT_REPOS_DIR=$TMP" > "$TMP/state/.env"
  before="$(snapshot "$copy")"; chmod -R a-w "$copy"

  out="$(bash "$copy/overnight.sh" "$app" 2>&1 < /dev/null)" || fail "run failed: ${out: -600}"
  eq "$(grep -c call "$GH_STUB_DIR/claude-calls")" 2 "the task and housekeeping ran"
  local sum; sum="$(cksum < "$copy/rules/overnight.md")"
  eq "$(cat "$GH_STUB_DIR/claude-rules-sum")" "$sum"$'\n'"$sum" "both sessions got the rules' content"
  local rules_path; while read -r rules_path; do
    [[ ! -e "$rules_path" ]] || fail "temp rules copy left behind: $rules_path"
  done < "$GH_STUB_DIR/claude-rules"
  lacks "$out" "could not pull" "no pull outside a checkout"
  eq "$(snapshot "$copy")" "$before" "nothing written in the copy"

  local name; name="$(basename "$app")"
  compgen -G "$TMP/state/logs/$name/*/r1-run.log" >/dev/null || fail "run log in the state dir"
  compgen -G "$TMP/state/logs/$name/*/r1-01-t1-fix-login.jsonl" >/dev/null || fail "task log in the state dir"
  compgen -G "$TMP/state/logs/*.lock" >/dev/null && fail "lock released"
  eq "$(jq -r '.lastSession.calls' "$TMP/state/stats/$name.json" | tr -d '\r')" 2 "stats in the state dir"
  [[ -s "$TMP/state/stats/$name-history.jsonl" ]] || fail "history in the state dir"

  eq "$(bash "$copy/stats.sh" "$name" | jq -r .sessions | tr -d '\r')" 2 "stats.sh <repo> reads the state dir"
  eq "$(bash "$copy/stats.sh" | jq -r '"\(.repos) \(.sessions)"' | tr -d '\r')" "1 2" "stats.sh sums the state dir"
  eq "$(snapshot "$copy")" "$before" "stats.sh writes nothing in the copy"
  chmod -R u+w "$copy"
}
test_stats_find_repos_from_the_callers_folder() {
  local tasks='[.repos, .tasks.overnight, .tasks.repos_counted] | join(" ")'
  eq "$(bash "$NL/stats.sh" | jq -r "$tasks" | tr -d '\r')" "0 0 0" "no stats yet"
  mkdir -p "$TMP/state/stats" "$TMP/mine/app/.git" "$TMP/mine/app/docs" "$TMP/else"
  echo '{"sessions": 1}' > "$TMP/state/stats/app.json"
  echo '{"taskSource": "local", "tasksCompleted": 5}' > "$TMP/mine/app/docs/nightlight-meta.json"
  local d; for d in "$TMP/mine" "$TMP/mine/app"; do
    eq "$(cd "$d" && bash "$NL/stats.sh" | jq -r "$tasks" | tr -d '\r')" "1 5 1" "no PROJECT_REPOS_DIR, from $d"
  done
  eq "$(cd "$TMP/else" && PROJECT_REPOS_DIR="$TMP/mine" bash "$NL/stats.sh" app | jq -r .tasks.completed | tr -d '\r')" 5 "PROJECT_REPOS_DIR from elsewhere"
}
test_state_dir_location() {
  eq "$(nl_state_dir)" "$(nl_abspath "$TMP/state")" "NIGHTLIGHT_STATE_DIR, created on first use"
  eq "$(NIGHTLIGHT_STATE_DIR="" XDG_CONFIG_HOME="$TMP/xdg" nl_state_dir)" "$(nl_abspath "$TMP/xdg/nightlight")" "XDG_CONFIG_HOME"
  eq "$(NIGHTLIGHT_STATE_DIR="" XDG_CONFIG_HOME="" HOME="$TMP/home" nl_state_dir)" "$(nl_abspath "$TMP/home/.config/nightlight")" "~/.config"
  mkdir -p "$TMP/caller"
  eq "$(NIGHTLIGHT_STATE_DIR=rel NL_CALLER_PWD="$TMP/caller" nl_state_dir)" "$(nl_abspath "$TMP/caller/rel")" "a relative dir is the caller's"
}
test_pull_only_in_a_checkout() {
  git() { echo "git $*"; }
  mkdir -p "$TMP/nl/plugin" && cd "$TMP/nl/plugin" || return
  eq "$(nl_pull)" "" "no .git: no pull"
  mkdir .git; eq "$(nl_pull)" "" "a .git in the plugin folder itself isn't a clone"
  mkdir ../.git; eq "$(nl_pull)" "git pull --quiet" "a clone pulls"
  git() { return 1; }; has "$(nl_pull)" "could not pull" "a failed pull only warns"
  local f; for f in "$NL"/*.sh; do lacks "$(cat "$f")" 'git pull --quiet' "$f uses nl_pull"; done
}
# The notice prints a command that works as is, and is gone once .env has moved.
test_legacy_state_notice() {
  local out; mkdir -p "$TMP/my nl/logs/app" && cd "$TMP/my nl" || return
  echo "PROJECT_REPOS_DIR=$TMP" > .env
  out="$( (nl_setup < /dev/null) 2>&1)" && fail "stops until .env is moved"
  eq "$(grep -c '^notice:' <<< "$out")" 1 "one line"
  eval "$(sed -n 's/^notice:.*Move yours with: //p' <<< "$out")"
  [[ -f "$TMP/state/.env" && -d "$TMP/state/logs/app" && ! -e .env && ! -e logs ]] || fail "the command moves everything"
  mkdir stats; out="$( (nl_setup < /dev/null) 2>&1)" || fail "runs after the move"
  eq "$out" "" "no notice once the state dir has .env"
}
test_no_repo_run_fails_when_nothing_is_found() {
  mkdir -p "$TMP/empty" "$TMP/none"; copy_nightlight "$TMP/copy"
  local out; out="$(cd "$TMP/empty" && HOME="$TMP/empty" PROJECT_REPOS_DIR="$TMP/none" bash "$TMP/copy/overnight.sh" 2>&1 < /dev/null)" && fail "exit 0 with nothing to run"
  has "$out" "no git repos under $(nl_abspath "$TMP/none")" "PROJECT_REPOS_DIR is scanned as the fallback"
}
test_linear_key_from_the_state_dir() {
  mkdir -p "$TMP/app/docs" "$TMP/state"
  echo '{"taskSource": "linear", "linear": {"teamId": "ENG"}}' > "$TMP/app/docs/nightlight-meta.json"
  cd "$TMP" && echo 'LINEAR_API_KEY=cwd' > .env
  unset LINEAR_API_KEY
  has "$(load_task_source "$TMP/app")" "LINEAR_API_KEY not found" "the working folder's .env isn't read"
  echo 'LINEAR_API_KEY=state' > "$TMP/state/.env"
  load_task_source "$TMP/app" 2>"$TMP/e"; eq "$LINEAR_API_KEY" state
  eq "$(bash -c 'echo "${LINEAR_API_KEY-unset}"')" unset "child processes don't get the key"
  export LINEAR_API_KEY=from-env; load_task_source "$TMP/app" 2>/dev/null
  eq "$(bash -c 'echo "${LINEAR_API_KEY-unset}"')" unset "not even when the caller exported it"
  eq "$(cat "$TMP/e")" "" "no gitignore warning outside a git repo"
  git init -q "$TMP/app"; echo 'LINEAR_API_KEY=repo' > "$TMP/app/.env"
  load_task_source "$TMP/app" 2>"$TMP/e"; eq "$LINEAR_API_KEY" repo "the target repo wins"
  has "$(cat "$TMP/e")" "not gitignored" "still warns in a git repo"
}
test_linear_key_check() {
  local out copy="$TMP/install/nightlight"; mkdir -p "$TMP/app" "$TMP/state"
  copy_nightlight "$copy" # a clean copy: the real checkout may hold old state
  out="$(bash "$copy/lib/linear-key.sh" "$TMP/app")" && fail "no key fails"
  has "$out" "linear.app/settings/account/security" "says where to create one"
  has "$out" "$(nl_abspath "$TMP/state")/.env" "and where to put it"
  has "$(load_task_source_linear_missing)" "LINEAR_API_KEY not found" "load_task_source prints the help"
  echo 'LINEAR_API_KEY=lin_api_secret' > "$TMP/state/.env"
  out="$(bash "$NL/lib/linear-key.sh" "$TMP/app" 2>&1)" || fail "a key in the state dir passes"
  eq "$out" "LINEAR_API_KEY found"
  lacks "$out" "lin_api_secret" "never prints the key"
}
test_linear_key_help_moves_old_state_first() {
  local copy="$TMP/install/nightlight" out; mkdir -p "$TMP/app" "$TMP/state"
  copy_nightlight "$copy"; rm -rf "$copy/.env" "$copy/logs" "$copy/stats"
  out="$(bash "$copy/lib/linear-key.sh" "$TMP/app")" && fail "no key fails"
  lacks "$out" "mv " "nothing old, no move advice"
  echo 'PROJECT_REPOS_DIR=x' > "$copy/.env"
  out="$(bash "$copy/lib/linear-key.sh" "$TMP/app")" && fail "no key fails"
  has "$out" "mv " "old .env in the checkout: move it first"
  has "$out" "$(nl_abspath "$copy")/.env" "names the old file"
  lacks "$out" "PROJECT_REPOS_DIR" "never prints its content"
  echo 'X=1' > "$TMP/state/.env"
  out="$(bash "$copy/lib/linear-key.sh" "$TMP/app")" && fail "no key fails"
  lacks "$out" "mv " "state .env exists, plain help"
}
load_task_source_linear_missing() {
  mkdir -p "$TMP/meta/docs"; echo '{"taskSource": "linear", "linear": {"teamId": "ENG"}}' > "$TMP/meta/docs/nightlight-meta.json"
  (unset LINEAR_API_KEY; load_task_source "$TMP/meta")
}

for f in $(declare -F | awk '$3 ~ /^test_/ {print $3}'); do t "${f#test_}" "$f"; done
done_testing
