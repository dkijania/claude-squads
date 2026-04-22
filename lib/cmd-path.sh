# shellcheck shell=bash
# squads path — print the absolute path of a squad's worktree.

cmd_path_usage() {
cat <<'EOF'
Usage: squads path <team>

Prints the absolute path of a squad's worktree. Useful in shell aliases:
    cd "$(squads path my-team)"
EOF
}

cmd_path() {
  local TEAM="${1:-}"
  case "$TEAM" in
    -h|--help) cmd_path_usage; return 0 ;;
    "") cmd_path_usage; return 2 ;;
  esac
  local dir="$SQUAD_DIR/$TEAM"
  if [[ ! -d "$dir" ]]; then
    echo "Squad not found: $dir" >&2
    return 2
  fi
  echo "$dir"
}
