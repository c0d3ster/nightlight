---
name: tidy-issues
description: Reviews all of a repo's open GitHub issues (unlabeled, queued nl:* tasks, decisions, discovered, research) against its code, merged PRs and in-flight branches, then closes the ones that shipped (including work done outside nightlight) or went stale, records partial progress, narrows or folds issues whose scope moved, and (only when labels are on) labels or relabels them into nl:* sections. Works whatever the repo's task source. Every comment, close, edit, and label needs per-item approval. Run it only when the user asks to run it now, by name or in plain words, never when they only mention it, ask about it, or say to wait.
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

## Target repo

`<nl>` below is the nightlight checkout holding this skill, as an absolute path: the skill's base directory with symlinks followed (it may be loaded through a link in `~/.claude/skills`), three levels up: `cd -P <skill base directory> && cd ../../.. && pwd`. The target repo is, in order: the --add-dir repo if one is attached; else the repo the args name (a sibling checkout's name, or a path); else the current working directory's repo (`git rev-parse --show-toplevel`) when it is a git checkout other than `<nl>`; else list the git checkouts in the current folder, or beside `<nl>` when that is a clone (it has a `.git`; an installed copy sits in the plugin cache), and ask me to pick. Resolve it to an absolute path. Run scripts from `<nl>` by absolute path, never relative to the cwd. GitHub calls are REST: copy the `gh api` commands below as written, and never use `gh issue`, `gh pr`, `gh label` or `gh repo`, which need GraphQL and fail in cloud sessions. `<owner/repo>` is `github.repo` from the repo's `docs/nightlight-meta.json` for issues when set, else `bash <nl>/lib/github.sh slug <repo-path>` (PRs always use the latter).

Args are `--labels` or `--no-labels`, optionally `--unlabeled-only` (review only issues with no `nl:*` label; `/nightlight:migrate-tasks` uses it, since its own run is what queues issues; without it every open issue is in scope), plus the target repo when none is attached (none given: read `taskSource` from the repo's `docs/nightlight-meta.json`, and use `--labels` when it is `github`, else `--no-labels`; say which one in the first step's announcement). Nothing is commented on, closed, edited, or relabeled without my explicit per-item approval. Never delete an issue. This session writes nothing to the repo's files and opens no PR. Announce each step in one line before starting it.

`--labels` is only for repos on the GitHub task source (or being migrated to it). For a repo already on issues but not yet opted in, `pnpm tidy <repo> --labels` is the labeling step, then `pnpm migrate <repo> --to github` flips `taskSource`. This skill never changes `taskSource`. With `--no-labels`, never add or create `nl:*` labels, and never offer "label" as an action: the labels would mean nothing to a repo that dispatches from `TASKS.md`.

## Steps

1. Resolve the issue repo: `github.repo` from the repo's `docs/nightlight-meta.json` if set, else origin (`bash <nl>/lib/github.sh slug <repo-path>`). Load label names: `source <nl>/lib/task-source.sh && source <nl>/lib/task-source-github.sh`, set `TS_GITHUB_REPO`, and use `ts_gh_label` (source the module directly; the meta file may not be `github` yet), honoring any `labels` overrides. With `--labels`, before applying labels, run `bash <nl>/lib/ensure-labels.sh <repo-path>` (creates any missing `nl:*` labels).
2. `gh api --paginate 'repos/<owner/repo>/issues?state=open&per_page=100' --jq '.[] | select(.pull_request | not) | {number, title, labels: [.labels[].name], updated_at, body}'`, and fetch PRs once: `gh api --paginate 'repos/<owner/repo>/pulls?state=all&per_page=100' --jq '.[] | {number, title, state, head: .head.ref, merged_at, body}'`. Sort every open issue into a group, excluding any issue the calling session just created (with `--unlabeled-only`, keep only the first group):
   - **Unlabeled**: no `nl:*` label.
   - **Queued**: carries a section label (`agentReady`, `verify` or `research` via `ts_gh_label`), whatever its stack or `nl:blocked` / `nl:needs-human` state. These may have been done in an interactive session, outside nightlight. Drop any whose task branch (head matching `overnight/*-i<n>-*`) already has a PR in any state: nightlight is handling it, and housekeeping closes it once that PR merges.
   - **Decisions and discovered**: `nl:decision` or `nl:discovered`. A decision may have been settled by code or a doc since it was filed; a discovered item may have shipped.
   - **Trackers**: `nl:stack-notes`. Not scouted. Propose closing one as completed when its title says `[done]` or every issue in its stack is closed; otherwise leave it.
   - **Other**: any remaining `nl:*` label.
3. Checkpoint before any scouting: show each group's count and each issue's number and title, then ask whether to review them: all (the default I'm offered first), one group, only the numbers I name, or skip. No answer means skip. Skip ends the session with nothing dispatched or changed.
4. Keep the PRs from step 2 so each issue is matched without a GitHub call per issue: merged ones (`merged_at` set) as evidence, open ones as work in flight. Also list remote branches pushed since the oldest chosen issue's `updated_at` (`git fetch --prune`, then `git for-each-ref --sort=-committerdate refs/remotes/origin`) so work that is pushed but not merged is not missed.
5. Per chosen issue, dispatch `nightlight:task-scout` in verify mode (foreground, batched in one message, ~8 at a time) with the issue text, any merged or open PRs that reference the issue number or share distinctive title words, the repo path, and `git log` since the issue's `updated_at`. Tell it to check main first, then the open PRs and recent branches it was given, and to say which one holds the work. It reports implemented, partial, or not implemented with evidence; for a decision, whether it was settled and where.
6. Propose one action per issue and show the exact text that would be posted:
   - **Shipped** (scout says implemented, ideally with a merged PR): comment linking the PR number(s) and the evidence, then close as completed. If the work is only on an open PR or unmerged branch, say so and leave the issue open: a `Closes #<n>` in that PR closes it on merge.
   - **Stale** (obsolete, superseded, or no longer applies, with the reason): comment with the reason, then close as not planned.
   - **Partial** (some of it shipped): comment with what is done and what is left, and leave it open.
   - **Narrow** (the scope moved, e.g. part shipped another way): replace the title and body with the remaining scope, keeping a line on where it came from.
   - **Fold** (what is left is covered by another open issue): comment pointing to that issue, close as not planned, and edit the other issue if it has to absorb anything (for example a note in it that excludes this work).
   - **Label** (`--labels` only, still wanted and not shipped): add its section label (and `nl:stack:<name>` if I name one) to an unlabeled issue.
   - **Relabel** (`--labels` only): swap one `nl:*` label for another, e.g. a decision I have already made becomes `nl:discovered` or a section label.
   - **Leave**, the default when unsure.
   I may approve a close without its comment; then close it with no comment. Closing a queued issue keeps its labels: a completed close counts as a manual completion in `pnpm stats`, and a not-planned close is not counted. If it is in a non-solo stack, name the stack so I can see what the close does to its chain. When I say an issue I think is done is not, look again (other branches, other names for the same work) before answering, and show what did and did not ship.
7. Before applying, re-read each approved issue's state (`gh api repos/<owner/repo>/issues/<n> --jq .state`) and skip any already closed, e.g. by a PR merged during the session. Apply only what I approve, per item:
   - Comment: `gh api -X POST repos/<owner/repo>/issues/<n>/comments -F body=@<file> --jq .html_url`.
   - Close: `gh api -X PATCH repos/<owner/repo>/issues/<n> -f state=closed -f state_reason=completed` (shipped, finished tracker) or `-f state_reason=not_planned` (stale, fold).
   - Narrow or edit: `gh api -X PATCH repos/<owner/repo>/issues/<n> -f 'title=<new title>' -F body=@<body-file>` (title only when it changes).
   - Label: `gh api -X POST repos/<owner/repo>/issues/<n>/labels -f 'labels[]=<label>' [-f 'labels[]=nl:stack:<name>']` (adds, keeps existing labels).
   - Remove a label (relabel): `gh api -X DELETE 'repos/<owner/repo>/issues/<n>/labels/<label>'`, then add the new one.
   Report a one-line summary at the end: closed as completed, closed as not planned, partial, narrowed, folded, labeled or relabeled, left, and the count still open.

Do not implement any code in this session.
