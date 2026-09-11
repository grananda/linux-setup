#!/usr/bin/env bash
#
# bootstrap.sh - set up a freshly installed CachyOS in one go: what Ansible needs
# to run, a clone of this repository, and then the playbook.
#
# It does only what Ansible cannot do for itself: exist, reach the AUR and
# Flathub, and find its playbook. Everything else - packages, dotfiles, services,
# secrets - is the playbook's job, not this script's.
#
# Usage:
#   ./bootstrap.sh                 everything: the bootstrap, then the playbook
#   ./bootstrap.sh --dry-run       show what it would do, without touching anything
#   ./bootstrap.sh --no-playbook   stop before the playbook
#   ./bootstrap.sh --no-upgrade    skip the full -Syu (only refresh the databases)
#
# Or straight from GitHub, without cloning first. It then clones the repository
# into $LINUX_SETUP_DIR (default ~/Git/linux-setup), or updates the clone already
# there, and runs the playbook from it:
#   curl -fsSL https://raw.githubusercontent.com/grananda/linux-setup/main/bootstrap.sh | bash
#   curl -fsSL ... | bash -s -- --dry-run
#
# Idempotent: running it twice does no harm. On a second run only what tracks
# "latest" does real work: the -Syu, the clone, and the Node LTS and Java the
# playbook installs.

set -euo pipefail

readonly REPO_URL="https://github.com/grananda/linux-setup.git"
readonly FLATHUB_URL="https://flathub.org/repo/flathub.flatpakrepo"

# The clone the script runs from, if any. Piped from curl there is no file behind
# it: BASH_SOURCE is empty ('curl | bash') or a pipe ('bash <(curl ...)'). A copy
# of the script downloaded on its own has no playbook next to it. Either way
# REPO_DIR stays empty, and the repository gets cloned.
readonly SELF="${BASH_SOURCE[0]:-}"
REPO_DIR=""
if [[ -f "$SELF" && -f "$(dirname -- "$SELF")/ansible/site.yml" ]]; then
    REPO_DIR="$(cd -- "$(dirname -- "$SELF")" && pwd)"
fi
readonly REPO_DIR

# Where the repository gets cloned when the script does not run from a clone.
# Otherwise, the clone it runs from is where the playbook runs.
readonly CLONE_DIR="${LINUX_SETUP_DIR:-$HOME/Git/linux-setup}"
readonly SETUP_DIR="${REPO_DIR:-$CLONE_DIR}"

# Hard dependencies. Without these Ansible either does not start or cannot reach
# the AUR and Flatpak.
#
# On a freshly installed CachyOS (Calamares) only 'ansible' and 'paru' are really
# missing; git, python, base-devel and flatpak ship with the ISO. All six are
# declared anyway: with --needed it costs nothing and it protects us from a future
# change in what the ISO ships.
#
# 'paru' lives in the [cachyos] repo as a binary, so nothing is built from the AUR
# here. This is the line that will have to change the day we move to plain Arch,
# where paru only exists in the AUR and has to be built with makepkg.
readonly -a HARD_DEPS=(base-devel git python ansible flatpak paru)

DRY_RUN=0
UPGRADE=1
PLAYBOOK=1
ARGS=()

if [[ -t 1 ]]; then
    readonly C_RESET=$'\e[0m' C_BOLD=$'\e[1m' C_DIM=$'\e[2m'
    readonly C_BLUE=$'\e[34m' C_GREEN=$'\e[32m' C_YELLOW=$'\e[33m' C_RED=$'\e[31m'
else
    readonly C_RESET='' C_BOLD='' C_DIM='' C_BLUE='' C_GREEN='' C_YELLOW='' C_RED=''
fi

step() { printf '\n%s==>%s %s%s%s\n' "$C_BLUE" "$C_RESET" "$C_BOLD" "$*" "$C_RESET"; }
info() { printf '    %s\n' "$*"; }
ok()   { printf '  %s+%s %s\n' "$C_GREEN" "$C_RESET" "$*"; }
warn() { printf '  %s!%s %s\n' "$C_YELLOW" "$C_RESET" "$*" >&2; }
die()  { printf '\n%serror:%s %s\n' "$C_RED" "$C_RESET" "$*" >&2; exit 1; }

# Run a command, or print it when --dry-run is in effect.
run() {
    if (( DRY_RUN )); then
        printf '  %s[dry-run]%s %s\n' "$C_DIM" "$C_RESET" "$*"
        return 0
    fi
    "$@"
}

usage() {
    if [[ -f "$SELF" ]]; then
        awk 'NR>2 && /^#/ { sub(/^# ?/, ""); print; next } NR>2 { exit }' "$SELF"
    else
        printf 'Usage: bootstrap.sh [--dry-run] [--no-playbook] [--no-upgrade]\n'
        # The variable's name is printed on purpose, not its value.
        # shellcheck disable=SC2016
        printf 'Piped from curl it clones the repository into $LINUX_SETUP_DIR (default ~/Git/linux-setup), or updates the clone there.\n'
        printf 'See %s\n' "${REPO_URL%.git}"
    fi
}

parse_args() {
    while (( $# )); do
        case "$1" in
            --dry-run)    DRY_RUN=1 ;;
            --no-upgrade) UPGRADE=0 ;;
            --no-playbook) PLAYBOOK=0 ;;
            -h|--help)    usage; exit 0 ;;
            *)            die "unknown option: $1 (try --help)" ;;
        esac
        shift
    done
}

# --- preflight checks -------------------------------------------------------

check_distro() {
    [[ -r /etc/os-release ]] || die "no /etc/os-release here; this does not look like a systemd distro"
    local id
    id="$(. /etc/os-release && printf '%s' "${ID:-}")"
    [[ "$id" == "cachyos" ]] || die "this bootstrap targets CachyOS only (detected: ${id:-unknown})"
    ok "CachyOS detected"
}

check_not_root() {
    (( EUID != 0 )) || die "do not run this as root or under sudo: it needs to know who your user is"
    ok "user ${USER}"
}

check_sudo() {
    command -v sudo >/dev/null || die "sudo is missing"
    if (( DRY_RUN )); then
        ok "sudo present (credentials not requested in --dry-run)"
        return
    fi
    if ! sudo -n true 2>/dev/null; then
        info "pacman needs your password"
        sudo -v || die "without sudo nothing can be installed"
    fi
    ok "sudo available"
}

check_network() {
    if curl -fsS --max-time 8 -o /dev/null https://archlinux.org/ 2>/dev/null; then
        ok "network reachable"
    else
        die "no connectivity; pacman will not be able to download anything"
    fi
}

# --- steps ------------------------------------------------------------------

# A full -Syu with both keyrings included. They go in the same transaction on
# purpose: a separate 'pacman -Sy keyring' is a partial upgrade, which on a rolling
# release is exactly how a system gets broken.
sync_system() {
    if (( UPGRADE )); then
        step "Upgrading the system and the keyrings"
        run sudo pacman -Syu --needed --noconfirm archlinux-keyring cachyos-keyring
    else
        step "Refreshing package databases (--no-upgrade)"
        run sudo pacman -Sy --noconfirm
        warn "without -Syu, installing on refreshed databases is a partial upgrade; use this for testing only"
    fi
}

install_hard_deps() {
    step "Hard dependencies"

    local -a missing=() present=()
    local pkg
    for pkg in "${HARD_DEPS[@]}"; do
        if pacman -Qq "$pkg" &>/dev/null; then
            present+=("$pkg")
        else
            missing+=("$pkg")
        fi
    done

    if (( ${#present[@]} )); then
        info "already present: ${present[*]}"
    fi

    if (( ${#missing[@]} == 0 )); then
        ok "nothing missing"
        return
    fi

    info "missing: ${missing[*]}"
    run sudo pacman -S --needed --noconfirm "${missing[@]}"
    if (( DRY_RUN )); then
        ok "would install: ${missing[*]}"
    else
        ok "installed: ${missing[*]}"
    fi
}

# Flathub is not configured by the flatpak package: it has to be added once by
# hand. --if-not-exists makes this idempotent.
add_flathub() {
    step "Flatpak remote"

    if flatpak remotes --system --columns=name 2>/dev/null | grep -qx flathub; then
        ok "flathub already configured"
        return
    fi

    run sudo flatpak remote-add --system --if-not-exists flathub "$FLATHUB_URL"
    ok "flathub added"
}

# The playbook runs from a clone, kept up to date. Piped from curl the first time,
# there is none yet: it gets cloned.
ensure_clone() {
    step "Repository"

    if [[ -n "$REPO_DIR" ]]; then
        update_clone "$REPO_DIR"
        return
    fi
    if [[ -f "$CLONE_DIR/ansible/site.yml" ]]; then
        update_clone "$CLONE_DIR"
        return
    fi
    if [[ -n "$(ls -A "$CLONE_DIR" 2>/dev/null)" ]]; then
        die "$CLONE_DIR exists and is not a clone of linux-setup; set LINUX_SETUP_DIR to clone elsewhere"
    fi

    run git clone --quiet "$REPO_URL" "$CLONE_DIR"
    if (( DRY_RUN )); then
        ok "would clone into $CLONE_DIR"
    else
        ok "cloned into $CLONE_DIR"
    fi
}

# By fast-forward only, so local commits and uncommitted changes are never
# overwritten. When that is not possible the script stops and says why, rather
# than run a playbook older than the one on GitHub.
update_clone() {
    local dir="$1" before after

    if ! git -C "$dir" rev-parse --abbrev-ref '@{upstream}' &>/dev/null; then
        warn "$dir tracks no upstream branch: used as it is, not updated"
        return
    fi

    before="$(git -C "$dir" rev-parse HEAD)"
    run git -C "$dir" pull --ff-only --quiet \
        || die "could not update $dir; git says why above. Usually local changes are in the way, or the history has diverged from GitHub. Sort that out and run again."
    after="$(git -C "$dir" rev-parse HEAD)"

    if (( DRY_RUN )); then
        ok "would update $dir"
    elif [[ "$before" == "$after" ]]; then
        ok "$dir is up to date"
    else
        ok "updated $dir: ${before:0:7} -> ${after:0:7}"
    fi

    # Running from this clone, the script executing now may be older than the
    # one just pulled. Start over with the new one, so the whole run comes from
    # the same version.
    if [[ "$dir" == "$REPO_DIR" && "$before" != "$after" ]] \
        && ! git -C "$dir" diff --quiet "$before" "$after" -- bootstrap.sh; then
        info "bootstrap.sh itself changed: starting over with the new version"
        exec bash "$REPO_DIR/bootstrap.sh" "${ARGS[@]}"
    fi
}

# Collections the playbook needs beyond what the 'ansible' package bundles
# (community.general, with the pacman and flatpak modules): kewlfft.aur, for the
# AUR.
install_collections() {
    step "Ansible collections"

    local requirements="$SETUP_DIR/ansible/requirements.yml"
    if [[ ! -f "$requirements" ]] && (( ! DRY_RUN )); then
        info "no ${requirements#"$SETUP_DIR"/}; the ansible package already bundles community.general"
        ok "nothing to do"
        return
    fi

    run ansible-galaxy collection install -r "$requirements"
    ok "collections installed"
}

# Ansible asks for the sudo password itself (-K): it cannot reuse the one this
# script was given. ansible.cfg is looked up in the working directory, hence -C.
run_playbook() {
    step "Playbook"

    if (( ! PLAYBOOK )); then
        info "skipped (--no-playbook). To run it, from $SETUP_DIR:"
        info "  ansible-playbook ansible/site.yml -K"
        return
    fi

    info "from $SETUP_DIR; at the BECOME prompt, your sudo password again"
    run env -C "$SETUP_DIR" ansible-playbook ansible/site.yml -K \
        || die "the playbook failed; fix the cause and run it again from $SETUP_DIR: ansible-playbook ansible/site.yml -K"
}

summary() {
    step "Done"
    if (( DRY_RUN )); then
        warn "this was a --dry-run: nothing was touched"
        return
    fi
    info "ansible: $(ansible --version 2>/dev/null | head -1 || echo 'not available')"
    info "paru:    $(paru --version 2>/dev/null | head -1 || echo 'not available')"
    if (( PLAYBOOK )); then
        printf '\n    Log out and back in: that is when the session picks up the default Node and Java.\n'
    fi
}

main() {
    ARGS=("$@")
    parse_args "$@"

    step "Preflight checks"
    check_distro
    check_not_root
    check_sudo
    check_network

    sync_system
    install_hard_deps
    add_flathub
    ensure_clone
    install_collections
    run_playbook
    summary
}

# Nothing runs until this last line. If a 'curl | bash' download is cut short,
# bash never reaches it and the script does nothing instead of something half-done.
main "$@"
