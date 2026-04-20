#!/usr/bin/env bash
set -euo pipefail

usage() {
cat <<'EOF'
Usage:
  create-agent-team.sh TEAM_NAME [options]

Creates per-role git worktrees (builder/tester/reviewer by default) on branches
ai/<team>/<role>, based on a chosen base ref (default origin/develop). Initializes
a merge-friendly AGENT.md from a selected base template and injects task-specific
content into the Task slot. Optionally spawns WezTerm tabs running `claude`.

Key addition:
- You can disable cloning the canonical repo and instead REQUIRE it already exists,
  while still syncing it with remote refs.

Options:
  --repo-url URL              Git repo URL (default: https://github.com/MinaProtocol/mina.git)
  --main-dir PATH             Canonical repo location (default: ~/work/mina-main)
  --teams-dir PATH            Teams root directory (default: ~/work/mina-teams)
  --base REF                  Base ref to branch from (default: origin/develop).
                              Also used as the merge target for the PR.
                              Overrides the PR's base branch when used with --pr.

  --pr NUMBER|URL             Fetch PR metadata from GitHub via gh. Auto-sets:
                              - --base to origin/<pr-base-branch> (unless --base given)
                              - --start-branch to the PR's head branch
                              - --task to PR summary (unless --task/--task-file/--task-stdin given)
                              - TEAM defaults to port-<pr-number> if not given

  --start-branch REF          Start the builder worktree on this existing branch instead of
                              creating a new one. Useful to resume work on an existing branch.
                              Tester/reviewer still get new branches based off this one.

  --no-clone                  Do NOT clone if main repo missing; error instead.
                              (Useful if cloning is slow and you manage the repo yourself.)

  --sync-branches LIST        Comma-separated branch names to sync from origin before creating worktrees.
                              Default: develop,compatible,master,main
                              This does: git fetch origin <name>:refs/remotes/origin/<name> (for each)
                              and verifies each ref exists.
                              NOTE: This is in addition to the base ref validation.

  --roles LIST                Comma-separated roles (default: builder,tester,reviewer)

  --skills-dir PATH           Shared skills dir to symlink into each worktree at .claude/skills
                              (default: ~/work/claude-skills)

  --templates-dir PATH        Templates dir (default: ~/work/claude-templates)

  --agent-base-kind KIND      Select AGENT base template by kind:
                              - feature (default) -> AGENT.feature.base.md
                              - port              -> AGENT.port.base.md
                              - ci-fix            -> AGENT.ci-fix.base.md
                              - merge-fix         -> AGENT.merge-fix.base.md
  --agent-base PATH           Explicit path to AGENT base template (overrides --agent-base-kind)

  --task TEXT                 Task content string to inject into AGENT.md Task slot
  --task-file PATH            Task content from file to inject
  --task-stdin                Read task content from stdin to inject

  --spawn-wezterm             After creation, start WezTerm and open 1 tab per role, running `claude`
  --wezterm-bin PATH          WezTerm binary (default: wezterm)

  --allowed-tools LIST        Space-separated list of Claude --allowedTools
                              (default: Read Edit Write Glob Grep Bash(git:*) ...)

  --dry-run                   Print actions only (no filesystem/git changes)

Examples:
  # Normal feature team on latest develop
  create-agent-team.sh feat-foo \
    --base origin/develop \
    --spawn-wezterm \
    --task-stdin <<'EOF'
  ### Goal
  Add foo.
  EOF

  # Porting team on latest main, without cloning (repo must already exist)
  create-agent-team.sh port-18575 \
    --agent-base-kind port \
    --base origin/main \
    --no-clone \
    --sync-branches develop,compatible,master,main \
    --spawn-wezterm \
    --task-stdin <<'EOF'
  PR: https://github.com/MinaProtocol/mina/pull/18575
  Target: origin/main
  EOF
EOF
}

# TEAM is the first positional arg, but only if it doesn't look like a flag
TEAM=""
if [[ "${1:-}" != "" && "${1:-}" != --* ]]; then
  TEAM="$1"
  shift
fi

REPO_URL="https://github.com/MinaProtocol/mina.git"
MAIN_DIR="$HOME/work/claude/mina-main"
TEAMS_DIR="$HOME/work/claude/mina-teams"
SKILLS_DIR="$HOME/work/claude/claude-skills"
TEMPLATES_DIR="$HOME/work/claude/claude-templates"

AGENT_BASE_KIND="feature"
AGENT_BASE=""

BASE_REF=""
BASE_REF_EXPLICIT=0
START_BRANCH=""
PR_REF=""
ROLES_CSV=""
ROLES_EXPLICIT=0

TASK_TEXT=""
TASK_FILE=""
TASK_STDIN=0

SPAWN_WEZTERM=0
WEZTERM_BIN="wezterm"

NO_CLONE=0
SYNC_BRANCHES_CSV="develop,compatible,master,main"

CLAUDE_ALLOWED_TOOLS="Read Edit Write Glob Grep Bash"

DRY_RUN=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo-url) REPO_URL="$2"; shift 2 ;;
    --main-dir) MAIN_DIR="$2"; shift 2 ;;
    --teams-dir) TEAMS_DIR="$2"; shift 2 ;;
    --base) BASE_REF="$2"; BASE_REF_EXPLICIT=1; shift 2 ;;
    --start-branch) START_BRANCH="$2"; shift 2 ;;
    --pr) PR_REF="$2"; shift 2 ;;

    --no-clone) NO_CLONE=1; shift ;;

    --sync-branches) SYNC_BRANCHES_CSV="$2"; shift 2 ;;

    --roles) ROLES_CSV="$2"; ROLES_EXPLICIT=1; shift 2 ;;
    --skills-dir) SKILLS_DIR="$2"; shift 2 ;;

    --templates-dir) TEMPLATES_DIR="$2"; shift 2 ;;
    --agent-base-kind) AGENT_BASE_KIND="$2"; shift 2 ;;
    --agent-base) AGENT_BASE="$2"; shift 2 ;;

    --task) TASK_TEXT="$2"; shift 2 ;;
    --task-file) TASK_FILE="$2"; shift 2 ;;
    --task-stdin) TASK_STDIN=1; shift ;;

    --spawn-wezterm) SPAWN_WEZTERM=1; shift ;;
    --wezterm-bin) WEZTERM_BIN="$2"; shift 2 ;;

    --allowed-tools) CLAUDE_ALLOWED_TOOLS="$2"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown arg: $1"; usage; exit 2 ;;
  esac
done

# ---- Resolve --pr metadata ----
if [[ -n "$PR_REF" ]]; then
  echo "Fetching PR metadata for: $PR_REF"

  # Extract repo from REPO_URL for gh (owner/repo), stripping .git suffix
  GH_REPO="$(echo "$REPO_URL" | sed -E 's#.*[:/]([^/]+/[^/]+)$#\1#; s#\.git$##')"

  PR_JSON="$(gh pr view "$PR_REF" --repo "$GH_REPO" \
    --json headRefName,baseRefName,title,url,number,body)" || {
    echo "ERROR: Failed to fetch PR metadata for: $PR_REF"
    exit 2
  }

  PR_NUMBER="$(echo "$PR_JSON" | python3 -c "import sys,json; print(json.load(sys.stdin)['number'])")"
  PR_HEAD="$(echo "$PR_JSON" | python3 -c "import sys,json; print(json.load(sys.stdin)['headRefName'])")"
  PR_BASE="$(echo "$PR_JSON" | python3 -c "import sys,json; print(json.load(sys.stdin)['baseRefName'])")"
  PR_TITLE="$(echo "$PR_JSON" | python3 -c "import sys,json; print(json.load(sys.stdin)['title'])")"
  PR_URL="$(echo "$PR_JSON" | python3 -c "import sys,json; print(json.load(sys.stdin)['url'])")"

  # Default TEAM name based on agent kind if not provided
  if [[ -z "$TEAM" ]]; then
    case "$AGENT_BASE_KIND" in
      ci-fix)    TEAM="ci-fix-$PR_NUMBER" ;;
      merge-fix) TEAM="merge-fix-$PR_NUMBER" ;;
      port)      TEAM="port-$PR_NUMBER" ;;
      *)         TEAM="team-$PR_NUMBER" ;;
    esac
  fi

  # Default --base to PR's base branch (unless explicitly overridden)
  if [[ "$BASE_REF_EXPLICIT" -eq 0 ]]; then
    BASE_REF="origin/$PR_BASE"
  fi

  # Default --start-branch to PR's head branch
  if [[ -z "$START_BRANCH" ]]; then
    START_BRANCH="$PR_HEAD"
  fi

  # Default task content from PR (unless user provided --task/--task-file/--task-stdin)
  sources=0
  [[ -n "$TASK_TEXT" ]] && sources=$((sources+1))
  [[ -n "$TASK_FILE" ]] && sources=$((sources+1))
  [[ "$TASK_STDIN" -eq 1 ]] && sources=$((sources+1))
  if [[ "$sources" -eq 0 ]]; then
    case "$AGENT_BASE_KIND" in
      ci-fix)
        TASK_TEXT="### CI failure to fix
- PR: $PR_URL
- Title: $PR_TITLE
- Branch: $PR_HEAD
- Target branch: $BASE_REF

### Definition of done
- All CI jobs pass (except changelog)
- Fixes are minimal and focused
- No unrelated changes introduced"
        ;;
      merge-fix)
        # Determine conflicting branches based on PR target
        CONFLICT_BRANCHES=""
        case "$PR_BASE" in
          master|main) CONFLICT_BRANCHES="compatible, develop" ;;
          compatible)  CONFLICT_BRANCHES="develop" ;;
          *)           CONFLICT_BRANCHES="(unknown — check merge-cleanly CI job)" ;;
        esac
        TASK_TEXT="### PR with merge conflicts
- Original PR: $PR_URL
- Title: $PR_TITLE
- Source branch: $PR_HEAD
- Target branch: $PR_BASE
- Conflicting branches: $CONFLICT_BRANCHES

### Definition of done
- Port PRs created for each conflicting branch
- All port PRs pass CI (except changelog)
- Conflict resolutions are minimal and correct"
        ;;
      *)
        TASK_TEXT="### PR to port
- URL: $PR_URL
- Title: $PR_TITLE
- Source branch: $PR_HEAD
- Target mainline: $BASE_REF

### Notes
- Mechanical port only; record conflicts + decisions."
        ;;
    esac
  fi

  echo "  PR #$PR_NUMBER: $PR_TITLE"
  echo "  Head: $PR_HEAD -> Base: $BASE_REF"
fi

# Default BASE_REF if still unset
if [[ -z "$BASE_REF" ]]; then
  BASE_REF="origin/develop"
fi

if [[ -z "$TEAM" ]]; then
  echo "ERROR: TEAM_NAME required (or use --pr to auto-derive it)"
  usage
  exit 2
fi

# Validate task source selection
sources=0
[[ -n "$TASK_TEXT" ]] && sources=$((sources+1))
[[ -n "$TASK_FILE" ]] && sources=$((sources+1))
[[ "$TASK_STDIN" -eq 1 ]] && sources=$((sources+1))
if [[ "$sources" -gt 1 ]]; then
  echo "ERROR: Use only one of --task, --task-file, --task-stdin"
  exit 2
fi
if [[ -n "$TASK_FILE" && ! -f "$TASK_FILE" ]]; then
  echo "ERROR: --task-file not found: $TASK_FILE"
  exit 2
fi
# Resolve to absolute path before any cd
if [[ -n "$TASK_FILE" ]]; then
  TASK_FILE="$(cd "$(dirname "$TASK_FILE")" && pwd)/$(basename "$TASK_FILE")"
fi

# Resolve agent base template path
if [[ -z "$AGENT_BASE" ]]; then
  case "$AGENT_BASE_KIND" in
    feature) AGENT_BASE="$TEMPLATES_DIR/AGENT.feature.base.md" ;;
    port)    AGENT_BASE="$TEMPLATES_DIR/AGENT.port.base.md" ;;
    ci-fix)    AGENT_BASE="$TEMPLATES_DIR/AGENT.ci-fix.base.md" ;;
    merge-fix) AGENT_BASE="$TEMPLATES_DIR/AGENT.merge-fix.base.md" ;;
    *)
      echo "ERROR: Unknown --agent-base-kind: $AGENT_BASE_KIND (use feature|port|ci-fix|merge-fix)"
      exit 2
      ;;
  esac
fi

TEAM_DIR="$TEAMS_DIR/$TEAM"

# Default roles based on agent kind (unless --roles was explicit)
if [[ "$ROLES_EXPLICIT" -eq 0 ]]; then
  case "$AGENT_BASE_KIND" in
    port)      ROLES_CSV="builder,monitor,reviewer" ;;
    ci-fix)    ROLES_CSV="fixer,monitor,reviewer" ;;
    merge-fix) ROLES_CSV="merger,monitor,reviewer" ;;
    *)         ROLES_CSV="builder,tester,monitor,reviewer" ;;
  esac
fi

IFS=',' read -r -a ROLES <<< "$ROLES_CSV"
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

echo "Team:            $TEAM"
echo "Team dir:        $TEAM_DIR"
echo "Main dir:        $MAIN_DIR"
echo "Base ref:        $BASE_REF"
echo "Start branch:    ${START_BRANCH:-(new)}"
echo "Roles:           $ROLES_CSV"
echo "No-clone:        $NO_CLONE"
echo "Sync branches:   $SYNC_BRANCHES_CSV"
echo "Agent base:      $AGENT_BASE"
echo "Spawn WezTerm:   $SPAWN_WEZTERM"
echo

run mkdir -p "$TEAMS_DIR"
run mkdir -p "$TEAM_DIR"

# Canonical repo presence / clone
if [[ ! -d "$MAIN_DIR/.git" ]]; then
  if [[ "$NO_CLONE" -eq 1 ]]; then
    echo "ERROR: Canonical repo missing at $MAIN_DIR and --no-clone was set."
    echo "Create it once manually, e.g.: git clone \"$REPO_URL\" \"$MAIN_DIR\""
    exit 2
  fi
  run mkdir -p "$(dirname "$MAIN_DIR")"
  run git clone "$REPO_URL" "$MAIN_DIR"
fi

# Sync canonical repo
# - Prune stale refs
# - Explicitly fetch the important mainline branches you care about
git_in "$MAIN_DIR" fetch origin --prune

for b in "${SYNC_BRANCHES[@]}"; do
  # Fetch the branch explicitly into refs/remotes/origin/<branch>
  git_in "$MAIN_DIR" fetch origin "$b:refs/remotes/origin/$b"
done

# Validate base ref exists (when not dry-run)
if [[ "$DRY_RUN" -eq 0 ]]; then
  # Validate explicitly synced branches exist
  for b in "${SYNC_BRANCHES[@]}"; do
    if ! (cd "$MAIN_DIR" && git rev-parse --verify -q "refs/remotes/origin/$b" >/dev/null); then
      echo "ERROR: Expected remote-tracking ref missing: refs/remotes/origin/$b"
      echo "Hint: branch '$b' may not exist on origin, or you need a different remote."
      exit 2
    fi
  done

  # Validate BASE_REF exists
  if ! (cd "$MAIN_DIR" && git rev-parse --verify -q "$BASE_REF" >/dev/null); then
    echo "ERROR: Base ref not found: $BASE_REF"
    echo "Hint: try --base origin/main or origin/develop (or adjust --sync-branches)."
    exit 2
  fi
fi

# Resolve branch names per role
# When --start-branch is set, the primary role works directly on that branch.
# Primary role: "builder" for most kinds, "fixer" for ci-fix.
# Other roles get ai/$TEAM/$role branches based off the same point.
branch_for_role() {
  local role="$1"
  local is_primary=0
  case "$role" in
    builder|fixer|merger) is_primary=1 ;;
  esac
  if [[ "$is_primary" -eq 1 && -n "$START_BRANCH" ]]; then
    echo "$START_BRANCH"
  else
    echo "ai/$TEAM/$role"
  fi
}

PR_BRANCH="$(branch_for_role builder)"

# Clean up existing worktrees/branches if present
for role in "${ROLES[@]}"; do
  WT_DIR="$TEAM_DIR/$role"
  BRANCH="$(branch_for_role "$role")"

  if [[ -d "$WT_DIR" ]]; then
    echo "Removing existing worktree: $WT_DIR"
    git_in "$MAIN_DIR" worktree remove --force "$WT_DIR"
  fi

  # Only delete ai/* branches we created; never delete the PR's own branch
  if [[ "$DRY_RUN" -eq 0 && "$BRANCH" == ai/* ]]; then
    if (cd "$MAIN_DIR" && git show-ref --verify --quiet "refs/heads/$BRANCH"); then
      echo "Removing existing branch: $BRANCH"
      git_in "$MAIN_DIR" branch -D "$BRANCH"
    fi
  fi
done

# Fetch start branch if needed
if [[ -n "$START_BRANCH" ]]; then
  git_in "$MAIN_DIR" fetch origin "$START_BRANCH"
fi

# Create worktrees
for role in "${ROLES[@]}"; do
  WT_DIR="$TEAM_DIR/$role"
  BRANCH="$(branch_for_role "$role")"

  if [[ ( "$role" == "builder" || "$role" == "fixer" || "$role" == "merger" ) && -n "$START_BRANCH" ]]; then
    # Check out the existing branch directly (local tracking branch)
    git_in "$MAIN_DIR" worktree add "$WT_DIR" -B "$BRANCH" "origin/$START_BRANCH"
  else
    # New branch based off start branch tip or base ref
    local_base="$BASE_REF"
    if [[ -n "$START_BRANCH" ]]; then
      local_base="origin/$START_BRANCH"
    fi
    git_in "$MAIN_DIR" worktree add "$WT_DIR" -b "$BRANCH" "$local_base"
  fi
done

# Shared AGENT.md lives in the team directory, symlinked into each worktree
AGENT_TARGET="$TEAM_DIR/AGENT.md"

write_fallback_agent_base() {
  cat > "$AGENT_TARGET" <<'EOF'
# Agent Handoff

## Status
BUILDER_STARTED

## Lifecycle
- Builder ends with:  READY_FOR_TESTER
- Tester ends with:   READY_FOR_REVIEW
- Reviewer ends with: READY_FOR_PR

## Task
<!-- TASK_CONTENT_START -->
<!-- TASK_CONTENT_END -->
EOF
}

inject_task_into_agent_md() {
  python3 - "$AGENT_TARGET" <<'PY'
import os, re, sys
agent_path = sys.argv[1]
task = os.environ.get("TASK_PAYLOAD", "")
with open(agent_path, "r", encoding="utf-8") as f:
  s = f.read()
pat = re.compile(r"<!--\s*TASK_CONTENT_START\s*-->.*?<!--\s*TASK_CONTENT_END\s*-->", re.S)
replacement = "<!-- TASK_CONTENT_START -->\n" + task.rstrip() + "\n<!-- TASK_CONTENT_END -->"
if not pat.search(s):
  s = s.rstrip() + "\n\n## Task\n" + replacement + "\n"
else:
  s = pat.sub(replacement, s, count=1)
with open(agent_path, "w", encoding="utf-8") as f:
  f.write(s)
PY
}

if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "[dry-run] would create AGENT.md at $AGENT_TARGET"
else
  mkdir -p "$(dirname "$AGENT_TARGET")"
  if [[ -f "$AGENT_BASE" ]]; then
    cp "$AGENT_BASE" "$AGENT_TARGET"
  else
    write_fallback_agent_base
  fi

  TASK_PAYLOAD=""
  if [[ "$TASK_STDIN" -eq 1 ]]; then
    TASK_PAYLOAD="$(cat)"
  elif [[ -n "$TASK_FILE" ]]; then
    TASK_PAYLOAD="$(cat "$TASK_FILE")"
  elif [[ -n "$TASK_TEXT" ]]; then
    TASK_PAYLOAD="$TASK_TEXT"
  fi

  if [[ -n "$TASK_PAYLOAD" ]]; then
    export TASK_PAYLOAD
    inject_task_into_agent_md
    unset TASK_PAYLOAD
  fi
fi

# Symlink shared AGENT.md into each worktree
for role in "${ROLES[@]}"; do
  run ln -sfn "$AGENT_TARGET" "$TEAM_DIR/$role/AGENT.md"
done

# Link skills into each worktree
for role in "${ROLES[@]}"; do
  WT_DIR="$TEAM_DIR/$role"
  run mkdir -p "$WT_DIR/.claude"
  if [[ -d "$SKILLS_DIR" ]]; then
    run ln -sfn "$SKILLS_DIR" "$WT_DIR/.claude/skills"
  fi
done

echo
echo "Team created: $TEAM_DIR"
echo "AGENT.md: $AGENT_TARGET"
echo

# ---- Role prompt mapping ----
role_prompt() {
  local role="$1"
  local kind="$AGENT_BASE_KIND"

  local pr_branch="$PR_BRANCH"
  local merge_hint="The PR branch is $pr_branch. To integrate builder work: git fetch origin && git merge origin/$pr_branch."

  case "$kind" in
    port)
      case "$role" in
        builder)  echo "Read AGENT.md to understand the task, then run /port-old-pr. Your branch ($pr_branch) is the PR branch. When done, set Status to READY_FOR_MONITOR and push." ;;
        monitor)  echo "Read AGENT.md to understand the task. Poll AGENT.md until Status is READY_FOR_MONITOR. Then run /ci-monitor to trigger CI on PR branch ($pr_branch) and watch until green." ;;
        reviewer) echo "Read AGENT.md to understand the task. Poll AGENT.md until Status is READY_FOR_REVIEW. $merge_hint Then run /pr-self-review." ;;
        *)        echo "Read AGENT.md to understand your role and the task" ;;
      esac
      ;;
    ci-fix)
      case "$role" in
        fixer)    echo "Read AGENT.md to understand the task, then run /ci-fix. Your branch ($pr_branch) is the PR branch. When done, set Status to READY_FOR_MONITOR and push." ;;
        monitor)  echo "Read AGENT.md to understand the task. Poll AGENT.md until Status is READY_FOR_MONITOR. Then run /ci-monitor to trigger CI and watch until green." ;;
        reviewer) echo "Read AGENT.md to understand the task. Poll AGENT.md until Status is READY_FOR_REVIEW. $merge_hint Then run /pr-self-review." ;;
        *)        echo "Read AGENT.md to understand your role and the task" ;;
      esac
      ;;
    merge-fix)
      case "$role" in
        merger)   echo "Read AGENT.md to understand the task, then run /merge-conflict-fix. Your branch ($pr_branch) is the original PR branch. Create port branches for each conflicting target, push them, and create PRs. When done, set Status to READY_FOR_MONITOR." ;;
        monitor)  echo "Read AGENT.md to understand the task. Poll AGENT.md until Status is READY_FOR_MONITOR. Then run /ci-monitor on each port PR listed in Merger Notes. Watch until all are green." ;;
        reviewer) echo "Read AGENT.md to understand the task. Poll AGENT.md until Status is READY_FOR_REVIEW. Review all port PRs for correctness. Then run /pr-self-review." ;;
        *)        echo "Read AGENT.md to understand your role and the task" ;;
      esac
      ;;
    feature)
      case "$role" in
        builder)  echo "Read AGENT.md to understand the task, then implement the feature described in the Task section. Your branch ($pr_branch) is the PR branch." ;;
        tester)   echo "Read AGENT.md to understand the task. Poll AGENT.md until Status is READY_FOR_TESTER. $merge_hint Then run /tester-handoff. Cherry-pick any new commits (e.g. tests) back to $pr_branch." ;;
        monitor)  echo "Read AGENT.md to understand the task. Poll AGENT.md until Status is READY_FOR_MONITOR. Then run /ci-monitor to trigger CI on PR branch ($pr_branch) and watch until green." ;;
        reviewer) echo "Read AGENT.md to understand the task. Poll AGENT.md until Status is READY_FOR_REVIEW. $merge_hint Then run /pr-self-review." ;;
        *)        echo "Read AGENT.md to understand your role and the task" ;;
      esac
      ;;
    *)
      echo "Read AGENT.md to understand your role and the task"
      ;;
  esac
}

# ---- Write per-role launcher scripts ----
write_launcher() {
  local role="$1"
  local wt_dir="$TEAM_DIR/$role"
  local prompt
  prompt="$(role_prompt "$role")"
  local launcher="$wt_dir/.claude/launch-claude.sh"

  # Build quoted --allowedTools arguments (disable globbing to preserve *)
  local tools_args=""
  set -f
  for tool in $CLAUDE_ALLOWED_TOOLS; do
    tools_args+=" \"$tool\""
  done
  set +f

  cat > "$launcher" <<LAUNCH
#!/usr/bin/env bash
source "\$HOME/.nvm/nvm.sh"
nvm use 20
claude --allowedTools${tools_args} -- "$prompt"
LAUNCH
  chmod +x "$launcher"
}

# ---- WezTerm spawning ----
spawn_wezterm_tabs() {
  local first_role="${ROLES[0]}"
  local first_dir="$TEAM_DIR/$first_role"

  # Write launcher scripts for all roles
  for role in "${ROLES[@]}"; do
    write_launcher "$role"
  done

  # Ensure WezTerm mux is running
  if ! "$WEZTERM_BIN" cli list >/dev/null 2>&1; then
    "$WEZTERM_BIN" start --cwd /tmp >/dev/null 2>&1 &
    local retries=0
    while ! "$WEZTERM_BIN" cli list >/dev/null 2>&1; do
      retries=$((retries + 1))
      if [[ "$retries" -ge 20 ]]; then
        echo "ERROR: WezTerm mux socket not available after 10s"
        return 1
      fi
      sleep 0.5
    done
  fi

  # Spawn first tab in a new window
  local first_pane_id
  first_pane_id="$("$WEZTERM_BIN" cli spawn --new-window --cwd "$first_dir" -- /bin/bash -lic "$first_dir/.claude/launch-claude.sh; exec bash")"
  "$WEZTERM_BIN" cli set-tab-title --pane-id "$first_pane_id" "$TEAM/$first_role"

  # Get the window ID so remaining tabs go into the same window
  local window_id
  window_id="$("$WEZTERM_BIN" cli list --format json | python3 -c "
import sys, json
for p in json.load(sys.stdin):
    if p['pane_id'] == $first_pane_id:
        print(p['window_id'])
        break
")"

  for role in "${ROLES[@]}"; do
    if [[ "$role" == "$first_role" ]]; then
      continue
    fi
    local pane_id wt_dir
    wt_dir="$TEAM_DIR/$role"
    pane_id="$("$WEZTERM_BIN" cli spawn --window-id "$window_id" --cwd "$wt_dir" -- /bin/bash -lic "$wt_dir/.claude/launch-claude.sh; exec bash")"
    "$WEZTERM_BIN" cli set-tab-title --pane-id "$pane_id" "$TEAM/$role"
  done
}

if [[ "$SPAWN_WEZTERM" -eq 1 ]]; then
  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "[dry-run] would spawn WezTerm tabs for roles: $ROLES_CSV"
  else
    spawn_wezterm_tabs
    echo "Spawned WezTerm window + tabs for team: $TEAM"
  fi
fi

echo "PR branch:  $PR_BRANCH"
echo "All branches:"
for role in "${ROLES[@]}"; do
  echo "  $(branch_for_role "$role")"
done
