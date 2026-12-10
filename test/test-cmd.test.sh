#!/usr/bin/env bash
# lib/test-cmd.sh: the saved test command, else one detected from the repo's files.
source "$(dirname "$0")/helpers.sh"
source "$NL/lib/test-cmd.sh"

detects() { eq "$(nl_detect_test_cmd "$TMP/r")" "$1" "${2:-detected command}"; }

test_package_json_uses_the_lockfiles_manager() {
  mkdir -p "$TMP/r"
  echo '{"scripts":{"test":"vitest run"}}' > "$TMP/r/package.json"
  detects "npm test" "no lockfile means npm"
  touch "$TMP/r/yarn.lock"; detects "yarn test"
  touch "$TMP/r/pnpm-lock.yaml"; detects "pnpm test" "pnpm wins"
}
test_npm_placeholder_is_not_a_suite() {
  mkdir -p "$TMP/r"
  echo '{"scripts":{"test":"echo \"Error: no test specified\" && exit 1"}}' > "$TMP/r/package.json"
  detects "" "npm init placeholder"
  printf 'build:\n\tcc x\ntest:\n\t./t\n' > "$TMP/r/Makefile"
  detects "make test" "falls through to the Makefile"
}
test_other_stacks() {
  mkdir -p "$TMP/r/test"
  detects "" "nothing to go on"
  touch "$TMP/r/test/run.sh"; detects "bash test/run.sh"
  touch "$TMP/r/pyproject.toml"; detects "pytest"
  touch "$TMP/r/uv.lock"; detects "uv run pytest"
  touch "$TMP/r/go.mod"; detects "go test ./..."
  touch "$TMP/r/Cargo.toml"; detects "cargo test"
}
test_saved_wins_over_detected() {
  mkdir -p "$TMP/r/docs"
  touch "$TMP/r/Cargo.toml"
  nl_test_cmd "$TMP/r"; eq "$NL_TEST_SRC $NL_TEST_CMD" "detected cargo test"
  echo '{"testCommand":"just test"}' > "$TMP/r/docs/nightlight-meta.json"
  nl_test_cmd "$TMP/r"; eq "$NL_TEST_SRC $NL_TEST_CMD" "saved just test"
  rm "$TMP/r/Cargo.toml"; echo '{}' > "$TMP/r/docs/nightlight-meta.json"
  nl_test_cmd "$TMP/r"; eq "$NL_TEST_SRC|$NL_TEST_CMD" "|" "neither is not an error"
}
test_cli_prints_the_detected_command() {
  mkdir -p "$TMP/r" && touch "$TMP/r/go.mod"
  eq "$(bash "$NL/lib/test-cmd.sh" "$TMP/r")" "go test ./..."
}

t "package.json test script runs with the lockfile's manager" test_package_json_uses_the_lockfiles_manager
t "npm's placeholder test script isn't a suite" test_npm_placeholder_is_not_a_suite
t "other stacks: cargo, go, pytest, test/run.sh" test_other_stacks
t "a saved testCommand wins over detection" test_saved_wins_over_detected
t "the CLI prints the detected command" test_cli_prints_the_detected_command
done_testing
