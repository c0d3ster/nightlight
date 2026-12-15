#!/usr/bin/env bash
# PreToolUse hook each skill registers in its frontmatter: a call that matches a
# deny rule in nightlight's .claude/settings.json prompts you first instead of
# going through on an allow rule or auto mode. It asks rather than denies
# because you're there and may want the call (a merge after
# /nightlight:discover-tasks), and the hook stays on for the rest of the session
# once the skill has run.
# Overnight runs don't use it: --settings applies the deny rules outright.
#
# The rules are the project file's plus nl_settings' force-push denies, so a
# skill session still asks before a plain force-push. A lease push
# (--force-with-lease, --force-if-includes) to a branch goes through: the guard
# drops those flags before matching, so the main/master push rules still catch
# one aimed at the default branch. Overnight runs keep denying all of them.
#
# Reads the hook's JSON on stdin; prints an ask decision when the call matches a
# deny rule, nothing otherwise (the normal permission flow then decides). The
# matching mirrors the rule text, like the settings rules themselves: a Bash
# command is checked whole and per part of a chain (&&, ||, ;, |, newline), a
# Read path by its basename, an MCP tool by name (case-insensitive).
#
# You wait for this before every call it sees, so it is a single jq and starts
# nothing else. It also has to run in macOS's bash 3.2.

cd "${BASH_SOURCE[0]%/*}/.." && jq -c --slurpfile settings .claude/settings.json '
  # The text between "<tool>(" and the closing ")", for that tool'"'"'s rules.
  def patterns($tool): .[] | select(startswith($tool + "(") and endswith(")"))
    | {rule: ., glob: .[($tool | length) + 1:-1]};
  # Glob match without regex backtracking (long commands, newlines): split on "*",
  # the first piece anchors at the start, the last at the end, the rest occur in
  # order between them. A trailing ":*" means "starts with".
  def globmatch($t): sub(":\\*$"; "*") | split("*") as $p
    | if ($p | length) == 1 then $t == $p[0]
      else $p[0] as $first | $p[-1] as $last
        | ($t | startswith($first)) and ($t[($first | length):] | . as $rest
          | reduce $p[1:-1][] as $m ($rest; if . == null or $m == "" then .
              else split($m) | if length < 2 then null else .[1:] | join($m) end end)
          | . != null and endswith($last))
      end;
  def hit($tool; $texts): first(patterns($tool) | . as $r | select(any($texts[]; . as $t | $r.glob | globmatch($t))) | .rule);

  ($settings[0].permissions.deny // []) as $deny
  | if ($deny | length) == 0 then error("no deny rules in .claude/settings.json") else . end
  | ($deny + (["", "-C * "] | map("Bash(git \(.)push *--force*)", "Bash(git \(.)push -f*)", "Bash(git \(.)push * -f*)"))) as $rules
  | (.tool_name // "") as $tool
  | first(
      if $tool == "Bash" then
        (.tool_input.command // "" | gsub("\\s--force-(with-lease|if-includes)(=\\S*)?"; "")) as $cmd
        | ([$cmd] + ($cmd | [splits("&&|[|][|]|;|[|]|\n")] | map(gsub("^[\\s(]+|[\\s)]+$"; "")))) as $texts
        | $rules | hit("Bash"; $texts)
      elif $tool == "Read" then
        (.tool_input.file_path // "" | gsub("\\\\"; "/") | split("/") | last // "") as $name
        | $rules | hit("Read"; [$name])
      else $rules[] | select(ascii_downcase == ($tool | ascii_downcase)) end)
  | {hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "ask",
      permissionDecisionReason: "nightlight flags this (\(.), from its deny list)"}}
' || { echo "nightlight guard: can't check this call against the deny rules (is jq installed?)" >&2; exit 2; }
