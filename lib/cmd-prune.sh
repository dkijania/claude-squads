# shellcheck shell=bash
# squads prune — remove stale squad worktrees.

cmd_prune_usage() {
cat <<'EOF'
Usage: squads prune [options]

Removes squad worktrees under $SQUAD_DIR. Always prunes git-stale worktrees
(where the tracked metadata in the canonical repo is gone). Additional filters:

Options:
  --dry-run           Show what would be removed, make no changes.
  --older-than DAYS   Only prune squads whose TASK.md is older than DAYS days.
  --merged            Only prune squads whose HEAD is reachable from origin/<base>
                      (i.e. the branch has been merged). Requires squad-meta.json.
  --yes, -y           Don't prompt for confirmation per squad.
  -h, --help          Show this help.

Examples:
  squads prune --dry-run
  squads prune --older-than 14
  squads prune --merged --yes
EOF
}

cmd_prune() {
  local DRY=0
  local OLDER_THAN=0
  local MERGED_ONLY=0
  local ASSUME_YES=0
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --dry-run) DRY=1; shift ;;
      --older-than) OLDER_THAN="$2"; shift 2 ;;
      --merged) MERGED_ONLY=1; shift ;;
      --yes|-y) ASSUME_YES=1; shift ;;
      -h|--help) cmd_prune_usage; return 0 ;;
      *) echo "Unknown arg: $1"; cmd_prune_usage; return 2 ;;
    esac
  done

  if [[ ! -d "$MAIN_DIR/.git" ]]; then
    err "Canonical repo missing at $MAIN_DIR"
    return 2
  fi

  # Prune worktree metadata first (cheap, fixes git's view after manual rm -rf).
  if [[ "$DRY" -eq 1 ]]; then
    echo "[dry-run] git -C $MAIN_DIR worktree prune"
  else
    git -C "$MAIN_DIR" worktree prune
  fi

  local teams now_epoch
  teams="$(list_squads)"
  now_epoch="$(date +%s)"

  if [[ -z "$teams" ]]; then
    echo "No squads under $SQUAD_DIR"
    return 0
  fi

  local removed=0 skipped=0
  while IFS= read -r team; do
    local dir="$SQUAD_DIR/$team"
    local reason=""

    # Filter: --older-than
    if [[ "$OLDER_THAN" -gt 0 ]]; then
      local mtime=0
      if [[ -e "$dir/TASK.md" ]]; then
        mtime="$(stat -c %Y "$dir/TASK.md" 2>/dev/null || echo 0)"
      fi
      local age_days=$(( (now_epoch - mtime) / 86400 ))
      if [[ "$age_days" -lt "$OLDER_THAN" ]]; then
        skipped=$((skipped+1))
        continue
      fi
      reason="age=${age_days}d"
    fi

    # Filter: --merged (requires meta)
    if [[ "$MERGED_ONLY" -eq 1 ]]; then
      local base; base="$(read_squad_meta "$dir" base)"
      if [[ -z "$base" || ! -d "$dir/.git" && ! -f "$dir/.git" ]]; then
        skipped=$((skipped+1))
        continue
      fi
      local head_sha
      head_sha="$(git -C "$dir" rev-parse HEAD 2>/dev/null || echo "")"
      [[ -z "$head_sha" ]] && { skipped=$((skipped+1)); continue; }
      # Make sure canonical has the latest of the base ref.
      git -C "$MAIN_DIR" fetch origin "${base#origin/}" >/dev/null 2>&1 || true
      if ! git -C "$MAIN_DIR" merge-base --is-ancestor "$head_sha" "$base" 2>/dev/null; then
        skipped=$((skipped+1))
        continue
      fi
      reason="${reason:+$reason, }merged into $base"
    fi

    # Confirm
    local branch="?"
    if [[ -d "$dir/.git" || -f "$dir/.git" ]]; then
      branch="$(git -C "$dir" rev-parse --abbrev-ref HEAD 2>/dev/null || echo '?')"
    fi

    local label="$team (branch=$branch${reason:+, $reason})"
    if [[ "$DRY" -eq 1 ]]; then
      echo "[dry-run] would remove: $label"
      removed=$((removed+1))
      continue
    fi

    if [[ "$ASSUME_YES" -eq 0 ]]; then
      read -r -p "Remove $label? [y/N] " reply
      if [[ ! "$reply" =~ ^[Yy] ]]; then
        skipped=$((skipped+1))
        continue
      fi
    fi

    # Actually remove via the remove subcommand for consistency.
    # shellcheck disable=SC1091
    source "$LIB_DIR/cmd-remove.sh"
    cmd_remove --yes "$team" || warn "Failed to remove $team — continuing"
    removed=$((removed+1))
  done <<< "$teams"

  echo
  echo "Done. Removed=$removed Skipped=$skipped"
}
