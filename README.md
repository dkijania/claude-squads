# claude-squads

Opinionated tooling for spawning Claude Code "squads" — single Claude sessions where a coordinator agent orchestrates a set of subagents (builder / fixer / merger / monitor / reviewer) against a git worktree of the [Mina](https://github.com/MinaProtocol/mina) repo.

Built around four workflow kinds: **feature**, **port**, **ci-fix**, **merge-fix**, plus a **review-fix** variant and a nightly CI watcher.

## Layout

```
run-squad.sh              # main entry point — spawns a coordinator in a worktree
run-nightly-watch.sh      # cron-driven nightly CI triage (Buildkite)
create-teams.sh           # legacy multi-worktree approach (one worktree per role)
claude-agents/            # coordinator-*.md and subagent definitions
claude-skills/            # SKILL.md slash-commands (ci-fix, port-old-pr, merge-conflict-fix, ...)
claude-templates/         # AGENT.*.base.md templates used by create-teams.sh
tasks/                    # reusable task snippets
```

## run-squad.sh (primary tool)

Creates a git worktree under `~/work/claude/squads/<team>/`, copies the agent
definitions and skills into `.claude/`, writes a `TASK.md`, and launches
`claude` with the matching coordinator agent.

### Kinds

- `feature` — implement a feature from a task description
- `port` — port a PR onto a different base branch
- `ci-fix` — diagnose and fix failing Buildkite CI jobs on a PR (or nightly branch)
- `merge-fix` — resolve merge conflicts on a PR by creating port PRs against conflicting branches
- `review-fix` — address PR review comments

### Examples

```bash
# Port a PR (everything auto-detected from GitHub)
./run-squad.sh --pr 17466 --kind port

# Fix CI failures on a PR
./run-squad.sh --pr 18540 --kind ci-fix

# Fix nightly CI failures (no PR)
./run-squad.sh --kind ci-fix --branch develop

# Address PR review comments
./run-squad.sh --pr 18540 --kind review-fix

# Fix merge conflicts
./run-squad.sh --pr 17466 --kind merge-fix

# Feature with custom task
./run-squad.sh my-feature --kind feature --task "Add retry logic to the RPC client"

# Continue working on an existing squad
./run-squad.sh --pr 18540 --kind ci-fix --continue
```

Run `./run-squad.sh --help` for the full flag list and `./run-squad.sh --list-kinds` to see all registered coordinators.

## run-nightly-watch.sh

Cron-driven. Polls Buildkite for today's nightly builds on the Mina pipelines
(`mina-mainline-branches-nightlies`, `mina-end-to-end-nightlies`), and if any
non-changelog jobs failed, spins up a `coordinator-nightly` squad to investigate
and file fix PRs.

Suggested crontab:

```
15 7 * * * BK_TOKEN=... /path/to/run-nightly-watch.sh >> /path/to/nightly-reports/cron.log 2>&1
```

## create-teams.sh (legacy)

Earlier approach: one worktree per role (builder / tester / monitor / reviewer),
each in its own WezTerm tab, coordinating via a shared `AGENT.md` file.
`run-squad.sh` supersedes this with a single-context coordinator model.

## Requirements

- `claude` CLI on PATH
- `gh` CLI authenticated against GitHub
- `git` with worktree support
- `nvm` + node 20 (sourced by the launchers)
- `BK_TOKEN` env var for Buildkite-facing workflows
- Canonical Mina checkout at `~/work/claude/mina-main` (auto-cloned on first run)

## Scope

This toolkit is **tightly coupled to the Mina project**: default repo URL,
Buildkite org/pipeline names, OCaml-specific checks (`make reformat-diff`,
dune, `ocaml-test-enforcer`), branch conventions (`develop`, `compatible`,
`master`, `main`), and skill prompts all assume Mina. See [CLAUDE.md](./CLAUDE.md)
for notes on what would need to change to reuse it elsewhere.
