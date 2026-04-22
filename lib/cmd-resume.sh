# shellcheck shell=bash
# squads resume — resume a squad's last Claude session.

cmd_resume_usage() {
cat <<'EOF'
Usage: squads resume <team> [options]

cd's into $SQUAD_DIR/<team> and execs `claude --continue` there, picking up
the most recent session for that CWD.

Options:
  --pick           Use `claude --resume` instead — show an interactive picker
                   of all past sessions for the worktree.
  --session ID     Resume a specific session ID (claude --resume <ID>).
  --model MODEL    Override model for the resumed session.
  -h, --help       Show this help.

Session files live at ~/.claude/projects/<encoded-worktree-path>/*.jsonl.
Tip: `squads list` shows how many sessions each squad has.
EOF
}

cmd_resume() {
  local TEAM=""
  local MODE="continue"
  local SESSION_ID=""
  local MODEL=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --pick) MODE="resume"; shift ;;
      --session) MODE="resume-id"; SESSION_ID="$2"; shift 2 ;;
      --model) MODEL="$2"; shift 2 ;;
      -h|--help) cmd_resume_usage; return 0 ;;
      -*) echo "Unknown arg: $1"; cmd_resume_usage; return 2 ;;
      *) TEAM="$1"; shift ;;
    esac
  done

  if [[ -z "$TEAM" ]]; then
    echo "ERROR: team name required"
    cmd_resume_usage
    return 2
  fi

  local dir="$SQUAD_DIR/$TEAM"
  if [[ ! -d "$dir" ]]; then
    err "Squad not found: $dir"
    return 2
  fi

  cd "$dir"

  if [[ -f "$HOME/.nvm/nvm.sh" ]]; then
    # shellcheck disable=SC1091
    source "$HOME/.nvm/nvm.sh"
    nvm use 20 >/dev/null 2>&1 || true
  fi

  local -a args=()
  case "$MODE" in
    continue)  args+=(--continue) ;;
    resume)    args+=(--resume) ;;
    resume-id) args+=(--resume "$SESSION_ID") ;;
  esac
  [[ -n "$MODEL" ]] && args+=(--model "$MODEL")

  echo "Resuming squad: $TEAM ($dir)"
  exec claude "${args[@]}"
}
