#!/usr/bin/env bash
# lib/setup.sh: first-run checks and loading the optional .env.
source "$(dirname "$0")/helpers.sh"

# A copy of nightlight's template in a scratch dir, with setup.sh loaded.
# claude and gh are stubs that succeed, so CI needs neither installed or logged in.
in_clone() {
  mkdir -p "$TMP/nl" "$TMP/fake" && cp "$REPO/.env.example" "$TMP/nl/" && cd "$TMP/nl" || return 1
  printf '#!/bin/sh\nexit 0\n' > "$TMP/fake/claude"; cp "$TMP/fake/claude" "$TMP/fake/gh"; chmod +x "$TMP/fake/"*
  PATH="$TMP/fake:$PATH"
  source "$NL/lib/setup.sh" && nl_state
}

test_no_env_is_fine() {
  in_clone
  (nl_setup < /dev/null) || fail "runs with no .env"
  [[ -f .env || -f "$TMP/state/.env" ]] && fail "writes no .env"
  return 0
}
test_loads_env_and_checks_the_folder() {
  in_clone
  mkdir -p "$TMP/repos"
  echo "NIGHTLIGHT_MODEL=opus" > "$TMP/state/.env"
  (nl_setup < /dev/null && [[ $NIGHTLIGHT_MODEL == opus ]]) || fail "an .env without PROJECT_REPOS_DIR loads"
  echo "PROJECT_REPOS_DIR=$TMP/repos" > "$TMP/state/.env"
  (nl_setup < /dev/null) || fail "a valid .env passes"
  echo "PROJECT_REPOS_DIR=$TMP/missing" > "$TMP/state/.env"
  out="$( (nl_setup < /dev/null) 2>&1)" && fail "a missing folder fails"
  has "$out" "isn't a folder"
  return 0
}
test_missing_tools_are_named() {
  in_clone
  mkdir -p "$TMP/empty"
  out="$(PATH="$TMP/empty" "$BASH" -c "cd '$TMP/nl' && source '$NL/lib/setup.sh' && nl_setup" 2>&1 < /dev/null)" && fail "should exit"
  has "$out" "missing git claude jq gh"
  return 0
}

test_state_dir_is_exported_absolute() {
  in_clone
  (cd "$TMP/nl" && NIGHTLIGHT_STATE_DIR=rel && NL_CALLER_PWD="$TMP" && nl_state && [[ "$NIGHTLIGHT_STATE_DIR" == "$NL_STATE" && "$NL_STATE" != rel ]]) || fail "exports the resolved path"
}
test_notice_only_prints_a_working_mv() {
  in_clone
  mkdir -p "$TMP/nl/logs" "$TMP/nl/stats" "$TMP/state/logs/x"
  local out; out="$(nl_state 2>&1)"
  has "$out" "mv " "stats can still move"
  has "$out" "$TMP/nl/stats" "stats is in the mv"
  lacks "$(sed -n "s/.*Move yours with: //p" <<< "$out" | sed "s/ also exist.*//")" "$TMP/nl/logs" "logs would collide, so no mv for it"
  has "$out" "logs also exist there already"
}

t "no .env: runs, writes none" test_no_env_is_fine
t "loads .env; PROJECT_REPOS_DIR is optional but must exist when set" test_loads_env_and_checks_the_folder
t "state dir exported as an absolute path" test_state_dir_is_exported_absolute
t "the move notice never prints an mv that fails" test_notice_only_prints_a_working_mv
t "missing tools are listed by name" test_missing_tools_are_named
done_testing
