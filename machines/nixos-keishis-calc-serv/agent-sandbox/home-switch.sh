#!/usr/bin/env bash
set -euo pipefail

die() {
    printf 'agent-home-switch: %s\n' "$*" >&2
    exit 1
}

migrate=0
if [[ ${1:-} == --migrate ]]; then
    migrate=1
    shift
fi
[[ $# == 1 ]] || die "usage: agent-home-switch [--migrate] FLAKE_DIRECTORY"
[[ ${AGENT_SANDBOX:-} != 1 ]] || die "run this command on the host, outside agent-sandbox"
[[ $(id -u) != 0 ]] || die "run as the user who owns the sandbox, without sudo"
flake_dir="$(realpath -e -- "$1")"
[[ -f $flake_dir/flake.nix ]] || die "the supplied directory does not contain flake.nix"

readonly sandbox_root="${AGENT_SANDBOX_ROOT:?AGENT_SANDBOX_ROOT is not set}"
current_uid="$(id -u)"
current_gid="$(id -g)"
readonly sandbox_home="$sandbox_root/by-uid/$current_uid"
readonly state_dir="$sandbox_home/.local/state"
readonly profiles="$state_dir/nix/profiles"
readonly daemon_uri="unix:///nix/var/nix/daemon-socket/socket"
[[ ! -L $sandbox_home && -d $sandbox_home && $(realpath -e -- "$sandbox_home") == "$sandbox_home" ]] ||
    die "sandbox home is missing or invalid; ask an administrator to run: agent-sandbox-prepare $current_uid"
[[ $(stat -c '%u:%g:%a' -- "$sandbox_home") == "$current_uid:$current_gid:700" ]] ||
    die "sandbox home has an unexpected owner or mode"
for path in "$profiles" "$state_dir/agent-nix-state"; do
    [[ $(realpath -m -- "$path") == "$path" ]] ||
        die "profile state must not use symlinked directories: $path"
done

mkdir -p -- "$state_dir"
# Launchers take a shared lock while protecting their selected generation. An
# update serializes with that operation, but not with whole running sessions.
exec 9>"$state_dir/agent-home-switch.lock"
flock 9
mkdir -p -- "$profiles"

register_generation() {
    local generation=$1 target
    [[ -L $generation ]] || die "profile generation is not a symlink: $generation"
    target="$(readlink -- "$generation")"
    [[ $target == /nix/store/* && ${target#/nix/store/} != */* ]] ||
        die "profile generation does not point directly into the Nix store: $generation"
    if [[ -e $target ]]; then
        NIX_REMOTE="$daemon_uri" nix-store --realise "$target" --add-root "$generation" --indirect >/dev/null
    elif [[ $migrate == 1 ]]; then
        printf 'Leaving missing historical generation for inspection: %s\n' "$generation" >&2
    else
        die "profile target has been collected; rerun with --migrate: $generation"
    fi
}

register_current() {
    local name=$1 current="$profiles/$1" generation
    [[ -e $current || -L $current ]] || return 0
    [[ -L $current ]] || die "current profile is not a symlink: $current"
    generation="$(readlink -- "$current")"
    [[ $generation == "$name"-*-link && $generation != */* ]] ||
        die "unexpected current profile link: $current"
    register_generation "$profiles/$generation"
}

[[ ! -e $sandbox_home/.nix-profile || -L $sandbox_home/.nix-profile ]] ||
    die ".nix-profile is not a symlink"
if [[ $migrate == 1 ]]; then
    shopt -s nullglob
    for generation in "$profiles"/profile-*-link "$profiles"/home-manager-*-link; do
        register_generation "$generation"
    done
    # Keep broken links for inspection while allowing HM to build a new current
    # generation. Existing credentials and other home files are untouched.
    for current in "$profiles/profile" "$profiles/home-manager"; do
        if [[ -L $current && ! -e $current ]]; then
            backup_dir="$(mktemp -d "$state_dir/agent-home-migration.XXXXXXXX")"
            mv -- "$current" "$backup_dir/"
            printf 'Saved broken current profile link in %s\n' "$backup_dir" >&2
        fi
    done
    if [[ -L $sandbox_home/.nix-profile && ! -e $state_dir/agent-nix-profile-before-migration.txt ]]; then
        readlink -- "$sandbox_home/.nix-profile" >"$state_dir/agent-nix-profile-before-migration.txt"
    fi
elif [[ -L $sandbox_home/.nix-profile && $(readlink -- "$sandbox_home/.nix-profile") != "$profiles/profile" ]]; then
    die "legacy profile link; stop existing sandboxes and rerun with --migrate"
fi

register_current profile
register_current home-manager
# Give nix-env an explicit profile entry even on first use. This prevents it
# from selecting the normal user's profile outside the dedicated home.
ln -sfnT -- "$profiles/profile" "$sandbox_home/.nix-profile"

# The existing #sandbox HM configuration uses username 'agent'. Scope that name
# and all home paths to activation; the caller retains their normal UID and
# shell environment. Use the wrapper's config.nix.package, also for nix-store.
# HM also probes legacy profiles/gcroots beneath NIX_STATE_DIR using $USER.
# Keep those probes private so it cannot migrate a real host user's profile.
# An explicit daemon URI still connects Nix to the normal host daemon.
env -u NIX_PROFILE -u NIX_USER_PROFILE_DIR \
    HOME="$sandbox_home" USER=agent LOGNAME=agent \
    AGENT_SANDBOX_HOME="$sandbox_home" \
    XDG_CONFIG_HOME="$sandbox_home/.config" \
    XDG_DATA_HOME="$sandbox_home/.local/share" \
    XDG_STATE_HOME="$state_dir" \
    XDG_CACHE_HOME="$sandbox_home/.cache" \
    NIX_STATE_DIR="$state_dir/agent-nix-state" \
    NIX_REMOTE="$daemon_uri" \
    home-manager switch --impure --flake "path:$flake_dir#sandbox"

[[ -L $sandbox_home/.nix-profile && $(readlink -- "$sandbox_home/.nix-profile") == "$profiles/profile" ]] ||
    die "activation changed .nix-profile to an unsupported location"
[[ -e $profiles/profile ]] || die "activation did not create a usable Nix profile"
register_current profile
register_current home-manager
printf 'Applied the persistent agent home. Start a new sandbox to use the updated profile.\n'
