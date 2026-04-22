# shellcheck shell=bash
# squads list — show all squads with branch / kind / status.

cmd_list_usage() {
cat <<'EOF'
Usage: squads list [options]

Options:
  --json    Emit JSON instead of a table.
  -h        Show this help.
EOF
}

# Encode a filesystem path to the form Claude Code uses under
# ~/.claude/projects/ — each "/" is replaced with "-".
_encode_project_path() {
  echo "${1//\//-}"
}

_format_age() {
  local epoch="$1"
  local now
  now="$(date +%s)"
  local diff=$(( now - epoch ))
  if   (( diff < 60 ));     then echo "${diff}s"
  elif (( diff < 3600 ));   then echo "$(( diff / 60 ))m"
  elif (( diff < 86400 ));  then echo "$(( diff / 3600 ))h"
  else echo "$(( diff / 86400 ))d"
  fi
}

cmd_list() {
  local json=0
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --json) json=1; shift ;;
      -h|--help) cmd_list_usage; return 0 ;;
      *) echo "Unknown arg: $1"; cmd_list_usage; return 2 ;;
    esac
  done

  if [[ ! -d "$SQUAD_DIR" ]]; then
    [[ "$json" -eq 1 ]] && echo "[]" || echo "No squads directory: $SQUAD_DIR"
    return 0
  fi

  local teams
  teams="$(list_squads)"
  if [[ -z "$teams" ]]; then
    [[ "$json" -eq 1 ]] && echo "[]" || echo "No squads under $SQUAD_DIR"
    return 0
  fi

  if [[ "$json" -eq 1 ]]; then
    printf '['
    local first=1
    while IFS= read -r team; do
      local dir="$SQUAD_DIR/$team"
      local branch="?" kind="-" pr="-" status="?" age="?" sessions=0
      [[ -d "$dir/.git" || -f "$dir/.git" ]] && \
        branch="$(git -C "$dir" rev-parse --abbrev-ref HEAD 2>/dev/null || echo '?')"
      kind="$(read_squad_meta "$dir" kind)"; kind="${kind:--}"
      pr="$(read_squad_meta "$dir" pr_number)"; pr="${pr:--}"
      local created; created="$(read_squad_meta "$dir" created_at)"
      if [[ -n "$created" ]]; then
        age="$(_format_age "$(date -d "$created" +%s 2>/dev/null || echo 0)")"
      elif [[ -e "$dir/TASK.md" ]]; then
        age="$(_format_age "$(stat -c %Y "$dir/TASK.md" 2>/dev/null || echo 0)")"
      fi
      if [[ -d "$dir/.git" || -f "$dir/.git" ]]; then
        if [[ -n "$(git -C "$dir" status --porcelain 2>/dev/null)" ]]; then
          status="dirty"
        else
          status="clean"
        fi
      fi
      local encoded; encoded="$(_encode_project_path "$dir")"
      local sess_dir="$HOME/.claude/projects/$encoded"
      [[ -d "$sess_dir" ]] && sessions=$(find "$sess_dir" -maxdepth 1 -name '*.jsonl' 2>/dev/null | wc -l)

      [[ $first -eq 0 ]] && printf ','
      first=0
      printf '{"team":"%s","branch":"%s","kind":"%s","pr":"%s","age":"%s","status":"%s","sessions":%d,"path":"%s"}' \
        "$team" "$branch" "$kind" "$pr" "$age" "$status" "$sessions" "$dir"
    done <<< "$teams"
    printf ']\n'
    return 0
  fi

  # Table form — built as tab-separated rows then aligned with `column -t`.
  {
    printf 'TEAM\tBRANCH\tKIND\tPR\tAGE\tSTATUS\tSESSIONS\n'
    while IFS= read -r team; do
      local dir="$SQUAD_DIR/$team"
      local branch="?" kind="-" pr="-" status="?" age="?" sessions=0
      if [[ -d "$dir/.git" || -f "$dir/.git" ]]; then
        branch="$(git -C "$dir" rev-parse --abbrev-ref HEAD 2>/dev/null || echo '?')"
      fi
      kind="$(read_squad_meta "$dir" kind)"; kind="${kind:--}"
      pr="$(read_squad_meta "$dir" pr_number)"; pr="${pr:--}"
      local created; created="$(read_squad_meta "$dir" created_at)"
      if [[ -n "$created" ]]; then
        age="$(_format_age "$(date -d "$created" +%s 2>/dev/null || echo 0)")"
      elif [[ -e "$dir/TASK.md" ]]; then
        age="$(_format_age "$(stat -c %Y "$dir/TASK.md" 2>/dev/null || echo 0)")"
      fi
      if [[ -d "$dir/.git" || -f "$dir/.git" ]]; then
        if [[ -n "$(git -C "$dir" status --porcelain 2>/dev/null)" ]]; then
          status="dirty"
        else
          status="clean"
        fi
      else
        status="no-git"
      fi
      local encoded; encoded="$(_encode_project_path "$dir")"
      local sess_dir="$HOME/.claude/projects/$encoded"
      [[ -d "$sess_dir" ]] && sessions=$(find "$sess_dir" -maxdepth 1 -name '*.jsonl' 2>/dev/null | wc -l)

      printf '%s\t%s\t%s\t%s\t%s\t%s\t%d\n' \
        "$team" "$branch" "$kind" "$pr" "$age" "$status" "$sessions"
    done <<< "$teams"
  } | column -t -s $'\t'
}
