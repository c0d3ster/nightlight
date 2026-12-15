#!/usr/bin/env bash
# lib/setup.sh: first-run checks and .env creation from a fresh clone.
source "$(dirname "$0")/helpers.sh"

# A copy of nightlight's template in a scratch dir, with setup.sh loaded.
# claude and gh are stubs that succeed, so CI needs neither installed or logged in.
in_clone() {
  mkdir -p "$TMP/nl" "$TMP/fake" && cp "$NL/.env.example" "$TMP/nl/" && cd "$TMP/nl" || return 1
  printf '#!/bin/sh\nexit 0\n' > "$TMP/fake/claude"; cp "$TMP/fake/claude" "$TMP/fake/gh"; chmod +x "$TMP/fake/"*
  PATH="$TMP/fake:$PATH"
  source "$NL/lib/setup.sh" && nl_state
}

test_write_env_sets_the_repos_dir() {
  in_clone
  nl_write_env "/some/repos"
  eq "$(grep -c '^PROJECT_REPOS_DIR=' "$TMP/state/.env")" 1 "exactly one PROJECT_REPOS_DIR line"
  eq "$(sed -n 's/^PROJECT_REPOS_DIR=//p' "$TMP/state/.env")" /some/repos
  eq "$(grep -vc '^PROJECT_REPOS_DIR=' "$TMP/state/.env")" "$(grep -vEc '^#?[[:space:]]*PROJECT_REPOS_DIR=' .env.example)" "the rest of the template is kept"
}
test_write_env_appends_when_the_template_lacks_it() {
  in_clone
  echo 'NIGHTLIGHT_MODEL=x' > .env.example
  nl_write_env "/r"
  eq "$(cat "$TMP/state/.env")" $'NIGHTLIGHT_MODEL=x\nPROJECT_REPOS_DIR=/r'
}
test_no_env_without_a_terminal_says_what_to_do() {
  in_clone
  out="$( (nl_setup < /dev/null) 2>&1)" && fail "should exit"
  has "$out" ".env.example to $NL_STATE/.env"
  [[ -f .env || -f "$TMP/state/.env" ]] && fail "writes no .env without asking"
  return 0
}
test_loads_env_and_checks_the_folder() {
  in_clone
  mkdir -p "$TMP/repos"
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

t "nl_write_env sets PROJECT_REPOS_DIR from the template" test_write_env_sets_the_repos_dir
t "nl_write_env appends when the template has no line" test_write_env_appends_when_the_template_lacks_it
t "no .env and no terminal: instructions, no file" test_no_env_without_a_terminal_says_what_to_do
t "loads .env and checks PROJECT_REPOS_DIR exists" test_loads_env_and_checks_the_folder
t "missing tools are listed by name" test_missing_tools_are_named
done_testing
