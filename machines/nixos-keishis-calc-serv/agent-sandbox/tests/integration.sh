#!/usr/bin/env bash
# Run on Linux with bubblewrap, Bash, Git, coreutils, findutils, util-linux and getent in PATH.
# All writes, including simulated GC roots, stay in a disposable test directory.
# This tests actual mount/PID isolation; it does not claim to test GPU/VM execution.
# Inner shell programs expand variables inside their sandbox, not in this shell.
# shellcheck disable=SC2016
set -euo pipefail
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null

launcher=$(realpath "${1:-$(dirname "$0")/../agent-sandbox.sh}")
bwrap_bin=$(command -v bwrap)
bash_bin=$(realpath "$(command -v bash)")
env_bin=$(command -v env)
caller_uid=$(id -u)
if [[ ${AGENT_SANDBOX_TEST_INSIDE:-0} != 1 ]]; then
    fixture=$(mktemp -d "${TMPDIR:-/tmp}/agent-sandbox-test.XXXXXXXX")
    # Invoked indirectly by the EXIT trap.
    # shellcheck disable=SC2329
    cleanup_fixture() {
        local status=$?
        # Fixtures intentionally include mode-000 build trees. Do not follow
        # their symlinks when restoring traversal permissions for test cleanup.
        find -P "$fixture" -type d -exec chmod u+rwx -- {} \;
        rm -rf -- "$fixture"
        return "$status"
    }
    trap cleanup_fixture EXIT
    # The launcher intentionally replaces /tmp. Run the fixture at /sandbox in
    # an outer mount namespace, so tests do not depend on host /sandbox contents.
    "$bwrap_bin" --ro-bind / / --bind "$fixture" /sandbox --dev /dev --proc /proc \
        --setenv AGENT_SANDBOX_TEST_INSIDE 1 \
        "$bash_bin" "$(realpath "$0")" "$launcher"
    exit $?
fi
fixture=/sandbox
active_launcher=
active_job=
cleanup_active() {
    if [[ -n $active_launcher ]]; then kill -TERM "$active_launcher" 2>/dev/null || true; fi
    if [[ -n $active_job ]]; then wait "$active_job" 2>/dev/null || true; fi
}
trap cleanup_active EXIT

fail() {
    printf 'FAIL: %s\n' "$*" >&2
    exit 1
}
pass() { printf 'PASS: %s\n' "$*"; }
assert_clean() {
    [[ -z $(find "$session_root" -mindepth 1 -maxdepth 1 -name 'session.*' -print -quit) ]] ||
        fail 'session directory leaked'
}

export AGENT_SANDBOX_ROOT="$fixture/sandbox"
export AGENT_SANDBOX_BASH="$bash_bin"
export AGENT_SANDBOX_ENV="$env_bin"
export AGENT_SANDBOX_CACERT="${SSL_CERT_FILE:-/etc/ssl/certs/ca-certificates.crt}"
export AGENT_SANDBOX_CODEX_CONFIG="$fixture/codex-config.toml"
export AGENT_SANDBOX_CLAUDE_CONFIG="$fixture/claude-settings.json"
printf 'codex-system-settings\n' >"$AGENT_SANDBOX_CODEX_CONFIG"
printf 'claude-system-settings\n' >"$AGENT_SANDBOX_CLAUDE_CONFIG"
host_home="$fixture/host-home"
sandbox_home="$AGENT_SANDBOX_ROOT/by-uid/$caller_uid"
project_root="$AGENT_SANDBOX_ROOT/projects/$caller_uid"
session_root="$AGENT_SANDBOX_ROOT/sessions/$caller_uid"
project="$project_root/first project"
second_project="$project_root/second"
outside_project="$host_home/Gits/outside"
similar_root_project="${project_root}-suffix/outside"
mkdir -p "$sandbox_home" "$session_root" "$project" "$second_project" \
    "$outside_project" "$similar_root_project" "$fixture/storage" "$fixture/bin"
chmod 700 "$sandbox_home" "$session_root" "$project_root"
printf 'host-private\n' >"$host_home/private-marker"
printf 'other-project\n' >"$second_project/private-marker"
printf 'storage-private\n' >"$fixture/storage/private-marker"
printf 'persistent-home\n' >"$sandbox_home/home-marker"

# A mock only for GC-root registration: actual nix-store would modify the host
# user's auto roots. Preserve its relevant --realise/--add-root contract.
cat >"$fixture/bin/nix-store" <<EOF
#!$bash_bin
set -euo pipefail
target=
root=
while ((\$#)); do
    case \$1 in
        --realise) target=\$2; shift 2 ;;
        --add-root) root=\$2; shift 2 ;;
        --indirect) shift ;;
        *) printf 'unexpected nix-store argument: %s\\n' "\$1" >&2; exit 64 ;;
    esac
done
[[ -d \$target && -n \$root ]]
ln -s "\$target" "\$root"
printf '%s\\n' "\$root" >> '$fixture/pins'
printf '%s\\n' "\$target"
EOF
chmod +x "$fixture/bin/nix-store"
export PATH="$fixture/bin:$PATH"
export AGENT_SANDBOX_RUNTIME_PATH="$PATH"

# The outer sandbox supplies an observable /storage fixture and deliberately has
# no GPU/KVM nodes. The inner, actual launcher must hide these host resources.
# Host files are read-only; only this test's temporary directory is writable.
run() {
    local cwd=$1
    shift
    (
        cd "$cwd"
        HOME="$host_home" "$bwrap_bin" \
            --ro-bind / / --bind "$fixture" "$fixture" \
            --dev /dev --proc /proc \
            --ro-bind "$fixture/storage" /storage \
            "$bash_bin" -c 'printf "%s\n" "$$" > "$1"; shift; exec "$@"' test \
            "$fixture/launcher-pid" "$bash_bin" "$launcher" "$@"
    )
}

expect_failure() {
    local description=$1
    shift
    if run "$@" >"$fixture/failure-output" 2>&1; then
        cat "$fixture/failure-output" >&2
        fail "$description unexpectedly succeeded"
    fi
    assert_clean
    pass "$description"
}

expect_project_rejected() {
    local description=$1 cwd=$2
    if run "$cwd" -- "$bash_bin" -c : >"$fixture/failure-output" 2>&1; then
        fail "$description unexpectedly succeeded"
    fi
    if [[ $(<"$fixture/failure-output") != *"run inside a project under $project_root"* ]]; then
        cat "$fixture/failure-output" >&2
        fail "$description failed for an unrelated reason"
    fi
    assert_clean
    pass "$description"
}

# A real git repository and linked worktree catch .git common-dir and cwd bugs.
git -C "$project" init -q
git -C "$project" -c user.name=SandboxTest -c user.email=sandbox@example.invalid \
    commit --allow-empty -qm initial
printf 'tracked source\n' >"$project/source.txt"
mkdir "$project/tracked-output"
printf 'tracked data\n' >"$project/tracked-output/data"
git -C "$project" add source.txt tracked-output
git -C "$project" -c user.name=SandboxTest -c user.email=sandbox@example.invalid \
    commit -qm source
git -C "$project" worktree add -qb agent-a "$project/.worktrees/agent-a"
worktree="$project/.worktrees/agent-a"
host_net=$(readlink /proc/self/ns/net)
host_groups=$(id -G)

run "$worktree" -- "$bash_bin" -eu -c '
    [[ $HOME == "$1" && $PWD == "$2" ]]
    [[ $(id -u) == "$3" ]]
    [[ $(id -G) == "$8" ]]
    [[ $(readlink /proc/self/ns/net) == "$4" ]]
    [[ -r $HOME/home-marker ]]
    [[ ! -e $5/private-marker && ! -e $6/private-marker ]]
    [[ ! -e /storage/private-marker ]]
    [[ ! -e /dev/kvm && ! -e /dev/kfd ]]
    [[ ! -e /dev/dri/renderD128 ]]
    [[ -r /etc/nix/nix.conf && -r $SSL_CERT_FILE ]]
    [[ $(cat /etc/codex/config.toml) == codex-system-settings ]]
    [[ $(cat /etc/claude-code/managed-settings.json) == claude-system-settings ]]
    for config_file in /etc/codex/config.toml /etc/claude-code/managed-settings.json; do
        if (printf overwritten > "$config_file") 2>/dev/null; then
            printf "System configuration is writable: %s\n" "$config_file" >&2
            exit 1
        fi
    done
    [[ $(git rev-parse --show-toplevel) == "$2" ]]
    [[ $(git rev-parse --git-common-dir) == "$7/.git" ]]
    printf "saved\n" > "$HOME/new-home-file"
    printf "saved\n" > new-source-file
    for dir in "$TMPDIR" "$XDG_CACHE_HOME" "$AGENT_BUILD_DIR"; do
        [[ $dir == "$AGENT_SANDBOX_SESSION/"* && -d $dir ]]
        printf "discard\n" > "$dir/generated-output"
    done
    printf "%s\n" "$AGENT_SANDBOX_SESSION" > session-path
' test "$sandbox_home" "$worktree" "$caller_uid" "$host_net" \
    "$host_home" "$second_project" "$project" "$host_groups"
[[ -f $sandbox_home/new-home-file && -f $worktree/new-source-file ]] ||
    fail 'persistent writes were lost'
[[ ! -e $(cat "$worktree/session-path") ]] || fail 'build/cache/temp files survived exit'
assert_clean
pass 'worktree, UID, network, file isolation, read-only CLI settings, persistence and build cleanup'

# Builds can leave read-only trees, including directories without search/read
# access. Reclaim these physically without chmod following a project symlink.
readonly_project_dir="$project/persistent-readonly"
mkdir "$readonly_project_dir"
printf 'persistent protected data\n' >"$readonly_project_dir/source"
chmod 444 "$readonly_project_dir/source"
chmod 555 "$readonly_project_dir"
run "$worktree" -- "$bash_bin" -eu -c '
    mkdir -p "$AGENT_BUILD_DIR/read-only/nested" "$AGENT_BUILD_DIR/no-access/nested"
    printf discard > "$AGENT_BUILD_DIR/read-only/nested/output"
    printf discard > "$AGENT_BUILD_DIR/no-access/nested/output"
    chmod 555 "$AGENT_BUILD_DIR/read-only" "$AGENT_BUILD_DIR/read-only/nested"
    chmod 555 "$AGENT_BUILD_DIR/no-access/nested"
    chmod 000 "$AGENT_BUILD_DIR/no-access"
    ln -s "$1" "$AGENT_BUILD_DIR/persistent-project-link"
' test "$readonly_project_dir"
assert_clean
[[ $(stat -c %a "$readonly_project_dir") == 555 &&
$(stat -c %a "$readonly_project_dir/source") == 444 &&
$(cat "$readonly_project_dir/source") == 'persistent protected data' ]] ||
    fail 'session cleanup followed a symlink into the persistent project'
pass 'read-only build trees reclaimed without modifying persistent symlink targets'

# Only descendants of a project in this user's designated root are accepted.
# Resolve cwd physically so an in-root symlink cannot publish an outside project.
git -C "$outside_project" init -q
ln -s "$outside_project" "$project_root/outside-link"
expect_project_rejected 'HOME/Gits project rejected' "$outside_project"
expect_project_rejected 'project root itself rejected' "$project_root"
expect_project_rejected 'similar UID prefix outside project root rejected' "$similar_root_project"
expect_project_rejected 'project symlink outside project root rejected' "$project_root/outside-link"

# Preserve the dedicated HOME path and its profile link chain between sessions.
bash_store=${bash_bin%/bin/bash}
mkdir -p "$sandbox_home/.local/state/nix/profiles"
ln -s "$bash_store" "$sandbox_home/.local/state/nix/profiles/profile-1-link"
ln -s profile-1-link "$sandbox_home/.local/state/nix/profiles/profile"
ln -s "$sandbox_home/.local/state/nix/profiles/profile" "$sandbox_home/.nix-profile"
run "$project" -- "$bash_bin" -eu -c '
    [[ $(readlink -f "$HOME/.nix-profile") == "$1" ]]
    [[ -x $HOME/.nix-profile/bin/bash ]]
    cmp "$AGENT_SANDBOX_SESSION/profile/bin/bash" "$1/bin/bash"
    "$HOME/.nix-profile/bin/bash" -c ":"
    if [[ $2 == 1 ]]; then
        # The host-side mock is hidden here: a read-only real daemon query.
        nix-store --query --hash "$1" >/dev/null
    fi
' test "$bash_store" "${AGENT_SANDBOX_TEST_DAEMON:-0}"
[[ -s $fixture/pins ]] || fail 'profile was not pinned'
while IFS= read -r pin; do
    [[ ! -e $pin && ! -L $pin ]] || fail 'session GC pin survived exit'
done <"$fixture/pins"
assert_clean
pass 'stable profile symlink chain and temporary GC pin'
if [[ ${AGENT_SANDBOX_TEST_DAEMON:-0} != 1 ]]; then
    printf 'SKIP: real Nix daemon query (set AGENT_SANDBOX_TEST_DAEMON=1 outside restricted runners)\n'
fi

# Hiding an untracked output directory must discard only newly generated data.
mkdir -p "$worktree/build-output"
printf 'keep existing output\n' >"$worktree/build-output/host-file"
run "$worktree" --scratch build-output -- "$bash_bin" -eu -c '
    [[ ! -e build-output/host-file ]]
    printf discard > build-output/new-file
'
[[ -f $worktree/build-output/host-file && ! -e $worktree/build-output/new-file ]] ||
    fail 'scratch mount altered existing host files'
assert_clean
pass 'scratch outputs disappear while preexisting host contents remain'
expect_failure 'tracked scratch directory rejected' "$project" --scratch tracked-output -- "$bash_bin" -c :
expect_failure 'Git metadata scratch rejected' "$project" --scratch .git -- "$bash_bin" -c :
expect_failure 'parent traversal scratch rejected' "$worktree" --scratch .. -- "$bash_bin" -c :

expect_failure 'GPU unavailable fails closed' "$project" --gpu -- "$bash_bin" -c :
expect_failure 'KVM unavailable fails closed' "$project" --kvm -- "$bash_bin" -c :
expect_failure 'both unavailable fail closed' "$project" --gpu --kvm -- "$bash_bin" -c :

# A detached descendant cannot keep writing after the foreground command exits.
run "$worktree" -- "$bash_bin" -eu -c '
    (while :; do printf tick >> heartbeat; sleep 0.05; done) &
    sleep 0.2
'
[[ -s $worktree/heartbeat ]] || fail 'background lifecycle fixture did not start'
heartbeat_size=$(stat -c %s "$worktree/heartbeat")
sleep 0.2
[[ $(stat -c %s "$worktree/heartbeat") == "$heartbeat_size" ]] ||
    fail 'background process survived the foreground command'
assert_clean
pass 'foreground exit kills background descendants before cleanup'

# A clean operation must skip a live, locked session and reclaim an abandoned
# one. Concurrent sessions must not expose each other's temporary directories.
rm -f "$fixture/launcher-pid"
run "$worktree" -- "$bash_bin" -eu -c '
    printf "%s\n" "$AGENT_SANDBOX_SESSION" > live-session
    for ((attempt = 0; attempt < 100; attempt++)); do
        [[ ! -f release-session ]] || exit 0
        sleep 0.05
    done
    exit 99
' &
active_job=$!
for ((attempt = 0; attempt < 100; attempt++)); do
    [[ ! -f $worktree/live-session ]] || break
    sleep 0.02
done
[[ -f $worktree/live-session ]] || fail 'concurrent session failed to start'
active_launcher=$(cat "$fixture/launcher-pid")
live_session=$(cat "$worktree/live-session")
mkdir "$session_root/session.abandoned"
touch "$session_root/session.abandoned/.lock"
printf garbage >"$session_root/session.abandoned/generated-output"
mkdir -p "$session_root/session.abandoned/build/read-only/nested" \
    "$session_root/session.abandoned/build/no-access/nested"
printf garbage >"$session_root/session.abandoned/build/read-only/nested/output"
printf garbage >"$session_root/session.abandoned/build/no-access/nested/output"
chmod 555 "$session_root/session.abandoned/build/read-only" \
    "$session_root/session.abandoned/build/read-only/nested" \
    "$session_root/session.abandoned/build/no-access/nested"
chmod 000 "$session_root/session.abandoned/build/no-access"
ln -s "$readonly_project_dir" "$session_root/session.abandoned/build/persistent-project-link"
run "$project" --clean
[[ -d $live_session && ! -d $session_root/session.abandoned ]] ||
    fail 'cleanup removed a live session or kept abandoned data'
[[ $(stat -c %a "$readonly_project_dir") == 555 &&
$(stat -c %a "$readonly_project_dir/source") == 444 &&
$(cat "$readonly_project_dir/source") == 'persistent protected data' ]] ||
    fail 'abandoned cleanup followed a symlink into the persistent project'
run "$worktree" -- "$bash_bin" -eu -c '
    [[ $AGENT_SANDBOX_SESSION != "$1" && ! -e $1/tmp ]]
    touch release-session
' test "$live_session"
wait "$active_job"
active_job='' active_launcher=''
assert_clean
pass 'concurrent session isolation and read-only abandoned-session cleanup'

# Signal the wrapper itself, as happens when a terminal pane closes. The PID is
# recorded by the outer namespace, which shares the host PID namespace.
rm -f "$fixture/launcher-pid"
run "$worktree" -- "$bash_bin" -eu -c '
    printf "%s\n" "$AGENT_SANDBOX_SESSION" > signal-session
    for ((attempt = 0; attempt < 100; attempt++)); do
        printf tick >> signal-heartbeat
        sleep 0.05
    done
' &
active_job=$!
for ((attempt = 0; attempt < 100; attempt++)); do
    [[ ! -f $worktree/signal-heartbeat ]] || break
    sleep 0.02
done
[[ -f $worktree/signal-heartbeat ]] || fail 'signal lifecycle fixture failed to start'
active_launcher=$(cat "$fixture/launcher-pid")
kill -TERM "$active_launcher"
status=0
wait "$active_job" || status=$?
active_job='' active_launcher=''
[[ $status == 143 ]] || fail "TERM status became $status instead of 143"
heartbeat_size=$(stat -c %s "$worktree/signal-heartbeat")
sleep 0.1
[[ $(stat -c %s "$worktree/signal-heartbeat") == "$heartbeat_size" ]] ||
    fail 'process survived wrapper TERM'
assert_clean
pass 'wrapper TERM stops descendants and reclaims generated files'

# Preserve exact command status, including the nonzero path through cleanup.
status=0
run "$project" -- "$bash_bin" -c 'exit 37' || status=$?
[[ $status == 37 ]] || fail "command exit status became $status instead of 37"
assert_clean
pass 'nonzero status preserved and failed session cleaned'

# A genuine controlling terminal is needed to verify shell foreground process
# groups. Python is optional for the basic mount tests, but should be present
# for the final validation on a development host.
python_bin=${AGENT_SANDBOX_TEST_PYTHON:-$(command -v python3 || true)}
if [[ -n $python_bin ]]; then
    printf "PS1='SANDBOX_PROMPT> '\nexport PS1\n" >"$sandbox_home/.bash_profile"
    "$python_bin" - "$bwrap_bin" "$bash_bin" "$launcher" "$fixture" "$project" "$host_home" <<'PY'
import errno
import fcntl
import os
import pty
import select
import signal
import struct
import sys
import termios
import time

bwrap, bash, launcher, fixture, project, host_home = sys.argv[1:]
pid, terminal = pty.fork()
if pid == 0:
    os.chdir(project)
    os.environ["HOME"] = host_home
    os.execv(bwrap, [bwrap, "--ro-bind", "/", "/", "--bind", fixture, fixture,
                     "--dev", "/dev", "--proc", "/proc", "--ro-bind",
                     fixture + "/storage", "/storage", bash, launcher])

pending = b""
transcript = b""
prompt = b"SANDBOX_PROMPT> "

def expect(needle, timeout=5):
    global pending, transcript
    deadline = time.monotonic() + timeout
    while needle not in pending:
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            raise AssertionError("PTY timed out waiting for " + repr(needle))
        if not select.select([terminal], [], [], remaining)[0]:
            continue
        try:
            data = os.read(terminal, 65536)
        except OSError as error:
            if error.errno != errno.EIO:
                raise
            data = b""
        if not data:
            raise AssertionError("PTY closed waiting for " + repr(needle))
        pending += data
        transcript += data
    pending = pending.split(needle, 1)[1]

try:
    expect(prompt)
    os.write(terminal, b"printf 'TTY_READY:%s\\n' \"$(test -t 0 && echo yes)\"\n")
    expect(b"TTY_READY:yes\r\n")
    expect(prompt)
    os.write(terminal, b"echo SLEEP_START; sleep 30\n")
    expect(b"SLEEP_START\r\n")
    time.sleep(0.1)
    os.write(terminal, b"\x1a")
    expect(b"Stopped")
    expect(prompt)
    os.write(terminal, b"fg\n")
    time.sleep(0.1)
    os.write(terminal, b"\x03")
    expect(prompt)
    fcntl.ioctl(terminal, termios.TIOCSWINSZ, struct.pack("HHHH", 41, 113, 0, 0))
    os.write(terminal, b"stty size\n")
    expect(b"41 113\r\n")
    expect(prompt)
    os.write(terminal, b"exit\n")
    deadline = time.monotonic() + 5
    while time.monotonic() < deadline:
        result, status = os.waitpid(pid, os.WNOHANG)
        if result:
            assert os.waitstatus_to_exitcode(status) == 0, status
            pid = 0
            break
        time.sleep(0.02)
    assert pid == 0, "interactive launcher did not exit"
except BaseException:
    sys.stderr.write(transcript.decode(errors="replace"))
    raise
finally:
    os.close(terminal)
    if pid:
        try:
            os.kill(pid, signal.SIGTERM)
        except ProcessLookupError:
            pass
        os.waitpid(pid, 0)
PY
    assert_clean
    pass 'interactive PTY, Ctrl-Z, fg, Ctrl-C and terminal resize'
else
    printf 'SKIP: interactive PTY checks (install Python 3 or set AGENT_SANDBOX_TEST_PYTHON)\n'
fi

# A profile may resolve on the host while traversing a hidden intermediate link.
# Such a chain must be migrated, not accepted as a working sandbox profile.
ln -s "$bash_store" "$host_home/external-profile"
rm "$sandbox_home/.local/state/nix/profiles/profile-1-link"
ln -s "$host_home/external-profile" "$sandbox_home/.local/state/nix/profiles/profile-1-link"
expect_failure 'host-only intermediate profile link rejected' "$project" -- "$bash_bin" -c :
rm "$sandbox_home/.local/state/nix/profiles/profile-1-link"
ln -s "$bash_store" "$sandbox_home/.local/state/nix/profiles/profile-1-link"

# The normal host-only broken profile must not silently lose installed commands.
rm "$sandbox_home/.nix-profile"
ln -s "$host_home/missing-profile" "$sandbox_home/.nix-profile"
expect_failure 'broken profile rejected' "$project" -- "$bash_bin" -c :

printf 'Integration tests passed (GPU compute, KVM execution and real Nix GC require host checks).\n'
