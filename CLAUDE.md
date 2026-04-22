# CLAUDE.md — guidance for Claude Code working in this repo

## What this repo is

Shell + markdown tooling that spawns Claude Code "squads" against the Mina
repository. The launchers build a git worktree, wire in agent definitions and
skills, write a `TASK.md`, and invoke `claude` with a coordinator agent that
orchestrates subagents in one context.

## Entry points

- `squads` — unified CLI. Subcommands:
  - `squads run` — launch a coordinator squad in a worktree
  - `squads setup` — bootstrap workstation deps
  - `squads list` — table of squads (team / branch / kind / PR / age / status / session count)
  - `squads prune [--dry-run] [--older-than N] [--merged]` — remove stale worktrees
  - `squads remove <team>` — tear down one squad
  - `squads resume <team> [--pick|--session ID]` — `claude --continue` in the worktree
  - `squads path <team>` — print worktree path (for shell aliases)
- `run-nightly-watch.sh` — cron-driven nightly CI triage (kept as a top-level
  script so existing crontabs don't break; still sources `.env` directly).

Dispatcher is `./squads`; subcommand bodies live in `lib/cmd-<name>.sh` and
share `lib/common.sh` (env loading, `_resolve_repo_path`, logging, squad-meta
helpers).

## Directories

- `claude-agents/` — agent markdown files. `coordinator-<kind>.md` is selected
  by `--kind`; other files are subagents (builder, fixer, merger, monitor,
  reviewer, tester, local-checker, review-checker, nightly-investigator, ...).
  Copied (not symlinked) into each squad's `.claude/agents/` — Claude requires
  real files.
- `claude-skills/` — each subdir is a slash-command (`SKILL.md`). Symlinked
  into each squad's `.claude/skills/`.
- `claude-settings.json` — default Claude Code permissions. Copied to
  `.claude/settings.json` in each squad at creation time; `--continue`
  preserves whatever's already there.
- `tasks/` — reusable task prompt snippets.

## Configuration

Both launchers source `.env` at the repo root on startup (if it exists).
`.env.example` documents every supported key with defaults. Override
precedence: **CLI flag > `.env` > compiled-in default**.

Relative paths in `.env` (e.g. the default `MAIN_DIR="../mina"`) resolve
against the repo root via `_resolve_repo_path`, not against the caller's CWD.
That lets cron jobs and aliases work regardless of where they're invoked from.

Env keys read by the scripts: `MAIN_DIR`, `SQUAD_DIR`, `REPORTS_DIR`,
`REPO_URL`, `SYNC_BRANCHES`, `DEFAULT_BASE`, `DEFAULT_MODEL`, `BK_ORG`,
`BK_NIGHTLY_PIPELINES`.

Buildkite auth is **not** in `.env` — it's stored in `~/.config/bk/` by
`bk configure`. Scripts and agents call `bk api <endpoint>` instead of raw
curl.

`AGENTS_DIR` and `SKILLS_DIR` are always resolved to `$REPO_ROOT/claude-agents`
and `$REPO_ROOT/claude-skills` — these travel with the repo and aren't
user-configurable via `.env` (but `squads run` still honors `--agents-dir` /
`--skills-dir` flags for unusual cases).

Each squad worktree gets a `.claude/squad-meta.json` stamp at creation time
recording team / kind / base / start_branch / pr_number / pr_url / model /
created_at. `squads list` reads it for display, and `squads run --continue`
uses it to recover the kind when the team name is the only arg.

## Permissions

`claude-settings.json` at the repo root defines the default permission model
installed into each squad's `.claude/settings.json`. Key rules:

- File tools (`Read/Edit/Write/Glob/Grep`) are scoped to `./**` — i.e., the
  worktree only. Absolute paths outside the worktree will prompt.
- `git`, `gh`, `make`, `dune`, `opam`, `npm`, `node`, `python3`, and common
  read-only shell commands are pre-approved.
- `bk *` is fully pre-approved (auth is local, scope is Buildkite-only).
- `curl` is pre-approved only with `api.github.com` in the URL (substring
  match; docs warn this is fragile but it covers skill usage). `wget`, `scp`,
  `rsync`, `nc`, `ssh` are denied.
- `~/.ssh`, `~/.aws`, `~/.gnupg`, `~/.netrc`, `~/work/secrets`, and other
  sensitive paths are in the deny list, as are writes outside the worktree.
- Per Claude Code's rules, **deny wins over allow**.

Edit `claude-settings.json` to change defaults for future squads. `--continue`
preserves existing `.claude/settings.json`, so hand-edits survive.

## Conventions

- Squad worktrees live at `$SQUAD_DIR/<team>/` (default
  `~/work/claude/squads/<team>/`).
- Canonical Mina checkout at `$MAIN_DIR/` (default `../mina`, a sibling of this
  repo).
- New branches created by squads use `ai/<team>` or `ai/<team>/<role>`; the
  launchers will hard-delete branches matching `ai/*` but never touch others.
- Branches synced by default: `develop, compatible, master, main`.
- Default base: `origin/develop` (overridable via `DEFAULT_BASE` or `--base`).
- Default model: `opus` (overridable via `DEFAULT_MODEL` or `--model`).

## Mina-specific assumptions (important)

These are baked into the scripts and skills — changing target project means
editing `.env` **and** rewriting the skill prompts:

- Repo URL (`REPO_URL`), sync branches, and base default are env-configurable
  — set them in `.env` to point at any git repo.
- Buildkite org (`BK_ORG`) and nightly pipelines (`BK_NIGHTLY_PIPELINES`) are
  env-configurable in `run-nightly-watch.sh`, but agent prompts in
  `claude-agents/coordinator-nightly.md` and `claude-agents/nightly-investigator.md`
  still mention `o-1-labs-2` inline — edit those files if forking.
- `changelog` CI job failures are always ignored (hardcoded in
  `claude-skills/ci-fix/`).
- Fast checks assume `make reformat-diff`, dune, and the OCaml toolchain
  (`claude-skills/run-project-checks/`, `claude-skills/ocaml-test-enforcer/`).
- `merge-fix` kind assumes the Mina branch topology (master ← compatible ←
  develop) when picking conflicting branches.

## When editing

- Adding a new coordinator kind: drop `coordinator-<kind>.md` into
  `claude-agents/` — `squads run --list-kinds` auto-discovers it.
- Adding a new skill: create `claude-skills/<name>/SKILL.md` with frontmatter.
  It becomes `/<name>` inside any squad.
- Adding a new `squads` subcommand: create `lib/cmd-<name>.sh` defining
  `cmd_<name>()`, then add `<name>` to the dispatch case in `squads`. Use
  `lib/common.sh` helpers (`log/ok/warn/err`, `read_squad_meta`, `list_squads`).
- Don't rename existing coordinator/skill files without updating the scripts
  that reference them by name (`coordinator-nightly`, `/port-old-pr`,
  `/ci-monitor`, `/pr-self-review`, `/ci-fix`, `/merge-conflict-fix`,
  `/run-project-checks`, `/ocaml-test-enforcer`, `/tester-handoff`,
  `/review-fix`).
- The scripts are bash with `set -euo pipefail` — preserve that.
- `run-nightly-watch.sh` is intentionally NOT wired into `squads` — it has its
  own `.env` loader and resolves paths independently so cron users don't need
  to update their crontab. If you refactor common logic, make sure both code
  paths stay in sync.

## Reusing for a non-Mina project

Would require at minimum:

- Set `REPO_URL`, `MAIN_DIR`, `SYNC_BRANCHES`, `DEFAULT_BASE` in `.env`.
- For CI workflows: set `BK_ORG` and `BK_NIGHTLY_PIPELINES`, or replace the
  Buildkite-aware skills (`ci-fix`, `ci-monitor`, nightly watcher) with CI
  logic for the target system.
- Replace OCaml-specific skills (`ocaml-test-enforcer`,
  `run-project-checks`) with equivalents for the target language.
- Edit agent prompts that still inline `o-1-labs-2` (see Mina-specific
  assumptions above).
- Revisit branch-topology assumptions in `coordinator-merge-fix` /
  `merge-conflict-fix`.

The worktree/coordinator/subagent scaffolding itself is project-agnostic; the
skills and CI integrations are not.
