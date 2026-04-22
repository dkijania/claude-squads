#!/usr/bin/env bash
set -euo pipefail

# Nightly CI watcher — run via cron daily after 7:00 UTC
#
# Crontab entry (run at 7:15 UTC daily):
#   15 7 * * * /path/to/claude-squads/run-nightly-watch.sh >> /path/to/nightly-reports/cron.log 2>&1
#
# Manual run:
#   ./run-nightly-watch.sh [--dry-run]

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

# ---- Load .env ----
if [[ -f "$SCRIPT_DIR/.env" ]]; then
  set -a
  # shellcheck disable=SC1091
  source "$SCRIPT_DIR/.env"
  set +a
fi

_resolve_repo_path() {
  local p="$1"
  [[ "$p" = /* ]] && { echo "$p"; return; }
  (cd "$SCRIPT_DIR" && cd "$p" 2>/dev/null && pwd) || echo "$SCRIPT_DIR/$p"
}

MAIN_DIR="$(_resolve_repo_path "${MAIN_DIR:-../mina}")"
SQUAD_DIR="${SQUAD_DIR:-$HOME/work/claude/squads}"
REPORTS_DIR="${REPORTS_DIR:-$HOME/work/claude/nightly-reports}"
AGENTS_DIR="$SCRIPT_DIR/claude-agents"
SKILLS_DIR="$SCRIPT_DIR/claude-skills"
MODEL="${DEFAULT_MODEL:-opus}"
BK_ORG="${BK_ORG:-o-1-labs-2}"
BK_NIGHTLY_PIPELINES_CSV="${BK_NIGHTLY_PIPELINES:-mina-mainline-branches-nightlies,mina-end-to-end-nightlies}"
SYNC_BRANCHES_CSV="${SYNC_BRANCHES:-develop,compatible,master,main}"
DEFAULT_BASE="${DEFAULT_BASE:-origin/develop}"
DRY_RUN=0

if ! command -v bk >/dev/null 2>&1; then
  echo "ERROR: bk CLI not found. Install with ./squads setup or see https://github.com/buildkite/cli"
  exit 2
fi

if ! bk api /user >/dev/null 2>&1; then
  echo "ERROR: bk not configured. Run: bk configure"
  exit 2
fi

DATE="$(date -u +%Y-%m-%d)"
TEAM="nightly-$DATE"
WORK_DIR="$SQUAD_DIR/$TEAM"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) DRY_RUN=1; shift ;;
    --model) MODEL="$2"; shift 2 ;;
    -h|--help)
      echo "Usage: run-nightly-watch.sh [--dry-run] [--model MODEL]"
      echo ""
      echo "Checks today's Buildkite nightly CI results and fixes failures."
      echo "Designed to run via cron at 7:15 UTC daily."
      exit 0
      ;;
    *) echo "Unknown arg: $1"; exit 2 ;;
  esac
done

echo "============================================"
echo "Nightly CI Watcher — $DATE"
echo "============================================"
echo ""

# ---- Quick pre-check: are there any failures worth investigating? ----
IFS=',' read -r -a PIPELINES <<< "$BK_NIGHTLY_PIPELINES_CSV"

HAS_FAILURES=0
for pipeline in "${PIPELINES[@]}"; do
  FAILED_COUNT=$(bk api "/pipelines/$pipeline/builds?per_page=1" 2>/dev/null | \
    python3 -c "
import sys, json
builds = json.load(sys.stdin)
if not builds:
    print(0)
    sys.exit()
b = builds[0]
created = b.get('created_at','')[:10]
today = '$DATE'
if created != today:
    print(0)
    sys.exit()
failed = [j for j in b.get('jobs',[]) if j.get('state') == 'failed' and 'changelog' not in j.get('name','').lower()]
print(len(failed))
" 2>/dev/null || echo "0")

  echo "$pipeline: $FAILED_COUNT failures today"
  if [[ "$FAILED_COUNT" -gt 0 ]]; then
    HAS_FAILURES=1
  fi
done

echo ""

if [[ "$HAS_FAILURES" -eq 0 ]]; then
  echo "All nightlies green (or no builds today). Nothing to do."
  mkdir -p "$REPORTS_DIR"
  echo "# Nightly Report — $DATE" > "$REPORTS_DIR/$DATE.md"
  echo "" >> "$REPORTS_DIR/$DATE.md"
  echo "Status: ALL_GREEN" >> "$REPORTS_DIR/$DATE.md"
  echo "No failures found in today's nightly builds." >> "$REPORTS_DIR/$DATE.md"
  exit 0
fi

if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "[dry-run] Would launch squad '$TEAM' to investigate failures."
  exit 0
fi

# ---- Ensure canonical repo is up to date ----
if [[ ! -d "$MAIN_DIR/.git" ]]; then
  echo "ERROR: Canonical repo missing at $MAIN_DIR"
  exit 2
fi

git -C "$MAIN_DIR" fetch origin --prune
IFS=',' read -r -a SYNC_BRANCHES_ARR <<< "$SYNC_BRANCHES_CSV"
for b in "${SYNC_BRANCHES_ARR[@]}"; do
  git -C "$MAIN_DIR" fetch origin "$b:refs/remotes/origin/$b" 2>/dev/null || true
done

# ---- Clean up previous nightly worktree ----
if [[ -d "$WORK_DIR" ]]; then
  git -C "$MAIN_DIR" worktree remove --force "$WORK_DIR" 2>/dev/null || true
fi

BRANCH="ai/$TEAM"
if git -C "$MAIN_DIR" show-ref --verify --quiet "refs/heads/$BRANCH" 2>/dev/null; then
  git -C "$MAIN_DIR" branch -D "$BRANCH"
fi

# ---- Create worktree ----
mkdir -p "$SQUAD_DIR"
git -C "$MAIN_DIR" worktree add "$WORK_DIR" -b "$BRANCH" "$DEFAULT_BASE"

# ---- Link agents, skills, and settings ----
mkdir -p "$WORK_DIR/.claude/agents"
for f in "$AGENTS_DIR"/*.md; do
  cp "$f" "$WORK_DIR/.claude/agents/"
done
if [[ -d "$SKILLS_DIR" ]]; then
  ln -sfn "$SKILLS_DIR" "$WORK_DIR/.claude/skills"
fi
if [[ -f "$SCRIPT_DIR/claude-settings.json" ]]; then
  cp "$SCRIPT_DIR/claude-settings.json" "$WORK_DIR/.claude/settings.json"
fi

# ---- Write task ----
mkdir -p "$REPORTS_DIR"

PIPELINES_MD="$(printf -- "- %s\n" "${PIPELINES[@]}")"
cat > "$WORK_DIR/TASK.md" <<EOF
# Nightly CI Triage — $DATE

Check today's Buildkite nightly CI results and fix any failures.

## Pipelines to check
$PIPELINES_MD

## Buildkite access
- Use the \`bk\` CLI (already authenticated via \`bk configure\`).
- Org: $BK_ORG
- Raw REST calls: \`bk api "/pipelines/<pipeline>/builds?per_page=1"\`

## Instructions
1. Fetch today's builds from each pipeline
2. Identify failed jobs (ignore changelog)
3. Analyze failure logs
4. Fix actionable failures (create branches from the failing branch, not develop)
5. Create PRs for fixes
6. Write report to $REPORTS_DIR/$DATE.md
EOF

echo "Task written to: $WORK_DIR/TASK.md"
echo ""
echo "Squad ready: $WORK_DIR"
echo "Branch: $BRANCH"
echo ""

# ---- Launch ----
echo "Launching nightly coordinator..."
echo ""

cd "$WORK_DIR"

if [[ ! -f "$HOME/.nvm/nvm.sh" ]]; then
  echo "ERROR: nvm not found at $HOME/.nvm/nvm.sh"
  exit 2
fi
source "$HOME/.nvm/nvm.sh"
nvm use 20

exec claude \
  --agent "coordinator-nightly" \
  --model "$MODEL" \
  --allowedTools "Read,Edit,Write,Glob,Grep,Bash" \
  "Read TASK.md and execute the task described in it."
