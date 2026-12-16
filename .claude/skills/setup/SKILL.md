---
name: setup
description: For Claude Code only. Adds the `nightlight` command to your terminal by writing ~/.local/bin/nightlight, so `nightlight overnight <repo>` works without a clone. Run it once after installing the plugin; updates don't need it again.
disable-model-invocation: true
hooks:
  PreToolUse:
    - matcher: "Bash|Read|mcp__.*"
      hooks:
        - type: command
          command: 'bash "${CLAUDE_PLUGIN_ROOT}/lib/guard.sh"'
---

Run this one command, as is:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/lib/shim.sh"
```

It writes `~/.local/bin/nightlight`, a small script that finds the plugin's current folder on every call, and prints a warning when `~/.local/bin` isn't on `PATH`.

Then tell the user, briefly:

- where it wrote the command, or the error if it failed. If a different `nightlight` is already there, say so and stop: never move or delete it yourself.
- the `PATH` warning with its `export` line, if it printed one. Don't edit their shell startup files unless they ask. This session's `PATH` can differ from their terminal's, so `command -v nightlight` in a new terminal is the real check.
- the next step, in a terminal: `nightlight overnight <repo>`. The first run asks for the folder holding their repos.

Don't start a run from here.
