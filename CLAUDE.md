# CLAUDE.md — guidance for Claude Code working in this repo

## What this repo is

Shell + markdown tooling that spawns Claude Code "squads" against the Mina
repository. The launchers build a git worktree, wire in agent definitions and
skills, write a `TASK.md`, and invoke `claude` with a coordinator agent that
orchestrates subagents in one context.

## Entry points

- `run-squad.sh` — main launcher (single context, coordinator + subagents)
- `run-nightly-watch.sh` — cron-driven nightly CI triage
- `create-teams.sh` — older per-role-worktree model; kept for reference

## Directories

- `claude-agents/` — agent markdown files. `coordinator-<kind>.md` is selected
  by `--kind`; other files are subagents (builder, fixer, merger, monitor,
  reviewer, tester, local-checker, review-checker, nightly-investigator, ...).
  Copied (not symlinked) into each squad's `.claude/agents/` — Claude requires
  real files.
- `claude-skills/` — each subdir is a slash-command (`SKILL.md`). Symlinked
  into each squad's `.claude/skills/`.
- `claude-templates/` — `AGENT.<kind>.base.md` templates used by
  `create-teams.sh` only. `run-squad.sh` doesn't use these.
- `tasks/` — reusable task prompt snippets.

## Conventions

- Squad worktrees live at `~/work/claude/squads/<team>/`.
- Canonical Mina checkout at `~/work/claude/mina-main/`.
- New branches created by squads use `ai/<team>` or `ai/<team>/<role>`; the
  launchers will hard-delete branches matching `ai/*` but never touch others.
- Branches synced by default: `develop, compatible, master, main`.
- Default base: `origin/develop` (overridable with `--base`).
- Default model: `opus` (overridable with `--model`).

## Mina-specific assumptions (important)

These are baked into the scripts and skills — changing target project means
rewriting them:

- Repo defaults to `https://github.com/MinaProtocol/mina.git`.
- Buildkite org: `o-1-labs-2`. Pipelines: `mina-mainline-branches-nightlies`,
  `mina-end-to-end-nightlies`.
- `changelog` CI job failures are always ignored.
- Fast checks assume `make reformat-diff`, dune, and the OCaml toolchain.
- `ocaml-test-enforcer` skill encodes OCaml/dune-specific test rules.
- `merge-fix` kind assumes the Mina branch topology (master ← compatible ←
  develop) when picking conflicting branches.

## When editing

- Adding a new coordinator kind: drop `coordinator-<kind>.md` into
  `claude-agents/` — `run-squad.sh --list-kinds` auto-discovers it.
- Adding a new skill: create `claude-skills/<name>/SKILL.md` with frontmatter.
  It becomes `/<name>` inside any squad.
- Don't rename existing coordinator/skill files without updating the scripts
  that reference them by name (`coordinator-nightly`, `/port-old-pr`,
  `/ci-monitor`, `/pr-self-review`, `/ci-fix`, `/merge-conflict-fix`,
  `/run-project-checks`, `/ocaml-test-enforcer`, `/tester-handoff`,
  `/review-fix`).
- The scripts are bash with `set -euo pipefail` — preserve that.

## Reusing for a non-Mina project

Would require at minimum:

- Override defaults via flags or fork: `--repo-url`, `--main-dir`,
  `--sync-branches`, `--base`.
- Replace or disable the Buildkite-aware skills (`ci-fix`, `ci-monitor`,
  nightly watcher) with CI logic for the target system.
- Replace OCaml-specific skills (`ocaml-test-enforcer`,
  `run-project-checks`) with equivalents for the target language.
- Revisit branch-topology assumptions in `coordinator-merge-fix` /
  `merge-conflict-fix`.

The worktree/coordinator/subagent scaffolding itself is project-agnostic; the
skills and CI integrations are not.
