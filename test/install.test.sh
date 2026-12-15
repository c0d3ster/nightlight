#!/usr/bin/env bash
# install.sh with HOME pointed at a temp dir.
source "$(dirname "$0")/helpers.sh"
# Git Bash copies on `ln -s` without this; other systems ignore it.
export MSYS=winsymlinks:nativestrict
SK="$NL/.claude/skills" AG="$NL/.claude/agents"
run() { HOME="$TMP/home" bash "$NL/install.sh" "$@"; }

test_unlink() {
  local h="$TMP/home/.claude" out
  mkdir -p "$h/skills/mine" "$h/agents" "$TMP/elsewhere"; echo keep > "$h/skills/mine/notes"
  ln -s "$SK/plan-tasks" "$h/skills/plan-tasks"
  ln -s "$AG/task-scout.md" "$h/agents/task-scout.md"
  ln -s "$TMP/elsewhere" "$h/skills/foreign"
  out="$(run --unlink)"; eq "$?" 0 "exit code"
  has "$out" "Unlinked: plan-tasks"; has "$out" "Unlinked: task-scout.md"
  eq "$(ls "$h/skills")" $'foreign\nmine' "only links into this checkout removed"
  eq "$(ls "$h/agents")" "" "agent link removed"
  eq "$(readlink "$h/skills/foreign")" "$TMP/elsewhere" "foreign link untouched"
  eq "$(cat "$h/skills/mine/notes")" keep "plain dir untouched"
  [[ -f "$SK/plan-tasks/SKILL.md" && -f "$AG/task-scout.md" ]] || fail "link targets deleted"
  eq "$(run --unlink)" "Done." "safe to repeat"
}
test_no_flag_prints_plugin_commands() {
  local out; out="$(run)"; eq "$?" 0 "exit code"
  has "$out" "claude plugin marketplace add c0d3ster/nightlight"
  has "$out" "claude plugin install nightlight@nightlight"
  [[ ! -e "$TMP/home" ]] || fail "wrote to HOME"
}

for f in $(declare -F | awk '$3 ~ /^test_/ {print $3}'); do t "${f#test_}" "$f"; done
done_testing
