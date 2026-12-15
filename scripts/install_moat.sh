#!/usr/bin/env bash
#
# install_moat.sh -- installer for the moat sandbox tool.
#
# Installs, in the user's home directory (no root required for the files):
#
#   ~/.local/bin/moat                 moat binary (AaltoRSE/moat release)
#   ~/.local/bin/moat-harness-conf    harness configuration tool
#                                     (AaltoRSE/moat-harness-conf release)
#   ~/.config/moat/moat-config.yaml   default sandbox configuration
#                                     (an existing config is never overwritten)
#   ~/.config/moat-install/providers.json   LLM provider specification
#   ~/.bashrc or ~/.zshrc             PATH block for the binaries
#                                     (added only with the user's consent)
#   ~/agents-home                     agent home directories
#                                     (created by moat-harness-conf)
#
# On Linux, system packages curl, tar and apptainer are installed if
# missing, via aptdcon (PackageKit) with a sudo apt-get fallback. On
# macOS nothing is installed: curl and tar ship with the system, and
# Docker (the only runtime moat supports there) is checked for -- if
# it is missing, the script stops with installation instructions.
#
# LLM provider setup (moat-harness-conf) only runs when the machine is
# connected to the Aalto network.
#
# Usage:
#   curl -sSL <url-of-this-script> | bash     (interactive prompts read /dev/tty)
#   ./install_moat.sh [install|uninstall] [-h|--help]
#
# This script must be run as a regular user; sudo is only used for the
# apt-get fallback of package installation.

set -euo pipefail

# ---------------------------------------------------------------------------
# Configuration -- everything that gets installed lives in this block.
# Adjust here; nothing below should need editing.
# ---------------------------------------------------------------------------

# Download sources
MOAT_RELEASE_URL="https://github.com/AaltoRSE/moat/releases/latest/download"
HARNESS_RELEASE_URL="https://github.com/AaltoRSE/moat-harness-conf/releases/latest/download"
CONFIG_BASE_URL="https://raw.githubusercontent.com/AaltoRSE/aalto-moat/refs/heads/main/configs"

# Aalto network connectivity probe target
AALTO_PROBE_URL="https://llm-gateway.k8s.aalto.fi"

# Destinations (user-local)
BIN_DIR="$HOME/.local/bin"                       # executables
CONFIG_DIR="$HOME/.config/moat"                  # moat configuration
HARNESS_CONFIG_DIR="$HOME/.config/moat-install"  # provider specification
AGENTS_HOME_BASE="$HOME/agents-home"             # agent home directories

MOAT_CONFIG="$CONFIG_DIR/moat-config.yaml"
PROVIDERS_JSON="$HARNESS_CONFIG_DIR/providers.json"

# Start marker of the PATH block added to the shell rc file; its presence
# lets later runs detect the block (see path_block_present / check_path).
PATH_BLOCK_START="# >>> moat install >>>"

# Detect WSL2
is_wsl() {
    [ -n "${WSL_DISTRO_NAME:-}" ] || grep -qiE 'microsoft|wsl' /proc/version 2>/dev/null
}

# Downloaded artifacts (platform-specific tarballs)
MOAT_TARBALL="moat_$(uname -s)_$(uname -m).tar.gz"
HARNESS_TARBALL="moat-harness-conf_$(uname -s)_$(uname -m).tar.gz"
MOAT_TARBALL_URL="$MOAT_RELEASE_URL/$MOAT_TARBALL"
HARNESS_TARBALL_URL="$HARNESS_RELEASE_URL/$HARNESS_TARBALL"

# System packages to ensure
PKG_CURL="curl"
PKG_TAR="tar"
PKG_APPTAINER="apptainer"

# State flags
AALTO_NETWORK=false   # set by check_aalto_network, read by setup_providers

# Temporary download workspace, cleaned up on exit
TMP_WORKDIR=""

# ---------------------------------------------------------------------------
# Small helpers
# ---------------------------------------------------------------------------

info() { printf '%s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }
error() { printf 'error: %s\n' "$*" >&2; }
die() {
    error "$@"
    exit 1
}

# confirm "prompt" -- ask a y/N question, return 0 for yes, 1 for no.
# Reads from /dev/tty when stdin is not a terminal, so piping this script
# to bash (curl ... | bash) still allows interactive prompts.
confirm() {
    local prompt="$1" answer=""
    if [ -t 0 ]; then
        read -r -p "$prompt [y/N] " answer || return 1
    elif [ -r /dev/tty ]; then
        read -r -p "$prompt [y/N] " answer < /dev/tty || return 1
    else
        warn "No interactive terminal available; answering 'no'."
        return 1
    fi
    [[ "$answer" =~ ^[Yy]([Ee][Ss])?$ ]]
}

# path_block_present <rcfile> -- true if the moat PATH block is already
# present in the file, detected via its start marker.
path_block_present() {
    grep -qF "$PATH_BLOCK_START" "$1" 2>/dev/null
}

# add_path_block <rcfile> -- append the moat PATH block to the file. The
# marker lines let later runs detect the block (path_block_present), so
# the user is never asked about it twice.
add_path_block() {
    {
        printf '\n%s\n' "$PATH_BLOCK_START"
        printf '# Added by install_moat.sh: make the moat binaries available on PATH\n'
        printf 'export PATH="%s:$PATH"\n' "$BIN_DIR"
        printf '# <<< moat install <<<\n'
    } >> "$1"
}

# fetch <url> <dest-file> -- download a file, die with a clear message on failure
fetch() {
    local url="$1" dest="$2"
    info "Downloading $(basename "$dest") from $url"
    if ! curl -fsSL "$url" -o "$dest"; then
        die "Failed to download $url"
    fi
}

# apt_install <package> -- install a system package via aptdcon (PackageKit),
# falling back to sudo apt-get. Returns non-zero if both fail.
apt_install() {
    local pkg="$1"
    if command -v aptdcon >/dev/null 2>&1; then
        info "Installing package '$pkg' via aptdcon..."
        if aptdcon --install "$pkg"; then
            return 0
        fi
        warn "aptdcon failed to install '$pkg'."
    fi
    info "Falling back to: sudo apt-get install $pkg"
    sudo apt-get install -y "$pkg"
}

# ensure_command <command> <package> -- skip if command exists, otherwise
# try to install the package. Failure is non-fatal (warn only).
ensure_command() {
    local cmd="$1" pkg="$2"
    if command -v "$cmd" >/dev/null 2>&1; then
        info "'$cmd' is already installed."
        return 0
    fi
    warn "'$cmd' not found -- attempting to install package '$pkg'..."
    if ! apt_install "$pkg"; then
        warn "Could not install '$pkg'. Install it manually, then re-run this script."
        return 0
    fi
    if command -v "$cmd" >/dev/null 2>&1; then
        info "'$pkg' installed successfully."
    else
        warn "'$pkg' was installed but '$cmd' is still not available."
    fi
}

# ---------------------------------------------------------------------------
# Install steps (each step is a function; orchestrated by do_install)
# ---------------------------------------------------------------------------

# Ask the user about the Aalto network and verify with a connectivity probe.
# Only sets AALTO_NETWORK; provider setup is skipped when it stays false.
check_aalto_network() {
    info "LLM provider setup requires access to the Aalto network."
    if confirm "Are you currently on the Aalto network?"; then
        info "Checking connectivity to ${AALTO_PROBE_URL}..."
        if curl -fsS --max-time 10 -o /dev/null "$AALTO_PROBE_URL"; then
            AALTO_NETWORK=true
            info "Aalto network is reachable."
            return 0
        fi
        warn "Could not reach ${AALTO_PROBE_URL}."
        warn "You do not appear to be connected to the Aalto network."
        if ! confirm "Continue the installation without provider setup?"; then
            die "Aborted by user. Re-run this script from the Aalto network."
        fi
    else
        info "Continuing without provider setup."
    fi
    AALTO_NETWORK=false
    warn "LLM providers will NOT be configured."
    warn "Re-run this script from the Aalto network to set them up."
}

# Check that Docker is available on macOS. moat supports only the Docker
# runtime there, and Docker Desktop cannot be installed non-interactively
# from a script, so nothing is installed. A missing Docker is fatal: the
# installation instructions are printed in a prominent block and the
# script stops. An installed-but-not-running Docker only warns.
check_docker_macos() {
    if ! command -v docker >/dev/null 2>&1; then
        local dmg_url
        if [ "$(uname -m)" = "arm64" ]; then
            dmg_url="https://desktop.docker.com/mac/main/arm64/Docker.dmg"
        else
            dmg_url="https://desktop.docker.com/mac/main/amd64/Docker.dmg"
        fi
        cat >&2 <<EOF
################################################################################
# Docker is not installed -- moat on macOS requires Docker Desktop.
#
# To install Docker Desktop:
#   1. Download it from https://www.docker.com/products/docker-desktop/
#      or get the dmg for this machine directly:
#        $dmg_url
#   2. Open Docker.dmg and drag Docker into /Applications.
#   3. Start Docker Desktop and wait until it is running.
#
# Then re-run this script to continue the installation.
################################################################################
EOF
        die "Installation aborted because Docker is missing."
    elif ! docker info >/dev/null 2>&1; then
        warn "Docker is installed, but its daemon is not reachable."
        warn "Start Docker Desktop, wait for it to finish starting, then re-run this script."
    else
        info "Docker is installed and running."
    fi
}

# Ensure curl, tar and apptainer are available, installing missing packages
# (Linux). On macOS, curl and tar ship with the system and Docker is only
# checked for (see check_docker_macos).
install_dependencies() {
    info "Checking dependencies..."
    if [ "$(uname -s)" = "Darwin" ]; then
        for cmd in curl tar; do
            if command -v "$cmd" >/dev/null 2>&1; then
                info "'$cmd' is already installed."
            else
                warn "'$cmd' not found, although it normally ships with macOS."
            fi
        done
        check_docker_macos
        return 0
    fi
    if is_wsl && ! command -v apptainer >/dev/null 2>&1; then
        info "WSL detected: adding Apptainer PPA and FUSE dependencies..."
        sudo add-apt-repository -y ppa:apptainer/ppa
        sudo apt-get update -qq
        sudo apt-get install -y -qq curl tar squashfuse fuse2fs uidmap apptainer
        return 0
    fi
    ensure_command curl "$PKG_CURL"
    ensure_command tar "$PKG_TAR"
    ensure_command apptainer "$PKG_APPTAINER"
}

# Download and install both release binaries, overwriting existing versions
install_binaries() {
    mkdir -p "$BIN_DIR"
    TMP_WORKDIR="$(mktemp -d)"

    info "Fetching moat binary..."
    curl -fsSL "$MOAT_TARBALL_URL" | tar -xz -C "$TMP_WORKDIR" moat
    install -m 0755 "$TMP_WORKDIR/moat" "$BIN_DIR/moat"

    info "Fetching moat-harness-conf binary..."
    curl -fsSL "$HARNESS_TARBALL_URL" | tar -xz -C "$TMP_WORKDIR" moat-harness-conf
    install -m 0755 "$TMP_WORKDIR/moat-harness-conf" "$BIN_DIR/moat-harness-conf"

    info "Binaries installed to $BIN_DIR (existing files overwritten)."
}

# If the session is Wayland, add the Wayland socket as a mount to the
# vscode and vscodium environments so their sandboxes can reach the
# display server. Only run right after the template config was created;
# an existing user config is never touched. The mount path keeps $UID
# literal (single quotes) -- moat expands it per user at runtime.
# Called from install_configs; needs the moat binary, not the harnesses.
configure_wayland() {
    if [ "${XDG_SESSION_TYPE:-}" != "wayland" ]; then
        info "Session type is '${XDG_SESSION_TYPE:-unknown}', not wayland -- skipping Wayland socket mounts."
        return 0
    fi
    info "Wayland session detected -- adding Wayland socket mounts for vscode and vscodium..."
    if ! "$BIN_DIR/moat" -c $MOAT_CONFIG config append envs.vscode.mounts '/run/user/$UID/wayland-0'; then
        warn "Failed to add the Wayland socket mount to the vscode environment."
    fi
    if ! "$BIN_DIR/moat" -c $MOAT_CONFIG config append envs.vscodium.mounts '/run/user/$UID/wayland-0'; then
        warn "Failed to add the Wayland socket mount to the vscodium environment."
    fi
}

# On macOS, set the default runtime to docker (moat only supports
# Docker Desktop there -- see check_docker_macos). Only run right after
# the template config was created; an existing user config is never
# touched. Called from install_configs; needs the moat binary.
configure_runtime() {
    if [ "$(uname -s)" != "Darwin" ]; then
        return 0
    fi
    info "macOS detected -- setting default runtime to docker..."
    if ! "$BIN_DIR/moat" -c $MOAT_CONFIG config set defaults.runtime docker; then
        warn "Failed to set the default runtime to docker."
    fi
}

# Fetch the configuration files. moat-config.yaml is never overwritten;
# providers.json is refreshed on every run. A freshly created template
# config is adapted to the user's system (see configure_wayland and
# configure_runtime).
install_configs() {
    mkdir -p "$CONFIG_DIR" "$HARNESS_CONFIG_DIR"

    if [ -f "$MOAT_CONFIG" ]; then
        info "Existing config found at $MOAT_CONFIG -- leaving it untouched."
    elif [ "$(uname -s)" = "Darwin" ]; then
        fetch "$CONFIG_BASE_URL/moat-config-mac.yaml" "$MOAT_CONFIG"
        info "Installed macOS config to $MOAT_CONFIG"
        configure_runtime
    elif is_wsl; then
        fetch "$CONFIG_BASE_URL/moat-config-wsl.yaml" "$MOAT_CONFIG"
        info "Installed WSL config to $MOAT_CONFIG"
    else
        fetch "$CONFIG_BASE_URL/moat-config.yaml" "$MOAT_CONFIG"
        info "Installed default config to $MOAT_CONFIG"
        configure_wayland
        configure_runtime
    fi

    fetch "$CONFIG_BASE_URL/providers.json" "$PROVIDERS_JSON"
    info "Installed provider specification to $PROVIDERS_JSON"
}

# Configure LLM providers (agent homes, provider registrations) with
# moat-harness-conf. Only runs when the Aalto network check passed.
setup_providers() {
    if [ "$AALTO_NETWORK" != true ]; then
        return 0
    fi
    info "Configuring LLM providers with moat-harness-conf..."
    local extra_flags=""
    if [ "$(uname -s)" = "Darwin" ]; then
        extra_flags="--plain"
    fi
    if ! "$BIN_DIR/moat-harness-conf" \
        --home-base "$AGENTS_HOME_BASE" \
        --provider-specification "$PROVIDERS_JSON" \
        $extra_flags; then
        warn "moat-harness-conf failed. You can re-run this script to retry."
    else
        info "Providers configured (agent homes under $AGENTS_HOME_BASE)."
    fi
}

# Ensure the binary directory is on PATH. If it is not, ask the user
# whether to add a marked PATH block to ~/.bashrc (or ~/.zshrc); the
# marker lets later runs detect the block and skip the question. A
# 'no' answer is not recorded, so the question repeats on later runs
# until the block is added. Never fails the installation. This also
# covers WSL (no special case anymore).
check_path() {
    case ":$PATH:" in
        *":$BIN_DIR:"*) return 0 ;;
    esac
    local rcfile="$HOME/.bashrc"
    case "${SHELL:-}" in
        */zsh) rcfile="$HOME/.zshrc" ;;
    esac
    if path_block_present "$rcfile"; then
        info "$rcfile already adds $BIN_DIR to the PATH (start a new shell, or 'source $rcfile', to pick it up)."
        return 0
    fi
    warn "$BIN_DIR is not on your PATH."
    if confirm "Add it permanently to $rcfile?"; then
        add_path_block "$rcfile"
        info "PATH block added to $rcfile -- takes effect in new shells (or: source $rcfile)."
    else
        warn "Fix with:  export PATH=\"$BIN_DIR:\$PATH\""
        warn "Add that line to your $rcfile to make it permanent."
    fi
}

# ---------------------------------------------------------------------------
# Orchestration
# ---------------------------------------------------------------------------

do_install() {
    info "Installing moat..."
    check_aalto_network
    install_dependencies
    install_binaries
    install_configs
    setup_providers
    check_path

    info "Installation finished. Summary:"
    info "  binaries : $BIN_DIR/moat, $BIN_DIR/moat-harness-conf"
    info "  config   : $MOAT_CONFIG (existing configs are never overwritten)"
    info "  providers: $PROVIDERS_JSON"
    if [ "$AALTO_NETWORK" = true ]; then
        info "  agent homes: $AGENTS_HOME_BASE (providers were configured)"
    else
        info "  provider setup was skipped (no Aalto network)"
    fi
}

# Remove a single named file; never recursive
remove_file() {
    if [ -e "$1" ]; then
        info "Removing $1"
        rm "$1"
    fi
}

# Remove a single named directory only if it is empty (rmdir, never rm -r)
remove_dir() {
    if [ -d "$1" ]; then
        if rmdir "$1" 2>/dev/null; then
            info "Removing empty directory $1"
        else
            warn "Skipped $1 (not empty -- remove its contents manually if desired)"
        fi
    fi
}

do_uninstall() {
    info "Uninstalling moat (removing each file individually, no recursion)..."
    remove_file "$BIN_DIR/moat"
    remove_file "$BIN_DIR/moat-harness-conf"
    remove_file "$CONFIG_DIR/moat-config.yaml"
    remove_dir "$CONFIG_DIR"
    remove_file "$PROVIDERS_JSON"
    remove_dir "$HARNESS_CONFIG_DIR"
    info "Uninstall complete."
    info "Note: $AGENTS_HOME_BASE, the PATH block in your shell rc file, and"
    info "system packages (apptainer, ...) were left untouched."
}

# ---------------------------------------------------------------------------
# Help and entry point
# ---------------------------------------------------------------------------

usage() {
    cat <<EOF
install_moat.sh -- installer for the moat sandbox tool

Usage:
  install_moat.sh              install moat (default)
  install_moat.sh install      install moat
  install_moat.sh uninstall    remove the files installed by this script
  install_moat.sh -h|--help    show this help

What gets installed, and where (all paths configurable at the top of
this script):
  $BIN_DIR/moat                        moat binary (AaltoRSE/moat release)
  $BIN_DIR/moat-harness-conf           harness configuration tool
                                       (AaltoRSE/moat-harness-conf release)
  $CONFIG_DIR/moat-config.yaml         default sandbox configuration
                                       (an existing config is never overwritten)
  $HARNESS_CONFIG_DIR/providers.json   LLM provider specification
  ~/.bashrc / ~/.zshrc                 PATH block for the binaries
                                       (added only with your consent)
  $AGENTS_HOME_BASE                    agent home directories
                                       (created by moat-harness-conf)

On Linux, system packages curl, tar and apptainer are installed if
missing, using aptdcon (PackageKit) or, as a fallback, sudo apt-get.
On macOS nothing is installed: curl and tar ship with the system, and
Docker (the only container runtime moat supports there) is checked
for; if it is missing, the script aborts with installation
instructions (it only warns if Docker is installed but not running).

Notes:
  - LLM provider setup only runs when connected to the Aalto network;
    re-run the script later from the Aalto network to configure providers.
  - 'uninstall' removes each installed file individually (no recursive
    deletion) and leaves agent homes and system packages untouched.
  - Interactive prompts read from the terminal, so the script also works
    when piped to bash: curl -sSL <url> | bash
EOF
}

main() {
    local action="install"
    while [ $# -gt 0 ]; do
        case "$1" in
            install | uninstall)
                action="$1"
                ;;
            -h | --help)
                usage
                return 0
                ;;
            *)
                error "Unknown argument: '$1' (see --help)"
                usage >&2
                exit 1
                ;;
        esac
        shift
    done

    cleanup_trap() { rm -rf "$TMP_WORKDIR"; }
    trap cleanup_trap EXIT

    case "$action" in
        install) do_install ;;
        uninstall) do_uninstall ;;
    esac
}

main "$@"
