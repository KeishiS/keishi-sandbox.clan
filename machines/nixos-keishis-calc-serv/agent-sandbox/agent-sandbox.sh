#!/usr/bin/env bash
set -euo pipefail

die() { printf 'agent-sandbox: %s\n' "$*" >&2; exit 1; }
usage() {
    cat <<'EOF'
Usage: agent-sandbox [--gpu] [--kvm] [--scratch RELATIVE_DIR]... [-- COMMAND...]
       agent-sandbox --clean

Run from a project below /sandbox/projects/<uid> or your real home's Gits directory.
--scratch overlays an existing, untracked directory with disposable session data.
--clean removes abandoned sessions only; live sessions are locked and skipped.
EOF
}

gpu=0 kvm=0 clean=0
scratch=()
while [[ $# -gt 0 ]]; do
    case $1 in
        --gpu) gpu=1; shift ;;
        --kvm) kvm=1; shift ;;
        --scratch) [[ $# -ge 2 ]] || die '--scratch requires a relative directory'; scratch+=("$2"); shift 2 ;;
        --clean) clean=1; shift ;;
        --help|-h) usage; exit 0 ;;
        --) shift; break ;;
        *) die "unknown option: $1 (use -- before a command)" ;;
    esac
done

root=${AGENT_SANDBOX_ROOT:?}
uid=$(id -u)
gid=$(id -g)
[[ $uid != 0 ]] || die 'run as a normal user'
[[ ${AGENT_SANDBOX:-0} != 1 ]] || die 'start a new sandbox from the host'
[[ $root == /* && $root != / ]] || die 'invalid sandbox root'
sandbox_home="$root/by-uid/$uid"
projects="$root/projects/$uid"
sessions="$root/sessions/$uid"
if (( clean )); then
    (( !gpu && !kvm && ${#scratch[@]} == 0 && $# == 0 )) || die '--clean must be used alone'
fi
for dir in "$sandbox_home" "$projects" "$sessions"; do
    [[ ! -L $dir && -d $dir ]] || die "missing directory: $dir (ask an administrator to run: agent-sandbox-prepare $uid)"
    [[ $(stat -c '%u:%g:%a' "$dir") == "$uid:$gid:700" ]] || die "unexpected owner or permissions: $dir"
done

# Builds may make directories read-only. Repair only physical, owned directories
# in an inactive session: never follow links into the persistent home/project.
remove_session() {
    find -P "$1" -xdev -type d -uid "$uid" -exec chmod u+rwx -- '{}' \; &&
        rm -rf --one-file-system -- "$1"
}

# Each session holds its own lock until bwrap and its children have stopped.
# Never use age-based deletion: a multiplexer may keep a session alive for weeks.
clean_sessions() {
    local old lockfd allocation
    exec {allocation}>"$sessions/.allocation.lock"
    flock "$allocation"
    shopt -s nullglob
    for old in "$sessions"/session.*; do
        [[ -d $old && ! -L $old && $(stat -c %u "$old") == "$uid" ]] || continue
        [[ -f $old/.lock && ! -L $old/.lock ]] || continue
        exec {lockfd}<>"$old/.lock"
        if flock -n "$lockfd"; then
            remove_session "$old" || die "cannot remove abandoned session: $old"
        fi
        exec {lockfd}>&-
    done
    exec {allocation}>&-
}
if (( clean )); then clean_sessions; exit 0; fi

cwd=$(pwd -P)
project=
roots=("$projects")
if [[ -d $HOME/Gits ]]; then roots+=("$(realpath -e -- "$HOME/Gits")"); fi
for base in "${roots[@]}"; do
    [[ $cwd == "$base/"* ]] || continue
    relative=${cwd#"$base/"}
    project="$base/${relative%%/*}"
    break
done
[[ -n $project && -d $project && ! -L $project ]] || die 'run inside a project under /sandbox/projects/<uid> or ~/Gits'
[[ $project != /storage && $project != /storage/* ]] || die '/storage projects are not supported'
[[ $project != "$sandbox_home" && $project != "$sandbox_home/"* ]] || die 'keep projects outside the persistent sandbox home'

# A linked worktree also needs its common Git directory, within this project.
if git -C "$cwd" rev-parse --git-dir >/dev/null 2>&1; then
    for kind in --git-dir --git-common-dir; do
        git_dir=$(git -C "$cwd" rev-parse --path-format=absolute "$kind")
        git_dir=$(realpath -e -- "$git_dir")
        [[ $git_dir == "$project/"* ]] || die "Git metadata is outside the project: $git_dir"
    done
fi

scratch_paths=()
for path in "${scratch[@]}"; do
    [[ $path != /* && $path != '' ]] || die '--scratch requires a relative directory'
    destination=$(realpath -e -- "$cwd/$path") || die "create the scratch directory first: $path"
    [[ -d $destination && $destination == "$cwd/"* ]] || die "scratch must be below the working directory: $path"
    [[ /${destination#"$project/"}/ != */.git/* ]] || die 'Git metadata cannot be scratch space'
    if git -C "$cwd" rev-parse --git-dir >/dev/null 2>&1; then
        tracked=$(git -C "$cwd" ls-files -- "$destination")
        [[ -z $tracked ]] || die "scratch contains tracked files: $path"
    fi
    for previous in "${scratch_paths[@]}"; do
        [[ $destination != "$previous" && $destination != "$previous/"* && $previous != "$destination/"* ]] || die 'scratch directories must not overlap'
    done
    scratch_paths+=("$destination")
done

device_args=()
if (( gpu )); then
    [[ -c /dev/kfd && -r /dev/kfd && -w /dev/kfd ]] || die 'GPU requested but /dev/kfd is unavailable or inaccessible'
    shopt -s nullglob
    render_nodes=(/dev/dri/renderD*)
    (( ${#render_nodes[@]} )) || die 'GPU requested but no render nodes exist'
    device_args+=(--ro-bind /sys /sys --dev-bind /dev/kfd /dev/kfd
        --ro-bind-try /run/opengl-driver /run/opengl-driver
        --ro-bind-try /etc/OpenCL/vendors /etc/OpenCL/vendors)
    for node in "${render_nodes[@]}"; do
        [[ -r $node && -w $node ]] || die "GPU render node is inaccessible: $node"
        device_args+=(--dev-bind "$node" "$node")
    done
fi
if (( kvm )); then
    [[ -c /dev/kvm && -r /dev/kvm && -w /dev/kvm ]] || die 'KVM requested but /dev/kvm is unavailable or inaccessible (check kvm group membership)'
    device_args+=(--dev-bind /dev/kvm /dev/kvm)
fi
[[ -S /nix/var/nix/daemon-socket/socket ]] || die 'Nix daemon socket is unavailable'

# Hold a directory-wide allocation lock so --clean cannot race creation of .lock.
exec {allocation_fd}>"$sessions/.allocation.lock"
flock "$allocation_fd"
session=$(mktemp -d "$sessions/session.XXXXXXXX")
exec {session_fd}>"$session/.lock"
flock "$session_fd"
flock -u "$allocation_fd"
exec {allocation_fd}>&-
child=
sync_read=
# Called indirectly by the EXIT trap, including during signal handling.
# shellcheck disable=SC2329
cleanup() {
    local status=$?
    trap - EXIT
    trap '' INT TERM HUP
    if [[ -n $child ]]; then
        kill -TERM "$child" 2>/dev/null || true
        wait "$child" 2>/dev/null || true
        # bwrap's monitor may exit before its PID namespace has been destroyed.
        [[ -z $sync_read ]] || cat <&"$sync_read" >/dev/null
    fi
    remove_session "$session" || printf 'agent-sandbox: cleanup failed: %s\n' "$session" >&2
    exit "$status"
}
trap cleanup EXIT
mkdir -p "$session"/{tmp,cache,build,runtime,scratch}
chmod 700 "$session/runtime"

# Freeze the current profile for this session before releasing the HM update lock.
mkdir -p "$sandbox_home/.local/state"
exec {profile_fd}>"$sandbox_home/.local/state/agent-home-switch.lock"
flock -s "$profile_fd"
if [[ -L $sandbox_home/.nix-profile || -e $sandbox_home/.nix-profile ]]; then
    profile=$(readlink -e -- "$sandbox_home/.nix-profile") || die 'broken .nix-profile; run agent-home-switch --migrate from the host'
    [[ $profile == /nix/store/* && -d $profile/bin ]] || die '.nix-profile must resolve to a Nix store profile'
    link=$(readlink -- "$sandbox_home/.nix-profile") || die '.nix-profile must be a symlink'
    [[ $link == "$sandbox_home/.local/state/nix/profiles/profile" || $link == /nix/store/* ]] || die 'legacy .nix-profile path; run agent-home-switch --migrate from the host'
    if [[ $link != /nix/store/* ]]; then
        profiles="$sandbox_home/.local/state/nix/profiles"
        [[ $(realpath -e -- "$profiles") == "$profiles" ]] || die 'profile directory must stay inside the sandbox home'
        generation=$(readlink -- "$profiles/profile") || die 'invalid current profile link'
        [[ $generation == profile-*-link && $generation != */* ]] || die 'profile generation must stay inside the sandbox home'
        [[ $(readlink -- "$profiles/$generation") == "$profile" ]] || die 'profile generation must point directly into the Nix store'
    fi
    nix-store --realise "$profile" --add-root "$session/profile" --indirect >/dev/null
fi
flock -u "$profile_fd"
exec {profile_fd}>&-

printf 'agent:x:%s:%s:Agent sandbox:%s:%s\n' "$uid" "$gid" "$sandbox_home" "$AGENT_SANDBOX_BASH" >"$session/passwd"
printf 'agent:x:%s:\n' "$gid" >"$session/group"
printf '%s\n' 'passwd: files' 'group: files' 'hosts: files dns' >"$session/nsswitch.conf"

args=(
    --die-with-parent --unshare-user --unshare-ipc --unshare-pid --unshare-uts
    --hostname agent-sandbox --unshare-cgroup-try --cap-drop ALL --clearenv
    --ro-bind /nix/store /nix/store
    --bind /nix/var/nix/daemon-socket /nix/var/nix/daemon-socket
    --ro-bind-try /etc/nix/nix.conf /etc/nix/nix.conf
    --ro-bind-try /etc/nix/registry.json /etc/nix/registry.json
    --ro-bind "$AGENT_SANDBOX_CACERT" /etc/ssl/certs/ca-certificates.crt
    --ro-bind-try /etc/resolv.conf /etc/resolv.conf
    --ro-bind-try /etc/hosts /etc/hosts
    --ro-bind-try /run/current-system /run/current-system
    --ro-bind "$session/passwd" /etc/passwd
    --ro-bind "$session/group" /etc/group
    --ro-bind "$session/nsswitch.conf" /etc/nsswitch.conf
    --symlink "$AGENT_SANDBOX_BASH" /bin/sh
    --symlink "$AGENT_SANDBOX_BASH" /bin/bash
    --symlink "$AGENT_SANDBOX_ENV" /usr/bin/env
    --proc /proc --dev /dev
    --bind "$sandbox_home" "$sandbox_home"
    --bind "$project" "$project"
    --bind "$session/tmp" "$session/tmp"
    --bind "$session/cache" "$session/cache"
    --bind "$session/build" "$session/build"
    --bind "$session/runtime" "$session/runtime"
    --bind "$session/tmp" /tmp
    --bind "$session/tmp" /var/tmp
    --setenv HOME "$sandbox_home"
    --setenv USER agent --setenv LOGNAME agent
    --setenv SHELL "$AGENT_SANDBOX_BASH"
    --setenv PATH "$session/profile/bin:$sandbox_home/.local/bin:$sandbox_home/.local/share/pnpm/bin:$AGENT_SANDBOX_RUNTIME_PATH:/run/current-system/sw/bin"
    --setenv TERM "${TERM:-xterm-256color}"
    --setenv COLORTERM "${COLORTERM:-truecolor}"
    --setenv LANG C.UTF-8
    --setenv SSL_CERT_FILE "$AGENT_SANDBOX_CACERT"
    --setenv NIX_SSL_CERT_FILE "$AGENT_SANDBOX_CACERT"
    --setenv NIX_REMOTE daemon
    --setenv AGENT_SANDBOX 1
    --setenv AGENT_SANDBOX_HOME "$sandbox_home"
    --setenv AGENT_SANDBOX_SESSION "$session"
    --setenv AGENT_BUILD_DIR "$session/build"
    --setenv XDG_CONFIG_HOME "$sandbox_home/.config"
    --setenv XDG_DATA_HOME "$sandbox_home/.local/share"
    --setenv XDG_STATE_HOME "$sandbox_home/.local/state"
    --setenv XDG_CACHE_HOME "$session/cache"
    --setenv XDG_RUNTIME_DIR "$session/runtime"
    --setenv TMPDIR "$session/tmp"
    --setenv CARGO_TARGET_DIR "$session/build/cargo"
    --setenv CARGO_BUILD_BUILD_DIR "$session/build/cargo-intermediate"
    --setenv GOCACHE "$session/cache/go-build"
    --setenv npm_config_cache "$session/cache/npm"
    --setenv PIP_CACHE_DIR "$session/cache/pip"
    --setenv CCACHE_DIR "$session/cache/ccache"
    --setenv SCCACHE_DIR "$session/cache/sccache"
    --chdir "$cwd"
)
if [[ -e $session/profile ]]; then args+=(--ro-bind "$profile" "$session/profile"); fi
if [[ -n ${AGENT_SANDBOX_NIX_LD:-} ]]; then
    args+=(--symlink "$AGENT_SANDBOX_NIX_LD" /lib64/ld-linux-x86-64.so.2)
    args+=(--setenv NIX_LD /run/current-system/sw/share/nix-ld/lib/ld.so
        --setenv NIX_LD_LIBRARY_PATH /run/current-system/sw/share/nix-ld/lib)
fi
# Device nodes are opt-in; all sessions use the host's network namespace.
args+=("${device_args[@]}")
for i in "${!scratch_paths[@]}"; do
    mkdir "$session/scratch/$i"
    args+=(--bind "$session/scratch/$i" "${scratch_paths[$i]}")
done
if [[ $# == 0 ]]; then set -- "$AGENT_SANDBOX_BASH" --login -i; fi

# Wait for the namespace's sync descriptor to close, not just its outer monitor.
# Opening both ends before spawning also avoids a FIFO open/exit race.
mkfifo "$session/finished"
exec {sync_fd}<>"$session/finished"
exec {sync_read}<"$session/finished"
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP
# Explicit stdin preserves the controlling terminal for the interactive shell.
"$AGENT_SANDBOX_ENV" --default-signal=INT,QUIT bwrap "${args[@]}" --sync-fd "$sync_fd" -- "$@" <&0 &
child=$!
exec {sync_fd}>&-
status=0
wait "$child" || status=$?
cat <&"$sync_read" >/dev/null
child=
exit "$status"
