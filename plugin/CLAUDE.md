# nightlight

This repo is tooling for unattended overnight sessions against target repos. When a session runs, this repo is the working directory and the target repo is attached via --add-dir — except when nightlight is dogfooding itself, where there is no separate --add-dir and nightlight is its own target repo for that run.

## Design principles

- Weigh efficiency (token/API cost, run time) and cleanliness (output noise, code surface) on every change to this repo. Prefer the leaner option unless there's a concrete reason not to.

## Session topology

- NEVER commit to, branch in, or modify the nightlight repo itself during a session — unless nightlight IS the target repo for that run (dogfooding). In that case, treat it exactly like any other target repo: this rule does not apply, and everything in `rules/overnight.md` (branching, PRs, TASKS.md maintenance, etc.) proceeds normally against nightlight's own working directory. Otherwise, all code work, branches, commits, and PRs happen in the separate added target repo (use its path explicitly for git operations).
- The target repo's own CLAUDE.md defines that repo's code conventions and test/lint commands. Follow it for all code written there. Never modify the target repo's CLAUDE.md.

## Overnight Agent Workflow

The rules for overnight sessions (branching, PRs, quality gates, task sources, housekeeping) are in `rules/overnight.md`. `overnight.sh` passes that file to every session it starts (other commands do not, so skills state the rules they rely on); edit them there, not here. Read it before changing the runner, its prompts or the skills.
