# claude-squads

Opinionated tooling for spawning Claude Code "squads" — single Claude sessions where a coordinator agent orchestrates a set of subagents (builder / fixer / merger / monitor / reviewer) against a git worktree of the [Mina](https://github.com/MinaProtocol/mina) repo.

Built around four workflow kinds: **feature**, **port**, **ci-fix**, **merge-fix**, plus a **review-fix** variant and a nightly CI watcher.

## Layout

```
squads                    # unified CLI — dispatches to lib/cmd-*.sh
lib/                      # subcommand implementations + shared helpers
  common.sh               #   env loading, logging, squad-meta helpers
  cmd-run.sh              #   squads run    — launch a coordinator squad
  cmd-setup.sh            #   squads setup  — bootstrap workstation deps
  cmd-list.sh             #   squads list   — table of all squads
  cmd-prune.sh            #   squads prune  — remove stale worktrees
  cmd-remove.sh           #   squads remove — tear down one squad
  cmd-resume.sh           #   squads resume — claude --continue in the worktree
  cmd-path.sh             #   squads path   — print a worktree's absolute path
run-nightly-watch.sh      # cron-driven nightly CI triage (kept separate)
.env.example              # all configuration keys, with safe defaults
claude-settings.json      # default Claude Code permissions installed into each squad
claude-agents/            # coordinator-*.md and subagent definitions
claude-skills/            # SKILL.md slash-commands (ci-fix, port-old-pr, merge-conflict-fix, ...)
tasks/                    # reusable task snippets
```

## Configuration

All paths, defaults, and Buildkite coordinates are loaded from a `.env` file
in the repo root. Copy `.env.example` to `.env` and edit as needed:

```bash
cp .env.example .env
$EDITOR .env
```

CLI flags always override `.env`; `.env` overrides the compiled-in defaults.
Relative paths in `.env` (like the default `MAIN_DIR="../mina"`) resolve against
the repo root, not your current working directory. See `.env.example` for the
full list of keys.

## Permissions

`claude-settings.json` at the repo root is copied into each squad's
`.claude/settings.json` at creation time, pre-approving the tools a Mina
workflow actually needs:

- **Allowed** inside the worktree: `Read/Edit/Write/Glob/Grep(./**)`, plus
  `git`, `gh`, `make`, `dune`, `opam`, `npm`, `node`, `python3`, and common
  read-only shell (`ls`, `cat`, `rg`, `grep`, `find`, `sed`, `awk`, …).
- **Network**: `curl` is pre-approved only when the URL contains
  `api.buildkite.com` or `api.github.com`; `WebFetch` is allowed against the
  same hosts. Everything else prompts. `wget`, `scp`, `rsync`, `nc`, `ssh`
  are denied outright.
- **Sensitive paths** (`~/.ssh`, `~/.aws`, `~/.gnupg`, `~/.netrc`,
  `~/work/secrets`, `/etc/shadow`, …) are in the deny list. Writes outside
  the worktree (`Write(~/**)`, `Write(//etc/**)`) are also denied.
- **Deny wins** over allow (per Claude Code's permission evaluation order),
  so the denylist is a belt-and-suspenders safety net over the CWD-relative
  allow patterns.

Edit `claude-settings.json` to change the defaults for future squads. Existing
squads keep the settings snapshot taken when they were created; `--continue`
preserves whatever is already in `.claude/settings.json` so you can hand-edit
per-squad exceptions.

## The `squads` CLI

`./squads` is the single entry point; all operations are subcommands. Run
`./squads --help` for the top-level list and `./squads <cmd> --help` for
per-command options.

### squads run

Creates a git worktree under `$SQUAD_DIR/<team>/`, copies the agent
definitions and skills into `.claude/`, stamps `.claude/squad-meta.json`,
writes `TASK.md`, and launches `claude` with the matching coordinator.

Kinds:

- `feature` — implement a feature from a task description
- `port` — port a PR onto a different base branch
- `ci-fix` — diagnose and fix failing Buildkite CI jobs on a PR (or nightly branch)
- `merge-fix` — resolve merge conflicts by creating port PRs against conflicting branches
- `review-fix` — address PR review comments
- `docs` — write / fix documentation

```bash
# Port a PR (everything auto-detected from GitHub)
./squads run --pr 17466 --kind port

# Fix CI failures on a PR
./squads run --pr 18540 --kind ci-fix

# Fix nightly CI failures (no PR)
./squads run --kind ci-fix --branch develop

# Address PR review comments
./squads run --pr 18540 --kind review-fix

# Fix merge conflicts
./squads run --pr 17466 --kind merge-fix

# Feature with custom task
./squads run my-feature --kind feature --task "Add retry logic to the RPC client"

# Continue an existing squad (kind auto-detected from squad-meta.json)
./squads run ci-fix-18540 --continue
```

### squads list / path / resume

```bash
# Table of all squads (team, branch, kind, PR, age, status, session count)
./squads list
./squads list --json         # machine-readable

# Print one squad's worktree path — handy in aliases
cd "$(./squads path team-18771)"

# Resume the most recent Claude session for a squad (after a restart, etc.)
./squads resume team-18771
./squads resume team-18771 --pick              # interactive session picker
./squads resume team-18771 --session <ID>      # specific session by ID
```

Session files live at `~/.claude/projects/<encoded-worktree-path>/*.jsonl`; the
session count in `squads list` reflects how many are on disk.

### squads prune / remove

```bash
./squads prune --dry-run                      # see what would be removed
./squads prune --older-than 14                # only squads idle ≥14 days
./squads prune --merged --yes                 # prune any whose branch is merged

./squads remove ci-fix-18540                  # tear down one squad explicitly
./squads remove ci-fix-18540 --yes            # no confirmation
```

`prune`/`remove` only delete branches that match `ai/*` — existing feature
branches (e.g. a `dkijania/…` that was checked out via `--start-branch`) are
left alone.

## run-nightly-watch.sh

Cron-driven. Polls Buildkite for today's nightly builds on the Mina pipelines
(`mina-mainline-branches-nightlies`, `mina-end-to-end-nightlies`), and if any
non-changelog jobs failed, spins up a `coordinator-nightly` squad to investigate
and file fix PRs.

Suggested crontab:

```
15 7 * * * /path/to/run-nightly-watch.sh >> /path/to/nightly-reports/cron.log 2>&1
```

(Authentication comes from `~/.config/bk/` — make sure `bk configure` has
been run as the cron user.)

## Requirements

- `claude` CLI on PATH
- `gh` CLI authenticated against GitHub (`gh auth login`)
- `git` with worktree support
- `nvm` + node 20 (sourced by the launchers)
- `python3` and `jq` (JSON parsing)
- Buildkite CLI `bk`, configured via `bk configure` — required for `ci-fix`
  and the nightly watcher. No token in `.env` — `bk` stores its own.

## Setup from scratch

### 1. Clone this repo

```bash
git clone https://github.com/dkijania/claude-squads.git
cd claude-squads
```

### 2. Run `squads setup`

```bash
./squads setup               # interactive
./squads setup --yes         # accept all optional prompts
./squads setup --clone-mina  # also pre-clone Mina into ../mina
./squads setup --skip-bk     # skip Buildkite CLI install
```

The script is idempotent. It checks for and installs anything missing from:
`git`, `curl`, `python3`, `jq`, `nvm` + node 20, `claude`, `gh`,
`bk` (Buildkite CLI). It then copies `.env.example` to `.env` (if absent)
and optionally clones Mina.

On macOS it uses Homebrew; on Linux it uses `apt-get` and installs `bk`
from the official GitHub release tarball. Sudo is used only for system
package installs.

If you prefer to install things manually, see the commands at the bottom of
this section.

### 3. Finish configuration

```bash
gh auth login              # if squads setup flagged gh as not authenticated
bk configure               # stores your Buildkite token in ~/.config/bk
bk use o-1-labs-2          # select the Mina org as default
$EDITOR .env               # only needed if you're customizing paths / pipelines
```

See `.env.example` for the full list of keys.

### 4. Canonical Mina checkout

The launchers use a single "canonical" Mina clone as the source for git
worktrees — each squad is a worktree off it, not a fresh clone. The default
`MAIN_DIR` is `../mina` (a sibling directory next to this repo).

If you ran `squads setup --clone-mina`, this is already done. Otherwise:

- **Auto-clone (easiest):** skip this step. First invocation of `squads run`
  will `git clone` Mina into `MAIN_DIR` for you.
- **Pre-clone manually:** `git clone https://github.com/MinaProtocol/mina.git ../mina`

Want it somewhere else? Set `MAIN_DIR=/abs/path` in `.env` (or pass
`--main-dir /abs/path` on each invocation).

### 5. Smoke test

```bash
./squads --help
./squads run --list-kinds
./squads run my-feature --kind feature --task "hello world" --dry-run
```

If the dry-run prints a plan without errors, you're set.

### Manual install (alternative to `squads setup`)

```bash
# nvm + node 20
curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.39.7/install.sh | bash
nvm install 20

# Claude Code
npm install -g @anthropic-ai/claude-code

# GitHub CLI
sudo apt install gh   # or: brew install gh
gh auth login

# Buildkite CLI (optional)
# macOS:
brew install buildkite/buildkite/buildkite-cli
# Linux: download the latest binary from
# https://github.com/buildkite/cli/releases and put it on $PATH

# jq
sudo apt install jq   # or: brew install jq
```

## Scope

This toolkit is **tightly coupled to the Mina project**: default repo URL,
Buildkite org/pipeline names, OCaml-specific checks (`make reformat-diff`,
dune, `ocaml-test-enforcer`), branch conventions (`develop`, `compatible`,
`master`, `main`), and skill prompts all assume Mina. See [CLAUDE.md](./CLAUDE.md)
for notes on what would need to change to reuse it elsewhere.
