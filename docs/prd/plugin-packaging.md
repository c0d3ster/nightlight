# PRD: Plugin packaging

Status: active, revised 2026-12-08. Owner: c0d3ster.
Inputs: [`docs/research/plugin-packaging.md`](../research/plugin-packaging.md) (live prototype and docs review), the directory docs listed under Sources

## Summary

nightlight ships as a Claude Code plugin for the public launch: the skills, agents, guard and the overnight runner, listed in Anthropic's plugin directory and also installable from a marketplace in this repo, replacing `install.sh` and the need to clone. Overnight runs start from a terminal or from a Claude session and work the same as today. The plugin adds nothing to sessions that never run a nightlight skill.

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
10. nightlight is listed in Anthropic's plugin directory. Installing it from there gives Claude Code `nightlight@synced`, which behaves exactly like `nightlight@nightlight`.

## Non-goals

- Guarding subagents through agent frontmatter. A plugin ignores agent frontmatter hooks. `task-scout` and `task-investigator` only read. `pr-fixer` edits and pushes, but only on the one PR branch `/nightlight:review-prs` hands it.
- A plugin-wide `hooks/hooks.json`. It would run in every session.
- claude.ai chat and Cowork. nightlight needs a local shell, git and `gh`, so it targets Claude Code only. Skill descriptions say so. It must still install cleanly from the directory, which means nothing in it may make those surfaces refuse the plugin (see Layout).

## Users

- **Directory users** who find nightlight in Anthropic's directory and get it in Claude Code as `nightlight@synced`.
- **Marketplace users** installing from GitHub with the Goal 1 commands.
- Neither kind clones nightlight, including to run overnight.
- **The owner and contributors** working from a clone, who need the scripts to use the checkout's own copy.

## Layout

The repo root is both the marketplace and the plugin. Nothing moves.

```
.claude-plugin/
  plugin.json        name "nightlight", displayName, version, description, author,
                     homepage, repository, license "MIT", keywords,
                     icon "./.claude-plugin/icon.png",
                     network { hosts: ["api.github.com", "api.linear.app"] },
                     "skills": "./.claude/skills/",
                     "agents": ["./.claude/agents/task-scout.md",
                                "./.claude/agents/task-investigator.md",
                                "./.claude/agents/pr-fixer.md"]
  marketplace.json   name "nightlight", owner, plugins: [{ "name": "nightlight", "source": "./" }]
cli/nightlight       entry point: nightlight <overnight|stats|...> [args] runs the matching script from the plugin root
rules/overnight.md   the overnight workflow rules, passed to every runner session
```

- The install copies the whole repo root, so the runner's scripts, `lib/` and `format-stream.jq` ship with it. No `hooks/hooks.json` and no plugin `settings.json` (a plugin can't ship permission rules).
- **No top-level `bin/`.** claude.ai chat and Cowork refuse a whole plugin that has one. The docs don't say whether that also stops a directory install from reaching Claude Code, but avoiding `bin/` costs nothing: its only use was putting `nightlight` on the Bash tool's PATH. The entry point lives in `cli/`, and skills call it as `bash "${CLAUDE_PLUGIN_ROOT}/cli/nightlight"`, which Claude Code substitutes in skill text.
- **Directory file rules** the repo must keep meeting:
  - no symlinks, no `..` paths, no `.DS_Store`/`Thumbs.db`;
  - no binaries but images;
  - at most 512 files, each non-image under 256 KiB;
  - a README of 40+ words and a `LICENSE`.
- `pnpm-lock.yaml` is removed: a `package.json` with a lockfile at the plugin root gets held for review, and nightlight has no dependencies. `package.json` stays for the contributor scripts.

## Guard

- Each skill registers the guard in its frontmatter with exactly `bash "${CLAUDE_PLUGIN_ROOT}/lib/guard.sh" || exit 2` (the `|| exit 2` blocks the call when the guard file is missing, since bash exits 127 and Claude Code lets a call through on that): no other variable, command substitution or `..`, since the directory's validator blocks those in hook commands.
- The guard answers "ask" for any call matching the deny rules in `.claude/settings.json`, from the skill's first run to the end of the session. A missing guard or unreadable rules still block the call.
- The agents carry no hooks.
- In auto mode the "ask" may go to the auto-mode classifier instead of prompting you. That is accepted: auto mode already lets the classifier decide.
- `lib/guard.sh` itself uses shell variables and command substitution, which the directory holds for a human reviewer if it scans skill-frontmatter hooks. That's accepted. The README explains what the guard does.

## Names

Skills are `/nightlight:<skill>` and agents `nightlight:<agent>`. Docs, scripts and skill text use the namespaced form. `nightlight` is a permanent name once published: the directory refuses renames.

Bare names keep working for every user, not just contributors: `/plan-tasks` runs `/nightlight:plan-tasks` because each SKILL.md sets `name:` in its frontmatter, and Claude Code lets a plugin skill with a `name:` answer to the bare name unless another command already uses it ([skills docs](https://code.claude.com/docs/en/skills)). Every skill must keep its `name:` field. The bare name goes to something else when:

- the user has a personal (`~/.claude/skills`) or project (`.claude/skills`) skill with that name, which wins;
- another installed plugin ships a skill with that name (the docs don't say which plugin wins);
- a built-in or existing command already uses the name.

Generic names (`/overnight`, `/review-prs`, `/write-prd`) are likelier to collide than `/plan-tasks` or `/discover-tasks`. That is why nightlight's own references use the prefix. Leftover `install.sh` symlinks in `~/.claude/skills` count as personal skills and take the bare names, so `install.sh --unlink` (M4) is what hands them back to the plugin. M1 should check that the bare `/nightlight` works, since that skill has the same name as the plugin.

## Install and updates

- **Directory users:** add nightlight from the directory on claude.ai. It appears in Claude Code as `nightlight@synced` at the next session start, and updates arrive as the directory publishes them.
- **Marketplace users:** the two `claude plugin` commands from Goal 1. Third-party marketplaces don't auto-update by default, so the README tells users to run `claude plugin update nightlight@nightlight`.
- **Contributors:** the scripts pass `--plugin-dir <checkout>` and turn off both `nightlight@nightlight` and `nightlight@synced` for that session in the settings they pass, so they always use the checkout's copy whatever is installed.
- **Versioning:** `version` in `plugin.json` is semver and bumps in every release, with a matching `v<version>` git tag.
- **Release branch:** the directory tracks a `release` branch. Each release fast-forwards it to the new tag. Day-to-day pushes to `main` never trigger a directory scan or review.

## Disclosure

The directory's security scan fails plugins that send data to undisclosed places or change permission settings without saying so. The README gets a "What nightlight runs and sends" section covering:

- the `claude -p` sessions the runner starts, and the `--settings` file it passes to them, which carries the allow and deny lists and the `enabledPlugins` override, without touching the user's own settings files;
- GitHub REST calls through `gh api`, plus git pushes to the target repo's `origin`;
- Linear GraphQL calls through `curl` to `api.linear.app` with `LINEAR_API_KEY` from the state dir's `.env`, and tracker writes through the Linear MCP server;
- `/nightlight:setup` writing `~/.local/bin/nightlight`;
- the state dir and what's in it;
- that the guard only adds prompts and never allows anything.

## Runner

The runner is the same `overnight.sh`, run from wherever nightlight lives: the plugin's install folder, or a clone.

- **Entry points:** skills call `${CLAUDE_PLUGIN_ROOT}/cli/nightlight`. `/nightlight:setup` writes `~/.local/bin/nightlight`, a shim that looks up the current install folder with `claude plugin list --json` on every call (`nightlight@synced` or `nightlight@nightlight`, whichever is enabled), so a terminal, tmux or cron can run it and updates never break it.
- **Starting from a session:** on Linux and macOS, `/nightlight:overnight <repo> [flags]` starts the runner detached from the session, prints where the log is and how to stop it, and returns. Closing the session doesn't stop the run. A machine that sleeps still does, as today. On Windows Git Bash, which can't detach a process the same way, the skill prints the exact `nightlight overnight ...` command to run in a terminal instead.
- **State:** `.env`, `logs/`, `stats/`, the per-repo lock and the Linear status ledger live in `${NIGHTLIGHT_STATE_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/nightlight}`, never in the install folder, which every update replaces.
- **Rules:** the overnight workflow rules live in `rules/overnight.md` and reach every runner session through `--append-system-prompt-file`. A plugin's `CLAUDE.md` is never loaded. nightlight's own `CLAUDE.md` points to the file.
- **Safety:** unchanged. The working folder is nightlight's own folder, never the target; the target comes in through `--add-dir`; `lib/settings.sh` builds the settings and they go in through `--settings`.
- **Updates:** from a plugin install, the runner doesn't `git pull`; `claude plugin update` or the directory updates it. A clone still pulls.

## Milestones

Stacks: `plugin: M1 -> M2 -> M3 -> M4 -> M6 -> M7 -> M8 -> M9 -> M5 -> M10`

### M1: Plugin manifest and marketplace

Status: todo
Adds `.claude-plugin/plugin.json` and `.claude-plugin/marketplace.json` per the Layout section, removes `pnpm-lock.yaml`, and gives the guard a single hook command, `bash "${CLAUDE_PLUGIN_ROOT}/lib/guard.sh"`. Symlinked installs from `install.sh` stop finding the guard; their users switch to `--plugin-dir` or the marketplace, which M4 documents.
Acceptance:
- `claude plugin validate --strict .` passes and lists the seven skills and three agents.
- With `--plugin-dir <checkout>` from another repo, `/nightlight:discover-tasks` loads and its hook finds the guard.
- When `/nightlight:review-prs` dispatches `pr-fixer`, it's recorded whether the skill's guard sees that subagent's calls.
- `bash test/run.sh` passes, with a static test that:
  - both manifests parse and `plugin.json` names every skill directory and agent file;
  - every skill's hook command is exactly the one above;
  - the repo meets the Layout's directory file rules.
Depends on: none
Open decision: none

### M2: Scripts load the checkout's plugin

Status: todo
`plan.sh`, `discover.sh`, `prd.sh`, `migrate.sh` and `tidy.sh` pass `--plugin-dir "$NL"` and type `/nightlight:<skill>`. The settings they pass (`lib/settings.sh`) also set `enabledPlugins` to turn off `nightlight@nightlight` and `nightlight@synced` for that session, so the checkout's copy loads even when the plugin is installed.
Acceptance:
- Each script opens its skill exactly once, from the checkout's copy, whether the plugin is installed from the marketplace or not.
- A test asserts every script passes `--plugin-dir` and that the generated settings turn off both plugin ids.
- A normal session started afterwards still has the installed plugin enabled.
- Whether `enabledPlugins` can turn off a synced plugin is checked once one exists (M10). If it can't, M10 records the workaround.
Depends on: M1
Open decision: none

### M3: Namespaced names everywhere

Status: todo
Skill text dispatches `nightlight:task-scout`, `nightlight:task-investigator` and `nightlight:pr-fixer`. README, `CLAUDE.md`, the prompts in `overnight.sh` and the shell scripts' messages use `/nightlight:<skill>`.
Acceptance:
- `grep` finds no bare skill name in the places above. The bare names are `/nightlight` without a colon, `/plan-tasks`, `/discover-tasks`, `/migrate-tasks`, `/tidy-issues`, `/write-prd` and `/review-prs`.
- Allowed exceptions: `docs/tasks-archive/`, `docs/research/`, and one README note that bare names still work.
- A static test enforces it.
Depends on: M2
Open decision: none

### M4: Retire install.sh

Status: todo
README setup leads with the directory listing, then the two `claude plugin` commands, with a short contributor section for `--plugin-dir`. `install.sh` keeps only `--unlink`, so existing users can remove their links, for one release.
Acceptance:
- On Windows Git Bash with no Developer Mode, installing from the marketplace and running `/nightlight:plan-tasks` from another repo works, and in default mode a later `git merge` in that session prompts.
- `bash install.sh --unlink` removes old links, and `test/install.test.sh` covers `--unlink` only.
- `pnpm install-skills` is removed or points at the new commands.
Depends on: M3
Open decision: none

### M6: Runner state outside the install folder

Status: todo
Every script reads `.env` from, and writes `logs/`, `stats/`, the lock and the status ledger to, the state dir in the Runner section. `lib/env.sh` looks for `LINEAR_API_KEY` there instead of in nightlight's own folder. The scripts skip `git pull` when nightlight's folder isn't a git checkout. A clone with an existing `.env`, `logs/` or `stats/` gets a one-line notice with the command to move them.
Acceptance:
- A test copies the repo to a read-only folder outside git and runs `overnight.sh` there against a fixture repo with the `gh` stub. It writes nothing inside the copy, its logs and stats land in the state dir, and it doesn't try to pull.
- `stats.sh` reads the state dir.
- `bash test/run.sh` passes.
Depends on: M4
Open decision: none

### M7: Workflow rules from a file

Status: todo
The "Overnight Agent Workflow" rules move from `CLAUDE.md` to `rules/overnight.md`, and `CLAUDE.md` points to it. `overnight.sh` passes the file with `--append-system-prompt-file` on every session, and the task and housekeeping prompts stop referring to "the CLAUDE.md of THIS repo".
Acceptance:
- A test asserts every `claude -p` call in `overnight.sh` passes `--append-system-prompt-file` with the rules file, and that no prompt mentions nightlight's `CLAUDE.md`.
- A live `--limit 1` run from a copy with no `CLAUDE.md` opens a task PR that follows the branch naming and `TASK_RESULT` rules.
Depends on: M6
Open decision: none

### M8: Terminal entry point

Status: todo
Adds `cli/nightlight` and the `/nightlight:setup` skill that writes the `~/.local/bin/nightlight` shim, per the Runner section. The README's overnight section uses `nightlight overnight <repo>`.
Acceptance:
- On a machine with no checkout, after install and `/nightlight:setup`, `nightlight overnight <repo> --limit 1` in a terminal opens one task PR and runs housekeeping, with logs in the state dir.
- After a version bump and `claude plugin update`, the same command runs the new version.
- A test covers `cli/nightlight`'s argument dispatch and that the repo has no top-level `bin/`.
Depends on: M7
Open decision: none

### M9: Start a run from a Claude session

Status: todo
Adds `/nightlight:overnight <repo> [flags]`, which starts `nightlight overnight` detached and reports the log path and how to stop it. On Windows Git Bash it prints the command to run in a terminal instead of detaching.
Acceptance:
- Starting a `--limit 1` run from a Claude session and closing the session right away still produces the task PR and housekeeping. Checked on Linux and macOS.
- Starting a second run on the same repo while one is active is refused by the existing lock.
- On Windows Git Bash the skill prints a command that, run in a terminal, starts the run.
Depends on: M8
Open decision: none

### M5: First release

Status: todo
Sets `version` to `1.0.0`, tags it `v1.0.0`, creates the `release` branch at that tag, and adds the "What nightlight runs and sends" README section from Disclosure. The README documents the release step: bump `version`, tag, push, fast-forward `release`.
Acceptance:
- On a second machine with no checkout, the Goal 1 commands install the tagged version, `CLAUDE_PLUGIN_ROOT` points at the plugin cache, and `lib/guard.sh` there keeps its exec bit.
- After a test bump on a branch marketplace, `claude plugin update nightlight@nightlight` picks up the new version, and `nightlight` in a terminal runs the new one.
- `claude plugin validate --strict .` still passes.
Depends on: M9
Open decision: none

### M10: Directory listing

Status: todo
Human-only: it needs the owner's paid claude.ai account and the submission portal. Submit at claude.ai/directory/manage as a plugin bundle from `c0d3ster/nightlight` (plugin path: root), tracking the `release` branch with the GitHub push webhook, publish setting "reviewer publishes only the first version".
The listing and compliance steps:
- the contact email;
- data handling answers: nightlight stores no personal data itself and sends repo content only to the user's own GitHub and Linear;
- the four acknowledgements.
Then wait for the scan and human review, and answer any holds.
Acceptance:
- The listing is live.
- On a clean machine, adding it from claude.ai makes `nightlight@synced` appear in Claude Code, where `/nightlight:plan-tasks` works and the guard prompts on a denied call.
- A later release pushed to `release` reaches `nightlight@synced` without a portal visit.
- M2's synced-plugin check is done.
Depends on: M5
Open decision: none

## Open questions

These were not answered by the docs read on 2026-12-08 and get settled during M1 or M10:

- Does the directory's validator check `hooks:` in skill frontmatter, or only `hooks/hooks.json`?
- Can a plugin be in the directory and in its own marketplace at once? The GitHub README for `claude-plugins-official` says `marketplace.json` is "being phased out for third-party plugins". If both can't coexist, the directory wins and Goal 1 becomes the fallback for users without a paid plan.
- The Software Directory Policy and review times weren't read. Read the policy before submitting.

## Sources

- https://code.claude.com/docs/en/plugins/publish
- https://code.claude.com/docs/en/plugins/manifest-reference
- https://claude.com/docs/plugins/pre-submission-checklist
- https://claude.com/docs/plugins/submit
- https://claude.com/docs/directory/publish
- https://claude.com/docs/plugins/platform-support
- https://github.com/anthropics/claude-plugins-official
