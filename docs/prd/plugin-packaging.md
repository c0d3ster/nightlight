# PRD: Plugin packaging

Status: draft, 2026-11-29. Owner: c0d3ster.
Inputs: [`docs/research/plugin-packaging.md`](../research/plugin-packaging.md) (live prototype and docs review)

## Summary

nightlight's skills, agents and guard ship as a Claude Code plugin, installed from a marketplace in this repo, replacing `install.sh` and its symlinks before the public launch. The overnight runner stays a cloned-repo script. The plugin adds nothing to sessions that never run a nightlight skill.

## Problem

Using the skills outside the nightlight checkout means running `bash install.sh`, which symlinks them into `~/.claude`. That needs Developer Mode on Windows, has to be re-run whenever a skill is added, and the guard hook finds its script through a fragile path walk. There is no versioning, no update channel and no way to find nightlight from Claude Code itself.

## Goals

1. On a machine with no nightlight checkout, `claude plugin marketplace add c0d3ster/nightlight` then `claude plugin install nightlight@nightlight` makes `/nightlight:plan-tasks` and the other skills work in any repo.
2. No step creates a symlink, so Windows needs no Developer Mode.
3. A session that never runs a nightlight skill runs no nightlight hook.
4. After a nightlight skill runs, a call on nightlight's deny list prompts instead of running or being refused.
5. Overnight runs keep applying the deny list outright through `--settings`.
6. A release reaches installed users through `claude plugin update` once `version` is bumped.

## Non-goals

- Packaging the overnight runner. It needs a terminal entry point, a state dir outside the version dir and the workflow rules moved out of `CLAUDE.md`. None of that blocks launch; a later PRD covers it.
- Guarding subagents. nightlight's two agents only read, and a plugin ignores agent frontmatter hooks.
- A plugin-wide `hooks/hooks.json`. It would run in every session.
- Submitting to Anthropic's plugin directory.

## Users

- **Launch users** installing from GitHub, who never clone nightlight unless they run overnight.
- **The owner and contributors** working from a clone, who need the scripts to use the checkout's own copy.

## Layout

The repo root is both the marketplace and the plugin. Nothing moves.

```
.claude-plugin/
  plugin.json        name "nightlight", version, description, author,
                     "skills": "./.claude/skills/",
                     "agents": ["./.claude/agents/task-scout.md", "./.claude/agents/task-investigator.md"]
  marketplace.json   name "nightlight", owner, plugins: [{ "name": "nightlight", "source": "./" }]
```

No `hooks/hooks.json`, no `bin/`, no plugin `settings.json` (a plugin can't ship permission rules).

## Guard

- Each skill registers `lib/guard.sh` in its frontmatter. Inside a plugin, `$CLAUDE_PLUGIN_ROOT` is the plugin root, so the hook runs `$CLAUDE_PLUGIN_ROOT/lib/guard.sh`.
- The guard answers "ask" for any call matching the deny rules in `.claude/settings.json`, from the skill's first run to the end of the session. A missing guard or unreadable rules still block the call.
- The agents carry no hooks.

## Names

Skills are `/nightlight:<skill>` and agents `nightlight:<agent>`. Bare names keep working where no other skill takes them, but docs, scripts and skill text use the namespaced form.

## Install and updates

- **Users:** the two `claude plugin` commands from Goal 1. Third-party marketplaces don't auto-update by default, so the README tells users to run `claude plugin update nightlight@nightlight`.
- **Contributors:** the scripts pass `--plugin-dir <checkout>`, so they always use the checkout's copy whatever is installed.
- **Versioning:** `version` in `plugin.json` is semver and bumps in every release, with a matching git tag.

## Runner

Unchanged. `overnight.sh` runs from the clone, builds its settings with `lib/settings.sh` and passes them with `--settings`. It doesn't load the plugin.

## Milestones

Stacks: `plugin: M1 -> M2 -> M3 -> M4 -> M5`

### M1: Plugin manifest and marketplace

Status: todo
Adds `.claude-plugin/plugin.json` and `.claude-plugin/marketplace.json` per the Layout section. Each skill's hook command looks for `$CLAUDE_PLUGIN_ROOT/lib/guard.sh` first and falls back to `$CLAUDE_PLUGIN_ROOT/../../../lib/guard.sh`, so symlinked installs keep working until M4.
Acceptance: `claude plugin validate .` passes with no warnings and lists the five skills and two agents. With `--plugin-dir <checkout>` from another repo, `/nightlight:discover-tasks` loads and its hook finds the guard. The existing `install.sh` setup still finds the guard. `bash test/run.sh` passes, with a static test that both manifests parse and `plugin.json` names every skill directory.
Depends on: none
Open decision: none

### M2: Scripts load the checkout's plugin

Status: todo
`plan.sh`, `discover.sh`, `prd.sh`, `migrate.sh` and `tidy.sh` pass `--plugin-dir "$NL"` and type `/nightlight:<skill>`.
Acceptance: each script opens its skill exactly once, both with the plugin installed from the marketplace and without it. A test asserts every script passes `--plugin-dir`.
Depends on: M1
Open decision: what happens when the same plugin is installed and also passed with `--plugin-dir` (see Open questions). If the installed copy wins, this milestone stops and reports it.

### M3: Namespaced names everywhere

Status: todo
Skill text dispatches `nightlight:task-scout` and `nightlight:task-investigator`. README, `CLAUDE.md`, the prompts in `overnight.sh` and the shell scripts' messages use `/nightlight:<skill>`.
Acceptance: `grep` finds no bare `/plan-tasks`, `/discover-tasks`, `/migrate-tasks`, `/tidy-issues` or `/write-prd` outside `docs/tasks-archive/`, `docs/research/` and one README note that bare names still work. A static test enforces it.
Depends on: M2
Open decision: none

### M4: Retire install.sh

Status: todo
README setup uses the two `claude plugin` commands, with a short contributor section for `--plugin-dir`. `install.sh` keeps only `--unlink`, so existing users can remove their links, for one release. The skills' `../../..` fallback is removed.
Acceptance: on Windows Git Bash with no Developer Mode, installing from the marketplace and running `/nightlight:plan-tasks` from another repo works, and a `git merge` later in that session prompts. `bash install.sh --unlink` removes old links. `test/install.test.sh` covers `--unlink` only. `pnpm install-skills` is removed or points at the new commands.
Depends on: M3
Open decision: none

### M5: First release

Status: todo
Sets `version` to the first release number, tags it, and documents the release step (bump `version`, tag, push) in the README.
Acceptance: on a second machine with no checkout, the Goal 1 commands install the tagged version, `CLAUDE_PLUGIN_ROOT` points at the plugin cache, and `lib/guard.sh` there keeps its exec bit. After a test bump on a branch marketplace, `claude plugin update nightlight@nightlight` picks up the new version.
Depends on: M4
Open decision: the first version number, `0.1.0` or `1.0.0`.

## Open questions

1. When the plugin is installed and also passed with `--plugin-dir`, which copy loads? M2's test answers it; if the installed copy wins, the owner decides how the scripts handle it.
2. In auto mode, does the guard's "ask" reach the user as a prompt, or go to the classifier? Checked in M4's interactive test. If it goes to the classifier, the owner decides whether that is acceptable.
3. First version number (M5). Owner decides.
