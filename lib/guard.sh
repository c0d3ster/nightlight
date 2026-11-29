#!/usr/bin/env bash
# PreToolUse hook each skill registers in its frontmatter: a call that matches a
# deny rule in nightlight's .claude/settings.json prompts you first instead of
# going through on an allow rule or auto mode. It asks rather than denies
# because you're there and may want the call (a merge after /discover-tasks),
# and the hook stays on for the rest of the session once the skill has run.
# Overnight runs don't use it: --settings applies the deny rules outright.
#
# Reads the hook's JSON on stdin; prints an ask decision when the call matches a
# deny rule, nothing otherwise (the normal permission flow then decides). The
# matching mirrors the rule text, like the settings rules themselves: a Bash
# command is checked whole and per part of a chain (&&, ||, ;, |, newline), a
# Read path by its basename, an MCP tool by name (case-insensitive).

settings="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/.claude/settings.json"
input="$(cat)"
tool="$(jq -r '.tool_name // empty' <<< "$input")"

ask() {
  jq -cn --arg r "nightlight flags this ($1, from its .claude/settings.json deny list)" \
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

mapfile -t rules < <(jq -r '.permissions.deny[]?' "$settings" 2>/dev/null)
[[ ${#rules[@]} -gt 0 ]] || { echo "nightlight guard: can't read deny rules from $settings" >&2; exit 2; }

case "$tool" in
  Bash)
    cmd="$(jq -r '.tool_input.command // empty' <<< "$input")"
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
