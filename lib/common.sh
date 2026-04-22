# shellcheck shell=bash
# Shared helpers sourced by all squads subcommands.
# Expects REPO_ROOT to be set by the caller (the `squads` dispatcher).

: "${REPO_ROOT:?REPO_ROOT must be set before sourcing common.sh}"

# ---- Load .env ----
if [[ -f "$REPO_ROOT/.env" ]]; then
  set -a
  # shellcheck disable=SC1091
  source "$REPO_ROOT/.env"
  set +a
fi

# Resolve a path: if relative, anchor to REPO_ROOT (not the caller's CWD).
_resolve_repo_path() {
  local p="$1"
  [[ "$p" = /* ]] && { echo "$p"; return; }
  (cd "$REPO_ROOT" && cd "$p" 2>/dev/null && pwd) || echo "$REPO_ROOT/$p"
}

# ---- Shared defaults (env wins; callers may still override) ----
: "${REPO_URL:=https://github.com/MinaProtocol/mina.git}"
: "${SQUAD_DIR:=$HOME/work/claude/squads}"
: "${SYNC_BRANCHES:=develop,compatible,master,main}"
: "${DEFAULT_BASE:=origin/develop}"
: "${DEFAULT_MODEL:=opus}"

MAIN_DIR="$(_resolve_repo_path "${MAIN_DIR:-../mina}")"
export MAIN_DIR

AGENTS_DIR="$REPO_ROOT/claude-agents"
SKILLS_DIR="$REPO_ROOT/claude-skills"

# ---- Logging helpers ----
log()  { printf '\n\033[1;34m==>\033[0m %s\n' "$*"; }
ok()   { printf '    \033[32m✓\033[0m %s\n' "$*"; }
warn() { printf '    \033[33m!\033[0m %s\n' "$*"; }
err()  { printf '    \033[31m✗\033[0m %s\n' "$*" >&2; }

have() { command -v "$1" >/dev/null 2>&1; }

# ---- Squad metadata stamp ----
# Written to $WORK_DIR/.claude/squad-meta.json at squad creation time.
# Used by `squads list` and `squads run --continue` to recover kind/PR/base.
write_squad_meta() {
  local work_dir="$1" team="$2" kind="$3" base="$4" start_branch="$5" pr_number="$6" pr_url="$7" model="$8"
  local meta="$work_dir/.claude/squad-meta.json"
  mkdir -p "$(dirname "$meta")"
  python3 - "$meta" "$team" "$kind" "$base" "$start_branch" "$pr_number" "$pr_url" "$model" <<'PY'
import json, sys, datetime
path, team, kind, base, start_branch, pr_number, pr_url, model = sys.argv[1:]
data = {
    "team": team,
    "kind": kind,
    "base": base,
    "start_branch": start_branch or None,
    "pr_number": int(pr_number) if pr_number else None,
    "pr_url": pr_url or None,
    "model": model,
    "created_at": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
}
with open(path, "w") as f:
    json.dump(data, f, indent=2)
PY
}

# Read a single key from squad-meta.json. Prints empty string if missing.
read_squad_meta() {
  local work_dir="$1" key="$2"
  local meta="$work_dir/.claude/squad-meta.json"
  [[ -f "$meta" ]] || { echo ""; return; }
  python3 -c "
import json, sys
try:
    d = json.load(open('$meta'))
    v = d.get('$key', '')
    print('' if v is None else v)
except Exception:
    print('')
"
}

# List all squads under SQUAD_DIR (prints team names, one per line).
list_squads() {
  [[ -d "$SQUAD_DIR" ]] || return 0
  find "$SQUAD_DIR" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' 2>/dev/null | sort
}
