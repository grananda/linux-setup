#!/usr/bin/env bash
#
# bootstrap.sh - bring a freshly installed CachyOS to the point where Ansible can run.
#
# It does only what Ansible cannot do for itself: exist, and be able to talk to
# the AUR and to Flathub. Everything else - packages, dotfiles, services, secrets -
# is the playbook's job, not this script's.
#
# Usage:
#   ./bootstrap.sh                 install and upgrade
#   ./bootstrap.sh --dry-run       show what it would do, without touching anything
#   ./bootstrap.sh --no-upgrade    skip the full -Syu (only refresh the databases)
#
# Or straight from GitHub, without cloning first:
#   curl -fsSL https://raw.githubusercontent.com/grananda/linux-setup/main/bootstrap.sh | bash
#   curl -fsSL ... | bash -s -- --dry-run
#
# Idempotent: running it twice does no harm. Only the -Syu can do real work on a
# second run, and only because the mirrors have moved on since the first.

set -euo pipefail

readonly REPO_URL="https://github.com/grananda/linux-setup.git"
readonly REQUIREMENTS_URL="https://raw.githubusercontent.com/grananda/linux-setup/main/ansible/requirements.yml"
readonly FLATHUB_URL="https://flathub.org/repo/flathub.flatpakrepo"

# Where the script lives, if anywhere. Piped from curl there is no file behind it:
# BASH_SOURCE is empty ('curl | bash') or a pipe ('bash <(curl ...)'), and there is
# no clone around it to find ansible/ in. REPO_DIR stays empty in that case.
readonly SELF="${BASH_SOURCE[0]:-}"
if [[ -f "$SELF" ]]; then
    readonly REPO_DIR="$(cd -- "$(dirname -- "$SELF")" && pwd)"
else
    readonly REPO_DIR=""
fi
readonly REQUIREMENTS="${REPO_DIR:+${REPO_DIR}/ansible/requirements.yml}"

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
        printf 'Usage: bootstrap.sh [--dry-run] [--no-upgrade]\nSee %s\n' "${REPO_URL%.git}"
    fi
}

parse_args() {
    while (( $# )); do
        case "$1" in
            --dry-run)    DRY_RUN=1 ;;
            --no-upgrade) UPGRADE=0 ;;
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

# Collections the playbook needs beyond what the 'ansible' package bundles
# (community.general, with the pacman and flatpak modules): kewlfft.aur, for the
# AUR. Piped from curl there is no clone to read the list from, so it comes from
# the repository the script itself came from.
install_collections() {
    step "Ansible collections"

    local requirements="$REQUIREMENTS"
    if [[ -z "$requirements" ]]; then
        info "no local clone (piped from curl): fetching requirements.yml from GitHub"
        if (( DRY_RUN )); then
            requirements="<temp file>"
        else
            requirements="$(mktemp)"
        fi
        run curl -fsSL -o "$requirements" "$REQUIREMENTS_URL"
    elif [[ ! -f "$requirements" ]]; then
        info "no ${requirements#"$REPO_DIR"/}; the ansible package already bundles community.general"
        ok "nothing to do"
        return
    fi

    run ansible-galaxy collection install -r "$requirements"
    if [[ -z "$REQUIREMENTS" ]] && (( ! DRY_RUN )); then
        rm -f "$requirements"
    fi
    ok "collections installed"
}

summary() {
    step "Done"
    if (( DRY_RUN )); then
        warn "this was a --dry-run: nothing was touched"
        return
    fi
    info "ansible: $(ansible --version 2>/dev/null | head -1 || echo 'not available')"
    info "paru:    $(paru --version 2>/dev/null | head -1 || echo 'not available')"
    if [[ -n "$REPO_DIR" ]]; then
        printf '\n    Next step, from %s:\n      ansible-playbook ansible/site.yml -K\n' "$REPO_DIR"
    else
        printf '\n    Next step: clone %s and, from the clone:\n      ansible-playbook ansible/site.yml -K\n' "$REPO_URL"
    fi
}

main() {
    parse_args "$@"

    step "Preflight checks"
    check_distro
    check_not_root
    check_sudo
    check_network

    sync_system
    install_hard_deps
    add_flathub
    install_collections
    summary
}

# Nothing runs until this last line. If a 'curl | bash' download is cut short,
# bash never reaches it and the script does nothing instead of something half-done.
main "$@"
