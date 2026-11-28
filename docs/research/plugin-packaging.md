# Packaging nightlight as a Claude Code plugin

Run 2026-11-28 in a Linux cloud container, Claude Code 2.1.332. Builds on [claude-plugin-distribution.md](claude-plugin-distribution.md) (2026-11-06, Windows), which covered `bin/`, `BASH_SOURCE` and the runner's path assumptions. This doc answers how the overnight runner would work as a plugin, what a plugin gains over `install.sh`, and whether to ship one before launch.

## Summary

Ship the skills, agents and guard hook as a plugin before launch, and keep the runner a cloned-repo script for now. The repo root can be its own marketplace and plugin with nothing moved (verified live), so `install.sh` and its symlinks give way to two `claude plugin` commands, and the plugin's `hooks/hooks.json` closes the subagent gap that frontmatter hooks leave open. The runner gains little from a plugin today: it already passes `--settings` explicitly, its rules can move to `--append-system-prompt-file` (verified), but a plugin gives it no terminal entry point, no state dir it can see, and no safe way to launch from a skill.

## Findings

Tags: **[live]** checked in this run with a throwaway plugin, a small model and small `--max-turns`; **[docs]** from code.claude.com; **[prior]** from the 2026-11-06 doc or the previous session.

### Live prototype

A scratch plugin `nlprobe` (manifest, one skill, one agent, `hooks/hooks.json`, `bin/nlprobe-bin`, `lib/`, a dotfile, a root `CLAUDE.md` and `.claude/settings.json`) was loaded three ways: `--plugin-dir`, a local-directory marketplace installed into a scratch `CLAUDE_CONFIG_DIR`, and a second plugin whose manifest pointed at `.claude/skills/` and `.claude/agents/` with marketplace `source: "./"`. A separate git repo was the cwd. Everything was deleted afterwards, including the plugin data dir and two usage counters the `--plugin-dir` runs left in `~/.claude.json`.

| # | Question | Result |
| --- | --- | --- |
| 1 | `CLAUDE_PLUGIN_ROOT` in a plugin skill's frontmatter hook | **Plugin root**, not the skill dir (unlike the symlink install). `CLAUDE_PLUGIN_DATA` unset there. |
| 2 | In `hooks/hooks.json` hooks | Root and data both set. Data was `~/.claude/plugins/data/nlprobe-inline` under `--plugin-dir` and `.../data/nlprobe-nlprobe-mkt` when installed, so the data dir differs between dev and installed use. |
| 3 | In skill and agent markdown text | `${CLAUDE_PLUGIN_ROOT}` substituted in both, `${CLAUDE_PLUGIN_DATA}` in skill text. |
| 4 | In a `bin/` script | Neither variable set, `CLAUDE_PROJECT_DIR` unset. `BASH_SOURCE` found the plugin root. `bin/` was on the Bash tool's PATH in the main session and in a plugin subagent. |
| 5 | Plugin agent frontmatter `hooks:` | **Ignored.** A hook that only appended to a log never fired. Matches the docs. |
| 6 | `hooks/hooks.json` inside subagents | **Fires** for a plugin subagent, with `agent_type` = `nlprobe:prober` in the hook input. |
| 7 | Can a plugin hook deny? | **Yes.** Denied `echo FORBIDDEN...` despite an allow rule `Bash(echo:*)` from `--settings`, in `acceptEdits` and in `dontAsk`, in the main session and the subagent. |
| 8 | Deny under `bypassPermissions` | **Not tested.** The run was refused by this environment's auto-mode classifier. |
| 9 | Does the runner's env reach plugin hooks? | **Yes.** `NIGHTLIGHT_RUN=1` set on the `claude -p` process was visible in the hook. |
| 10 | Install-time copy | Dotfiles, `lib/`, `.claude/`, `CLAUDE.md` and the exec bit on `bin/` all copied to `cache/<mkt>/<plugin>/<version>/`. But for a **local-directory marketplace** `CLAUDE_PLUGIN_ROOT` pointed at the **source dir**, not the cache copy (the docs say such plugins load in place). A GitHub-sourced install was not tested. |
| 11 | `installed_plugins.json` | `{"version": 2, "plugins": {"<p>@<mkt>": [{"scope", "installPath", "version", ...}]}}`. Undocumented format. |
| 12 | Repo root as both marketplace and plugin | **Works.** `marketplace.json` with `source: "./"`, `plugin.json` with `"skills": "./.claude/skills/"` and `"agents": [...]`: validate passed, install passed, `/rootplug:hello` ran and `rootplug:helper` was listed. |
| 13 | Root `CLAUDE.md` in a plugin | Not loaded. `claude plugin validate` warns: "CLAUDE.md at the plugin root is not loaded as project context". |
| 14 | `--settings` in an untrusted cwd | Its allow and deny rules **apply**. |
| 15 | A cwd's own `.claude/settings.json` in an untrusted cwd | **Deny applies, allow is ignored**: `Ignoring 1 permissions.allow entry from .claude/settings.json: this workspace has not been trusted.` A fresh plugin cache dir is an untrusted cwd. |
| 16 | `--add-dir` target's `.claude/settings.json` allow | Not loaded (a target allow for `ls` did nothing in `dontAsk`). Matches the docs. |
| 17 | `--append-system-prompt-file` in `-p` with `stream-json` | **Works.** The model quoted the file's sentence verbatim. |
| 18 | `CLAUDE.md` of a non-nightlight cwd in `-p` | **Inconclusive here.** It did not load from a scratch dir even after marking it trusted in a scratch config, while nightlight's own checkout did. This cloud container probably restricts it; recheck on a real machine. |

### 1. The runner as a plugin

**How it would start.** Three options, none clean:

- **A skill that launches it in the background.** Rejected. The runner lives for hours, sleeps through usage-limit resets and kills its children on exit. As a background Bash task it dies with the interactive session (closed terminal, sleep, sign-in expiry) [prior]. In `-p`, background work is capped at 10 minutes and plugin monitors don't start at all [docs: headless, plugins-reference].
- **Plugin `bin/`.** `bin/` is on the Bash tool's PATH only; the user's terminal is not documented [docs: plugins-reference]. A terminal or cron entry point needs a shim (e.g. `~/.local/bin/nightlight`) that finds the current version. The version dir changes on every update and old ones are pruned after 14 days [prior], so the shim has to read `installPath` from `~/.claude/plugins/installed_plugins.json` each time, an undocumented format [live].
- **Cloned-repo script (today).** Works, and since #139 `<nightlight>/overnight.sh .` works from inside any repo.

**Where its inputs come from without a checkout as cwd.**

| Input | Today | As a plugin |
| --- | --- | --- |
| Allowlist and denylist | `--settings .claude/settings.json`, already explicit (`overnight.sh` `dispatch()`) | Same flag, absolute path into the plugin root. Applies with no trust needed [live]. Never rely on the cwd's project settings: their allow rules are ignored until the dir is trusted [live]. |
| Workflow rules (`CLAUDE.md`, 140 lines) | Loaded as project memory because cwd is nightlight | Not loadable from a plugin [docs, live]. Move to a rules file passed with `--append-system-prompt-file` [live]. The prompts' "CLAUDE.md of THIS repo" wording and "run it from this repo, nightlight" lines change with it. |
| `.env` (`PROJECT_REPOS_DIR`, `NIGHTLIGHT_MODEL`, `LINEAR_API_KEY`) | `source .env` in the checkout | Can't live in the version dir. `CLAUDE_PLUGIN_DATA` isn't visible to `bin/` [live], and its path differs between `--plugin-dir` and installed use [live]. Use a home config dir, e.g. `${XDG_CONFIG_HOME:-~/.config}/nightlight/.env`, overridable by `NIGHTLIGHT_STATE_DIR`. |
| `logs/`, `stats/`, the per-repo lock | Inside the checkout | Same state dir. The lock must move too, or two versions could run against one repo. |
| `format-stream.jq`, `lib/*`, `docs/stats-schema.json` | Relative to the checkout | Resolved from `BASH_SOURCE` [prior, live]. |

**Does the safety model survive?** Yes, if three things hold:

1. **Permissions still go in through `--settings`.** CLI settings beat project and user settings per key, list keys like `permissions.allow` merge across scopes, and a deny from any source is final [docs: settings, permissions]. Unlisted calls in `-p` are still denied [docs: headless].
2. **The cwd stays a directory nightlight owns, never the target.** With cwd set to the target, its `.claude/settings.json` and `settings.local.json` deny rules and hooks would merge into every session, plus its allow rules once trusted. Its `CLAUDE.md` would load as project memory rather than through `--add-dir`. Today none of that happens. A plugin runner can `cd` to its own root, as today.
3. **The guard covers what `--settings` can't.** `hooks/hooks.json` fires in every subagent, built-in ones included [docs: hooks; live for plugin agents]. Inside runner sessions that is defense in depth, since `--settings` already applies to subagents.

**What changes for `--add-dir` and trust.**

- `--add-dir` loads the target's skills, agents and commands, and from its settings files only `enabledPlugins` and `extraKnownMarketplaces` [docs: permissions]. Its permission rules don't load [docs, live]. That is the same with or without a plugin. Note it means a target repo can switch on plugins the user already has installed in overnight sessions. It isn't new, but it is worth knowing.
- Trust matters for the first time. A new plugin version is a new, untrusted cwd. Today the checkout's own `.claude/settings.json` allow list is silently ignored in an untrusted checkout and survives only because `overnight.sh` passes the same file with `--settings`. A plugin runner must keep doing that.

### 2. Plugin versus clone plus `install.sh`

| Concern | Clone + `install.sh` | Plugin |
| --- | --- | --- |
| Install | Clone, `bash install.sh`, re-run when a skill is added | `claude plugin marketplace add <clone or c0d3ster/nightlight>` then `claude plugin install nightlight@nightlight` |
| Updates | `git pull` | From the clone as a local marketplace: `git pull`, picked up at the next session start, no version bump [docs: plugin-marketplaces]. From GitHub: `claude plugin update`. Auto-update is off by default for third-party marketplaces [docs: discover-plugins]. |
| Versioning | None | `version` in `plugin.json` pins installs until it changes [docs: plugins-reference]. Every release has to bump it, or GitHub installs never see the change. |
| Discovery | README only | `/plugin` marketplace UI and, optionally, Anthropic's directory submission [prior] |
| Windows | Symlinks need Developer Mode, and `install.sh` stops if it gets a copy | Copies, no symlinks [docs: plugin-marketplaces; live on Linux]. Untested on Windows. |
| Names | `/plan-tasks`, `task-scout` | `/nightlight:plan-tasks`, `nightlight:task-scout` [docs: skills, sub-agents; live]. Bare `/plan-tasks` still works unless another skill takes the name [docs: skills]. |
| Permission enforcement | Skill frontmatter hook runs `lib/guard.sh` | Same for skills, plus `hooks/hooks.json` [live]. The allowlist still can't ship [docs: plugins-reference, sub-agents]. |
| Subagent gap | Each agent has its own hook, and built-in agents a skill dispatches (`general-purpose` in multi-repo discover) are uncovered | Plugin agents' frontmatter hooks are **ignored** [docs: sub-agents; live], so `hooks/hooks.json` is the only way, and it covers built-in subagents too [docs: hooks] |
| Hook path lookup | Skills: `$CLAUDE_PLUGIN_ROOT` is the skill dir, `cd ../../..`. Agents: no variable, `readlink` on `~/.claude/agents/<name>.md` | `${CLAUDE_PLUGIN_ROOT}/lib/guard.sh` everywhere [live]. The current `../../..` would climb **above** the plugin root, fail to find the guard, exit 2 and block every Bash, Read and MCP call. It must change in the same commit. |
| Scope of the guard | Only while a nightlight skill or agent is active | `hooks/hooks.json` fires in **every** session with the plugin enabled [docs: hooks]. Unscoped, it would apply nightlight's denylist (`rm -rf`, `git merge*`, `.env` reads, `git -c`) to all of the user's work. The guard must exit 0 unless `agent_type` starts with `nightlight:` or `NIGHTLIGHT_RUN` is set [live: both are visible to the hook]. |
| Managed machines | `strictPluginOnlyCustomization` turns skill hooks off | Plugin skill hooks and plugin hooks survive it; `allowManagedHooksOnly` still blocks them [docs: hooks, skills] |

## Recommendation

**Recommendation, not a decision.** Ship the skills, agents and guard as a plugin before launch, with the repo root as its own marketplace. Keep the runner a cloned-repo script and revisit packaging it after launch.

Why: the plugin fixes real problems now (Windows symlinks, the subagent gap, the fragile hook lookup, `install.sh` re-runs) at low risk, since loading was verified with nothing moved. Packaging the runner fixes nothing a user hits today, and it needs a shim built on an undocumented file plus a state-dir and rules-file refactor.

### Minimal layout (additions only, nothing moves)

```
.claude-plugin/
  plugin.json        name "nightlight", version, description, author,
                     "skills": "./.claude/skills/",
                     "agents": ["./.claude/agents/task-scout.md", "./.claude/agents/task-investigator.md"]
  marketplace.json   name "nightlight", owner, plugins: [{ "name": "nightlight", "source": "./" }]
hooks/
  hooks.json         PreToolUse, matcher "Bash|Read|mcp__.*",
                     command: bash "${CLAUDE_PLUGIN_ROOT}/lib/guard.sh"
lib/guard.sh         + scope check: exit 0 unless agent_type starts with "nightlight:" or NIGHTLIGHT_RUN is set
.claude/skills/*     frontmatter hook path becomes "$CLAUDE_PLUGIN_ROOT/lib/guard.sh"
.claude/agents/*     frontmatter hooks removed (ignored in a plugin); hooks.json covers them
```

No `bin/` yet. No plugin `settings.json`, since it can't carry permissions.

### Migration steps

1. Add `plugin.json` and `marketplace.json`. Verify: `claude plugin validate .` passes with only description and author warnings, and lists the five skills and two agents.
2. Change each skill's hook command to `$CLAUDE_PLUGIN_ROOT/lib/guard.sh`, keeping the not-found exit 2. Verify: a plugin skill denies `git merge` from another repo.
3. Add `hooks/hooks.json` and the guard's scope check. Remove the agents' frontmatter hooks. Verify: (a) a deny inside `nightlight:task-scout`; (b) a deny inside a `general-purpose` agent dispatched by `/nightlight:discover-tasks`; (c) no deny in an unrelated session with the plugin enabled.
4. Have `plan.sh`, `discover.sh`, `prd.sh`, `migrate.sh` and `tidy.sh` pass `--plugin-dir "$NL"` and type `/nightlight:<skill>`. That way they never depend on what the user installed. Set `NIGHTLIGHT_RUN=1` in `overnight.sh`. Verify: what happens when the same plugin is both installed and passed by `--plugin-dir` (see Open Questions).
5. Update skill text and docs to the `nightlight:` names, including the skills' own `task-scout`/`task-investigator` dispatch lines, `/plan-tasks` mentions in prompts, and the README.
6. Replace `install.sh` with the two `claude plugin` commands in the README, and keep `install.sh --unlink` for one release so existing users can remove their links. Verify on Windows Git Bash: install from the local clone, run `/nightlight:plan-tasks` from another repo, and confirm the guard runs.
7. Test a GitHub-sourced install (`claude plugin marketplace add c0d3ster/nightlight`) on a second machine. Verify `CLAUDE_PLUGIN_ROOT` points at the cache copy and `lib/guard.sh` is there with its exec bit.
8. Tag the release and bump `version` with it from then on.

### Later, if the runner is packaged

Resolve `NIGHTLIGHT_HOME` from `BASH_SOURCE`. Move `.env`, `logs/`, `stats/` and the lock to `${XDG_CONFIG_HOME:-~/.config}/nightlight` (`NIGHTLIGHT_STATE_DIR` override). Move the workflow rules into `rules/overnight.md` passed with `--append-system-prompt-file`, and have `CLAUDE.md` point to it so dogfooding still works. Generate the `--settings` file at launch with absolute plugin paths. Ship `bin/nightlight` plus a `/nightlight:setup` skill that writes a terminal shim reading `installed_plugins.json`. Keep the cwd at the plugin root, never the target.

## Open Questions

Need the owner:

- Is the namespace change acceptable at launch (`/nightlight:plan-tasks` in docs, bare `/plan-tasks` working where unambiguous)?
- Should the GitHub marketplace be advertised at launch, which commits to bumping `version` every release, or only "add your clone as a local marketplace", which needs no versioning?
- Is it acceptable that the plugin guard sees every tool call in every session (exiting 0 outside nightlight), or should the plugin be off by default (`defaultEnabled: false`) and enabled per project?

Unverified, to check live:

- Which copy wins when the same plugin is installed and also passed with `--plugin-dir`?
- Does a plugin hook's deny hold under `bypassPermissions` and `auto`? The docs don't say, and the test was refused here.
- Does a GitHub-sourced install copy `lib/`, dotfiles and exec bits intact on Windows, and does `CLAUDE_PLUGIN_ROOT` then point at the cache?
- Does a non-nightlight cwd's `CLAUDE.md` load in `-p` on a normal machine? It didn't in this container (finding 18).
- Can a mid-run plugin update swap the version dir under a running runner? This only matters if the runner is packaged.

Bugs found, not fixed (pre-existing, outside this doc's scope):

- **Allowlist escape via `*/lib/`:** `Bash(bash */lib/stack-notes.sh:*)`, `*/lib/ensure-labels.sh`, `*/lib/github.sh slug` and `*/lib/merge-pr.sh` match any directory named `lib`. A task session can write `<target>/lib/stack-notes.sh` (Edit is allowed in `acceptEdits`) and run it with `bash <target>/lib/stack-notes.sh`, which runs arbitrary code. Anchoring the rules to nightlight's absolute path, or generating them at launch, closes it.
- **Deny false positive:** `Bash(git merge*)` also denies `git merge-base`. It was hit in this run.
- **Silent allowlist loss:** in an untrusted nightlight checkout, the project allow list is ignored with only a stderr warning. `overnight.sh` is safe because it passes `--settings`, but interactive `plan.sh` and the other scripts don't, so a fresh machine gets prompts the README doesn't explain.

## Sources

- Plugins reference (layout, `bin/`, variables, plugin `CLAUDE.md`, monitors, versioning): https://code.claude.com/docs/en/plugins-reference
- Plugins (cache location): https://code.claude.com/docs/en/plugins
- Plugin marketplaces (`marketplace.json`, local marketplaces, validate): https://code.claude.com/docs/en/plugin-marketplaces
- Discover plugins (install, scopes, updates, auto-update defaults, `-p` loading): https://code.claude.com/docs/en/discover-plugins
- Hooks (plugin hooks in subagents, decision precedence, `allowManagedHooksOnly`): https://code.claude.com/docs/en/hooks
- Skills (frontmatter hooks, namespacing, `strictPluginOnlyCustomization`): https://code.claude.com/docs/en/skills
- Subagents ("plugin subagents don't support the hooks, mcpServers, or permissionMode frontmatter fields"): https://code.claude.com/docs/en/sub-agents
- Settings (precedence, `--settings` merging, `extraKnownMarketplaces` and trust): https://code.claude.com/docs/en/settings
- Permissions (rule order, deny is final, what `--add-dir` loads): https://code.claude.com/docs/en/permissions
- Headless (`-p` defaults, background-work cap, bare mode): https://code.claude.com/docs/en/headless
- Not read: the plugins CLI reference, plugin loading, settings reference and auto-mode pages, so `--keep-data`, `--plugin-url`, auto-update env vars and the exact managed-setting keys are unverified here. Parts of the hooks, skills, sub-agents and permissions pages were read as summaries past ~40K characters; the facts above that rely on them are the hook decision precedence and the `strictPluginOnlyCustomization` behavior.
- Live prototype, 2026-11-28, described above (deleted).
- Local code: `overnight.sh` (`dispatch()`, prompt builders), `plan.sh`, `lib/guard.sh`, `.claude/settings.json`, `.claude/skills/*/SKILL.md`, `.claude/agents/*.md`, `install.sh`.
