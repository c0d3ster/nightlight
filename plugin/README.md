# nightlight

For Claude Code only. Write a PRD, plan it into small stacked tasks, run them overnight as unattended sessions that each open a reviewable pull request, then review and merge them with you. Nothing merges without your approval.

Run `/nightlight:setup` once after installing, then start with `/nightlight:nightlight` for the whole flow, or a single step such as `/nightlight:plan-tasks`, `/nightlight:overnight` or `/nightlight:review-prs`.

Tasks can live in a `TASKS.md` file, GitHub issues or Linear. Overnight sessions run in auto mode with an explicit allowlist and denylist, and nothing merges without your approval.

## What nightlight runs and sends

nightlight has no server and no telemetry. It runs on your machine, with your own `claude`, `gh`, git and Linear logins.

**What it runs**

- One unattended `claude -p` session per task overnight, plus one for housekeeping. In Linear mode, short sessions on Haiku also read and update issues, limited to the few Linear tools each one needs. All of them send what they read to your model provider, like any Claude Code session.
- An overnight run keeps going in the background after you close the Claude session that started it, and prints how to stop it. On Windows it opens its own terminal window. Nothing starts on a schedule or by itself.
- Task and housekeeping sessions get nightlight's allowlist and denylist through `--settings`, for that session only. Your own Claude settings files are never changed.
- Sessions run the target repo's own commands, such as its tests and package installs, which reach whatever they reach.

**What it sends**

- **GitHub:** API calls through `gh` for pull requests, issues, labels, milestones and comments. Git pushes its own branches, plus fixes and rebases on the pull requests you ask it to review, and deletes merged and interrupted branches.
- **Linear, only if you choose it:** issues, comments and stack notes, through the Linear MCP server you connected. There is no API key.

**What it writes on your machine**

- The target repo's checkout, on its own branches.
- `~/.config/nightlight`: settings, run totals and logs. The logs hold full session transcripts, including file contents the sessions read, and stay on your machine.
- Claude's memory for the target repo: `/nightlight:discover-tasks` reads it, and deletes a memory once you approve turning it into a task or PRD unit.
- `~/.local/bin/nightlight`, only when you run `/nightlight:setup`.

Full documentation: https://github.com/c0d3ster/nightlight
