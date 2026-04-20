#!/usr/bin/env bash
set -euo pipefail

# ---- Locate repo root and load .env ----
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [[ -f "$SCRIPT_DIR/.env" ]]; then
  set -a
  # shellcheck disable=SC1091
  source "$SCRIPT_DIR/.env"
  set +a
fi

# Resolve a path: if relative, anchor it to the repo root (not CWD).
_resolve_repo_path() {
  local p="$1"
  [[ "$p" = /* ]] && { echo "$p"; return; }
  (cd "$SCRIPT_DIR" && cd "$p" 2>/dev/null && pwd) || echo "$SCRIPT_DIR/$p"
}

usage() {
cat <<'EOF'
Usage:
  run-squad.sh [TEAM_NAME] [options]

Launches a single Claude Code session with a coordinator agent that orchestrates
subagents (builder/fixer/merger, monitor, reviewer) sequentially within one context.

Options:
  --pr NUMBER|URL             Fetch PR metadata from GitHub. Auto-sets base, start-branch, task, and team name.
  --base REF                  Target branch (default: from PR or origin/develop). Overrides PR's base.
  --start-branch REF          Start from existing branch (default: from PR's head).
  --kind KIND                 Coordinator kind: port, ci-fix, merge-fix, review-fix, feature (default: feature)
  --branch REF                For ci-fix without --pr: nightly branch to fix. PR will target this branch.

  --repo-url URL              Git repo URL (env: REPO_URL)
  --main-dir PATH             Canonical repo checkout (env: MAIN_DIR, default: ../mina)
  --squad-dir PATH            Squads root directory (env: SQUAD_DIR)
  --agents-dir PATH           Shared agents dir (default: <repo>/claude-agents)
  --skills-dir PATH           Shared skills dir (default: <repo>/claude-skills)

  --task TEXT                  Task content string (overrides PR auto-generation)
  --task-file PATH             Task content from file

  --continue                  Reuse existing worktree instead of recreating it.
                              Preserves TASK.md; if --task/--task-file given, appends as follow-up.
  --sync-branches LIST        Branches to sync (env: SYNC_BRANCHES, default: develop,compatible,master,main)
  --no-clone                  Error if main repo missing instead of cloning.
  --model MODEL               Model for coordinator (env: DEFAULT_MODEL, default: opus)

  --list-kinds                List available coordinator kinds and exit.
  --dry-run                   Print actions only.
  -h, --help                  Show this help.

Examples:
  # Port a PR (everything auto-detected)
  run-squad.sh --pr 17466 --kind port

  # Fix CI failures on a PR
  run-squad.sh --pr 18540 --kind ci-fix

  # Fix nightly CI failures (no PR)
  run-squad.sh --kind ci-fix --branch develop

  # Address PR review comments
  run-squad.sh --pr 18540 --kind review-fix

  # Fix merge conflicts
  run-squad.sh --pr 17466 --kind merge-fix

  # Feature with custom task
  run-squad.sh my-feature --kind feature --task "Add retry logic to the RPC client"

  # Continue working on an existing squad
  run-squad.sh --pr 18540 --kind ci-fix --continue

  # Continue with additional instructions
  run-squad.sh --pr 18540 --kind ci-fix --continue --task "Also fix the linting errors"

  # Port to a different target than the PR's base
  run-squad.sh --pr 17466 --kind port --base origin/develop
EOF
}

# ---- Defaults (env wins; CLI flags win over both) ----
TEAM=""
REPO_URL="${REPO_URL:-https://github.com/MinaProtocol/mina.git}"
MAIN_DIR="$(_resolve_repo_path "${MAIN_DIR:-../mina}")"
SQUAD_DIR="${SQUAD_DIR:-$HOME/work/claude/squads}"
AGENTS_DIR="$SCRIPT_DIR/claude-agents"
SKILLS_DIR="$SCRIPT_DIR/claude-skills"

KIND="feature"
BASE_REF=""
BASE_REF_EXPLICIT=0
START_BRANCH=""
PR_REF=""
NIGHTLY_BRANCH=""
MODEL="${DEFAULT_MODEL:-opus}"

TASK_TEXT=""
TASK_FILE=""

NO_CLONE=0
CONTINUE=0
SYNC_BRANCHES_CSV="${SYNC_BRANCHES:-develop,compatible,master,main}"
DRY_RUN=0

# ---- Parse args ----
if [[ "${1:-}" != "" && "${1:-}" != --* ]]; then
  TEAM="$1"
  shift
fi

while [[ $# -gt 0 ]]; do
  case "$1" in
    --pr) PR_REF="$2"; shift 2 ;;
    --base) BASE_REF="$2"; BASE_REF_EXPLICIT=1; shift 2 ;;
    --start-branch) START_BRANCH="$2"; shift 2 ;;
    --kind) KIND="$2"; shift 2 ;;
    --branch) NIGHTLY_BRANCH="$2"; shift 2 ;;
    --repo-url) REPO_URL="$2"; shift 2 ;;
    --main-dir) MAIN_DIR="$2"; shift 2 ;;
    --squad-dir) SQUAD_DIR="$2"; shift 2 ;;
    --agents-dir) AGENTS_DIR="$2"; shift 2 ;;
    --skills-dir) SKILLS_DIR="$2"; shift 2 ;;
    --task) TASK_TEXT="$2"; shift 2 ;;
    --task-file) TASK_FILE="$2"; shift 2 ;;
    --sync-branches) SYNC_BRANCHES_CSV="$2"; shift 2 ;;
    --no-clone) NO_CLONE=1; shift ;;
    --continue) CONTINUE=1; shift ;;
    --model) MODEL="$2"; shift 2 ;;
    --list-kinds)
      echo "Available kinds:"
      for f in "$AGENTS_DIR"/coordinator-*.md; do
        kind="$(basename "$f" .md)"
        kind="${kind#coordinator-}"
        echo "  $kind"
      done
      exit 0 ;;
    --dry-run) DRY_RUN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown arg: $1"; usage; exit 2 ;;
  esac
done

# ---- Resolve task-file to absolute path ----
if [[ -n "$TASK_FILE" ]]; then
  if [[ ! -f "$TASK_FILE" ]]; then
    echo "ERROR: --task-file not found: $TASK_FILE"
    exit 2
  fi
  TASK_FILE="$(cd "$(dirname "$TASK_FILE")" && pwd)/$(basename "$TASK_FILE")"
  TASK_TEXT="$(cat "$TASK_FILE")"
fi

# ---- Resolve --pr metadata ----
if [[ -n "$PR_REF" ]]; then
  echo "Fetching PR metadata for: $PR_REF"
  GH_REPO="$(echo "$REPO_URL" | sed -E 's#.*[:/]([^/]+/[^/]+)$#\1#; s#\.git$##')"

  PR_JSON="$(gh pr view "$PR_REF" --repo "$GH_REPO" \
    --json headRefName,baseRefName,title,url,number,body,author)" || {
    echo "ERROR: Failed to fetch PR metadata for: $PR_REF"
    exit 2
  }

  PR_NUMBER="$(echo "$PR_JSON" | python3 -c "import sys,json; print(json.load(sys.stdin)['number'])")"
  PR_HEAD="$(echo "$PR_JSON" | python3 -c "import sys,json; print(json.load(sys.stdin)['headRefName'])")"
  PR_BASE="$(echo "$PR_JSON" | python3 -c "import sys,json; print(json.load(sys.stdin)['baseRefName'])")"
  PR_TITLE="$(echo "$PR_JSON" | python3 -c "import sys,json; print(json.load(sys.stdin)['title'])")"
  PR_URL="$(echo "$PR_JSON" | python3 -c "import sys,json; print(json.load(sys.stdin)['url'])")"
  PR_AUTHOR="$(echo "$PR_JSON" | python3 -c "import sys,json; print(json.load(sys.stdin)['author']['login'])")"
  IS_COPILOT=0
  if [[ "$PR_AUTHOR" == *copilot* ]]; then
    IS_COPILOT=1
    echo "  Detected Copilot PR (author: $PR_AUTHOR)"
  fi

  # Default TEAM
  if [[ -z "$TEAM" ]]; then
    case "$KIND" in
      ci-fix)    TEAM="ci-fix-$PR_NUMBER" ;;
      merge-fix) TEAM="merge-fix-$PR_NUMBER" ;;
      port)      TEAM="port-$PR_NUMBER" ;;
      review-fix) TEAM="review-fix-$PR_NUMBER" ;;
      *)         TEAM="team-$PR_NUMBER" ;;
    esac
  fi

  # Default --base
  if [[ "$BASE_REF_EXPLICIT" -eq 0 ]]; then
    BASE_REF="origin/$PR_BASE"
  fi

  # Default --start-branch
  if [[ -z "$START_BRANCH" ]]; then
    START_BRANCH="$PR_HEAD"
  fi

  # Generate PR task
  PR_TASK=""
  case "$KIND" in
    ci-fix)
      PR_TASK="Fix CI failures on PR $PR_URL ($PR_TITLE).
Branch: $PR_HEAD
Target: $BASE_REF
Analyze failing jobs (ignore changelog), fix code issues, push, and ensure CI passes."
      ;;
    merge-fix)
      CONFLICT_BRANCHES=""
      case "$PR_BASE" in
        master|main) CONFLICT_BRANCHES="compatible, develop" ;;
        compatible)  CONFLICT_BRANCHES="develop" ;;
        *)           CONFLICT_BRANCHES="(check merge-cleanly CI job)" ;;
      esac
      PR_TASK="Fix merge conflicts blocking PR $PR_URL ($PR_TITLE).
Branch: $PR_HEAD
Target: $PR_BASE
Conflicting branches: $CONFLICT_BRANCHES
Create port branches, resolve conflicts, create PRs, and ensure CI passes on all."
      ;;
    port)
      PR_TASK="Port PR $PR_URL ($PR_TITLE) onto $BASE_REF.
Source branch: $PR_HEAD
Target mainline: $BASE_REF
Rebase/cherry-pick, resolve conflicts, run checks, push, and ensure CI passes."
      ;;
    review-fix)
      GH_USER="$(gh api user --jq .login 2>/dev/null || echo "unknown")"
      PR_TASK="Address review comments on PR $PR_URL ($PR_TITLE).
Branch: $PR_HEAD
Target: $BASE_REF
PR author: $PR_AUTHOR
Your GitHub username: $GH_USER

Go through all review comments on this PR. Ignore comments from the PR author ($PR_AUTHOR) and from yourself ($GH_USER).
For each remaining comment:
- If it is a precise, actionable request — implement it.
- If it is a question or general suggestion — print your suggested response to console for the user to handle.

Stage all fixes (git add) but do NOT commit. After all fixes, verify formatting and compilation.
When done, list staged changes and wait for the user to review and commit."
      ;;
    *)
      PR_TASK="Work on PR $PR_URL ($PR_TITLE).
Branch: $PR_HEAD
Target: $BASE_REF"
      ;;
  esac

  # Add Copilot-specific instructions
  if [[ "$IS_COPILOT" -eq 1 ]]; then
    PR_TASK="$PR_TASK

--- Copilot PR cleanup ---
This PR was created by Copilot. The first commit is an empty \"Initial plan\" commit that should be removed.
Before doing any other work, remove it with: git rebase -onto HEAD~N HEAD~(N-1) where N is the total number of commits,
or more simply: git rebase --onto <base> <initial-plan-commit-sha> HEAD
Verify the first commit message starts with \"Initial plan\" before removing it.
Also review and remove any auto-generated docs that are not useful (empty stubs, placeholder documentation)."
  fi

  # Combine: PR task + optional additional instructions
  if [[ -n "$TASK_TEXT" ]]; then
    TASK_TEXT="$PR_TASK

--- Additional instructions ---
$TASK_TEXT"
  else
    TASK_TEXT="$PR_TASK"
  fi

  echo "  PR #$PR_NUMBER: $PR_TITLE"
  echo "  Head: $PR_HEAD -> Base: $BASE_REF"
fi

# ---- Nightly ci-fix (no PR) ----
if [[ "$KIND" == "ci-fix" && -z "$PR_REF" ]]; then
  if [[ -z "$NIGHTLY_BRANCH" ]]; then
    echo "ERROR: --kind ci-fix without --pr requires --branch to specify the nightly branch to fix."
    exit 2
  fi

  SANITIZED_BRANCH="${NIGHTLY_BRANCH//\//-}"

  if [[ -z "$TEAM" ]]; then
    TEAM="ci-fix-nightly-$SANITIZED_BRANCH"
  fi

  if [[ "$BASE_REF_EXPLICIT" -eq 0 ]]; then
    BASE_REF="origin/$NIGHTLY_BRANCH"
  fi

  if [[ -z "$START_BRANCH" ]]; then
    START_BRANCH="$NIGHTLY_BRANCH"
  fi

  NIGHTLY_TASK="Fix nightly CI failures on branch $NIGHTLY_BRANCH.
Branch: $NIGHTLY_BRANCH
Target: $BASE_REF
Analyze failing nightly CI jobs (ignore changelog), fix code issues, push to a new branch, and create a PR against $NIGHTLY_BRANCH."

  if [[ -n "$TASK_TEXT" ]]; then
    TASK_TEXT="$NIGHTLY_TASK

--- Additional instructions ---
$TASK_TEXT"
  else
    TASK_TEXT="$NIGHTLY_TASK"
  fi

  echo "  Nightly ci-fix for branch: $NIGHTLY_BRANCH"
fi

# Default BASE_REF
if [[ -z "$BASE_REF" ]]; then
  BASE_REF="${DEFAULT_BASE:-origin/develop}"
fi

if [[ -z "$TEAM" ]]; then
  echo "ERROR: TEAM_NAME required (or use --pr to auto-derive it)"
  usage
  exit 2
fi

if [[ -z "$TASK_TEXT" && "$CONTINUE" -eq 0 ]]; then
  echo "ERROR: Task required. Use --pr, --task, or --task-file."
  exit 2
fi

# ---- Validate kind ----
COORDINATOR="coordinator-$KIND"
if [[ ! -f "$AGENTS_DIR/$COORDINATOR.md" ]]; then
  echo "ERROR: Unknown kind '$KIND'. No agent file: $AGENTS_DIR/$COORDINATOR.md"
  echo "Available kinds: $(ls "$AGENTS_DIR"/coordinator-*.md 2>/dev/null | sed 's/.*coordinator-//;s/\.md//' | tr '\n' ' ')"
  exit 2
fi

# ---- Setup ----
WORK_DIR="$SQUAD_DIR/$TEAM"
IFS=',' read -r -a SYNC_BRANCHES <<< "$SYNC_BRANCHES_CSV"

run() {
  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "[dry-run] $*"
  else
    "$@"
  fi
}

# Run a git command inside a directory (avoids eval + cd chains)
git_in() {
  local dir="$1"; shift
  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "[dry-run] (in $dir) git $*"
  else
    git -C "$dir" "$@"
  fi
}

echo
echo "Squad:           $TEAM"
echo "Kind:            $KIND"
echo "Coordinator:     $COORDINATOR"
echo "Work dir:        $WORK_DIR"
echo "Main dir:        $MAIN_DIR"
echo "Base ref:        $BASE_REF"
echo "Start branch:    ${START_BRANCH:-(new)}"
echo "Model:           $MODEL"
echo

# ---- Ensure canonical repo ----
if [[ ! -d "$MAIN_DIR/.git" ]]; then
  if [[ "$NO_CLONE" -eq 1 ]]; then
    echo "ERROR: Canonical repo missing at $MAIN_DIR and --no-clone was set."
    exit 2
  fi
  run mkdir -p "$(dirname "$MAIN_DIR")"
  run git clone "$REPO_URL" "$MAIN_DIR"
fi

# Sync
git_in "$MAIN_DIR" fetch origin --prune
for b in "${SYNC_BRANCHES[@]}"; do
  git_in "$MAIN_DIR" fetch origin "$b:refs/remotes/origin/$b" 2>/dev/null || true
done

# ---- Prune stale worktrees ----
git_in "$MAIN_DIR" worktree prune

# ---- Worktree setup ----
if [[ "$CONTINUE" -eq 1 ]]; then
  # Continue mode: reuse existing worktree
  if [[ ! -d "$WORK_DIR" ]]; then
    echo "ERROR: --continue specified but worktree does not exist: $WORK_DIR"
    exit 2
  fi
  BRANCH="$(cd "$WORK_DIR" && git rev-parse --abbrev-ref HEAD)"
  echo "Continuing existing worktree: $WORK_DIR (branch: $BRANCH)"
else
  # Fresh mode: tear down and recreate
  if [[ -d "$WORK_DIR" ]]; then
    echo "Removing existing worktree: $WORK_DIR"
    git_in "$MAIN_DIR" worktree remove --force "$WORK_DIR" 2>/dev/null || true
  fi

  # Determine branch name
  if [[ -n "$START_BRANCH" ]]; then
    BRANCH="$START_BRANCH"
    git_in "$MAIN_DIR" fetch origin "$START_BRANCH"
  else
    BRANCH="ai/$TEAM"
  fi

  # Clean up old branch (only ai/* branches)
  if [[ "$DRY_RUN" -eq 0 && "$BRANCH" == ai/* ]]; then
    if (cd "$MAIN_DIR" && git show-ref --verify --quiet "refs/heads/$BRANCH"); then
      echo "Removing existing branch: $BRANCH"
      git_in "$MAIN_DIR" branch -D "$BRANCH"
    fi
  fi

  # Create worktree
  run mkdir -p "$SQUAD_DIR"
  if [[ -n "$START_BRANCH" ]]; then
    git_in "$MAIN_DIR" worktree add "$WORK_DIR" -B "$BRANCH" "origin/$START_BRANCH"
  else
    git_in "$MAIN_DIR" worktree add "$WORK_DIR" -b "$BRANCH" "$BASE_REF"
  fi
fi

# ---- Link agents and skills ----
run mkdir -p "$WORK_DIR/.claude"

if [[ "$DRY_RUN" -eq 0 ]]; then
  # Copy agent definitions (can't symlink directory — claude needs real files)
  mkdir -p "$WORK_DIR/.claude/agents"
  for f in "$AGENTS_DIR"/*.md; do
    cp "$f" "$WORK_DIR/.claude/agents/"
  done

  # Symlink skills
  if [[ -d "$SKILLS_DIR" ]]; then
    ln -sfn "$SKILLS_DIR" "$WORK_DIR/.claude/skills"
  fi

  # Install default permissions (if a user already has settings.json here,
  # e.g. via --continue, keep theirs).
  if [[ -f "$SCRIPT_DIR/claude-settings.json" && ! -f "$WORK_DIR/.claude/settings.json" ]]; then
    cp "$SCRIPT_DIR/claude-settings.json" "$WORK_DIR/.claude/settings.json"
  fi
else
  echo "[dry-run] would copy agents from $AGENTS_DIR to $WORK_DIR/.claude/agents/"
  echo "[dry-run] would symlink skills from $SKILLS_DIR to $WORK_DIR/.claude/skills"
  echo "[dry-run] would install $SCRIPT_DIR/claude-settings.json to $WORK_DIR/.claude/settings.json"
fi

echo

# ---- Write task file ----
TASK_FILE_PATH="$WORK_DIR/TASK.md"
if [[ "$DRY_RUN" -eq 0 ]]; then
  if [[ "$CONTINUE" -eq 1 && -f "$TASK_FILE_PATH" ]]; then
    if [[ -n "$TASK_TEXT" ]]; then
      cat >> "$TASK_FILE_PATH" <<EOF

--- Follow-up instructions ($(date +%Y-%m-%d\ %H:%M)) ---
$TASK_TEXT
EOF
      echo "Appended follow-up to: $TASK_FILE_PATH"
    else
      echo "Preserving existing: $TASK_FILE_PATH"
    fi
  else
    cat > "$TASK_FILE_PATH" <<EOF
$TASK_TEXT
EOF
    echo "Task written to: $TASK_FILE_PATH"
  fi
else
  echo "[dry-run] would write task to $TASK_FILE_PATH"
fi

echo
echo "Squad ready: $WORK_DIR"
echo "Branch:      $BRANCH"
echo "Coordinator: $COORDINATOR"
echo

# ---- Launch ----
if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "[dry-run] would launch: claude --agent $COORDINATOR --model $MODEL"
  exit 0
fi

echo "Launching coordinator..."
echo

cd "$WORK_DIR"

# Source nvm for node
if [[ ! -f "$HOME/.nvm/nvm.sh" ]]; then
  echo "ERROR: nvm not found at $HOME/.nvm/nvm.sh"
  exit 2
fi
source "$HOME/.nvm/nvm.sh"
nvm use 20

exec claude \
  --agent "$COORDINATOR" \
  --model "$MODEL" \
  --allowedTools "Read,Edit,Write,Glob,Grep,Bash" \
  "Read TASK.md and execute the task described in it."
