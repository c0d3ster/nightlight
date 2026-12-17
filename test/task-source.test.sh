#!/usr/bin/env bash
# lib/task-source.sh with MSYS path conversion off, where a native Windows jq
# can't open /c/... paths. The variable is a no-op on Linux and macOS.
source "$(dirname "$0")/helpers.sh"
source "$NL/lib/task-source.sh"
export MSYS_NO_PATHCONV=1
unset NIGHTLIGHT_MODEL

meta() { mkdir -p "$TMP/r/docs"; printf '%s' "$1" > "$TMP/r/docs/nightlight-meta.json"; }

test_loads_this_checkout_by_absolute_path() {
  # A checkout without a Linear key (CI) gets past the meta read and stops there.
  load_task_source "$NL" > "$TMP/out" 2>/dev/null || has "$(cat "$TMP/out")" "LINEAR_API_KEY not found"
}
test_loads_github_meta_from_an_absolute_path() {
  meta '{"taskSource": "github", "model": "opus", "github": {"repo": "acme/app"}, "labels": {"verify": "v"}}'
  load_task_source "$TMP/r" > "$TMP/out" || fail "load failed: $(cat "$TMP/out")"
  eq "$TASK_SOURCE $TS_GITHUB_REPO $NL_MODEL $TS_LABELS_JSON" 'github acme/app opus {"verify":"v"}'
}
test_loads_linear_meta_from_an_absolute_path() {
  meta '{"taskSource": "linear", "linear": {"teamId": "ENG", "statuses": {"done": null}}}'
  echo 'LINEAR_API_KEY=test-key' > "$TMP/r/.env.local"
  load_task_source "$TMP/r" > "$TMP/out" 2>/dev/null || fail "load failed: $(cat "$TMP/out")"
  eq "$TASK_SOURCE $TS_LINEAR_TEAM_ID $TS_LINEAR_STATUSES_JSON" 'linear ENG {"done":null}'
}
test_missing_meta_means_local() {
  mkdir -p "$TMP/r"; load_task_source "$TMP/r" || fail "load failed"
  eq "$TASK_SOURCE $TS_LABELS_JSON $NL_MODEL" "local {} sonnet"
}
test_bad_meta_still_fails() {
  meta '{nope'; load_task_source "$TMP/r" > "$TMP/out" && fail "invalid JSON should fail"
  has "$(cat "$TMP/out")" "is not valid JSON"
  meta ''; load_task_source "$TMP/r" >/dev/null && fail "empty file should fail"
  meta '{"model": ""}'; load_task_source "$TMP/r" > "$TMP/out" && fail "empty model should fail"
  has "$(cat "$TMP/out")" "must be a non-empty string"
}

test_env_get_prefers_gitignored_files_without_path_conversion() {
  source "$NL/lib/env.sh"
  local d="$TMP/envrepo"; mkdir -p "$d"; (cd "$d" && git init -q)
  echo ".env" > "$d/.gitignore"
  echo "LINEAR_API_KEY=ignored" > "$d/.env"; echo "LINEAR_API_KEY=tracked" > "$d/.env.development"
  local out; out="$(env_get LINEAR_API_KEY "$d" 2>"$TMP/err")"
  eq "$out" ignored "gitignored file wins"; eq "$(cat "$TMP/err")" "" "no false warning"
}

for f in $(declare -F | awk '$3 ~ /^test_/ {print $3}'); do t "${f#test_}" "$f"; done
done_testing
