# shellcheck shell=bash
# squads run — launch a coordinator squad against a worktree.

cmd_run_usage() {
cat <<'EOF'
Usage: squads run [TEAM_NAME] [options]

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

  --task TEXT                 Task content string (overrides PR auto-generation)
  --task-file PATH            Task content from file

  --continue                  Reuse existing worktree instead of recreating it.
                              Preserves TASK.md; if --task/--task-file given, appends as follow-up.
                              If TEAM is the only arg, auto-detects kind/base from .claude/squad-meta.json.
  --sync-branches LIST        Branches to sync (env: SYNC_BRANCHES, default: develop,compatible,master,main)
  --no-clone                  Error if main repo missing instead of cloning.
  --model MODEL               Model for coordinator (env: DEFAULT_MODEL, default: opus)

  --list-kinds                List available coordinator kinds and exit.
  --dry-run                   Print actions only.
  -h, --help                  Show this help.

Examples:
  squads run --pr 17466 --kind port
  squads run --pr 18540 --kind ci-fix
  squads run --kind ci-fix --branch develop
  squads run --pr 18540 --kind review-fix
  squads run my-feature --kind feature --task "Add retry logic to the RPC client"
  squads run ci-fix-18540 --continue
EOF
}

cmd_run() {
  # ---- Defaults ----
  local TEAM=""
  local BASE_REF=""
  local BASE_REF_EXPLICIT=0
  local START_BRANCH=""
  local PR_REF=""
  local NIGHTLY_BRANCH=""
  local KIND="feature"
  local KIND_EXPLICIT=0
  local MODEL="$DEFAULT_MODEL"
  local TASK_TEXT=""
  local TASK_FILE=""
  local NO_CLONE=0
  local CONTINUE=0
  local SYNC_BRANCHES_CSV="$SYNC_BRANCHES"
  local DRY_RUN=0
  local run_repo_url="$REPO_URL"
  local run_main_dir="$MAIN_DIR"
  local run_squad_dir="$SQUAD_DIR"
  local run_agents_dir="$AGENTS_DIR"
  local run_skills_dir="$SKILLS_DIR"

  # First positional (if not a flag) is TEAM.
  if [[ "${1:-}" != "" && "${1:-}" != --* && "${1:-}" != -* ]]; then
    TEAM="$1"
    shift
  fi

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --pr) PR_REF="$2"; shift 2 ;;
      --base) BASE_REF="$2"; BASE_REF_EXPLICIT=1; shift 2 ;;
      --start-branch) START_BRANCH="$2"; shift 2 ;;
      --kind) KIND="$2"; KIND_EXPLICIT=1; shift 2 ;;
      --branch) NIGHTLY_BRANCH="$2"; shift 2 ;;
      --repo-url) run_repo_url="$2"; shift 2 ;;
      --main-dir) run_main_dir="$2"; shift 2 ;;
      --squad-dir) run_squad_dir="$2"; shift 2 ;;
      --agents-dir) run_agents_dir="$2"; shift 2 ;;
      --skills-dir) run_skills_dir="$2"; shift 2 ;;
      --task) TASK_TEXT="$2"; shift 2 ;;
      --task-file) TASK_FILE="$2"; shift 2 ;;
      --sync-branches) SYNC_BRANCHES_CSV="$2"; shift 2 ;;
      --no-clone) NO_CLONE=1; shift ;;
      --continue) CONTINUE=1; shift ;;
      --model) MODEL="$2"; shift 2 ;;
      --list-kinds)
        echo "Available kinds:"
        for f in "$run_agents_dir"/coordinator-*.md; do
          local kind
          kind="$(basename "$f" .md)"
          kind="${kind#coordinator-}"
          echo "  $kind"
        done
        return 0 ;;
      --dry-run) DRY_RUN=1; shift ;;
      -h|--help) cmd_run_usage; return 0 ;;
      *) echo "Unknown arg: $1"; cmd_run_usage; return 2 ;;
    esac
  done

  # ---- --continue <team> auto-detection ----
  # If --continue with a known team and no explicit --kind, try to recover
  # kind/base/start-branch from the squad's meta stamp.
  if [[ "$CONTINUE" -eq 1 && -n "$TEAM" && "$KIND_EXPLICIT" -eq 0 ]]; then
    local candidate="$run_squad_dir/$TEAM"
    if [[ -f "$candidate/.claude/squad-meta.json" ]]; then
      local meta_kind meta_base meta_branch
      meta_kind="$(read_squad_meta "$candidate" kind)"
      meta_base="$(read_squad_meta "$candidate" base)"
      meta_branch="$(read_squad_meta "$candidate" start_branch)"
      [[ -n "$meta_kind" ]] && KIND="$meta_kind"
      [[ -n "$meta_base" && "$BASE_REF_EXPLICIT" -eq 0 ]] && BASE_REF="$meta_base"
      [[ -n "$meta_branch" && -z "$START_BRANCH" ]] && START_BRANCH="$meta_branch"
      echo "Recovered from squad-meta.json: kind=$KIND base=$BASE_REF"
    fi
  fi

  # ---- Resolve task-file to absolute path ----
  if [[ -n "$TASK_FILE" ]]; then
    if [[ ! -f "$TASK_FILE" ]]; then
      echo "ERROR: --task-file not found: $TASK_FILE"
      return 2
    fi
    TASK_FILE="$(cd "$(dirname "$TASK_FILE")" && pwd)/$(basename "$TASK_FILE")"
    TASK_TEXT="$(cat "$TASK_FILE")"
  fi

  local PR_NUMBER="" PR_URL=""

  # ---- Resolve --pr metadata ----
  if [[ -n "$PR_REF" ]]; then
    echo "Fetching PR metadata for: $PR_REF"
    local GH_REPO PR_JSON PR_HEAD PR_BASE PR_TITLE PR_AUTHOR IS_COPILOT GH_USER
    GH_REPO="$(echo "$run_repo_url" | sed -E 's#.*[:/]([^/]+/[^/]+)$#\1#; s#\.git$##')"

    PR_JSON="$(gh pr view "$PR_REF" --repo "$GH_REPO" \
      --json headRefName,baseRefName,title,url,number,body,author)" || {
      echo "ERROR: Failed to fetch PR metadata for: $PR_REF"
      return 2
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
    local PR_TASK=""
    case "$KIND" in
      ci-fix)
        PR_TASK="Fix CI failures on PR $PR_URL ($PR_TITLE).
Branch: $PR_HEAD
Target: $BASE_REF
Analyze failing jobs (ignore changelog), fix code issues, push, and ensure CI passes."
        ;;
      merge-fix)
        local CONFLICT_BRANCHES=""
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

    if [[ "$IS_COPILOT" -eq 1 ]]; then
      PR_TASK="$PR_TASK

--- Copilot PR cleanup ---
This PR was created by Copilot. The first commit is an empty \"Initial plan\" commit that should be removed.
Before doing any other work, remove it with: git rebase -onto HEAD~N HEAD~(N-1) where N is the total number of commits,
or more simply: git rebase --onto <base> <initial-plan-commit-sha> HEAD
Verify the first commit message starts with \"Initial plan\" before removing it.
Also review and remove any auto-generated docs that are not useful (empty stubs, placeholder documentation)."
    fi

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
  if [[ "$KIND" == "ci-fix" && -z "$PR_REF" && "$CONTINUE" -eq 0 ]]; then
    if [[ -z "$NIGHTLY_BRANCH" ]]; then
      echo "ERROR: --kind ci-fix without --pr requires --branch to specify the nightly branch to fix."
      return 2
    fi

    local SANITIZED_BRANCH="${NIGHTLY_BRANCH//\//-}"

    if [[ -z "$TEAM" ]]; then
      TEAM="ci-fix-nightly-$SANITIZED_BRANCH"
    fi

    if [[ "$BASE_REF_EXPLICIT" -eq 0 ]]; then
      BASE_REF="origin/$NIGHTLY_BRANCH"
    fi

    if [[ -z "$START_BRANCH" ]]; then
      START_BRANCH="$NIGHTLY_BRANCH"
    fi

    local NIGHTLY_TASK="Fix nightly CI failures on branch $NIGHTLY_BRANCH.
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
    BASE_REF="$DEFAULT_BASE"
  fi

  if [[ -z "$TEAM" ]]; then
    echo "ERROR: TEAM_NAME required (or use --pr to auto-derive it)"
    cmd_run_usage
    return 2
  fi

  if [[ -z "$TASK_TEXT" && "$CONTINUE" -eq 0 ]]; then
    echo "ERROR: Task required. Use --pr, --task, or --task-file."
    return 2
  fi

  # ---- Validate kind ----
  local COORDINATOR="coordinator-$KIND"
  if [[ ! -f "$run_agents_dir/$COORDINATOR.md" ]]; then
    echo "ERROR: Unknown kind '$KIND'. No agent file: $run_agents_dir/$COORDINATOR.md"
    echo "Available kinds: $(ls "$run_agents_dir"/coordinator-*.md 2>/dev/null | sed 's/.*coordinator-//;s/\.md//' | tr '\n' ' ')"
    return 2
  fi

  # ---- Setup ----
  local WORK_DIR="$run_squad_dir/$TEAM"
  local -a SYNC_BRANCHES_ARR
  IFS=',' read -r -a SYNC_BRANCHES_ARR <<< "$SYNC_BRANCHES_CSV"

  run() {
    if [[ "$DRY_RUN" -eq 1 ]]; then
      echo "[dry-run] $*"
    else
      "$@"
    fi
  }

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
  echo "Main dir:        $run_main_dir"
  echo "Base ref:        $BASE_REF"
  echo "Start branch:    ${START_BRANCH:-(new)}"
  echo "Model:           $MODEL"
  echo

  # ---- Ensure canonical repo ----
  if [[ ! -d "$run_main_dir/.git" ]]; then
    if [[ "$NO_CLONE" -eq 1 ]]; then
      echo "ERROR: Canonical repo missing at $run_main_dir and --no-clone was set."
      return 2
    fi
    run mkdir -p "$(dirname "$run_main_dir")"
    run git clone "$run_repo_url" "$run_main_dir"
  fi

  # Sync
  git_in "$run_main_dir" fetch origin --prune
  for b in "${SYNC_BRANCHES_ARR[@]}"; do
    git_in "$run_main_dir" fetch origin "$b:refs/remotes/origin/$b" 2>/dev/null || true
  done

  git_in "$run_main_dir" worktree prune

  local BRANCH
  if [[ "$CONTINUE" -eq 1 ]]; then
    if [[ ! -d "$WORK_DIR" ]]; then
      echo "ERROR: --continue specified but worktree does not exist: $WORK_DIR"
      return 2
    fi
    BRANCH="$(cd "$WORK_DIR" && git rev-parse --abbrev-ref HEAD)"
    echo "Continuing existing worktree: $WORK_DIR (branch: $BRANCH)"
  else
    if [[ -d "$WORK_DIR" ]]; then
      echo "Removing existing worktree: $WORK_DIR"
      git_in "$run_main_dir" worktree remove --force "$WORK_DIR" 2>/dev/null || true
    fi

    if [[ -n "$START_BRANCH" ]]; then
      BRANCH="$START_BRANCH"
      git_in "$run_main_dir" fetch origin "$START_BRANCH"
    else
      BRANCH="ai/$TEAM"
    fi

    if [[ "$DRY_RUN" -eq 0 && "$BRANCH" == ai/* ]]; then
      if (cd "$run_main_dir" && git show-ref --verify --quiet "refs/heads/$BRANCH"); then
        echo "Removing existing branch: $BRANCH"
        git_in "$run_main_dir" branch -D "$BRANCH"
      fi
    fi

    run mkdir -p "$run_squad_dir"
    if [[ -n "$START_BRANCH" ]]; then
      git_in "$run_main_dir" worktree add "$WORK_DIR" -B "$BRANCH" "origin/$START_BRANCH"
    else
      git_in "$run_main_dir" worktree add "$WORK_DIR" -b "$BRANCH" "$BASE_REF"
    fi
  fi

  # ---- Link agents, skills, settings, meta ----
  run mkdir -p "$WORK_DIR/.claude"

  if [[ "$DRY_RUN" -eq 0 ]]; then
    mkdir -p "$WORK_DIR/.claude/agents"
    for f in "$run_agents_dir"/*.md; do
      cp "$f" "$WORK_DIR/.claude/agents/"
    done

    if [[ -d "$run_skills_dir" ]]; then
      ln -sfn "$run_skills_dir" "$WORK_DIR/.claude/skills"
    fi

    if [[ -f "$REPO_ROOT/claude-settings.json" && ! -f "$WORK_DIR/.claude/settings.json" ]]; then
      cp "$REPO_ROOT/claude-settings.json" "$WORK_DIR/.claude/settings.json"
    fi

    # Write / refresh meta stamp. On --continue with no change, we refresh
    # only if missing (preserve original created_at when stamp already exists).
    if [[ "$CONTINUE" -eq 0 || ! -f "$WORK_DIR/.claude/squad-meta.json" ]]; then
      write_squad_meta "$WORK_DIR" "$TEAM" "$KIND" "$BASE_REF" "$START_BRANCH" "$PR_NUMBER" "$PR_URL" "$MODEL"
    fi
  else
    echo "[dry-run] would copy agents from $run_agents_dir to $WORK_DIR/.claude/agents/"
    echo "[dry-run] would symlink skills from $run_skills_dir to $WORK_DIR/.claude/skills"
    echo "[dry-run] would install $REPO_ROOT/claude-settings.json to $WORK_DIR/.claude/settings.json"
    echo "[dry-run] would stamp $WORK_DIR/.claude/squad-meta.json"
  fi

  echo

  # ---- Write task file ----
  local TASK_FILE_PATH="$WORK_DIR/TASK.md"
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

  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "[dry-run] would launch: claude --agent $COORDINATOR --model $MODEL"
    return 0
  fi

  echo "Launching coordinator..."
  echo

  cd "$WORK_DIR"

  if [[ ! -f "$HOME/.nvm/nvm.sh" ]]; then
    echo "ERROR: nvm not found at $HOME/.nvm/nvm.sh"
    return 2
  fi
  # shellcheck disable=SC1091
  source "$HOME/.nvm/nvm.sh"
  nvm use 20

  exec claude \
    --agent "$COORDINATOR" \
    --model "$MODEL" \
    --allowedTools "Read,Edit,Write,Glob,Grep,Bash" \
    "Read TASK.md and execute the task described in it."
}
