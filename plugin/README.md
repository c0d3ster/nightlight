# nightlight

For Claude Code only. Write a PRD, plan it into small stacked tasks, run them overnight as unattended sessions that each open a reviewable pull request, then review and merge them with you. Nothing merges without your approval.

Run `/nightlight:setup` once after installing, then start with `/nightlight:nightlight` for the whole flow, or a single step such as `/nightlight:plan-tasks`, `/nightlight:overnight` or `/nightlight:review-prs`.

Tasks can live in a `TASKS.md` file, GitHub issues or Linear. Overnight sessions run in auto mode with an explicit allowlist and denylist, and a guard hook checks risky `git`, `gh` and `rm` commands in every skill.

Full documentation: https://github.com/c0d3ster/nightlight
