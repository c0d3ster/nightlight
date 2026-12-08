#!/usr/bin/env bash
# PreToolUse hook each skill registers in its frontmatter: a call that matches a
# deny rule in nightlight's .claude/settings.json prompts you first instead of
# going through on an allow rule or auto mode. It asks rather than denies
# because you're there and may want the call (a merge after /discover-tasks),
# and the hook stays on for the rest of the session once the skill has run.
# Overnight runs don't use it: --settings applies the deny rules outright.
#
# The rules are nl_settings' (the project file plus the script-only denies),
# so a skill session still asks before a plain force-push. A lease push
# (--force-with-lease, --force-if-includes) to a branch goes through: the guard
# drops those flags before matching, so the main/master push rules still catch
# one aimed at the default branch. Overnight runs keep denying all of them.
#
# Reads the hook's JSON on stdin; prints an ask decision when the call matches a
# deny rule, nothing otherwise (the normal permission flow then decides). The
# matching mirrors the rule text, like the settings rules themselves: a Bash
# command is checked whole and per part of a chain (&&, ||, ;, |, newline), a
# Read path by its basename, an MCP tool by name (case-insensitive).

source "$(dirname "${BASH_SOURCE[0]}")/settings.sh"
input="$(cat)"
tool="$(jq -r '.tool_name // empty' <<< "$input")"

ask() {
  jq -cn --arg r "nightlight flags this ($1, from its deny list)" \
    '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "ask", permissionDecisionReason: $r}}'
  exit 0
}

# matches <text> <rule-pattern>: the rule's glob, with a trailing ":*" meaning
# "starts with".
matches() {
  local text="$1" pat="$2"
  [[ "$pat" == *':*' ]] && pat="${pat%:\*}*"
  # shellcheck disable=SC2053 # the pattern is a glob on purpose
  [[ "$text" == $pat ]]
}

mapfile -t rules < <(nl_settings 2>/dev/null | jq -r '.permissions.deny[]?')
[[ ${#rules[@]} -gt 0 ]] || { echo "nightlight guard: can't read deny rules from nl_settings" >&2; exit 2; }

case "$tool" in
  Bash)
    cmd="$(jq -r '.tool_input.command // empty' <<< "$input" | sed -E 's/[[:space:]]--force-(with-lease|if-includes)(=[^[:space:]]*)?//g')"
    mapfile -t parts < <(printf '%s\n' "$cmd" | awk '{gsub(/&&|\|\||;|\|/, "\n"); print}' | sed -E 's/^[[:space:](]+//; s/[[:space:])]+$//')
    for rule in "${rules[@]}"; do
      [[ "$rule" == 'Bash('*')' ]] || continue
      pat="${rule#Bash(}"; pat="${pat%)}"
      matches "$cmd" "$pat" && ask "$rule"
      for part in "${parts[@]}"; do [[ -n "$part" ]] && matches "$part" "$pat" && ask "$rule"; done
    done ;;
  Read)
    path="$(jq -r '.tool_input.file_path // empty' <<< "$input")"
    for rule in "${rules[@]}"; do
      [[ "$rule" == 'Read('*')' ]] || continue
      pat="${rule#Read(}"; pat="${pat%)}"
      matches "${path##*/}" "$pat" && ask "$rule"
    done ;;
  mcp__*)
    for rule in "${rules[@]}"; do
      [[ "${rule,,}" == "${tool,,}" ]] && ask "$rule"
    done ;;
esac
exit 0
