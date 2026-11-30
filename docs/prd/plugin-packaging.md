# PRD: Plugin packaging

Status: active, 2026-11-30. Owner: c0d3ster.
Inputs: [`docs/research/plugin-packaging.md`](../research/plugin-packaging.md) (live prototype and docs review)

## Summary

nightlight ships as a Claude Code plugin for the public launch: the skills, agents, guard and the overnight runner, installed from a marketplace in this repo, replacing `install.sh` and the need to clone. Overnight runs start from a terminal or from a Claude session and work the same as today. The plugin adds nothing to sessions that never run a nightlight skill.

## Problem

Running overnight means cloning nightlight and running its scripts from the clone. Using the skills outside the checkout means running `bash install.sh`, which symlinks them into `~/.claude`. That needs Developer Mode on Windows, has to be re-run whenever a skill is added, and the guard hook finds its script through a fragile path walk. There is no versioning, no update channel and no way to find nightlight from Claude Code itself.

## Goals

1. On a machine with no nightlight checkout, `claude plugin marketplace add c0d3ster/nightlight` then `claude plugin install nightlight@nightlight` makes `/nightlight:plan-tasks` and the other skills work in any repo.
2. No step creates a symlink, so Windows needs no Developer Mode.
3. A session that never runs a nightlight skill runs no nightlight hook.
4. After a nightlight skill runs, a call on nightlight's deny list prompts instead of running or being refused.
5. Overnight runs keep applying the deny list outright through `--settings`.
6. A release reaches installed users through `claude plugin update` once `version` is bumped.
7. On a machine with no checkout, `nightlight overnight <repo>` in a terminal, or `/nightlight:overnight <repo>` in a Claude session, runs the same overnight loop as a clone does today: one session per task, task PRs, housekeeping.
8. On Linux and macOS, a run started from a Claude session keeps going after that session closes.
9. Nothing the runner writes lives in the plugin's install folder, so updates lose no logs, stats or settings.

## Non-goals

- Guarding subagents. nightlight's two agents only read, and a plugin ignores agent frontmatter hooks.
- A plugin-wide `hooks/hooks.json`. It would run in every session.
- Submitting to Anthropic's plugin directory.

## Users

- **Launch users** installing from GitHub, who never clone nightlight, including to run overnight.
- **The owner and contributors** working from a clone, who need the scripts to use the checkout's own copy.

## Layout

The repo root is both the marketplace and the plugin. Nothing moves.

```
.claude-plugin/
  plugin.json        name "nightlight", version, description, author,
                     "skills": "./.claude/skills/",
                     "agents": ["./.claude/agents/task-scout.md", "./.claude/agents/task-investigator.md"]
  marketplace.json   name "nightlight", owner, plugins: [{ "name": "nightlight", "source": "./" }]
bin/nightlight       entry point: nightlight <overnight|stats|...> [args] runs the matching script from the plugin root
rules/overnight.md   the overnight workflow rules, passed to every runner session
```

The install copies the whole repo root, so the runner's scripts, `lib/` and `format-stream.jq` ship with it. No `hooks/hooks.json` and no plugin `settings.json` (a plugin can't ship permission rules).

## Guard

- Each skill registers `lib/guard.sh` in its frontmatter. Inside a plugin, `$CLAUDE_PLUGIN_ROOT` is the plugin root, so the hook runs `$CLAUDE_PLUGIN_ROOT/lib/guard.sh`.
- The guard answers "ask" for any call matching the deny rules in `.claude/settings.json`, from the skill's first run to the end of the session. A missing guard or unreadable rules still block the call.
- The agents carry no hooks.
- In auto mode the "ask" may go to the auto-mode classifier instead of prompting you. That is accepted: auto mode already lets the classifier decide.

## Names

Skills are `/nightlight:<skill>` and agents `nightlight:<agent>`. Bare names keep working where no other skill takes them, but docs, scripts and skill text use the namespaced form.

## Install and updates

- **Users:** the two `claude plugin` commands from Goal 1. Third-party marketplaces don't auto-update by default, so the README tells users to run `claude plugin update nightlight@nightlight`.
- **Contributors:** the scripts pass `--plugin-dir <checkout>` and turn the installed `nightlight@nightlight` off for that session in the settings they pass, so they always use the checkout's copy whatever is installed.
- **Versioning:** `version` in `plugin.json` is semver and bumps in every release, with a matching git tag.

## Runner

The runner is the same `overnight.sh`, run from wherever nightlight lives: the plugin's install folder, or a clone.

- **Entry points:** `bin/nightlight` is on the Bash tool's PATH in every Claude session. `/nightlight:setup` writes `~/.local/bin/nightlight`, a shim that looks up the current install folder with `claude plugin list --json` on every call, so a terminal, tmux or cron can run it and updates never break it.
- **Starting from a session:** on Linux and macOS, `/nightlight:overnight <repo> [flags]` starts the runner detached from the session, prints where the log is and how to stop it, and returns. Closing the session doesn't stop the run. A machine that sleeps still does, as today. On Windows Git Bash, which can't detach a process the same way, the skill prints the exact `nightlight overnight ...` command to run in a terminal instead.
- **State:** `.env`, `logs/`, `stats/`, the per-repo lock and the Linear status ledger live in `${NIGHTLIGHT_STATE_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/nightlight}`, never in the install folder, which every update replaces.
- **Rules:** the overnight workflow rules live in `rules/overnight.md` and reach every runner session through `--append-system-prompt-file`. A plugin's `CLAUDE.md` is never loaded. nightlight's own `CLAUDE.md` points to the file.
- **Safety:** unchanged. The working folder is nightlight's own folder, never the target; the target comes in through `--add-dir`; `lib/settings.sh` builds the settings and they go in through `--settings`.
- **Updates:** from a plugin install, the runner doesn't `git pull`; `claude plugin update` updates it. A clone still pulls.

## Milestones

Stacks: `plugin: M1 -> M2 -> M3 -> M4 -> M6 -> M7 -> M8 -> M9 -> M5`

### M1: Plugin manifest and marketplace

Status: todo
Adds `.claude-plugin/plugin.json` and `.claude-plugin/marketplace.json` per the Layout section. Each skill's hook command looks for `$CLAUDE_PLUGIN_ROOT/lib/guard.sh` first and falls back to `$CLAUDE_PLUGIN_ROOT/../../../lib/guard.sh`, so symlinked installs keep working until M4.
Acceptance: `claude plugin validate .` passes with no warnings and lists the five skills and two agents. With `--plugin-dir <checkout>` from another repo, `/nightlight:discover-tasks` loads and its hook finds the guard. The existing `install.sh` setup still finds the guard. `bash test/run.sh` passes, with a static test that both manifests parse and `plugin.json` names every skill directory.
Depends on: none
Open decision: none

### M2: Scripts load the checkout's plugin

Status: todo
`plan.sh`, `discover.sh`, `prd.sh`, `migrate.sh` and `tidy.sh` pass `--plugin-dir "$NL"` and type `/nightlight:<skill>`. The settings they pass (`lib/settings.sh`) also set `enabledPlugins` to turn the installed `nightlight@nightlight` off for that session, so the checkout's copy loads even when the plugin is installed.
Acceptance: each script opens its skill exactly once, from the checkout's copy, both with the plugin installed from the marketplace and without it. A test asserts every script passes `--plugin-dir` and that the generated settings turn `nightlight@nightlight` off. A normal session started afterwards still has the installed plugin enabled.
Depends on: M1
Open decision: none

### M3: Namespaced names everywhere

Status: todo
Skill text dispatches `nightlight:task-scout` and `nightlight:task-investigator`. README, `CLAUDE.md`, the prompts in `overnight.sh` and the shell scripts' messages use `/nightlight:<skill>`.
Acceptance: `grep` finds no bare `/plan-tasks`, `/discover-tasks`, `/migrate-tasks`, `/tidy-issues` or `/write-prd` outside `docs/tasks-archive/`, `docs/research/` and one README note that bare names still work. A static test enforces it.
Depends on: M2
Open decision: none

### M4: Retire install.sh

Status: todo
README setup uses the two `claude plugin` commands, with a short contributor section for `--plugin-dir`. `install.sh` keeps only `--unlink`, so existing users can remove their links, for one release. The skills' `../../..` fallback is removed.
Acceptance: on Windows Git Bash with no Developer Mode, installing from the marketplace and running `/nightlight:plan-tasks` from another repo works, and in default mode a `git merge` later in that session prompts. `bash install.sh --unlink` removes old links. `test/install.test.sh` covers `--unlink` only. `pnpm install-skills` is removed or points at the new commands.
Depends on: M3
Open decision: none

### M5: First release

Status: todo
Sets `version` to `1.0.0`, tags it `v1.0.0`, and documents the release step (bump `version`, tag, push) in the README. Ships last, after the runner milestones.
Acceptance: on a second machine with no checkout, the Goal 1 commands install the tagged version, `CLAUDE_PLUGIN_ROOT` points at the plugin cache, and `lib/guard.sh` there keeps its exec bit. After a test bump on a branch marketplace, `claude plugin update nightlight@nightlight` picks up the new version, and `nightlight` in a terminal runs the new one.
Depends on: M9
Open decision: none

### M6: Runner state outside the install folder

Status: todo
Every script reads `.env` from, and writes `logs/`, `stats/`, the lock and the status ledger to, the state dir in the Runner section. `lib/env.sh` looks for `LINEAR_API_KEY` there instead of in nightlight's own folder. The scripts skip `git pull` when nightlight's folder isn't a git checkout. A clone with an existing `.env`, `logs/` or `stats/` gets a one-line notice with the command to move them.
Acceptance: a test copies the repo to a read-only folder outside git and runs `overnight.sh` there against a fixture repo with the `gh` stub: it writes nothing inside the copy, its logs and stats land in the state dir, and it doesn't try to pull. `stats.sh` reads the state dir. `bash test/run.sh` passes.
Depends on: M4
Open decision: none

### M7: Workflow rules from a file

Status: todo
The "Overnight Agent Workflow" rules move from `CLAUDE.md` to `rules/overnight.md`, and `CLAUDE.md` points to it. `overnight.sh` passes the file with `--append-system-prompt-file` on every session, and the task and housekeeping prompts stop referring to "the CLAUDE.md of THIS repo".
Acceptance: a test asserts every `claude -p` call in `overnight.sh` passes `--append-system-prompt-file` with the rules file, and that no prompt mentions nightlight's `CLAUDE.md`. A live `--limit 1` run from a copy with no `CLAUDE.md` opens a task PR that follows the branch naming and `TASK_RESULT` rules.
Depends on: M6
Open decision: none

### M8: Terminal entry point

Status: todo
Adds `bin/nightlight` and the `/nightlight:setup` skill that writes the `~/.local/bin/nightlight` shim, per the Runner section. The README's overnight section uses `nightlight overnight <repo>`.
Acceptance: on a machine with no checkout, after install and `/nightlight:setup`, `nightlight overnight <repo> --limit 1` in a terminal opens one task PR and runs housekeeping, with logs in the state dir. After a version bump and `claude plugin update`, the same command runs the new version. A test covers `bin/nightlight`'s argument dispatch.
Depends on: M7
Open decision: none

### M9: Start a run from a Claude session

Status: todo
Adds `/nightlight:overnight <repo> [flags]`, which starts `nightlight overnight` detached and reports the log path and how to stop it. On Windows Git Bash it prints the command to run in a terminal instead of detaching.
Acceptance: starting a `--limit 1` run from a Claude session and closing the session right away still produces the task PR and housekeeping. Starting a second run on the same repo while one is active is refused by the existing lock. Checked on Linux and macOS. On Windows Git Bash the skill prints a command that, run in a terminal, starts the run.
Depends on: M8
Open decision: none

## Open questions

None.
