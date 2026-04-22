# shellcheck shell=bash
# squads remove — tear down a specific squad.

cmd_remove_usage() {
cat <<'EOF'
Usage: squads remove <team> [options]

Removes the worktree at $SQUAD_DIR/<team> and deletes its ai/<team> branch
if one exists. Never touches branches that don't match ai/*.

Options:
  --yes, -y   Don't prompt for confirmation.
  -h, --help  Show this help.
EOF
}

cmd_remove() {
  local ASSUME_YES=0
  local TEAM=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --yes|-y) ASSUME_YES=1; shift ;;
      -h|--help) cmd_remove_usage; return 0 ;;
      -*) echo "Unknown arg: $1"; cmd_remove_usage; return 2 ;;
      *) TEAM="$1"; shift ;;
    esac
  done

  if [[ -z "$TEAM" ]]; then
    echo "ERROR: team name required"
    cmd_remove_usage
    return 2
  fi

  local dir="$SQUAD_DIR/$TEAM"
  if [[ ! -d "$dir" ]]; then
    err "Squad not found: $dir"
    return 2
  fi

  local branch="?"
  if [[ -d "$dir/.git" || -f "$dir/.git" ]]; then
    branch="$(git -C "$dir" rev-parse --abbrev-ref HEAD 2>/dev/null || echo '?')"
  fi

  if [[ "$ASSUME_YES" -eq 0 ]]; then
    read -r -p "Remove $TEAM (branch=$branch)? [y/N] " reply
    [[ ! "$reply" =~ ^[Yy] ]] && { echo "Cancelled."; return 0; }
  fi

  if [[ -d "$MAIN_DIR/.git" ]]; then
    git -C "$MAIN_DIR" worktree remove --force "$dir" 2>/dev/null || true
    git -C "$MAIN_DIR" worktree prune
    if [[ "$branch" == ai/* ]] && git -C "$MAIN_DIR" show-ref --verify --quiet "refs/heads/$branch"; then
      git -C "$MAIN_DIR" branch -D "$branch"
      ok "Deleted branch $branch"
    fi
  fi

  # If the worktree remove didn't clean the directory (e.g. it was orphaned),
  # do it ourselves — guarded to stay under SQUAD_DIR.
  if [[ -d "$dir" && "$dir" == "$SQUAD_DIR"/* ]]; then
    rm -rf "$dir"
  fi

  ok "Removed squad: $TEAM"
}
