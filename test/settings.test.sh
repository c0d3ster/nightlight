#!/usr/bin/env bash
# lib/settings.sh: the --settings JSON every script passes to claude.
source "$(dirname "$0")/helpers.sh"
source "$NL/lib/settings.sh"
nl_real="$(cd "$NL" && pwd -P)"

allow_rules() { jq -r '.permissions.allow[]' <<< "$1"; }
deny_rules() { jq -r '.permissions.deny[]' <<< "$1"; }

test_file_has_no_unanchored_script_rules() {
  eq "$(jq -r '.permissions.allow[] | select(test("^Bash\\(bash (\\*/)?lib/"))' "$NL/.claude/settings.json")" "" "script rules live in lib/settings.sh"
}
test_script_rules_are_absolute() {
  local out; out="$(nl_settings "$TMP")"
  has "$(allow_rules "$out")" "Bash(bash $nl_real/lib/stack-notes.sh:*)"
  has "$(allow_rules "$out")" "Bash(bash $nl_real/lib/sweep-stacks.sh:*)"
  has "$(allow_rules "$out")" "Bash(bash $nl_real/lib/pr-review.sh task-prs:*)"
  lacks "$(allow_rules "$out")" "lib/pr-review.sh:*" "only the read-only lookup, never merge"
  has "$(allow_rules "$out")" "Bash(bash $nl_real/lib/merge-pr.sh * chore/tasks-plan-*)"
  has "$(allow_rules "$out")" "Bash(bash $nl_real/lib/merge-pr.sh * docs/prd-*)"
  lacks "$(allow_rules "$out")" 'Bash(bash */lib/'
  has "$(deny_rules "$out")" 'Bash(git merge *)' "keeps the file's rules"
}
test_auto_mode_rules_pass_through() {
  local out; out="$(nl_settings "$TMP")"
  lacks "$(jq -c .autoMode <<< "$out")" 'github.com/' "autoMode names no account, since every install ships it"
  eq "$(jq -r '[.autoMode | .environment, .hard_deny, .soft_deny | index("$defaults") != null] | all' <<< "$out")" true "every autoMode list keeps the defaults"
  has "$(deny_rules "$out")" 'Bash(git push *--mirror*)'
  has "$(deny_rules "$out")" 'Bash(git -C * push *--all*)'
  has "$(deny_rules "$out")" 'Bash(git -C * push * +*)' "denies a +refspec force push"
}
test_other_target_denies_editing_nightlight() {
  has "$(deny_rules "$(nl_settings "$TMP")")" "Edit(/$nl_real/**)"
}
test_dogfooding_keeps_edits() {
  lacks "$(deny_rules "$(nl_settings "$TMP" "$NL")")" 'Edit(/' "nightlight as a target"
  lacks "$(deny_rules "$(nl_settings "$NL/..")")" 'Edit(/' "a parent dir holding nightlight"
  lacks "$(deny_rules "$(nl_settings --add-dir "$NL")")" 'Edit(/' "flags skipped"
}
test_state_dir_env_is_denied() {
  mkdir -p "$TMP/state"
  local rules; rules="$(deny_rules "$(NL_STATE="$TMP/state" nl_settings "$TMP")")"
  has "$rules" "Read(/$(cd "$TMP/state" && pwd -P)/.env)"
  has "$rules" "Read(/$(cd "$TMP/state" && pwd -P)/.env.*)"
  has "$rules" "Edit(/$(cd "$TMP/state" && pwd -P)/**)" "no writing the .env the runner sources"
}
test_installed_plugin_is_off() {
  local out; out="$(nl_settings "$TMP")"
  eq "$(jq -c '.enabledPlugins | [.["nightlight@nightlight"], .["nightlight@synced"]]' <<< "$out")" '[false,false]' "both plugin ids off"
  eq "$(jq -c 'del(.permissions, .enabledPlugins)' <<< "$out")" "$(jq -c 'del(.permissions, .enabledPlugins)' "$NL/.claude/settings.json")" "other settings kept"
}
# Every launch line opens its skill by plugin name, from this checkout.
test_scripts_load_the_checkout_plugin() {
  local script skill lines line
  while read -r script skill; do
    grep -qxF 'NL="$(nl_abspath .)"' "$NL/$script" || fail "$script doesn't set NL"
    lines="$(grep -E '^[^#]*claude "' "$NL/$script")"
    [[ -n "$lines" ]] || fail "$script has no launch line"
    while IFS= read -r line; do
      grep -qE "claude \"/nightlight:$skill[ \"\$]" <<< "$line" || fail "$script doesn't open /nightlight:$skill: $line"
      has "$line" ' --plugin-dir "$NL" ' "$script"
      has "$line" ' --settings "$(nl_settings ' "$script"
    done <<< "$lines"
  done <<'EOS'
plan.sh plan-tasks
discover.sh discover-tasks
prd.sh write-prd
migrate.sh migrate-tasks
tidy.sh tidy-issues
nightlight.sh nightlight
EOS
}

for f in $(declare -F | awk '$3 ~ /^test_/ {print $3}'); do t "${f#test_}" "$f"; done
done_testing
