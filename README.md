![nightlight logo: a glowing green plug-in nightlight](docs/nightlight-logo-320.png)

<h1 align="center">nightlight</h1>

<p align="center"><strong>Leave a light on while you sleep.</strong></p>

<p align="center">Plan by day, build overnight, merge by morning.</p>

<!-- Demo: a 30 to 60 second GIF or video of queueing tasks, the run, and the PRs waiting in the morning goes here. -->

## Install

```bash
claude plugin marketplace add c0d3ster/nightlight
claude plugin install nightlight@nightlight
```

Then run `/nightlight:setup` once in a Claude session to add the `nightlight` terminal command. You need Claude Code, git, jq and the GitHub CLI logged in with `gh auth login`, plus Git Bash on Windows ([full requirements](#requirements)).

## The workflow

| Step | Skill | What happens |
| --- | --- | --- |
| 1. Spec it | `/nightlight:write-prd` | drafts a PRD in `docs/prd/` with you |
| 2. Plan it | `/nightlight:discover-tasks`, `/nightlight:plan-tasks` | turns PRDs and the repo into tasks with acceptance criteria, numbered and grouped into stacks |
| 3. Run it overnight | `/nightlight:overnight` | ranks the ready tasks with you, then runs one fresh session per task while you sleep, each opening its own PR |
| 4. Review and merge | `/nightlight:review-prs` | answers review feedback, fixes and tests each PR, and merges stacks bottom-up once you approve |
| 5. Clean up | `/nightlight:housekeeping` | closes or archives finished tasks and removes finished stacks |

To start, open Claude in any repo and run `/nightlight:nightlight`. It sets the repo up if it's new (including confirming its test command), then walks steps 2 and 3 in one session. Nothing is written until you approve it.

## Why nightlight

- **No `--dangerously-skip-permissions`.** Sessions run in auto mode on top of an explicit allowlist and denylist. See the [safety model](#safety-model).
- **You merge, not the agent.** Sessions can't merge their own work or edit their permissions. Every task PR waits for you.
- **Stacked PRs for dependent work.** Tasks that build on each other chain as a stack and pass context forward through stack notes. Independent tasks branch from `main`.
- **Bounded cost.** Every task gets a fresh session with no shared memory, so a task costs only its own work.
- **Runs on Windows, macOS and Linux.** It uses the Bash that macOS ships, so there's nothing extra to install, and CI runs the suite on macOS and Linux. On Windows it runs in Git Bash.
- **Planning and review work in Claude Code on the web.** Every GitHub call is REST through `gh api`, so the planning and review skills can run in cloud sessions, which block GraphQL, once the plugin is available there (a plugin installed only in your user settings may not carry over). Cloud sessions have no `--add-dir`, so name the target repo or pick it when asked. Overnight runs need your own machine for now.
- **Your tracker, no infrastructure.** Tasks come from a `TASKS.md`, GitHub issues or Linear. It's plain bash with no server, daemon or telemetry ([what it runs and sends](#what-nightlight-runs-and-sends)).

---

The rest of this README is reference: [How it works](#how-it-works) · [Setup](#setup) · [Commands](#commands) · [Running overnight](#running-overnight) · [Skills](#skills) · [Task sources](#task-sources) · [Safety model](#safety-model)

## How it works

- `overnight.sh` runs one fresh `claude -p` session per open task, plus one for housekeeping at the end. Tasks share no memory, so a task's cost is bounded by its own work.
- Sessions launch from this repo, so its `.claude/settings.json` (permissions) applies to every target repo. The workflow rules are in `rules/overnight.md`, which `overnight.sh` passes to every session it starts as a system prompt addition. Other commands (plan, discover, migrate, tidy, prd) don't get it, so the skills carry the rules they depend on. The target's own `CLAUDE.md` supplies its conventions, and is never edited.
- Each task gets its own `overnight/<date>/*` branch and PR. Tasks in the same `[stack: <name>]` chain onto each other and pass context forward through stack notes. A later task sees only the latest entry.
- Each task ends with a `TASK_RESULT` line. Housekeeping checks those against the real branch and PR state, then updates the task list.

## Requirements

- Bash 3.2 or newer. The one macOS ships works, from Terminal, iTerm or any other terminal; on Windows, use Git Bash.
- [Claude Code](https://docs.claude.com/en/docs/claude-code), logged in.
- Git, [jq](https://jqlang.org/download), and the GitHub CLI authenticated with `gh auth login`. Every GitHub call is REST through `gh api`, so it also works in Claude Code cloud sessions, which block GraphQL.
- Optional: [pnpm](https://pnpm.io), used only as a script alias runner.
- A target repo with tests. nightlight saves its test command as `testCommand` in `docs/nightlight-meta.json` when it sets the repo up, after you confirm it. With none saved, overnight detects it from the repo's files (`package.json`'s `test` script with the lockfile's package manager, a Makefile `test` target, `cargo test`, `go test ./...`, pytest, rspec or `test/run.sh`), and a command named in the repo's `CLAUDE.md` wins over a detected one.

## Setup

### Install the plugin

This gives you the [skills](#skills) in any repo and the `nightlight` terminal command, with no clone. Pick step 1 or 2, then do step 3.

1. **From Anthropic's plugin directory:** look for nightlight at [claude.ai/directory](https://claude.ai/directory). If it's listed, add it there, and it shows up in Claude Code as `nightlight@synced` at your next session start.
2. **From this repo's marketplace,** if it isn't listed or you'd rather install from GitHub:

   ```bash
   claude plugin marketplace add c0d3ster/nightlight
   claude plugin install nightlight@nightlight
   ```

   Update with `claude plugin update nightlight@nightlight`. Marketplaces like this one don't auto-update by default.

Neither one creates symlinks, so Windows doesn't need Developer Mode.

3. **For overnight runs,** run `/nightlight:setup` once in a Claude session. It writes `~/.local/bin/nightlight`, so `nightlight overnight <repo>` works in any terminal, and tells you if `~/.local/bin` isn't on your `PATH`. The command looks up the plugin's current folder each time, so plugin updates don't need it again.

**Used `install.sh` before?** Run `bash install.sh --unlink` in the clone you linked from. Those links count as your personal skills, so they take the bare names ahead of the plugin. It removes only links into that clone, and the script goes away in the release after v1.0.0.

### Or run from a clone

A clone lets you change the rules and permissions. Its scripts do the same as the `nightlight` command.

1. Clone this repo somewhere permanent.
2. Run `./nightlight.sh` (or any other script but `stats.sh`) from a terminal. The first run checks for the required tools and `gh` login. Nothing else is required. For optional settings, copy `.env.example` to the [state dir](#state-dir) as `.env`.
3. Adjust `rules/overnight.md` and `.claude/settings.json` if the defaults don't fit.

Scripts pull the latest nightlight before they start, but only in a clone.

Target repos aren't added through Claude Code's `additionalDirectories` setting, which would be a permanent grant. The scripts pass `--add-dir` per run instead.

### State dir

Every script keeps its state in `~/.config/nightlight` (`$XDG_CONFIG_HOME/nightlight` if that's set), or in `NIGHTLIGHT_STATE_DIR` if you set it in your shell. Nothing is written to nightlight's own folder.

- `.env` is optional. It holds `PROJECT_REPOS_DIR`, `NIGHTLIGHT_MODEL` and `LINEAR_API_KEY`, all optional. The scripts read it before `claude` starts. Deny rules only stop the agent from reading env files.
- `logs/` holds run logs, the per-repo lock and the Linear status ledger.
- `stats/` holds cost and time totals.

**Have a clone with its own `.env`, `logs/` or `stats/`?** The next script prints the `mv` command for them. Until you move `.env`, every script but `stats.sh` stops there.

### Contributing

To try skill or agent changes from any repo, load your clone for one session:

```bash
claude --plugin-dir <nightlight>
```

The interactive scripts (`plan.sh`, `discover.sh` and so on) already do this, and turn off an installed copy for that session.

### Releasing

`version` in `.claude-plugin/plugin.json` is semver. Installed copies update only when it changes, so a fix reaches users only through a release.

[release-please](https://github.com/googleapis/release-please) does the versioning from the Angular commit messages (`.github/workflows/release.yml`):

1. Each merge to `main` updates one open release PR. It sets the next version (`fix:` or `perf:` → patch, `feat:` → minor, `BREAKING CHANGE` → major) in `plugin.json` and adds the commits to `CHANGELOG.md`. `docs:`, `chore:`, `test:` and `refactor:` commits don't start one.
2. Merging the release PR tags `v<version>` and fast-forwards `release` to it. This repo's marketplace reads `main`; Anthropic's directory tracks `release`. `release` only ever moves forward: never force it.

Needs "Allow GitHub Actions to create and approve pull requests" on in the repo's Actions settings. A PR opened by Actions doesn't start CI, which is fine for one that only changes the version and changelog.

## Commands

`nightlight` is the command [`/nightlight:setup`](#install-the-plugin) adds. In a clone, run the script instead, or its `pnpm` alias. All three take the same args.

| Command | In a clone | What it does |
| --- | --- | --- |
| `nightlight discover [repo] [--deep]` | `./discover.sh`, `pnpm discover` | turn the repo's memory and PRDs into task candidates (with `--deep`, also its README, code and other docs) |
| `nightlight prd <repo> [topic]` | `./prd.sh`, `pnpm prd` | draft a PRD in `docs/prd/` with you, then open and merge a PR |
| `nightlight plan [repo]` | `./plan.sh`, `pnpm plan` | break tasks down, number them, assign stacks |
| `nightlight overnight [repo] [flags]` | `./overnight.sh`, `pnpm overnight` | the unattended run |
| `nightlight nightlight [repo...] [step]` | `./nightlight.sh`, `pnpm nightlight` | the whole flow in one session: `/nightlight:nightlight` (below) |
| `nightlight migrate <repo> --to github\|linear` | `./migrate.sh`, `pnpm migrate` | move `TASKS.md` into issues, or adopt existing issues |
| `nightlight tidy <repo> [--labels\|--no-labels] [--unlabeled-only]` | `./tidy.sh`, `pnpm tidy` | review every open GitHub issue: close shipped or stale ones, note partial work, narrow or fold; `--labels` labels and relabels |
| `nightlight stats [repo]` | `./stats.sh`, `pnpm stats` | cost, time and task totals |
| | `bash test/run.sh`, `pnpm test` | the test suite (bash, a `gh` stub, no network; CI runs it on every PR) |

- **Repo argument:** a path, including `.`, is read from where you run the command, so `nightlight overnight .` (or `<nightlight>/overnight.sh .`) works from inside any repo. A bare name resolves against `PROJECT_REPOS_DIR` when it's set, else the folder you're in.
- **No repo:** `discover`, `plan`, `overnight` and `nightlight` cover every git repo at or under the folder you run them from that has work to do: run inside a repo for just that one, or from `~/Documents` for every repo below it. The search doesn't look inside a repo's own subfolders, skips hidden folders, `node_modules` and symlinks, and goes 4 levels deep (`NIGHTLIGHT_SCAN_DEPTH` changes that). From nightlight's own folder or your home folder, which don't say which repos you mean, they use `PROJECT_REPOS_DIR` instead, and stop with what to do when it isn't set.
- **Latest rules:** `prd`, `discover`, `plan`, `overnight`, `nightlight`, `migrate` and `tidy` pull nightlight first.
- **Interactive scripts:** `prd`, `discover`, `plan`, `nightlight`, `migrate` and `tidy` open a normal session with the skill already typed in, and write nothing until you approve.

```bash
nightlight prd some-repo lead map # optional: draft a PRD in docs/prd/
nightlight discover some-repo     # optional: collect task candidates
nightlight plan some-repo         # break down anything new or vague
nightlight overnight some-repo    # the unattended run
```

## Running overnight

`nightlight overnight` runs for hours and launches its own sessions, so start it from a terminal (`nightlight overnight some-repo`, or `nightlight overnight .` from inside the repo). In a clone, use `./overnight.sh` in its place. Run it in `tmux` or a window you leave open, with sleep disabled.

From a Claude session, `/nightlight:overnight` and `/nightlight:nightlight` start the run for you with `lib/detach.sh`. On Linux and macOS it's detached, so you can close the session; they report the log path, the command that stops the run, and a refusal if the repo already has one. On Windows they open a terminal window with the live output, or print the command to run if no window can open.

Run one repo at a time per machine, since they share a usage pool: `nightlight overnight repo-a && nightlight overnight repo-b`. With no repo, it runs every eligible repo in turn.

```bash
nightlight overnight some-repo --stop-after 27     # through task #27
nightlight overnight some-repo --limit 3           # dispatch 3 tasks
nightlight overnight some-repo --stack auth        # only [stack: auth]
nightlight overnight some-repo --only 31,27,40     # just these, in this order
nightlight overnight --dry-run                     # print what would dispatch, change nothing
nightlight overnight some-repo --extra-instructions "check the migration is reversible"
nightlight overnight some-repo --force             # kill leftover sessions, take a stale lock
```

- `--stop-after N` takes a task number, not a count. Tasks still run in order, so it marks where to stop.
- `--limit N` counts dispatched tasks, however each one ends.
- `--only` refuses to run a stacked task ahead of an open earlier task in its stack, since it would build without that work.
- `--dry-run` applies every filter and existing-PR skip, then prints `<repo> <id> <stack> <title>` per task. No lock, checkout or dispatch.
- **One repo only:** `--stop-after`, `--stack`, `--only`, `--extra-instructions` and `--override-prompt` need a single repo. `--limit`, `--dry-run` and `--force` apply per repo.
- `--override-prompt "<text>"` runs one bare session with no task loop or housekeeping.
- **Stopping:** Ctrl+C stops the run and kills its sessions. Closing the window on Windows doesn't, and the next run refuses to start until you pass `--force`. For a detached run, use the `kill -TERM -- -<pid>` command it printed, which also releases the lock.
- **Usage limits:** if the five-hour usage window runs out, the run sleeps until it resets and retries, up to 3 times per task. A weekly limit counts as a failure.
- **Failures:** two failed dispatches in a row stop that repo's tasks. Housekeeping still runs for what finished, and a failed housekeeping session is retried once.
- **Missed housekeeping:** if a run is interrupted before housekeeping, the next run catches up. In every task source, tasks whose PR already merged are skipped and housekeeping archives or closes them.
- **Stacks:** tasks don't wait for review. Each task builds on the previous task's branch, even when that one needs a human step.

Live output shows one `=== session started ===` / `=== session done ===` pair per task. A `gh api -X POST .../pulls` line means a PR was opened. Logs go to `logs/<repo>/<date>/` in the [state dir](#state-dir), named like the branches: `r<R>-<PP>-<t|i><NN>-<slug>.{jsonl,log,stderr.log}`, with `i` for issue tasks. Housekeeping gets its own set, and `r<R>-run.log` holds the whole run.

## Skills

Type a skill's slash command, or ask for it in plain words ("plan the tasks in my-app"). Claude starts a skill only when you ask to run it now, not when you mention it or say to wait, and every skill that writes still asks for your approval first.

| Skill                                | Script          | What it does                                                                                                                                     |
| ------------------------------------ | --------------- | ------------------------------------------------------------------------------------------------------------------------------------------------ |
| `/nightlight:nightlight [repo...] [step]`       | `nightlight.sh` | runs the whole flow, below                                                                                                                       |
| `/nightlight:write-prd [repo] <topic>`          | `prd.sh`        | drafts a PRD in `docs/prd/` with you, then opens and merges a PR for it                                                                          |
| `/nightlight:discover-tasks [--deep]`           | `discover.sh`   | proposes task candidates                                                                                                                         |
| `/nightlight:plan-tasks`                        | `plan.sh`       | breaks tasks down, assigns `#<n>` numbers, stacks (it leans toward stacking, since a wrong `solo` risks conflicting PRs) and acceptance criteria |
| `/nightlight:migrate-tasks --to github\|linear` | `migrate.sh`    | moves `TASKS.md` into issues, or adopts existing ones                                                                                            |
| `/nightlight:tidy-issues [--labels] [--unlabeled-only]` | `tidy.sh` | reviews all open GitHub issues (only unlabeled ones with `--unlabeled-only`, as `/nightlight:migrate-tasks` runs it) |
| `/nightlight:overnight [repo...] [stack] [top <n>]` |             | ranks the ready tasks across repos (or takes one repo's stack in order), gets your approval on the order, and starts the run detached, or in its own window on Windows (the last step of `/nightlight:nightlight`) |
| `/nightlight:setup`                             |                 | adds the `nightlight` command to your terminal, once per machine                                                                                 |
| `/nightlight:review-prs [overnight\|<pr>...]`   |                 | answers review feedback, reviews each PR's own commits, fixes, tests, and merges stacks bottom-up                                                |
| `/nightlight:housekeeping [repo]` | | closes or archives every task whose PR merged, moves Linear issues with an open PR to In Review, and cleans up finished stacks |

The bare names still work too (`/plan-tasks` for `/nightlight:plan-tasks`), unless another skill or command already uses that name.

Every skill investigates first and asks before writing, except `/nightlight:review-prs` and `/nightlight:housekeeping` (below), and `/nightlight:setup`, which only writes `~/.local/bin/nightlight` and never replaces a file it didn't write.

**`/nightlight:nightlight`** is the one to start with. It migrates repos that have never used nightlight (no `docs/nightlight-meta.json`), shows each repo's ready and unplanned counts, then asks where to start:

- **discover:** runs `/nightlight:discover-tasks`, then `/nightlight:plan-tasks`, then asks the same question.
- **plan:** runs `/nightlight:plan-tasks`, then asks whether to execute the work it just planned, the highest-priority work overall, or stop.
- **execute:** goes straight to ranking.

To execute, it runs `/nightlight:overnight`, which reads each repo's dispatch queue with `overnight.sh --dry-run` and orders tasks across repos by priority labels, what unblocks other work, active PRDs, and size, keeping each stack in order. You approve or edit the order, it checks the order with `--dry-run`, then it starts `nightlight overnight <repo> --only <ids>` per repo, one repo after another ([detached, or in a window on Windows](#running-overnight)), and prints the same command in case you'd rather run it yourself. Name repos to narrow the run, or a step (`discover`, `plan`, `execute`, or `overnight`) to start there: `/nightlight:nightlight web plan`. It writes no code itself, and every approval in the skills it chains still applies.

- **Local mode:** the only writes are the task list and `docs/nightlight-meta.json`, through a small PR the skill merges once you've approved its content.
- **GitHub and Linear mode:** the writes are issues and labels.
- **`/nightlight:write-prd`:** writes only the PRD, through a PR it merges once you've approved the draft.
- **`/nightlight:review-prs`:** restacks stale PRs (with `--force-with-lease`), pushes fixes to the PR branches, and replies to the review threads it handled without asking, then asks once before merging (pass `merge` to approve up front, `review-only` to write nothing). In GitHub and Linear mode it finishes with the `/nightlight:housekeeping` steps.
- **`/nightlight:housekeeping`:** catches the task list up with merged PRs without asking, since a merged PR is the approval. The overnight runner's last session and `/nightlight:review-prs` follow the same steps, so run it yourself only after merging by hand. In local mode it opens a housekeeping PR, so `/nightlight:review-prs` leaves that to you.

**Reviewing PRs:** `/nightlight:review-prs` covers every open PR by default, or `overnight [<date>]` for one run's. The skill is the orchestrator and owns the stack. It first restacks stale PRs (ones whose parent was rebase-merged but which were never rebased), so every PR's diff against its base is only its own work. Then it answers CodeRabbit and human review feedback, so the review doesn't repeat it. Next it runs the built-in `/code-review` on each PR, drops duplicates and checks the task's acceptance criteria itself. A `nightlight:pr-fixer` fixes what's real, one PR at a time. Merging goes bottom-up through `lib/pr-review.sh merge`, which retargets and restacks the PRs above each one. Feedback from authors without write access, other than known review bots (`NIGHTLIGHT_REVIEW_BOTS`), is ignored.

**Where tasks come from:** write a PRD with `/nightlight:write-prd`, merge it, then run `/nightlight:discover-tasks`.

- **Default:** discover reads the known work: the repo's Claude memory and every PRD in `docs/prd/` not marked `done`. Each PRD unit becomes a candidate with its stack, dependencies and open decision. `/nightlight:plan-tasks` keeps a `PRD: docs/prd/<file> <unit>` reference on every task, which is how a later discover knows the unit is tracked.
- **`--deep`:** also checks README claims against the code, TODOs and skipped tests, other plan and spec docs with how much is implemented, and whether PRD units are already built. Research docs are always opt-in; you pick them from a list.
- **Two repos:** one PRD per repo, each listing only its own units and linking the other. A unit that waits on the other repo stays in Discovered until that work lands.

The skills use three subagents, `nightlight:task-scout`, `nightlight:task-investigator` and `nightlight:pr-fixer`, which live in `.claude/agents/`.

**Target repo**, in this order:

1. the `--add-dir` repo, which is what the scripts pass
2. a repo named in the args (`/nightlight:plan-tasks my-repo`, as a sibling checkout's name or a path)
3. the repo you're in, if it isn't nightlight
4. otherwise the skill lists the checkouts beside nightlight and asks

In a Claude Code cloud session there's no `--add-dir`, so name the target or pick it when asked.

**From inside any repo:** [install the plugin](#install-the-plugin).

**Permissions outside nightlight:** skills can't ship permission rules, so each skill registers `lib/guard.sh` as a pre-tool-use hook. It only starts for `git`, `gh` and `rm` commands, `.env` reads and the few MCP tools on the deny list, so nothing else waits for it. Once a skill has run, any call in that session that matches the deny rules in `.claude/settings.json` prompts you first, even if an allow rule or auto mode would have let it through. It asks rather than refuses, so you can still merge or push in the same session after `/nightlight:discover-tasks`. Overnight runs don't rely on it: they apply the deny rules outright.

- **Needs the plugin:** the hook only finds the guard when nightlight is loaded as a plugin (`claude --plugin-dir <nightlight>`). Skills linked by `install.sh` run without it, so nothing prompts beyond your own permission rules.
- **Allowlist:** it doesn't carry over, because a hook can't pre-approve a call. Calls it would have allowed go to auto mode's classifier, or prompt you in other modes.
- **Subagents:** not covered. A skill's hook doesn't reach the agents it dispatches. `nightlight:pr-fixer` commits and pushes to PR branches, under your session's permission mode; the other agents only read.
- **Managed machines:** a managed `strictPluginOnlyCustomization` setting turns skill hooks off.

## Task sources

### Local `TASKS.md` (default)

```markdown
## Agent-Ready

- [ ] #48 [stack: auth] Add rate limiting to login endpoint
      Acceptance: 5 failed attempts locks for 15 min, test covers it

## Verify (may already be done)

- [ ] #49 Confirm CSRF protection is enabled on all POST routes

## Research

- [ ] #50 Compare Postgres full-text search vs. a dedicated search service
      Output: docs/research/search-options.md

## Decisions (human only)

- [ ] #51 Pick a payment provider

## Discovered

<!-- raw candidates; /nightlight:plan-tasks triages them -->
```

- **Sections:**
  - **Agent-Ready** tasks are implemented in order.
  - **Verify** tasks are confirmed, or implemented if missing.
  - **Research** tasks produce a markdown doc, never code.
  - **Decisions** are never attempted.
- `#<n>` is a permanent number assigned by `/nightlight:plan-tasks` from `nextTaskNumber` in `docs/nightlight-meta.json`. It's never reused.
- `[stack: <name>]`**:** tasks with the same stack run in sequence, each branching from the previous one. A task with no tag inherits the previous task's stack. `solo` tasks branch from `main` independently.
- **Glyphs:** `[!]` means blocked and `[/]` means it needs a human. Only housekeeping sets them.

### GitHub issues (opt-in)

In the target repo's `docs/nightlight-meta.json`:

```json
{ "taskSource": "github", "github": { "repo": "owner/name" } }
```

- **Tasks:** an open issue with a section label is a task, and its issue number is the task id. `github.repo` defaults to the repo's `origin`.
- **Labels:** `nl:agent-ready`, `nl:verify`, `nl:research`, `nl:blocked`, `nl:needs-human`, `nl:stack:<name>`, plus `nl:decision` and `nl:discovered`, which are never dispatched. The runner and skills create missing labels through `lib/ensure-labels.sh`.
- **Overriding names:** under `labels`, using the keys `agentReady`, `verify`, `research`, `blocked`, `needsHuman`, `decision`, `discovered`, `stackPrefix`, `priorityHigh` and `priorityLow`.
- **Order:** by issue number. The optional `nl:priority:high` and `nl:priority:low` labels move whole groups up or down; a stack ranks by its best member and is never split.
- **Non-solo stacks** are also GitHub milestones.
- **Stack notes** are comments on a `stack-notes: <stack>` issue.
- **Housekeeping** closes an issue once its PR merges, and sets the blocked and needs-human labels with a comment.

**Public repos:** issue text is untrusted input to an agent with write tools. The section label is the gate, since applying one needs triage access. Only comments from owners, members and collaborators reach the task, so keep triage access to people you trust.

### Linear (opt-in)

```json
{
  "taskSource": "linear",
  "linear": {
    "teamId": "ENG",
    "statuses": {
      "queued": "Todo",
      "started": "In Progress",
      "review": "In Review",
      "done": "Done"
    }
  }
}
```

- **Tasks:** open issues on that team with a section label. Their ids look like `ENG-142`, so `--stop-after` doesn't work; `--limit` and `--stack` do.
- **One team per repo:** don't share a team. Labels and the team are the only scope, so repos sharing a team would run each other's tasks.
- `statuses` is optional. Each phase takes a status name, or `null` to leave the issue alone; `queued` defaults to `null`, and the others default to the values shown.
- **Who moves status:** the runner sets `queued` and `started`, and housekeeping sets `review` and `done`. Housekeeping also restores any issue a run left behind to its original status, recorded in the [state dir](#state-dir)'s `logs/<repo>/status-ledger.json`.
- **Milestones and notes:** non-solo stacks are milestones inside a Linear project, and stack notes are a `stack-notes: <stack>` document.
- **Why two channels:** the bash runner can't call MCP, so it reads through Linear's GraphQL API with `LINEAR_API_KEY`. Writes go through the Linear MCP server, so the key never reaches the model and each operation can be allowed or denied separately.
- **What a session can edit:** the issue and comment write tools both create and edit, so allowing them lets a session change any issue in the workspace. The prompts read before writing, and every Linear delete tool is denied.
- **Tool names:** Linear's MCP server now names its tools in PascalCase (`CreateIssue`, `UpdateIssue`, `PostComment`). nightlight's prompts and allowlist still use the older snake_case names (`save_issue`, `save_comment`), so on the current server the write tools aren't on the allowlist: an interactive session asks before each write, and in an overnight run auto mode decides. Both spellings of the delete tools are denied. Moving to the new names is planned for the next feature release.
- **Login persistence:** 7 headless launches in a row reused the MCP login. Token refresh over several days and parallel launches are unverified.

Setup:

1. `gh auth login`, still needed for PRs.
2. **Create a Linear API key.** In Linear, go to Settings > Account > Security & Access ([direct link](https://linear.app/settings/account/security)), and under Personal API keys create one with read and write access. You can limit it to the repo's team.
3. **Save the key.** Add `LINEAR_API_KEY=lin_api_...` to the [state dir](#state-dir)'s `.env` to use it for every repo, or to a gitignored `.env.local` in the repo for that repo only. The repo's env files are checked first, gitignored ones before the rest, in the order `.env.local`, `.env.*.local`, `.env.*`, `.env`. Templates are skipped, and a warning prints if the file is in a git repo but not gitignored. `bash lib/linear-key.sh <repo>` checks it's found without printing it, and `/nightlight:migrate-tasks --to linear` runs that check first.
4. `claude mcp add --scope user --transport http linear https://mcp.linear.app/mcp`, then sign in with `/mcp`.

### Migrating

`pnpm migrate <repo> --to github` (or `linear`) moves open `TASKS.md` items into issues and archives the checked-off ones. Decisions become `nl:decision` issues and Discovered items `nl:discovered`. It then flips `taskSource` in a small PR.

- **Approval:** it dedupes against existing issues and merged PRs, and asks before each create.
- **Re-runs:** safe, since created issues carry a `Migrated from TASKS.md` marker.
- **Adopting issues** in a repo with no `TASKS.md` (GitHub only): `pnpm tidy <repo> --labels` labels them one at a time with your approval, then `pnpm migrate <repo> --to github` flips `taskSource`.

## Model

Overnight sessions default to `sonnet`. Set `NIGHTLIGHT_MODEL` in the [state dir](#state-dir)'s `.env` for every repo, or `"model"` in a repo's `docs/nightlight-meta.json` for one; the repo setting wins. Use an alias (`opus`, `sonnet`, `haiku`) to follow new releases, or a full model id to pin one version. The interactive skills use your session's model, and the two subagents use the `model:` in `.claude/agents/`.

## What you get in the morning

- One PR per task, targeting `main` or the previous branch in its stack.
- Unfinished work marked `NEEDS HUMAN: <steps>` or `blocked: <reason>`, in the task list and the PR description.
- **Local mode:** one `chore: session housekeeping <date>` PR. It's the only PR that touches the task list, the archive in `docs/tasks-archive/` and `docs/nightlight-meta.json`, so task PRs never conflict with it.
- **GitHub and Linear mode:** tracker updates and deleted merged stack branches, with no PR on a normal run.

Merge stacks bottom-up. Merge solo and housekeeping PRs in any order.

`pnpm stats` reads `stats/<repo>.json` in the [state dir](#state-dir), which every session's cost, time and tokens are added to. Remote modes also read task counts from labels. One line per run goes to `stats/<repo>-history.jsonl`. `total_cache_read_tokens` should grow roughly in line with the work done; see `docs/stats-schema.json`.

## Safety model

- **No** `--dangerously-skip-permissions`**.** Overnight sessions run in auto mode on top of an explicit allowlist and denylist in `.claude/settings.json`.
- **Three gates, in order:** the denylist blocks first, in every mode. The allowlist then approves known-safe calls without a model in the loop. Anything else goes to auto mode's classifier, which blocks destructive or irreversible actions instead of letting the run fail on a harmless command shape.
- **Classifier rules:** the `autoMode` block in `.claude/settings.json` names the trusted source control, hard-blocks pushes to `main` and edits to permission files, and soft-blocks pushes outside nightlight's branch prefixes. Claude Code ignores `autoMode` in a project settings file, so it only applies because the scripts pass the file with `--settings`. `claude --settings "$(bash -c 'source lib/settings.sh && nl_settings')" auto-mode config` shows the effective rules.
- **The allowlist** covers tests, lint, build, safe git, and `gh api` on the issues, pulls, labels, milestones and search endpoints.
- **Launch-time rules:** every script passes the settings with `--settings`, built by `lib/settings.sh`. It adds nightlight's own `lib/` scripts by absolute path, so a `lib/` dir written in the target can't borrow their allow rules. It also denies edits to the nightlight checkout unless it's the target. Passing them this way also keeps the allowlist when the checkout isn't a trusted workspace, where Claude Code ignores a project file's allow rules. They also turn off an installed nightlight plugin for that session, because the interactive scripts load this checkout's copy with `--plugin-dir`.
- **The denylist** blocks:
  - pushes naming `main` or `master` in any form, force pushes, and `--mirror` or `--all` pushes
  - `git merge`, and `--no-verify` or `-n` on commit
  - `git -c` and option injection through `git -C`
  - `rm -rf` and `.env` reads
  - edits to the nightlight checkout, unless it's the target
  - `gh api` DELETE, merge, `contents` and `git` endpoints
  - Linear's delete tools
- **No self-merges:** sessions can't merge their own work or edit the permissions.
- **Blocked tasks:** a task that needs judgment or credentials it lacks stops and is marked for you.

The denylist matches command text, so it's a guardrail, not a sandbox. It misses combined short flags like `git commit -anm`; in auto mode those fall to the classifier rather than a hard refusal. It also refuses a commit message that contains `-c` or `-n`. Turn on branch protection for `main` on every target repo: that's what actually enforces it.

**One exception:** `/nightlight:discover-tasks`, `/nightlight:plan-tasks` and `/nightlight:write-prd`, and `/nightlight:migrate-tasks` after a separate yes, merge their own task-list or PRD PR once you've approved its content. They do it through `lib/merge-pr.sh`: a rebase merge over REST, then a best-effort branch delete.

- The script only merges `chore/tasks-discover-*`, `chore/tasks-plan-*`, `chore/tasks-migrate-*` and `docs/prd-*` branches, and the allowlist only permits it for those.
- Raw `gh api` merges and `git merge` stay denied.
- `/nightlight:review-prs` merges through `lib/pr-review.sh merge`, after you approve the merge plan. No allow rule covers it, so it prompts unless your mode allows it.
- Overnight task and housekeeping PRs always wait for you.

## What nightlight runs and sends

nightlight has no server and no telemetry. It runs on your machine, with your own `claude`, `gh`, git and Linear logins.

**What it runs**

- **Claude sessions:** an overnight run starts one `claude -p` session per task, plus one for housekeeping. The interactive commands open a normal `claude` session. Like any Claude Code session, they send what they read to your model provider.
- **Permission settings:** every session nightlight starts gets its settings through `--settings`: the allow and deny lists from `.claude/settings.json`, and an `enabledPlugins` override that turns off the installed nightlight plugin. They apply to that session only. Your own Claude settings files are never changed.
- **The guard:** each skill registers `lib/guard.sh` as a hook, which checks later calls in that session against the deny list, on your machine. It only adds prompts and never allows anything. If it can't read its rules, it blocks the call.

**What it sends**

- **GitHub:** REST calls to `api.github.com` through `gh api`, for PRs, issues, labels, milestones and comments. Git fetches from the target repo's `origin`, pushes task, task-list and PRD branches to it, plus fixes to the PR branches you review with `/nightlight:review-prs`, and deletes merged branches and interrupted overnight ones there. A clone also pulls nightlight's own updates.
- **Linear, only in Linear mode:** the scripts call `api.linear.app` through `curl` with `LINEAR_API_KEY`, which they read from the target repo's env files or the [state dir](#state-dir)'s `.env`, to list tasks and set issue status. Sessions write issues, comments and stack notes through the Linear MCP server you connected.
- **What a task needs:** sessions run the target repo's own commands, so package installs and tests reach whatever they reach. The allowlist also covers a browser (Playwright MCP) and reading and editing Claude docs, if you have those connected.

**What it writes on your machine**

- **The target repo:** your checkout, on the branches above.
- **The [state dir](#state-dir):** `.env`, cost and time totals, the per-repo lock, the Linear status ledger, and run logs. The logs hold full session transcripts, including file contents the sessions read. They stay on your machine.
- `~/.local/bin/nightlight`**:** written by `/nightlight:setup`, only when you run it.

## Prior art

- [night-shift](https://github.com/ppuliu/night-shift): Claude and Codex review each other's work. Uses `--dangerously-skip-permissions`.
- [ClaudeNightsWatch](https://github.com/aniketkarne/ClaudeNightsWatch): a daemon that fires a task file just before your usage window resets.
- [continuous-claude](https://github.com/AnandChowdhary/continuous-claude): a loop of PR, wait for checks, merge, repeat.
- [Boucle](https://github.com/Bande-a-Bonnot/Boucle-framework): cron-scheduled, with memory across runs.

The difference here: permissions are never bypassed, and code always waits for a human merge.
