#!/usr/bin/env bash
# lib/detach.sh: a detached start survives its parent, reports a lock refusal,
# and stops with the printed command; Windows opens a window instead.
source "$(dirname "$0")/helpers.sh"
source "$NL/lib/detach.sh"

setup() {
  mkdir -p "$TMP/bin" "$TMP/app"
  printf '#!/bin/sh\necho %s\n' "$1" > "$TMP/bin/uname"; chmod +x "$TMP/bin/uname"
  export PATH="$TMP/bin:$PATH"
}
# Stands in for nightlight: takes the lock, then works until $TMP/go exists.
fake_run() {
  cat > "$TMP/run.sh" <<'RUN'
trap 'rm -rf "$TMP/lock"; exit 130' INT TERM
mkdir "$TMP/lock" 2>/dev/null || { echo "error: app already has an overnight run (pid 1)"; echo "  re-run with --force"; exit 1; }
echo "=== app ==="
echo "--- dispatching task #1 ---"
echo "nested=${CLAUDECODE:-no}${CLAUDE_CODE_SESSION_ID:-no}${CLAUDE_PID:-no}|keep=${CLAUDE_CONFIG_DIR:-gone}"
for _ in {1..150}; do [[ ! -e "$TMP/go" ]] || break; sleep 0.2; done
rm -rf "$TMP/lock"; echo finished > "$TMP/done"
RUN
  RUN_CMD="bash $(printf '%q' "$TMP/run.sh")"
}
until_true() { local _; for _ in {1..50}; do eval "$1" && return 0; sleep 0.2; done; return 1; }
log_of() { sed -n 's/^log: //p' <<< "$1"; }
no_setsid() { command() { [[ "$*" != "-v setsid" ]] && builtin command "$@"; }; }
# Off Linux, a setsid on PATH can belong to another MSYS install, whose PIDs and
# /tmp differ. detach.sh never uses one there, so only Linux tests it.
[[ "$(uname -s)" == Linux ]] || no_setsid

survives_and_logs() {
  local out log
  # Its own process, which is gone once the substitution returns.
  out="$(export CLAUDECODE=1 CLAUDE_CODE_SESSION_ID=s CLAUDE_PID=9 CLAUDE_CONFIG_DIR=/cfg; nl_detach "$TMP/app" "$RUN_CMD")" || fail "start failed: $out"
  [[ ! -e "$TMP/done" ]] || fail "returned only after the run ended"
  log="$(log_of "$out")"
  eq "$(dirname "$log")" "$(nl_abspath "$TMP/state")/logs/app/$(date +%F)" "log folder"
  touch "$TMP/go"
  until_true '[[ -e "$TMP/done" ]]' || fail "the run died with its parent"
  has "$(cat "$log")" "nested=nonono|keep=/cfg" "session variables unset, configuration kept"
}
stops_with_printed_command() {
  local out stop
  out="$(nl_detach "$TMP/app" "$RUN_CMD; touch $(printf '%q' "$TMP/next")")"
  stop="$(sed -n 's/^stop it.*: kill/kill/p' <<< "$out")"
  has "$stop" "kill -TERM -- -" "stop command"
  eval "$stop"
  until_true '[[ ! -e "$TMP/lock" ]]' || fail "lock still held"
  sleep 0.5; [[ ! -e "$TMP/next" ]] || fail "the chain went on after the stop"
}

test_survives_parent() { setup Linux; fake_run; survives_and_logs; }
test_survives_parent_without_setsid() { setup Darwin; fake_run; no_setsid; survives_and_logs; }
test_stop() { setup Linux; fake_run; stops_with_printed_command; }
test_stop_without_setsid() { setup Darwin; fake_run; no_setsid; stops_with_printed_command; }

test_lock_refused() {
  local out; setup Linux; fake_run; mkdir "$TMP/lock"
  out="$(nl_detach "$TMP/app" "$RUN_CMD")" && fail "a refused start should fail"
  has "$out" "already ended (exit 1)"; has "$out" "already has an overnight run"; lacks "$out" "started detached"
}
test_first_of_chain_refused() {
  local out; setup Linux; fake_run; mkdir "$TMP/lock"
  out="$(nl_detach "$TMP/app" "$RUN_CMD; echo '=== web ==='; echo '--- dispatching task #2 ---'; sleep 3")" || fail "the rest still runs"
  has "$out" "already has an overnight run"; has "$out" "started detached"
}
test_slow_start() {
  local out; setup Linux
  out="$(NL_DETACH_WAIT=1; nl_detach "$TMP/app" "sleep 3")" || fail "start failed"
  has "$out" "still starting"; has "$out" "started detached"
}
test_git_failure_after_lock_is_not_started() {
  local out; setup Linux
  out="$(nl_detach "$TMP/app" "echo '=== app ==='; sleep 1; echo 'error: pull failed'; exit 1")" && fail "should report the end"
  has "$out" "already ended (exit 1)"; lacks "$out" "started detached"
}
test_holds_lock_but_not_dispatching() {
  local out; setup Linux
  out="$(NL_DETACH_WAIT=1; nl_detach "$TMP/app" "echo '=== app ==='; sleep 3")" || fail "start failed"
  has "$out" "hasn't dispatched a task yet"; has "$out" "started detached"
}
test_git_error_lines_are_not_a_refusal() {
  local out; setup Linux
  out="$(nl_detach "$TMP/app" "echo 'error: cannot pull with rebase'; echo '=== app ==='; echo '--- dispatching task #1 ---'; sleep 3")" || fail "start failed"
  lacks "$out" "was refused"; has "$out" "started detached"
}
test_windows_opens_a_window() {
  local out sys
  for sys in MINGW64_NT-10.0 MSYS_NT-10.0; do
    setup "$sys"; rm -f "$TMP/mintty.args"
    printf '#!/bin/sh\necho "$@" > "$TMP/mintty.args"\n' > "$TMP/bin/mintty"; chmod +x "$TMP/bin/mintty"
    out="$(nl_detach "$TMP/app" "echo hi")"
    has "$out" "opened a new terminal window" "$sys"
    until_true '[[ -s "$TMP/mintty.args" ]]' || fail "$sys: mintty not started"
    [[ ! -e "$TMP/state/logs" ]] || fail "$sys: started detached"
  done
}
test_windows_prints_the_command() {
  local out script; setup MINGW64_NT-10.0
  printf '#!/bin/sh\nexit 1\n' > "$TMP/bin/cmd"; printf '#!/bin/sh\necho x\n' > "$TMP/bin/cygpath"
  chmod +x "$TMP/bin/cmd" "$TMP/bin/cygpath"
  command() { [[ "$*" != "-v mintty" ]] && builtin command "$@"; }
  out="$(nl_detach "$TMP/app" "echo it ran")"
  has "$out" "run this in a terminal instead"
  script="$(sed -n 's/^  bash //p' <<< "$out")"
  has "$(bash "$script" </dev/null)" "it ran" "the printed command starts the run"
}

# The skill is the only launcher: /nightlight:nightlight hands off to it.
test_the_overnight_skill_launches_through_detach() {
  local skill; skill="$(cat "$NL/.claude/skills/overnight/SKILL.md")"
  has "$skill" 'bash <nl>/lib/detach.sh'
  lacks "$skill" 'lib/new-window.sh' "no direct window launch"
}

for f in $(declare -F | awk '$3 ~ /^test_/ {print $3}'); do t "${f#test_}" "$f"; done
done_testing
