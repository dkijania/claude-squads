#!/usr/bin/env bash
set -euo pipefail

# setup.sh — bootstrap a claude-squads workstation.
#
# Idempotent: re-running is safe. Installs anything missing from:
#   claude, gh, nvm + node 20, python3, buildkite CLI (bk), jq
#
# Then:
#   - copies .env.example -> .env (if absent)
#   - clones MinaProtocol/mina into $MAIN_DIR (if --clone-mina)
#
# Usage:
#   ./setup.sh [--clone-mina] [--skip-bk] [--yes]
#
# Flags:
#   --clone-mina   Pre-clone Mina into MAIN_DIR (default: ../mina).
#   --skip-bk      Don't install the Buildkite CLI.
#   --yes          Don't prompt; assume yes to optional steps.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

CLONE_MINA=0
SKIP_BK=0
ASSUME_YES=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --clone-mina) CLONE_MINA=1; shift ;;
    --skip-bk)    SKIP_BK=1; shift ;;
    --yes|-y)     ASSUME_YES=1; shift ;;
    -h|--help)    sed -n '3,22p' "$0"; exit 0 ;;
    *) echo "Unknown arg: $1"; exit 2 ;;
  esac
done

log()  { printf '\n\033[1;34m==>\033[0m %s\n' "$*"; }
ok()   { printf '    \033[32m✓\033[0m %s\n' "$*"; }
warn() { printf '    \033[33m!\033[0m %s\n' "$*"; }
err()  { printf '    \033[31m✗\033[0m %s\n' "$*" >&2; }

have()  { command -v "$1" >/dev/null 2>&1; }
is_mac(){ [[ "$(uname -s)" == "Darwin" ]]; }

confirm() {
  [[ "$ASSUME_YES" -eq 1 ]] && return 0
  local prompt="$1"
  read -r -p "$prompt [y/N] " reply
  [[ "$reply" =~ ^[Yy] ]]
}

# ---- Detect sudo availability (Linux only) ----
SUDO=""
if ! is_mac; then
  if have sudo; then SUDO="sudo"; fi
fi

apt_install() {
  if ! is_mac && have apt-get; then
    $SUDO apt-get update -qq
    $SUDO apt-get install -y "$@"
  else
    err "Don't know how to install $* on this system. Install manually."
    return 1
  fi
}

# ---- 1. git, curl, python3, jq ----
log "Checking base tools (git, curl, python3, jq)"
for tool in git curl python3 jq; do
  if have "$tool"; then
    ok "$tool: $(command -v "$tool")"
  else
    warn "$tool missing — installing"
    if is_mac; then
      have brew || { err "Homebrew required on macOS. See https://brew.sh"; exit 1; }
      brew install "$tool"
    else
      apt_install "$tool"
    fi
  fi
done

# ---- 2. nvm + node 20 ----
log "Checking nvm + node 20"
export NVM_DIR="${NVM_DIR:-$HOME/.nvm}"
if [[ ! -s "$NVM_DIR/nvm.sh" ]]; then
  warn "nvm missing — installing to $NVM_DIR"
  curl -sSfL -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.39.7/install.sh | bash
else
  ok "nvm: $NVM_DIR"
fi
# shellcheck disable=SC1091
source "$NVM_DIR/nvm.sh"
if ! nvm ls 20 >/dev/null 2>&1; then
  warn "node 20 missing — installing"
  nvm install 20
fi
nvm use 20 >/dev/null
ok "node: $(node --version)"

# ---- 3. claude CLI ----
log "Checking claude"
if have claude; then
  ok "claude: $(command -v claude)"
else
  warn "claude missing — installing @anthropic-ai/claude-code globally via npm"
  npm install -g @anthropic-ai/claude-code
fi

# ---- 4. gh CLI ----
log "Checking gh"
if have gh; then
  ok "gh: $(command -v gh)"
else
  warn "gh missing — installing"
  if is_mac; then
    have brew && brew install gh || { err "Install gh manually: https://cli.github.com"; exit 1; }
  else
    apt_install gh || {
      warn "gh not in default apt — adding GitHub's repo"
      curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
        | $SUDO dd of=/usr/share/keyrings/githubcli-archive-keyring.gpg
      $SUDO chmod go+r /usr/share/keyrings/githubcli-archive-keyring.gpg
      echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
        | $SUDO tee /etc/apt/sources.list.d/github-cli.list >/dev/null
      $SUDO apt-get update -qq
      $SUDO apt-get install -y gh
    }
  fi
fi

if ! gh auth status >/dev/null 2>&1; then
  warn "gh is not authenticated. Run: gh auth login"
else
  ok "gh authenticated as: $(gh api user --jq .login 2>/dev/null || echo '?')"
fi

# ---- 5. Buildkite CLI (bk) ----
if [[ "$SKIP_BK" -eq 0 ]]; then
  log "Checking Buildkite CLI (bk)"
  if have bk; then
    ok "bk: $(command -v bk)"
  else
    warn "bk missing — installing"
    if is_mac; then
      have brew && brew install buildkite/buildkite/buildkite-cli \
        || { err "Install manually: https://github.com/buildkite/cli"; exit 1; }
    else
      # Linux: grab the latest release binary
      BK_VER="$(curl -sSfL https://api.github.com/repos/buildkite/cli/releases/latest | jq -r .tag_name)"
      BK_VER_NUM="${BK_VER#v}"
      ARCH="$(uname -m)"
      case "$ARCH" in
        x86_64|amd64) ARCH_TAG="amd64" ;;
        aarch64|arm64) ARCH_TAG="arm64" ;;
        *) err "Unsupported arch for bk: $ARCH"; exit 1 ;;
      esac
      TMPDIR="$(mktemp -d)"
      trap 'rm -rf "$TMPDIR"' EXIT
      URL="https://github.com/buildkite/cli/releases/download/${BK_VER}/cli_${BK_VER_NUM}_linux_${ARCH_TAG}.tar.gz"
      curl -sSfL -o "$TMPDIR/bk.tgz" "$URL"
      tar -xzf "$TMPDIR/bk.tgz" -C "$TMPDIR" bk
      $SUDO install -m 0755 "$TMPDIR/bk" /usr/local/bin/bk
    fi
    ok "bk: $(command -v bk)"
  fi

  if [[ -z "${BK_TOKEN:-}" ]] && ! grep -q '^BK_TOKEN=".*[^"]' "$SCRIPT_DIR/.env" 2>/dev/null; then
    warn "BK_TOKEN not set. Get one at https://buildkite.com/user/api-access-tokens"
    warn "and add it to $SCRIPT_DIR/.env"
  fi
else
  log "Skipping Buildkite CLI (--skip-bk)"
fi

# ---- 6. .env ----
log "Checking .env"
if [[ -f "$SCRIPT_DIR/.env" ]]; then
  ok ".env already exists — not overwriting"
else
  cp "$SCRIPT_DIR/.env.example" "$SCRIPT_DIR/.env"
  ok "Created .env from .env.example. Edit to set BK_TOKEN etc."
fi

# ---- 7. Canonical Mina checkout ----
log "Canonical Mina checkout"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/.env" 2>/dev/null || true
MAIN_DIR_RAW="${MAIN_DIR:-../mina}"
if [[ "$MAIN_DIR_RAW" = /* ]]; then
  MAIN_DIR_ABS="$MAIN_DIR_RAW"
else
  MAIN_DIR_ABS="$(cd "$SCRIPT_DIR" && cd "$(dirname "$MAIN_DIR_RAW")" 2>/dev/null && pwd)/$(basename "$MAIN_DIR_RAW")"
fi

if [[ -d "$MAIN_DIR_ABS/.git" ]]; then
  ok "Mina already cloned at $MAIN_DIR_ABS"
else
  if [[ "$CLONE_MINA" -eq 1 ]] || confirm "Clone Mina into $MAIN_DIR_ABS now?"; then
    git clone https://github.com/MinaProtocol/mina.git "$MAIN_DIR_ABS"
    ok "Cloned to $MAIN_DIR_ABS"
  else
    warn "Skipped. run-squad.sh will auto-clone on first use."
  fi
fi

# ---- Done ----
log "Setup complete"
cat <<EOF

Next steps:
  1. Edit $SCRIPT_DIR/.env (at minimum, set BK_TOKEN if you'll use ci-fix / nightly).
  2. Ensure gh is logged in: gh auth login
  3. Smoke test:
       ./run-squad.sh --help
       ./run-squad.sh --list-kinds
       ./run-squad.sh demo --kind feature --task "hello" --dry-run

EOF
