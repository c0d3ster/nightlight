---
name: setup
description: For Claude Code only. Adds the `nightlight` command to your terminal by writing ~/.local/bin/nightlight, so `nightlight overnight <repo>` works without a clone. Run it once after installing the plugin; updates don't need it again. Run it only when the user asks to run it now, by name or in plain words, never when they only mention it, ask about it, or say to wait.
hooks:
  PreToolUse:
    - matcher: "Bash"
      hooks:
        - type: command
          if: "Bash(git *)"
          command: 'bash "${CLAUDE_PLUGIN_ROOT}/lib/guard.sh" || exit 2'
        - type: command
          if: "Bash(gh *)"
          command: 'bash "${CLAUDE_PLUGIN_ROOT}/lib/guard.sh" || exit 2'
        - type: command
          if: "Bash(rm *)"
          command: 'bash "${CLAUDE_PLUGIN_ROOT}/lib/guard.sh" || exit 2'
    - matcher: "Read"
      hooks:
        - type: command
          if: "Read(//**/.env*)"
          command: 'bash "${CLAUDE_PLUGIN_ROOT}/lib/guard.sh" || exit 2'
    - matcher: "mcp__[Ll]inear__delete_(comment|attachment|status_update|diff_comment)|mcp__[Pp]laywright__browser_(run_code_unsafe|file_upload)"
      hooks:
        - type: command
          command: 'bash "${CLAUDE_PLUGIN_ROOT}/lib/guard.sh" || exit 2'
---

Run this one command, as is:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/lib/shim.sh"
```

It writes `~/.local/bin/nightlight`, a small script that finds the plugin's current folder on every call, and prints a warning when `~/.local/bin` isn't on `PATH`.

Then tell the user, briefly:

- where it wrote the command, or the error if it failed. If a different `nightlight` is already there, say so and stop: never move or delete it yourself.
- the `PATH` warning with its `export` line, if it printed one. Don't edit their shell startup files unless they ask. This session's `PATH` can differ from their terminal's, so `command -v nightlight` in a new terminal is the real check.
- the next step, in a terminal: `nightlight overnight` inside a repo, or in the folder holding their repos to cover all of them.

Don't start a run from here.
