#!/usr/bin/env bash
# lib/guard.sh, the PreToolUse hook the skills register, against the real
# deny list in .claude/settings.json. A match asks you first; it never denies.
source "$(dirname "$0")/helpers.sh"

# reason <tool> <command-or-path>: the deny reason, empty when allowed.
reason() {
  local key=command; [[ "$1" == Read ]] && key=file_path
  jq -cn --arg t "$1" --arg v "$2" --arg k "$key" '{tool_name: $t, tool_input: {($k): $v}}' \
    | bash "$NL/lib/guard.sh" | jq -r '.hookSpecificOutput.permissionDecisionReason // empty'
}
asks() { has "$(reason "$1" "$2")" "${3:-nightlight flags}" "$1 $2 asks"; }
allowed() { eq "$(reason "$1" "$2")" "" "$1 $2 allowed"; }

test_git_rules() {
  asks Bash 'git push origin main' 'Bash(git push * main*)'
  asks Bash 'git push origin HEAD:refs/heads/main'
  asks Bash 'git -C /r push -f origin x'
  asks Bash 'git commit -m "x" --no-verify'
  asks Bash 'git commit -n -m x'
  asks Bash 'git -c core.hooksPath=/dev/null commit -m x'
  asks Bash 'git merge'
  asks Bash 'git merge --no-ff other'
  asks Bash 'git -C /r merge other'
  allowed Bash 'git merge-base HEAD main'
  allowed Bash 'git -C /r merge-base HEAD main'
  allowed Bash 'git push -u origin feat/main-menu'
  allowed Bash 'git push --force-with-lease origin feat/x'
  allowed Bash 'git -C /r push --force-with-lease=feat/x:abc123 --force-if-includes origin feat/x'
  asks Bash 'git push --force-with-lease origin main' 'Bash(git push * main*)'
  asks Bash 'git push --force-with-lease --force origin feat/x' 'Bash(git push *--force*)'
  asks Bash 'git push --force origin feat/x'
  allowed Bash 'git commit -m "ok"'
}
test_chains_are_checked_per_part() {
  asks Bash 'npm test && git push --force origin x'
  asks Bash 'ls; git merge other'
  asks Bash 'echo x | git -C r push origin HEAD:main'
  asks Bash '(git merge other)'
  allowed Bash 'npm test && git status'
}
test_wrapped_commands_are_checked() {
  asks Bash 'sleep 1 & git merge other'
  allowed Bash 'git status 2>&1 | head && git log &>/dev/null'
  asks Bash 'echo $(git merge other)'
  asks Bash 'echo `git push --force origin x`'
  asks Bash 'bash -c "git merge other"'
  asks Bash "sh -c 'git push origin main'"
  asks Bash 'bash -lc "git merge other"'
  asks Bash "sh -ec 'git push origin main'"
  allowed Bash 'bash -l script.sh'
  asks Bash 'eval git merge other'
  asks Bash 'GIT_TRACE=1 git merge other'
  asks Bash 'FOO="a b" BAR=1 git push -f origin x'
  asks Bash 'env GIT_DIR=.git git merge other'
  asks Bash 'command git -C /r merge other'
  allowed Bash 'GIT_PAGER=cat git log'
}
test_force_spellings() {
  asks Bash 'git push origin +feat/x' 'Bash(git push * +*)'
  asks Bash 'git -C /r push origin +HEAD:feat/x'
  asks Bash 'git push -uf origin feat/x' 'Bash(git push * -f*)'
  asks Bash 'git commit -anm x'
  allowed Bash 'git push -u origin feat/x'
  allowed Bash 'git commit -am x'
  asks Bash 'rm -rf build'
}
test_multiline_and_long_commands() {
  asks Bash $'git commit -m "line1\nline2" --no-verify'
  asks Bash $'git push \\\n origin main'
  asks Bash $'git push origin \\\n --force feat/x'
  asks Bash $'gh api \\\n -X DELETE repos/a/b/git/refs/heads/x'
  asks Bash $'git -C /r \\\n merge other'
  local long; long="$(printf "a push commit %.0s" $(seq 1 1500))"
  allowed Bash "git -C /r log --format=\"$long\""
  asks Bash "git -C /r log --format=\"$long\" --no-verify"
}
test_prefix_rules() {
  asks Bash 'rm -rf build' 'Bash(rm -rf:*)'
  allowed Bash 'rm build/out.txt'
}
test_gh_api_rules() {
  asks Bash 'gh api -X DELETE repos/a/b/git/refs/heads/x'
  asks Bash 'gh api -X PUT repos/a/b/pulls/3/merge -f merge_method=rebase'
  asks Bash 'gh api -X PUT repos/a/b/contents/README.md -f message=x'
  allowed Bash 'gh api repos/a/b/contents/README.md'
  allowed Bash "gh api 'repos/a/b/pulls?state=all&per_page=100'"
  allowed Bash 'gh api -X POST repos/a/b/issues/3/comments -F body=@f'
}
test_read_rules() {
  asks Read /r/.env; asks Read /r/.env.local
  allowed Read /r/.envrc; allowed Read /r/src/env.ts
}
test_mcp_rules() {
  local out
  out="$(jq -cn '{tool_name: "mcp__Linear__DeleteComment", tool_input: {}}' | bash "$NL/lib/guard.sh")"
  eq "$(jq -r .hookSpecificOutput.permissionDecision <<< "$out")" ask "MCP delete asks, any case"
  eq "$(jq -cn '{tool_name: "mcp__linear__PostComment", tool_input: {}}' | bash "$NL/lib/guard.sh")" "" "MCP save allowed"
}
test_other_tools_pass() {
  eq "$(jq -cn '{tool_name: "Edit", tool_input: {file_path: "/r/.env"}}' | bash "$NL/lib/guard.sh")" "" "only Read rules exist for .env"
}
test_unreadable_settings_blocks() {
  mkdir -p "$TMP/nl/lib" "$TMP/nl/.claude"; cp "$NL/lib/guard.sh" "$TMP/nl/lib/"; echo '{}' > "$TMP/nl/.claude/settings.json"
  echo '{"tool_name": "Bash", "tool_input": {"command": "ls"}}' | bash "$TMP/nl/lib/guard.sh" 2>/dev/null
  eq "$?" 2 "fails closed"
}
# guard.sh lists nl_settings' force-push denies itself, to stay a single jq.
test_script_only_denies_ask_too() {
  local rule n=0
  source "$NL/lib/settings.sh"
  while IFS= read -r rule; do
    rule="${rule#Bash(}"; asks Bash "$(sed 's/\*/ x /g' <<< "${rule%)}")"; n=$((n + 1))
  done < <(jq -rn --argjson all "$(nl_settings "$NL")" --slurpfile own "$NL/.claude/settings.json" \
    '$all.permissions.deny - $own[0].permissions.deny | .[] | select(startswith("Bash("))')
  eq "$n" 8 "nl_settings' own Bash denies"
}
# A Mac's stock bash is 3.2, and a guard that fails there blocks every call.
test_runs_on_bash_3_2() {
  echo 'enable -n mapfile readarray' > "$TMP/old-bash"
  BASH_ENV="$TMP/old-bash" asks Bash 'git merge other'
  eq "$(grep -nE 'mapfile|readarray|(declare|local) -A|(,,|\^\^)\}' "$NL/lib/guard.sh")" "" "no bash 4 syntax"
}
test_skills_register_the_guard() {
  # The plugin directory's validator blocks anything fancier in a hook command.
  # `|| exit 2` blocks the call when the guard can't run (bash exits 127 on a
  # missing file, which Claude Code treats as a non-blocking error).
  local f want='bash "${CLAUDE_PLUGIN_ROOT}/lib/guard.sh" || exit 2'
  for f in "$NL"/.claude/skills/*/SKILL.md; do
    eq "$(sed -n '/^---$/,/^---$/s/^ *command: //p' "$f" | sort -u)" "'$want'" "$f hook command"
  done
  has "$(jq -cn '{tool_name: "Bash", tool_input: {command: "git merge x"}}' | CLAUDE_PLUGIN_ROOT="$NL" bash -c "$want")" \
    '"permissionDecision":"ask"' "the command finds the guard from the plugin root"
  CLAUDE_PLUGIN_ROOT="$TMP/no-plugin" bash -c "$want" < /dev/null 2>/dev/null
  eq "$?" 2 "a missing guard blocks the call"
}
# The hooks name what they cover, so no other call waits for the guard. A deny
# rule outside that would never be checked.
test_hooks_cover_every_deny_rule() {
  local first="$NL/.claude/skills/overnight/SKILL.md" f hooks rule matcher
  hooks="$(sed -n '/^hooks:$/,/^---$/p' "$first")"; matcher="$(sed -n 's/^ *- matcher: "\(mcp__.*\)"$/\1/p' <<< "$hooks")"
  for f in "$NL"/.claude/skills/*/SKILL.md; do eq "$(sed -n '/^hooks:$/,/^---$/p' "$f")" "$hooks" "$f has the same hooks"; done
  while IFS= read -r rule; do
    case "$rule" in
      'Bash('*) rule="${rule#Bash(}"; has "$hooks" "if: \"Bash(${rule%% *} *)\"" "a hook for $rule" ;;
      'Read(.env'*) has "$hooks" '- matcher: "Read"' "a hook for $rule"; lacks "$hooks" 'if: "Read(' "the Read hook has no path pattern" ;;
      *) [[ "$rule" =~ ^($matcher)$ ]] || fail "no hook for $rule" ;;
    esac
  done < <(jq -r '.permissions.deny[]' "$NL/.claude/settings.json" | tr -d '\r')
}
# The server name is the user's, so the matcher takes either case, as the guard does.
test_hook_matcher_ignores_server_name_case() {
  local matcher
  matcher="$(sed -n 's/^ *- matcher: "\(mcp__.*\)"$/\1/p' "$NL/.claude/skills/overnight/SKILL.md")"
  [[ "mcp__Linear__DeleteComment" =~ ^($matcher)$ ]] || fail "Linear is not matched"
  [[ "mcp__Playwright__browser_file_upload" =~ ^($matcher)$ ]] || fail "Playwright is not matched"
  [[ "mcp__linear__DeleteComment" =~ ^($matcher)$ ]] || fail "linear is not matched"
  [[ "mcp__linear__RemoveTeamMember" =~ ^($matcher)$ ]] || fail "RemoveTeamMember is not matched"
  if [[ "mcp__linear__UpdateIssue" =~ ^($matcher)$ ]]; then fail "UpdateIssue is matched"; fi
}
# The agents only read, and a plugin would ignore their frontmatter hooks.
test_agents_register_no_hooks() {
  local f
  for f in "$NL"/.claude/agents/*.md; do lacks "$(sed -n '/^---$/,/^---$/p' "$f")" 'hooks:' "$f has no hooks"; done
}

for f in $(declare -F | awk '$3 ~ /^test_/ {print $3}'); do t "${f#test_}" "$f"; done
done_testing
