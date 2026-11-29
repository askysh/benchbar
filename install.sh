#!/bin/bash
#
# install.sh: the one line installer for BenchBar. `install.sh --help` says
# what it does and which flags it takes: the text is in usage() below, not
# in these comments, so it is there when the script comes through a pipe.
# Everything runs from main, called on the last line: a download that is
# cut short runs nothing.

set -euo pipefail

usage() {
  cat <<'USAGE'
install.sh: the one line installer for BenchBar.

  curl --proto '=https' --tlsv1.2 -fsSL https://raw.githubusercontent.com/askysh/benchbar/main/install.sh | bash

What it does, in this order, and says so before each step:
  1. checks macOS, Apple Silicon (warns on Intel), the Xcode Command Line
     Tools (offers xcode-select --install and waits) and Homebrew (offers
     the official installer)
  2. clones the CLI into ~/.local/share/benchbar (or pulls), links
     benchbar and frappe-mac into ~/.local/bin, and adds that folder to
     PATH in ~/.zshrc inside a marker block
  3. installs or updates the BenchBar app from the latest GitHub release:
     the zip is checked against the release's SHA256SUMS, and when gh (the
     GitHub CLI) is installed and signed in, against its build provenance
     (gh attestation verify, pinned to this repository's release workflow; a
     failure stops the install, except that a release older than 0.9.0 has
     none and is installed on its checksum);
     the unpacked app must pass codesign --verify --deep --strict and
     spctl --assess (a Developer ID signature, notarized); then it is
     copied next to the old app and swapped in with one rename; skipped
     when no release exists yet
  4. offers "benchbar adopt" for a bench it finds, or "benchbar install"

On Linux (Ubuntu 24.04, WSL included) it does the CLI half only, in the
same place: it checks git, clones the CLI into ~/.local/share/benchbar (or
pulls), links benchbar into ~/.local/bin and adds that folder to PATH in
~/.bashrc (~/.zshrc for zsh). There is no app on Linux, and it never runs
sudo: a missing git is reported with the apt command. It needs no terminal
and no questions; BENCHBAR_NONINTERACTIVE=1 asks for the same. Next:
benchbar install (on WSL the Windows tray continues the setup on its own).

Homebrew owns a half it installed: with the benchbar formula
(<prefix>/opt/benchbar) the CLI half is skipped, with the benchbar-app
cask (<prefix>/Caskroom/benchbar-app) the app half. Each prints the brew
command that updates it instead, so a Mac never gets a second copy.

Flags:
  --yes             accept every default, no questions (no TTY needed). On a
                    Mac that already has the CLI in ~/.local/share/benchbar
                    this is an update: CLI and app only, no adopt or install
                    of a bench, no Homebrew installer
  --dry-run         print the plan and every command, change nothing
  --no-app          CLI only
  --app-only        app only
  --version vX.Y.Z  install that release of the app instead of the latest;
                    on Linux, with --no-app and for a release candidate
                    (vX.Y.Z-rc.N, installed only when named), also check
                    out that release of the CLI (a detached checkout, a
                    rerun without it goes back to main)
  --uninstall       remove the app, the links and the PATH block; offer to
                    stop and remove the launchd agents and the checkout
                    (with --yes: yes to both). Benches, sites and databases
                    are never touched.

It never runs sudo itself. The only step that may ask for your password
is Homebrew's own installer, and it says so first. Works on macOS
/bin/bash 3.2. Prompts read from /dev/tty, so it works when piped.
USAGE
}

# the release workflow that attests the Mac files, and the deadline of each gh
# call (the tests shorten it; only under FL_TESTING=1)
ATTEST_WORKFLOW="askysh/benchbar/.github/workflows/release.yml"
ATTEST_TIMEOUT=30
[[ "${FL_TESTING:-}" != "1" ]] || ATTEST_TIMEOUT="${BENCHBAR_ATTEST_TIMEOUT:-30}"

BENCHBAR_REPO="${BENCHBAR_REPO:-https://github.com/askysh/benchbar.git}"
BENCHBAR_API="${BENCHBAR_API:-https://api.github.com/repos/askysh/benchbar}"
BENCHBAR_HOME="${BENCHBAR_HOME:-$HOME/.local/share/benchbar}"
BIN_DIR="${BENCHBAR_BIN_DIR:-$HOME/.local/bin}"
APP_DIR="${BENCHBAR_APP_DIR:-$HOME/Applications}"
APP="${APP_DIR}/BenchBar.app"
# zsh reads $ZDOTDIR/.zshrc when ZDOTDIR is set; Linux uses bash unless the
# login shell is zsh (the same rule as the CLI's own rc block)
IS_LINUX=0
[[ "$(uname -s)" == "Linux" ]] && IS_LINUX=1
if [[ "$IS_LINUX" == "1" && "${SHELL:-}" != *zsh ]]; then
  RC_FILE="${BENCHBAR_RC_FILE:-$HOME/.bashrc}"
else
  RC_FILE="${BENCHBAR_RC_FILE:-${ZDOTDIR:-$HOME}/.zshrc}"
fi
RC_START="# >>> benchbar-path >>>"
RC_END="# <<< benchbar-path <<<"

YES=0; DRY=0; DO_CLI=1; DO_APP=1; UNINSTALL=0; PIN=""
CHANGED=0
# the CLI checkout was there before this run: with --yes this run is an update
UPDATING=0
[[ -d "${BENCHBAR_HOME}/.git" ]] && UPDATING=1

# parse_args "$@": sets YES, DRY, DO_CLI, DO_APP, UNINSTALL and PIN
parse_args() {
  while [[ "$#" -gt 0 ]]; do
    case "$1" in
      -y|--yes) YES=1 ;;
      --dry-run) DRY=1 ;;
      --no-app) DO_APP=0 ;;
      --app-only) DO_CLI=0 ;;
      --version) PIN="${2:-}"; shift ;;
      --version=*) PIN="${1#*=}" ;;
      --uninstall) UNINSTALL=1 ;;
      -h|--help) usage; exit 0 ;;
      *) printf 'Unknown option: %s (try --help)\n' "$1" >&2; exit 1 ;;
    esac
    shift
  done
  [[ -z "$PIN" || "$PIN" == v* ]] || PIN="v${PIN}"
}

# ---------------------------------------------------------------- output

if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
  B="$(tput bold 2>/dev/null || true)"; D="$(tput dim 2>/dev/null || true)"; R="$(tput sgr0 2>/dev/null || true)"
  GREEN="$(tput setaf 2 2>/dev/null || true)"; YELLOW="$(tput setaf 3 2>/dev/null || true)"; RED="$(tput setaf 1 2>/dev/null || true)"
else
  B=""; D=""; R=""; GREEN=""; YELLOW=""; RED=""
fi
ok()   { printf '  %s[OK]%s %s\n' "$GREEN" "$R" "$1"; }
same() { printf '  %s[OK]%s %s (unchanged)\n' "$GREEN" "$R" "$1"; }
warn() { printf '  %s[WARN]%s %s\n' "$YELLOW" "$R" "$1"; }
fail() { printf '  %s[FAIL]%s %s\n' "$RED" "$R" "$1" >&2; }
info() { printf '  %s..%s %s\n' "$D" "$R" "$1"; }
step() { printf '\n%s==> %s%s\n' "$B" "$1" "$R"; }
die()  { fail "$1"; [[ -n "${2:-}" ]] && printf '  fix: %s\n' "$2" >&2; exit 1; }

# run CMD...: prints the command in dry-run, runs it otherwise
run() {
  if [[ "$DRY" == "1" ]]; then info "dry-run: $*"; return 0; fi
  "$@"
}

has_tty() {
  [[ "${BENCHBAR_NONINTERACTIVE:-}" != "1" ]] || return 1
  [[ -r /dev/tty ]] && { true </dev/tty; } 2>/dev/null
}

# confirm QUESTION DEFAULT(y|n): --yes takes the default; no TTY takes the default
confirm() {
  local q="$1" def="${2:-n}" ans=""
  if [[ "$YES" == "1" ]]; then info "auto: ${q} -> ${def}"; [[ "$def" == "y" ]]; return; fi
  if ! has_tty; then info "no terminal: ${q} -> ${def}"; [[ "$def" == "y" ]]; return; fi
  if [[ "$def" == "y" ]]; then
    printf '  %s [Y/n] ' "$q" >/dev/tty; read -r ans </dev/tty || ans=""
    [[ -z "$ans" || "$ans" =~ ^[Yy] ]]
  else
    printf '  %s [y/N] ' "$q" >/dev/tty; read -r ans </dev/tty || ans=""
    [[ "$ans" =~ ^[Yy] ]]
  fi
}

# ---------------------------------------------------------------- helpers

sha256_of() { shasum -a 256 "$1" | awk '{print $1}'; }

app_version() {
  # the version of the installed app, or nothing
  local plist="${APP}/Contents/Info.plist"
  [[ -f "$plist" ]] || return 0
  awk '/<key>CFBundleShortVersionString<\/key>/ { l = $0; if (l !~ /<string>/) getline l; sub(/.*<string>/, "", l); sub(/<\/string>.*/, "", l); print l; exit }' "$plist"
}

quit_app() {
  pgrep -xq BenchBar 2>/dev/null || return 0
  if [[ "$DRY" == "1" ]]; then info "dry-run: would quit the running BenchBar"; return 0; fi
  info "quitting the running BenchBar"
  osascript -e 'tell application id "com.akashmishra.benchbar" to quit' >/dev/null 2>&1 || true
  local i=0
  while pgrep -xq BenchBar 2>/dev/null && [[ "$i" -lt 20 ]]; do sleep 0.5; i=$((i + 1)); done
  pgrep -xq BenchBar 2>/dev/null && { pkill -x BenchBar 2>/dev/null || true; sleep 1; }
  return 0
}

rc_block_state() {
  # missing | present
  [[ -f "$RC_FILE" ]] || { printf 'missing'; return 0; }
  if grep -q -x -F "$RC_START" "$RC_FILE" && grep -q -x -F "$RC_END" "$RC_FILE"; then printf 'present'; else printf 'missing'; fi
}

# the bin folder as written into the rc file: under the home folder it is
# spelled with $HOME so the block survives a renamed user
rc_bin_dir() {
  # shellcheck disable=SC2016  # a literal $HOME is the point
  case "$BIN_DIR" in
    "$HOME"/*) printf '$HOME/%s' "${BIN_DIR#"$HOME"/}" ;;
    *) printf '%s' "$BIN_DIR" ;;
  esac
}

rc_block_content() {
  local dir
  dir="$(rc_bin_dir)"
  printf '%s\n' "$RC_START" \
    "# Added by the BenchBar installer so that benchbar is on PATH." \
    "case \":\$PATH:\" in *\":${dir}:\"*) ;; *) export PATH=\"${dir}:\$PATH\" ;; esac" \
    "$RC_END"
}

# rc_target: the file a symlinked rc file points at (a dotfiles repo), so
# the write lands there and the link stays a link
rc_target() {
  local target="$RC_FILE" dir link
  while [[ -L "$target" ]]; do
    dir="$(cd "$(dirname "$target")" 2>/dev/null && pwd)" || break
    link="$(readlink "$target")" || break
    case "$link" in /*) target="$link" ;; *) target="${dir}/${link}" ;; esac
  done
  printf '%s' "$target"
}

# rc_replace TMP: TMP's content into the rc file: written next to the
# resolved target with its mode, then renamed onto it in one step (a link
# above it stays a link); the file is unchanged when anything fails
rc_replace() {
  local tmp="$1" target new mode
  target="$(rc_target)"
  [[ -s "$tmp" ]] || { rm -f "$tmp"; die "the new content for ${RC_FILE} is empty; not writing it"; }
  new="$(mktemp "${target}.XXXXXX" 2>/dev/null)" || { rm -f "$tmp"; die "could not write next to ${RC_FILE}" "check the folder's permissions; the file is unchanged"; }
  cat "$tmp" >"$new" 2>/dev/null || { rm -f "$tmp" "$new"; die "could not write ${RC_FILE}" "check its permissions; the file is unchanged"; }
  if [[ -e "$target" ]]; then mode="$(stat -c '%a' "$target" 2>/dev/null || stat -f '%Lp' "$target" 2>/dev/null)"; else mode=644; fi
  [[ -z "$mode" ]] || chmod "$mode" "$new" 2>/dev/null
  mv -f "$new" "$target" 2>/dev/null || { rm -f "$tmp" "$new"; die "could not write ${RC_FILE}" "check its permissions; the file is unchanged"; }
  rm -f "$tmp"
}

rc_block_write() {
  local want have tmp
  want="$(rc_block_content)"
  if [[ "$(rc_block_state)" == "present" ]]; then
    have="$(awk -v s="$RC_START" -v e="$RC_END" '$0 == s {p = 1} p {print} $0 == e {p = 0}' "$RC_FILE")"
    if [[ "$have" == "$want" ]]; then same "PATH block in ${RC_FILE}"; return 0; fi
    if [[ "$DRY" == "1" ]]; then info "dry-run: would refresh the PATH block in ${RC_FILE}"; return 0; fi
    tmp="$(mktemp "${TMPDIR:-/tmp}/benchbar-rc.XXXXXX")" || die "could not create a temp file"
    { awk -v s="$RC_START" -v e="$RC_END" '$0 == s {skip = 1} !skip {print} $0 == e {skip = 0}' "$RC_FILE" && printf '\n%s\n' "$want"; } >"$tmp" \
      || { rm -f "$tmp"; die "could not rewrite ${RC_FILE}" "the file is unchanged"; }
    rc_replace "$tmp"
    ok "PATH block refreshed in ${RC_FILE}"
  else
    if [[ "$DRY" == "1" ]]; then info "dry-run: would append the PATH block to ${RC_FILE}"; return 0; fi
    tmp="$(mktemp "${TMPDIR:-/tmp}/benchbar-rc.XXXXXX")" || die "could not create a temp file"
    { if [[ -f "$RC_FILE" ]]; then cat "$RC_FILE"; fi; printf '\n%s\n' "$want"; } >"$tmp" \
      || { rm -f "$tmp"; die "could not read ${RC_FILE}" "the file is unchanged"; }
    rc_replace "$tmp"
    ok "added ${BIN_DIR} to PATH in ${RC_FILE}"
  fi
  CHANGED=1
}

rc_block_remove() {
  [[ "$(rc_block_state)" == "present" ]] || { same "no PATH block in ${RC_FILE}"; return 0; }
  if [[ "$DRY" == "1" ]]; then info "dry-run: would remove the PATH block from ${RC_FILE}"; return 0; fi
  local tmp
  tmp="$(mktemp "${TMPDIR:-/tmp}/benchbar-rc.XXXXXX")" || die "could not create a temp file"
  awk -v s="$RC_START" -v e="$RC_END" '$0 == s {skip = 1} !skip {print} $0 == e {skip = 0}' "$RC_FILE" >"$tmp" \
    || { rm -f "$tmp"; die "could not rewrite ${RC_FILE}" "the file is unchanged"; }
  # a file that held only the block is empty afterwards
  if [[ -s "$tmp" ]]; then rc_replace "$tmp"; else : >"$(rc_target)"; rm -f "$tmp"; fi
  ok "removed the PATH block from ${RC_FILE}"
  CHANGED=1
}

# json_field NAME: the first string value of "NAME": "..." on stdin
json_field() { sed -n 's/.*"'"$1"'"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1; }

# ---------------------------------------------------------------- checks

# check_system_linux: Ubuntu, WSL included. Nothing here changes the machine.
check_system_linux() {
  step "System"
  local id="" ver="" line osr="${FL_OS_RELEASE:-/etc/os-release}" proc="${FL_PROC_VERSION:-/proc/version}"
  if [[ -r "$osr" ]]; then
    while IFS= read -r line; do
      case "$line" in
        ID=*) id="${line#ID=}"; id="${id//\"/}" ;;
        VERSION_ID=*) ver="${line#VERSION_ID=}"; ver="${ver//\"/}" ;;
      esac
    done <"$osr"
  fi
  if [[ "$id" == "ubuntu" && "$ver" == "24.04" ]]; then
    ok "Ubuntu ${ver}"
  else
    warn "${id:-Linux} ${ver} is not Ubuntu 24.04, the tested system; the CLI is installed, benchbar install may stop on it"
  fi
  if [[ -r "$proc" ]] && grep -qi microsoft "$proc" 2>/dev/null; then ok "WSL"; fi
  if [[ "$(id -u)" == "0" ]]; then
    warn "running as root; benchbar install refuses root, run this as your normal user"
  fi
  if [[ "$DO_CLI" == "1" ]]; then
    command -v git >/dev/null 2>&1 || die "git is not installed" "sudo apt update && sudo apt install -y git"
    ok "git $(git --version 2>/dev/null | awk '{print $3}')"
  fi
}

check_system() {
  if [[ "$IS_LINUX" == "1" ]]; then check_system_linux; return 0; fi
  step "System"
  [[ "$(uname -s)" == "Darwin" ]] || die "This installer is for macOS and Linux (Ubuntu 24.04, WSL included)." "on Windows use the BenchBar tray or https://github.com/askysh/benchbar/blob/main/docs/windows.md"
  local mac_ver mac_major
  mac_ver="$(sw_vers -productVersion 2>/dev/null || printf '?')"
  ok "macOS ${mac_ver}"
  # the app needs 14.0 (macos/project.yml, the cask's depends_on): an older
  # macOS would get an app that does not open, so the app is skipped there
  mac_major="${mac_ver%%.*}"
  if [[ "$mac_major" =~ ^[0-9]+$ && "$mac_major" -lt 14 && "$DO_APP" == "1" ]]; then
    warn "macOS ${mac_ver} is older than 14 (Sonoma), which the BenchBar app needs: the app is skipped, the CLI is installed"
    DO_APP=0
  fi
  if [[ "$(uname -m)" == "arm64" ]]; then
    ok "Apple Silicon"
  else
    warn "Intel Mac ($(uname -m)): the CLI is written for it but not checked on real hardware; the BenchBar app is built for Apple Silicon only and is skipped"
    DO_APP=0
  fi
  # the prebuilt app needs only curl, shasum and ditto: developer tools are for the CLI
  if [[ "$DO_CLI" != "1" ]]; then
    info "app only: skipping the Command Line Tools and Homebrew checks"
    return 0
  fi
  if xcode-select -p >/dev/null 2>&1; then
    ok "Xcode Command Line Tools at $(xcode-select -p)"
  elif [[ "$DRY" == "1" ]]; then
    info "dry-run: would run xcode-select --install and wait for it"
  else
    warn "Xcode Command Line Tools are missing; starting the installer (a dialog opens)"
    xcode-select --install >/dev/null 2>&1 || true
    info "waiting until the Command Line Tools are installed (finish the dialog, this continues on its own)"
    local i=0
    while ! xcode-select -p >/dev/null 2>&1; do
      sleep 5; i=$((i + 1))
      [[ "$i" -lt 360 ]] || die "gave up waiting after 30 minutes" "finish the Command Line Tools installer, then run this again"
    done
    ok "Xcode Command Line Tools installed"
  fi
  if command -v brew >/dev/null 2>&1; then
    ok "Homebrew $(brew --version 2>/dev/null | head -n 1 | awk '{print $2}') at $(brew --prefix)"
    return 0
  fi
  warn "Homebrew is not installed; benchbar needs it for Python, Node, MariaDB and Redis"
  if [[ "$DRY" == "1" ]]; then
    info "dry-run: would offer the official Homebrew installer (it asks for your password itself)"
    return 0
  fi
  if [[ "$YES" == "1" && "$UPDATING" == "1" ]]; then
    warn "an update with --yes never runs the Homebrew installer; install it from https://brew.sh"
    return 0
  fi
  if confirm "Run the official Homebrew installer now? (from brew.sh, it asks for your password)" y; then
    /bin/bash -c "$(curl --proto '=https' --tlsv1.2 -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)" </dev/tty
    for p in /opt/homebrew/bin/brew /usr/local/bin/brew; do
      [[ -x "$p" ]] && eval "$("$p" shellenv)"
    done
    command -v brew >/dev/null 2>&1 || die "Homebrew did not install" "see https://brew.sh, then run this again"
    ok "Homebrew installed"
  else
    warn "continuing without Homebrew; install it from https://brew.sh before benchbar install"
  fi
}

# ---------------------------------------------------------------- Homebrew

# brew_detect: BREW_CLI (<prefix>/opt/benchbar) when Homebrew has the
# benchbar formula, BREW_APP (<prefix>/Caskroom/benchbar-app) when it has
# the cask; empty otherwise, and without a brew on PATH
brew_detect() {
  local prefix=""
  BREW_CLI=""; BREW_APP=""
  command -v brew >/dev/null 2>&1 || return 0
  prefix="$(brew --prefix 2>/dev/null || true)"
  [[ -n "$prefix" ]] || return 0
  [[ -e "${prefix}/opt/benchbar" ]] && BREW_CLI="${prefix}/opt/benchbar"
  [[ -d "${prefix}/Caskroom/benchbar-app" ]] && BREW_APP="${prefix}/Caskroom/benchbar-app"
  return 0
}

# brew_guard: a half that Homebrew installed is skipped, with the brew
# command that updates it, so this installer never adds a second CLI or a
# second app next to brew's. Old apps and old self-updates fetch the newest
# install.sh, so they skip it too. Exits 0 when no half is left.
brew_guard() {
  local cli=0 app=0
  [[ -n "$BREW_CLI" && "$DO_CLI" == "1" ]] && cli=1
  [[ -n "$BREW_APP" && "$DO_APP" == "1" ]] && app=1
  [[ "$cli" == "1" || "$app" == "1" ]] || return 0
  # a release candidate: Homebrew installs only releases, and this installer
  # puts nothing next to brew's copies. With the formula alone the candidate's
  # app still goes in (brew's CLI hands off to the app's); when Homebrew holds
  # the app, or the CLI with --no-app, nothing of the candidate would be
  # installed, so it stops and says how to try one
  if [[ "$PIN" == *-rc.* ]] && { [[ "$app" == "1" ]] || [[ "$cli" == "1" && "$DO_APP" == "0" ]]; }; then
    local un="" back=""
    # the cask depends on the formula: the cask goes first
    [[ "$app" == "1" ]] && un="brew uninstall --cask benchbar-app" && back="askysh/tap/benchbar-app"
    [[ "$cli" == "1" ]] && un="${un:+${un} && }brew uninstall benchbar" && back="askysh/tap/benchbar${back:+ ${back}}"
    die "${PIN} is a release candidate, and Homebrew installed BenchBar on this Mac. Homebrew installs only releases, and this installer puts nothing next to Homebrew's copies. Nothing was changed." \
      "to try the candidate, remove Homebrew's copies first (${un}; your benches, sites and settings stay), then run this line again. To go back afterwards: run this line with --uninstall, then brew install ${back}, then benchbar repair"
  fi
  step "Homebrew"
  if [[ "$cli" == "1" ]]; then
    DO_CLI=0
    ok "the benchbar CLI is installed with Homebrew (${BREW_CLI}); this installer leaves it to brew"
    info "update it with: brew upgrade askysh/tap/benchbar"
    if [[ -e "${BENCHBAR_HOME}/benchbar" ]]; then
      # the installer's copy is still here: brew's repair takes over from it
      # (absolute: ~/.local/bin may still lead to the old copy in this shell)
      info "then, once, so Homebrew's CLI takes over from ${BENCHBAR_HOME}:"
      info "  ${BREW_CLI}/bin/benchbar repair   (moves the state, points ~/.local/bin at it, rewrites the helper block)"
    fi
  fi
  if [[ "$app" == "1" ]]; then
    DO_APP=0
    ok "the BenchBar app is installed with Homebrew (cask benchbar-app); it updates itself"
    info "or with brew: brew upgrade askysh/tap/benchbar-app"
  fi
  if [[ "$DO_CLI" == "0" && "$DO_APP" == "0" ]]; then
    step "Done"
    ok "nothing for this installer to do: Homebrew installs and updates BenchBar here"
    exit 0
  fi
}

# ---------------------------------------------------------------- CLI

install_cli() {
  step "Command line tool"
  # The CLI is checked out at the pinned release on Linux, with --no-app (the CLI
  # only, which Homebrew and self-update cannot pin) and for a release candidate.
  # An app update to a final release leaves the CLI on main: a tag would leave
  # the managed checkout detached (Update Now passes --version).
  CLI_PIN=""
  if [[ -n "$PIN" ]] && { [[ "$IS_LINUX" == "1" ]] || [[ "$DO_APP" == "0" ]] || [[ "$PIN" == *-rc.* ]]; }; then CLI_PIN="$PIN"; fi
  if [[ "$IS_LINUX" == "1" ]]; then
    command -v git >/dev/null 2>&1 || die "git not found" "sudo apt update && sudo apt install -y git"
  else
    command -v git >/dev/null 2>&1 || die "git not found" "install the Xcode Command Line Tools: xcode-select --install"
  fi
  if [[ -d "${BENCHBAR_HOME}/.git" && -n "$CLI_PIN" ]]; then
    # pinned: this release exactly, a detached checkout (a run without
    # --version goes back to main)
    local before after out
    before="$(git -C "$BENCHBAR_HOME" rev-parse --short HEAD 2>/dev/null || true)"
    if [[ "$DRY" == "1" ]]; then
      info "dry-run: git -C ${BENCHBAR_HOME} fetch --quiet --tags"
      info "dry-run: git -C ${BENCHBAR_HOME} checkout --quiet ${CLI_PIN}"
    else
      out="$(git -C "$BENCHBAR_HOME" fetch --quiet --tags 2>&1)" || { printf '%s\n' "$out"; die "git fetch failed in ${BENCHBAR_HOME}" "check the network, then run this again"; }
      out="$(git -C "$BENCHBAR_HOME" checkout --quiet "$CLI_PIN" 2>&1)" || { printf '%s\n' "$out"; die "no release ${CLI_PIN} in ${BENCHBAR_HOME}, or the checkout has changes" "fix the checkout or move it aside"; }
      after="$(git -C "$BENCHBAR_HOME" rev-parse --short HEAD 2>/dev/null || true)"
      if [[ "$before" == "$after" ]]; then same "CLI ${CLI_PIN} at ${BENCHBAR_HOME} (${after})"; else ok "CLI ${CLI_PIN} checked out in ${BENCHBAR_HOME} (${before} to ${after})"; CHANGED=1; fi
    fi
  elif [[ -d "${BENCHBAR_HOME}/.git" ]]; then
    local before after out ref=0 changes
    before="$(git -C "$BENCHBAR_HOME" rev-parse --short HEAD 2>/dev/null || true)"
    # a detached HEAD (a tag or commit checked out by hand) has no branch to
    # pull: a clean checkout goes back to main first. Untracked files do not
    # count (a 0.7 CLI leaves its moved state's symlink, .benchbar, which an
    # older .gitignore does not cover); with changes, the pull fails below.
    git -C "$BENCHBAR_HOME" symbolic-ref -q HEAD >/dev/null 2>&1 || ref=$?
    if [[ "$ref" == "1" ]] && changes="$(git -C "$BENCHBAR_HOME" status --porcelain --untracked-files=no 2>/dev/null)" && [[ -z "$changes" ]]; then
      if [[ "$DRY" == "1" ]]; then
        info "dry-run: git -C ${BENCHBAR_HOME} checkout --quiet main   (it is on a detached HEAD)"
      else
        out="$(git -C "$BENCHBAR_HOME" checkout --quiet main 2>&1)" || { printf '%s\n' "$out"; die "git checkout main failed in ${BENCHBAR_HOME}" "fix the checkout or move it aside"; }
        ok "${BENCHBAR_HOME} was on a detached HEAD (${before:-?}); switched back to main"
        CHANGED=1
      fi
    fi
    if [[ "$DRY" == "1" ]]; then
      info "dry-run: git -C ${BENCHBAR_HOME} pull --ff-only"
    else
      out="$(git -C "$BENCHBAR_HOME" pull --ff-only 2>&1)" || { printf '%s\n' "$out"; die "git pull failed in ${BENCHBAR_HOME}" "fix the checkout (uncommitted changes?) or move it aside"; }
      after="$(git -C "$BENCHBAR_HOME" rev-parse --short HEAD 2>/dev/null || true)"
      if [[ "$before" == "$after" ]]; then same "CLI at ${BENCHBAR_HOME} (${after})"; else ok "CLI updated ${before} to ${after} in ${BENCHBAR_HOME}"; CHANGED=1; fi
    fi
  elif [[ -e "$BENCHBAR_HOME" ]]; then
    die "${BENCHBAR_HOME} exists but is not a git checkout" "move it aside and run this again"
  else
    run mkdir -p "$(dirname "$BENCHBAR_HOME")"
    if [[ -n "$CLI_PIN" ]]; then
      run git clone --quiet --branch "$CLI_PIN" "$BENCHBAR_REPO" "$BENCHBAR_HOME" || die "could not clone ${CLI_PIN} from ${BENCHBAR_REPO}" "check the network and that the release exists"
      [[ "$DRY" == "1" ]] || ok "CLI ${CLI_PIN} cloned into ${BENCHBAR_HOME}"
    else
      run git clone --quiet "$BENCHBAR_REPO" "$BENCHBAR_HOME" || die "could not clone ${BENCHBAR_REPO}" "check the network, then run this again"
      [[ "$DRY" == "1" ]] || ok "CLI cloned into ${BENCHBAR_HOME}"
    fi
    CHANGED=1
  fi

  local name link target="${BENCHBAR_HOME}/benchbar" names="benchbar frappe-mac"
  [[ "$IS_LINUX" != "1" ]] || names="benchbar"
  for name in $names; do
    link="${BIN_DIR}/${name}"
    if [[ -L "$link" && "$(readlink "$link")" == "$target" ]]; then
      same "${link}"
    elif [[ -e "$link" && ! -L "$link" ]]; then
      warn "${link} is a regular file, not touching it; move it aside to get the link"
    else
      run mkdir -p "$BIN_DIR"
      run ln -sfn "$target" "$link"
      [[ "$DRY" == "1" ]] || ok "linked ${link}"
      CHANGED=1
    fi
  done
  rc_block_write
}

# ---------------------------------------------------------------- app

# release_lookup: sets REL_TAG, REL_ZIP_URL, REL_SUMS_URL from the GitHub API.
# Returns 1 when there is no (matching) release.
release_lookup() {
  local url json
  REL_TAG=""; REL_ZIP_URL=""; REL_SUMS_URL=""
  if [[ -n "$PIN" ]]; then url="${BENCHBAR_API}/releases/tags/${PIN}"; else url="${BENCHBAR_API}/releases/latest"; fi
  json="$(curl --proto '=https' --tlsv1.2 -fsSL -H 'Accept: application/vnd.github+json' "$url" 2>/dev/null)" || return 1
  REL_TAG="$(printf '%s' "$json" | json_field tag_name)"
  REL_ZIP_URL="$(printf '%s' "$json" | tr ',' '\n' | json_field browser_download_url | grep -E 'BenchBar-.*\.zip$' || true)"
  [[ -n "$REL_ZIP_URL" ]] || REL_ZIP_URL="$(printf '%s' "$json" | tr ',' '\n' | sed -n 's/.*"browser_download_url"[[:space:]]*:[[:space:]]*"\([^"]*BenchBar-[^"]*\.zip\)".*/\1/p' | head -n 1)"
  REL_SUMS_URL="$(printf '%s' "$json" | tr ',' '\n' | sed -n 's/.*"browser_download_url"[[:space:]]*:[[:space:]]*"\([^"]*SHA256SUMS\)".*/\1/p' | head -n 1)"
  [[ -n "$REL_TAG" && -n "$REL_ZIP_URL" ]]
}

install_app() {
  step "BenchBar app"
  local have want tmp zipname expected actual
  have="$(app_version)"
  if ! release_lookup; then
    if [[ -n "$PIN" ]]; then
      warn "no release ${PIN} on GitHub; the app is skipped"
    else
      warn "no BenchBar release on GitHub yet; the app is skipped (the CLI works without it)"
      info "build it yourself with scripts/macos-build.sh in ${BENCHBAR_HOME}, or wait for the first release"
    fi
    return 0
  fi
  want="${REL_TAG#v}"
  if [[ -n "$have" && "$have" == "$want" ]]; then
    same "BenchBar ${have} in ${APP_DIR}"
    return 0
  fi
  if [[ -n "$have" ]]; then info "BenchBar ${have} installed, release ${want} available"; else info "release ${want} available, app not installed yet"; fi
  if [[ "$DRY" == "1" ]]; then
    info "dry-run: would download ${REL_ZIP_URL}"
    info "dry-run: would check it against ${REL_SUMS_URL:-<no SHA256SUMS in the release>}"
    info "dry-run: would check its build provenance (gh attestation verify, when gh is signed in), unpack it, check the signature (codesign, spctl)"
    info "dry-run: would quit a running BenchBar and put the app into ${APP_DIR} with ditto and one rename"
    return 0
  fi
  [[ -n "$REL_SUMS_URL" ]] || die "release ${REL_TAG} has no SHA256SUMS; refusing to install an unchecked app" "download the dmg by hand from github.com/askysh/benchbar/releases"
  tmp="$(mktemp -d "${TMPDIR:-/tmp}/benchbar-app.XXXXXX")"
  zipname="$(basename "$REL_ZIP_URL")"
  info "downloading ${zipname}"
  curl --proto '=https' --tlsv1.2 -fsSL --retry 3 -o "${tmp}/${zipname}" "$REL_ZIP_URL" || { rm -rf "$tmp"; die "download failed: ${REL_ZIP_URL}"; }
  curl --proto '=https' --tlsv1.2 -fsSL --retry 3 -o "${tmp}/SHA256SUMS" "$REL_SUMS_URL" || { rm -rf "$tmp"; die "download failed: ${REL_SUMS_URL}"; }
  expected="$(awk -v f="$zipname" '$2 == f || $2 == "*" f || $2 == "./" f {print $1; exit}' "${tmp}/SHA256SUMS")"
  actual="$(sha256_of "${tmp}/${zipname}")"
  if [[ -z "$expected" || "$expected" != "$actual" ]]; then
    rm -rf "$tmp"
    die "checksum mismatch for ${zipname} (SHA256SUMS: ${expected:-not listed}, file: ${actual}); nothing installed" "try again later, or download the dmg by hand and check it yourself"
  fi
  ok "sha256 verified against SHA256SUMS"
  verify_provenance "${tmp}/${zipname}" "$REL_TAG" || { rm -rf "$tmp"; die "the build provenance of ${zipname} did not verify; nothing installed" "download the dmg by hand from github.com/askysh/benchbar/releases and check it: gh attestation verify BenchBar-${want}.dmg -R askysh/benchbar --signer-workflow ${ATTEST_WORKFLOW}"; }
  rm -rf "${tmp}/unpacked"; mkdir -p "${tmp}/unpacked"
  ditto -x -k "${tmp}/${zipname}" "${tmp}/unpacked" || { rm -rf "$tmp"; die "could not unpack ${zipname}"; }
  [[ -d "${tmp}/unpacked/BenchBar.app" ]] || { rm -rf "$tmp"; die "${zipname} does not contain BenchBar.app"; }
  # curl does not set the quarantine flag, so Gatekeeper never looked at this
  # app: look for it here, on the unpacked copy, before it replaces anything
  verify_app "${tmp}/unpacked/BenchBar.app" || { rm -rf "$tmp"; die "the unpacked app did not pass the signature check; nothing installed" "download the dmg by hand from github.com/askysh/benchbar/releases"; }
  # only now: the running app is quit and replaced after every check passed
  quit_app
  mkdir -p "$APP_DIR"
  swap_app "${tmp}/unpacked/BenchBar.app" || { rm -rf "$tmp"; die "could not put the app into ${APP_DIR}; the old app is as it was" "check the folder's permissions and the free space"; }
  touch "$APP"  # ditto keeps the build's mtime; a fresh one makes Finder reread the icon
  rm -rf "$tmp"
  CHANGED=1
  ok "BenchBar ${want} installed in ${APP_DIR}"
  info "start it with: open ${APP}"
}

# before_attestations TAG: true for a release older than 0.9.0, the first
# whose Mac files carry build provenance
before_attestations() {
  local v="${1#v}" major minor
  v="${v%%-*}"
  IFS=. read -r major minor _ <<<"$v"
  [[ "$major" =~ ^[0-9]+$ && "$minor" =~ ^[0-9]+$ ]] || return 1
  [[ "$major" -eq 0 && "$minor" -lt 9 ]]
}

# with_deadline SECONDS CMD...: CMD's exit code, or 124 when it did not end in
# time and was stopped (macOS has no timeout command)
with_deadline() {
  local secs="$1" pid watcher rc=0
  shift
  "$@" &
  pid=$!
  ( sleep "$secs"; kill "$pid" ) >/dev/null 2>&1 &
  watcher=$!
  wait "$pid" || rc=$?
  kill "$watcher" >/dev/null 2>&1 || true
  wait "$watcher" >/dev/null 2>&1 || true
  [[ "$rc" != 143 && "$rc" != 137 ]] || rc=124
  return "$rc"
}

# verify_provenance FILE TAG: the build provenance of a download, with `gh
# attestation verify`, pinned to this repository's release workflow. The
# checksum comes from the same release as the file, so it finds a damaged
# download, not a swapped one; the attestation says the file was built by
# that workflow. Without gh, with gh signed out, with gh that does not answer
# within the deadline, and for a release older than 0.9.0 that has no
# attestation, it says only the checksum was checked and returns 0. Any other
# failure of gh returns 1 after printing what gh said.
verify_provenance() {
  local f="$1" tag="${2:-}" out rc=0 name
  name="$(basename "$f")"
  local byhand="to check by hand: gh attestation verify ${name} -R askysh/benchbar --signer-workflow ${ATTEST_WORKFLOW}"
  if ! command -v gh >/dev/null 2>&1; then
    info "gh (the GitHub CLI) is not installed: only the checksum was checked, not where the file was built"
    info "$byhand"
    return 0
  fi
  with_deadline "$ATTEST_TIMEOUT" gh auth status >/dev/null 2>&1 || rc=$?
  if [[ "$rc" == 124 ]]; then
    info "gh did not answer within ${ATTEST_TIMEOUT} s: only the checksum was checked, not where the file was built"
    info "$byhand"
    return 0
  elif [[ "$rc" != 0 ]]; then
    info "gh is not signed in (gh auth login): only the checksum was checked, not where the file was built"
    info "$byhand"
    return 0
  fi
  rc=0
  out="$(with_deadline "$ATTEST_TIMEOUT" gh attestation verify "$f" -R askysh/benchbar --signer-workflow "$ATTEST_WORKFLOW" 2>&1)" || rc=$?
  if [[ "$rc" == 0 ]]; then
    ok "build provenance verified (gh attestation verify)"
    return 0
  fi
  if [[ "$rc" == 124 ]]; then
    info "gh attestation verify did not answer within ${ATTEST_TIMEOUT} s: only the checksum was checked, not where the file was built"
    info "$byhand"
    return 0
  fi
  if before_attestations "$tag" && printf '%s' "$out" | grep -qiE 'no attestations? found|HTTP 404|not found'; then
    info "${tag} is older than 0.9.0, the first release with build provenance: only the checksum was checked, not where the file was built"
    return 0
  fi
  fail "gh attestation verify did not accept ${name}:"
  printf '%s\n' "$out" | sed 's/^/      /' >&2
  return 1
}

# verify_app APP: the signature, then Gatekeeper's verdict (a Developer ID
# signature and a notarization ticket). Returns 1, after saying why, when
# either refuses.
verify_app() {
  local app="$1" out
  if ! out="$(codesign --verify --deep --strict "$app" 2>&1)"; then
    fail "codesign --verify --deep --strict refused the app:"
    printf '%s\n' "$out" | sed 's/^/      /' >&2
    return 1
  fi
  ok "code signature valid (codesign --verify --deep --strict)"
  if ! out="$(spctl --assess --type execute "$app" 2>&1)"; then
    fail "spctl --assess --type execute refused the app (not notarized, or not signed by a Developer ID):"
    printf '%s\n' "$out" | sed 's/^/      /' >&2
    return 1
  fi
  ok "Gatekeeper accepts the app: notarized (spctl --assess --type execute)"
}

# swap_app SRC: SRC is copied to BenchBar.app.new beside the installed app,
# the old app is renamed aside, the new one renamed into place and the old
# one removed. A failure on the way leaves the old app as it was; there is
# no moment with no app, except between the two renames.
swap_app() {
  local src="$1" new="${APP}.new" old="${APP}.old"
  rm -rf "$new" "$old"
  ditto "$src" "$new" || { rm -rf "$new"; return 1; }
  if [[ -e "$APP" ]]; then
    mv "$APP" "$old" || { rm -rf "$new"; return 1; }
  fi
  if ! mv "$new" "$APP"; then
    rm -rf "$new"
    [[ ! -e "$old" ]] || mv "$old" "$APP"
    return 1
  fi
  rm -rf "$old"
}

# ---------------------------------------------------------------- bench

offer_bench() {
  step "Your bench"
  local cli="${BENCHBAR_HOME}/benchbar" found=""
  [[ -x "$cli" ]] || { info "the CLI is not installed; skipping"; return 0; }
  # an update (BenchBar's Update Now, benchbar self-update) changes no bench
  if [[ "$YES" == "1" && "$UPDATING" == "1" ]]; then
    info "update with --yes: no bench is adopted or installed (later: benchbar adopt PATH, or benchbar install)"
    return 0
  fi
  found="$("$cli" list --json 2>/dev/null | tr ',' '\n' | sed -n 's/.*"path":"\([^"]*\)".*/\1/p' | head -n 1 || true)"
  if [[ -n "$found" ]]; then
    ok "found a bench at ${found}"
    if [[ "${BENCHBAR_NONINTERACTIVE:-}" == "1" ]]; then
      info "next: benchbar adopt ${found} --yes"
      return 0
    fi
    info "benchbar adopt registers it: Procfile.lean, runner, launchd agent and the bench* helpers, nothing inside sites/ or apps/"
    if [[ "$DRY" == "1" ]]; then info "dry-run: would offer: benchbar adopt ${found}"; return 0; fi
    if confirm "Run 'benchbar adopt ${found}' now? (it shows its plan and asks again before writing)" y; then
      # adopt keeps its own plan and question; only --yes here answers it
      if has_tty; then "$cli" adopt "$found" </dev/tty || true
      elif [[ "$YES" == "1" ]]; then "$cli" adopt "$found" --yes || true
      else "$cli" adopt "$found" || true; info "no terminal to answer adopt's question; later: benchbar adopt ${found} --yes"; fi
    else
      info "later: benchbar adopt ${found}"
    fi
    return 0
  fi
  ok "no bench found under ~ or ~/dev"
  if [[ "$IS_LINUX" == "1" ]]; then
    info "benchbar install sets up apt packages, MariaDB, a bench and a site; it asks for sudo once and for the Administrator password"
  else
    info "benchbar install sets up Homebrew packages, MariaDB, a bench and a site; it asks for two passwords"
  fi
  if [[ "$DRY" == "1" || "$YES" == "1" ]] || ! has_tty; then
    info "next: open a new terminal and run: benchbar install"
    if [[ "$IS_LINUX" == "1" ]] && grep -qi microsoft "${FL_PROC_VERSION:-/proc/version}" 2>/dev/null; then
      info "or let the BenchBar tray on Windows continue: it runs benchbar install for you"
    fi
    return 0
  fi
  if confirm "Run 'benchbar install' now? (takes 15 to 30 minutes)" n; then
    "$cli" install </dev/tty || true
  else
    info "later: benchbar install"
  fi
}

# ---------------------------------------------------------------- uninstall

# state_dir: where a 0.7.0 or later CLI keeps its state (state.sh): where
# the checkout's .benchbar link leads, else ~/.local/state/benchbar
state_dir() {
  if [[ -L "${BENCHBAR_HOME}/.benchbar" ]]; then readlink "${BENCHBAR_HOME}/.benchbar"; return 0; fi
  printf '%s/.local/state/benchbar' "${HOME%/}"
}

uninstall() {
  step "Uninstall BenchBar"
  info "removes: the app, the benchbar and frappe-mac links, the PATH block"
  info "keeps: every bench, site, database and Homebrew package"
  if [[ "$IS_LINUX" == "1" ]]; then
    :
  elif [[ -d "$APP" ]]; then
    quit_app
    run rm -rf "$APP"
    [[ "$DRY" == "1" ]] || ok "removed ${APP}"
    CHANGED=1
  else
    same "no app in ${APP_DIR}"
  fi
  local name link
  for name in benchbar frappe-mac; do
    link="${BIN_DIR}/${name}"
    if [[ -L "$link" ]] && [[ "$(readlink "$link")" == "${BENCHBAR_HOME}/"* ]]; then
      run rm -f "$link"
      [[ "$DRY" == "1" ]] || ok "removed ${link}"
      CHANGED=1
    elif [[ -e "$link" ]]; then
      warn "${link} was not created by this installer; left alone"
    else
      same "no ${link}"
    fi
  done
  rc_block_remove

  step "Background agents"
  local plist wd cli="${BENCHBAR_HOME}/benchbar" any=0
  if [[ "$IS_LINUX" == "1" ]]; then
    info "each bench runs as a systemd --user unit; stop and remove them first with: benchbar uninstall-service --all"
    any=1
  fi
  for plist in "$HOME"/Library/LaunchAgents/com.benchbar.*.plist; do
    [[ -f "$plist" ]] || continue
    any=1
    wd="$(awk '/<key>WorkingDirectory<\/key>/ { l = $0; if (l !~ /<string>/) getline l; sub(/.*<string>/, "", l); sub(/<\/string>.*/, "", l); print l; exit }' "$plist")"
    info "agent $(basename "$plist" .plist) runs the bench at ${wd:-?}"
    # --yes on --uninstall means "everything that is ours", so the answer is yes there
    if [[ "$YES" != "1" ]] && ! confirm "Stop it and remove the agent, runner and Procfile.lean? (the bench itself stays)" n; then
      info "kept; later: benchbar uninstall-service --bench-dir ${wd}"
      continue
    fi
    if [[ -x "$cli" && -n "$wd" && -d "$wd" ]]; then
      if [[ "$DRY" == "1" ]]; then info "dry-run: ${cli} uninstall-service --bench-dir ${wd} --yes"; else "$cli" uninstall-service --bench-dir "$wd" --yes || warn "uninstall-service reported a problem; see above"; fi
    else
      run launchctl bootout "gui/$(id -u)/$(basename "$plist" .plist)" 2>/dev/null || true
      run mkdir -p "$HOME/Library/LaunchAgents-disabled"
      run mv "$plist" "$HOME/Library/LaunchAgents-disabled/"
      [[ "$DRY" == "1" ]] || ok "moved $(basename "$plist") to ~/Library/LaunchAgents-disabled/"
    fi
    CHANGED=1
  done
  [[ "$any" == "1" ]] || same "no benchbar agents"

  step "Checkout"
  local state own="${BENCHBAR_HOME}/.benchbar" keep=0 user_state="${HOME%/}/.local/state/benchbar" leads=""
  state="$(state_dir)"
  # the other volume layout (state.sh): the state stayed in the checkout
  # and ~/.local/state/benchbar is a link to it, so the checkout holds
  # the state of every CLI on the Mac
  if [[ -L "$user_state" ]]; then
    leads="$(readlink "$user_state" 2>/dev/null || true)"
    [[ "$leads" == /* || -z "$leads" ]] || leads="${user_state%/*}/${leads}"
    if [[ "$leads" == "${BENCHBAR_HOME}/"* ]] || [[ -d "$own" && "$user_state" -ef "$own" ]]; then :; else leads=""; fi
  fi
  if [[ -d "$BENCHBAR_HOME" ]]; then
    if [[ -L "$own" ]]; then
      info "${BENCHBAR_HOME} holds the CLI; its logs, backups and remembered benches are in ${state}"
    elif [[ -n "$leads" ]]; then
      warn "${user_state} leads to ${leads}, which holds the state (logs, backups, remembered benches) of every benchbar on this Mac; kept ${BENCHBAR_HOME}"
      info "move the state first, then run this again: rm ${user_state} && mv ${leads} ${user_state}"
      keep=1
    elif [[ -d "$own" && -n "$BREW_CLI" && ! -e "$state" && ! -L "$state" ]]; then
      # Homebrew's CLI would have moved it on its first run. Through a name
      # of its own: across volumes mv copies, and a copy cut short must not
      # pass for the state
      info "${BENCHBAR_HOME} holds the CLI; its logs, backups and remembered benches (.benchbar/) move to ${state}, where Homebrew's benchbar reads them"
      run mkdir -p "${state%/*}"
      if run mv "$own" "${state%/*}/.benchbar-moving.$$" && run mv "${state%/*}/.benchbar-moving.$$" "$state"; then
        [[ "$DRY" == "1" ]] || ok "moved ${own} to ${state}"
      else
        warn "could not move ${own} to ${state}; kept ${BENCHBAR_HOME}"
        if [[ -d "${state%/*}/.benchbar-moving.$$" && -d "$own" ]]; then
          info "${state%/*}/.benchbar-moving.$$ is a partial copy; the state is still in ${own}"
        elif [[ -d "${state%/*}/.benchbar-moving.$$" ]]; then
          info "the state is in ${state%/*}/.benchbar-moving.$$ now; mv it to ${state} by hand"
        fi
        keep=1
      fi
    elif [[ -d "$own" && -n "$BREW_CLI" ]]; then
      warn "${own} holds state (logs, backups, remembered benches), and Homebrew's benchbar already has its own in ${state}; kept ${BENCHBAR_HOME}"
      info "move what you need out of ${own}, then: mv ${BENCHBAR_HOME} ~/.Trash/"
      keep=1
    else
      info "${BENCHBAR_HOME} holds the CLI and its logs and backups (.benchbar/)"
    fi
    if [[ "$keep" == "1" ]]; then
      :
    elif [[ ! -e "${BENCHBAR_HOME}/benchbar" || ! -e "${BENCHBAR_HOME}/.git" ]]; then
      # BENCHBAR_HOME comes from the environment: a folder that is not this
      # installer's checkout is never removed, with --yes or without
      warn "${BENCHBAR_HOME} does not hold benchbar and .git, so it is not a BenchBar checkout; kept it"
    elif [[ "$YES" == "1" ]] || confirm "Remove ${BENCHBAR_HOME}?" n; then
      run rm -rf "$BENCHBAR_HOME"
      [[ "$DRY" == "1" ]] || ok "removed ${BENCHBAR_HOME}"
      CHANGED=1
    else
      info "kept ${BENCHBAR_HOME}"
    fi
  else
    same "no checkout at ${BENCHBAR_HOME}"
  fi
  # since 0.7.0 the state is outside the checkout, and Homebrew's CLI shares
  # it: this never removes it
  if [[ -d "$state" && -n "$BREW_CLI" ]]; then
    info "kept ${state}: Homebrew's benchbar uses it"
  elif [[ -d "$state" ]]; then
    info "kept ${state} (logs, backups, the remembered benches); move it to the Trash once you no longer need it"
  fi
  if [[ -n "$BREW_CLI" || -n "$BREW_APP" ]]; then
    step "Homebrew"
    info "Homebrew's copies stay; this installer did not put them there. To remove them as well:"
    [[ -z "$BREW_CLI" ]] || info "  benchbar uninstall-service --all, then: brew uninstall benchbar"
    [[ -z "$BREW_APP" ]] || info "  brew uninstall --cask benchbar-app"
  fi
  printf '\n'
  if [[ "$DRY" == "1" ]]; then ok "dry-run finished; nothing was removed"
  elif [[ "$CHANGED" == "1" ]]; then ok "BenchBar removed. Open a new terminal to drop the old PATH."
  else ok "nothing to remove (unchanged)"; fi
}

# shell_path_note: the PATH block is a zsh/bash line in RC_FILE. A fish
# user, or a bash user on a Mac (bash reads ~/.bash_profile there), gets the
# line to add by hand, so benchbar is on PATH in their shell too.
shell_path_note() {
  [[ "$DO_CLI" == "1" && "$DRY" != "1" ]] || return 0
  case "$(basename "${SHELL:-}")" in
    fish)
      info "your shell is fish, which does not read ${RC_FILE}; to put benchbar on PATH, run once: fish_add_path ${BIN_DIR}" ;;
    bash)
      [[ "$IS_LINUX" == "1" ]] && return 0
      info "your shell is bash, which does not read ${RC_FILE}; add this line to ~/.bash_profile: export PATH=\"$(rc_bin_dir):\$PATH\"" ;;
  esac
  return 0
}

# ---------------------------------------------------------------- main

main() {
  parse_args "$@"
  printf '\n%sBenchBar installer%s%s\n' "$B" "$R" "$([[ "$DRY" == "1" ]] && printf ' (dry-run: nothing is changed)')"
  BREW_CLI=""; BREW_APP=""
  if [[ "$IS_LINUX" == "1" ]]; then
    # no Homebrew half and no app on Linux
    [[ "$DO_CLI" == "1" ]] || die "there is no BenchBar app on Linux; --app-only has nothing to do" "run this without --app-only to install the command line tool"
    DO_APP=0
  else
    brew_detect
  fi
  if [[ "$UNINSTALL" == "1" ]]; then
    uninstall
    exit 0
  fi
  brew_guard
  printf '  Plan:\n'
  [[ "$DO_CLI" == "1" && "$IS_LINUX" == "1" ]] && printf '   1. check Linux and git\n   2. clone or update the CLI in %s, link it into %s, add that folder to PATH in %s\n   3. offer benchbar adopt for an existing bench, or benchbar install\n' "$BENCHBAR_HOME" "$BIN_DIR" "$RC_FILE"
  [[ "$DO_CLI" == "1" && "$IS_LINUX" != "1" ]] && printf '   1. check macOS, the Command Line Tools and Homebrew\n   2. clone or update the CLI in %s, link it into %s, add that folder to PATH in %s\n' "$BENCHBAR_HOME" "$BIN_DIR" "$RC_FILE"
  [[ "$DO_APP" == "1" ]] && printf '   3. install or update the BenchBar app in %s from the %s GitHub release (sha256 checked; build provenance and signature too, when they can be)\n' "$APP_DIR" "${PIN:-latest}"
  [[ "$DO_CLI" == "1" && "$IS_LINUX" != "1" ]] && printf '   4. offer benchbar adopt for an existing bench, or benchbar install\n'
  if [[ "$DO_CLI" == "1" && "$IS_LINUX" != "1" ]]; then
    printf '  This script never runs sudo. Homebrew'"'"'s installer, if you accept it, asks for your password itself.\n'
  else
    printf '  This script never runs sudo.\n'
  fi

  check_system
  [[ "$DO_CLI" == "1" ]] && install_cli
  [[ "$DO_APP" == "1" ]] && install_app
  [[ "$DO_CLI" == "1" ]] && offer_bench

  step "Done"
  if [[ "$DRY" == "1" ]]; then
    ok "dry-run finished; nothing was changed"
  elif [[ "$CHANGED" == "1" ]]; then
    ok "BenchBar is installed. Open a new terminal (or run: source ${RC_FILE}), then: benchbar --help"
  else
    ok "everything was already in place (unchanged)"
  fi
  shell_path_note
  [[ -d "$APP" ]] && info "app: open ${APP}"
  [[ "$DO_CLI" == "1" ]] && info "testing guide: ${BENCHBAR_HOME}/docs/testing.md"
  exit 0
}

main "$@"
