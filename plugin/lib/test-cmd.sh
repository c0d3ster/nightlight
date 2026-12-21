#!/usr/bin/env bash
# The target repo's test command. Setup (/nightlight:migrate-tasks,
# /nightlight:plan-tasks) saves it as "testCommand" in docs/nightlight-meta.json
# after you confirm it; with none saved, overnight detects it from the repo's
# files instead of failing.
# CLI: bash lib/test-cmd.sh <repo> prints the detected command (empty if none).

# nl_detect_test_cmd <repo>: prints the first match, or nothing.
nl_detect_test_cmd() {
  local r="$1" t
  if [[ -f "$r/package.json" ]]; then
    t="$(jq -r '.scripts.test // empty' 2>/dev/null < "$r/package.json")"
    # npm init's placeholder only fails, so it isn't a test suite.
    if [[ -n $t && $t != *"no test specified"* ]]; then
      if [[ -f "$r/pnpm-lock.yaml" ]]; then echo "pnpm test"
      elif [[ -f "$r/yarn.lock" ]]; then echo "yarn test"
      elif [[ -f "$r/bun.lock" || -f "$r/bun.lockb" ]]; then echo "bun run test"
      else echo "npm test"
      fi
      return
    fi
  fi
  if [[ -f "$r/Makefile" ]] && grep -q '^test:' "$r/Makefile"; then echo "make test"; return; fi
  if [[ -f "$r/Cargo.toml" ]]; then echo "cargo test"; return; fi
  if [[ -f "$r/go.mod" ]]; then echo "go test ./..."; return; fi
  if [[ -f "$r/pyproject.toml" || -f "$r/pytest.ini" || -f "$r/setup.py" ]]; then
    if [[ -f "$r/uv.lock" ]]; then echo "uv run pytest"
    elif [[ -f "$r/poetry.lock" ]]; then echo "poetry run pytest"
    else echo "pytest"
    fi
    return
  fi
  if [[ -f "$r/Gemfile" && -d "$r/spec" ]]; then echo "bundle exec rspec"; return; fi
  if [[ -f "$r/test/run.sh" ]]; then echo "bash test/run.sh"; return; fi
}

# nl_test_cmd <repo>: sets NL_TEST_CMD and NL_TEST_SRC (saved, detected, or
# empty when there's neither).
nl_test_cmd() {
  local meta="$1/docs/nightlight-meta.json"
  NL_TEST_CMD="" NL_TEST_SRC=""
  [[ -f $meta ]] && NL_TEST_CMD="$(jq -r '.testCommand // empty' 2>/dev/null < "$meta")"
  if [[ -n $NL_TEST_CMD ]]; then NL_TEST_SRC=saved; return; fi
  NL_TEST_CMD="$(nl_detect_test_cmd "$1")"
  [[ -n $NL_TEST_CMD ]] && NL_TEST_SRC=detected
  return 0
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then nl_detect_test_cmd "${1:?usage: bash lib/test-cmd.sh <repo>}"; fi
