#!/usr/bin/env bash
# Run without root on Linux with Bash, coreutils and util-linux in PATH.
# Mock only privileged context/NSS checks; filesystem creation and leaf checks
# operate on real directories owned by the test user, outside the real /sandbox.
set -euo pipefail

helper=$(realpath "${1:-$(dirname "$0")/../prepare.sh}")
bash_bin=$(command -v bash)
fixture=$(mktemp -d "${TMPDIR:-/tmp}/agent-sandbox-prepare-test.XXXXXXXX")
trap 'rm -rf -- "$fixture"' EXIT

export TEST_CALLER_UID TEST_CALLER_GID TEST_REAL_STAT
TEST_CALLER_UID=$(id -u)
TEST_CALLER_GID=$(id -g)
TEST_REAL_STAT=$(command -v stat)
[[ $TEST_CALLER_UID != 0 ]] || {
    printf 'Run these tests as an ordinary user, not root.\n' >&2
    exit 1
}
export TEST_CALLER_NAME=sandbox-test-unaffiliated
export AGENT_SANDBOX_ROOT="$fixture/sandbox"
# Administrator provisioning must use the explicit target, not sudo's caller.
unset SUDO_UID SUDO_GID SUDO_USER AGENT_SANDBOX_ALLOWED_USERS AGENT_SANDBOX_ALLOWED_GROUPS
mkdir "$fixture/bin"

cat > "$fixture/bin/id" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
if [[ $# == 3 && $2 == -- ]]; then set -- "$1" "$3"; fi
if [[ $# == 1 && $1 == -u ]]; then
    printf '%s\n' "${TEST_EFFECTIVE_UID:-0}"
elif [[ $# == 2 && $2 == "$TEST_CALLER_NAME" ]]; then
    case "$1" in
        -u) printf '%s\n' "${TEST_ID_UID:-$TEST_CALLER_UID}" ;;
        -g) printf '%s\n' "${TEST_ID_GID:-$TEST_CALLER_GID}" ;;
        *) exit 64 ;;
    esac
else
    exit 64
fi
SH

cat > "$fixture/bin/getent" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
[[ ${1:-} == passwd ]] || exit 64
shift
if [[ ${1:-} == -- ]]; then shift; fi
[[ $# == 1 ]] || exit 64
case "$1" in
    "$TEST_CALLER_UID" | "$TEST_CALLER_NAME" | sandbox-test-alias) ;;
    root | 0) printf 'root:x:0:0:root:/root:/bin/sh\n'; exit 0 ;;
    *) exit 2 ;;
esac
printf '%s:x:%s:%s:Test user:/nonexistent:/bin/sh\n' \
    "${TEST_NSS_NAME-$TEST_CALLER_NAME}" "${TEST_NSS_UID-$TEST_CALLER_UID}" "${TEST_NSS_GID-$TEST_CALLER_GID}"
SH

cat > "$fixture/bin/mountpoint" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
[[ $# == 3 && $1 == -q && $2 == -- && $3 == "$AGENT_SANDBOX_ROOT" ]] || exit 64
[[ ${TEST_IS_MOUNTPOINT:-1} == 1 ]]
SH

cat > "$fixture/bin/stat" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
[[ $# == 4 && $1 == -c && $2 == '%u:%g:%a' && $3 == -- ]] || exit 64
if [[ $4 == "${TEST_STAT_OVERRIDE_PATH:-}" ]]; then
    printf '%s\n' "$TEST_STAT_OVERRIDE_VALUE"
    exit 0
fi
case "$4" in
    "$AGENT_SANDBOX_ROOT" | "$AGENT_SANDBOX_ROOT/by-uid" | \
    "$AGENT_SANDBOX_ROOT/projects" | "$AGENT_SANDBOX_ROOT/sessions")
        # Only parent ownership is synthetic. Keep actual mode validation so
        # filesystem fixtures still exercise the helper's permission checks.
        printf '0:0:%s\n' "$("$TEST_REAL_STAT" -c %a -- "$4")"
        ;;
    *) exec "$TEST_REAL_STAT" "$@" ;;
esac
SH
chmod +x "$fixture/bin/"*
export PATH="$fixture/bin:$PATH"

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$*"; }
reset_tree() {
    rm -rf -- "$AGENT_SANDBOX_ROOT"
    mkdir -m 711 "$AGENT_SANDBOX_ROOT"
    mkdir -m 711 "$AGENT_SANDBOX_ROOT/"{by-uid,projects,sessions}
}
run() { "$bash_bin" "$helper" "$TEST_CALLER_NAME"; }
expect_failure() {
    local description=$1 expected=$2
    shift 2
    if "$@" > "$fixture/failure-output" 2>&1; then
        fail "$description unexpectedly succeeded"
    fi
    local output
    output=$(cat "$fixture/failure-output")
    [[ $output == *"$expected"* ]] || {
        printf '%s\n' "$output" >&2
        fail "$description failed for an unexpected reason"
    }
    pass "$description"
}

reset_tree
run > "$fixture/success-output"
for parent in by-uid projects sessions; do
    leaf="$AGENT_SANDBOX_ROOT/$parent/$TEST_CALLER_UID"
    [[ $("$TEST_REAL_STAT" -c '%u:%g:%a' -- "$leaf") == "$TEST_CALLER_UID:$TEST_CALLER_GID:700" ]] ||
        fail "$parent leaf has incorrect ownership or permissions"
    printf 'persistent data\n' > "$leaf/existing-file"
done
output=$(cat "$fixture/success-output")
for expected in "$TEST_CALLER_NAME" \
    "$AGENT_SANDBOX_ROOT/by-uid/$TEST_CALLER_UID" \
    "$AGENT_SANDBOX_ROOT/projects/$TEST_CALLER_UID" \
    "$AGENT_SANDBOX_ROOT/sessions/$TEST_CALLER_UID"; do
    [[ $output == *"$expected"* ]] || fail 'initialization output is missing the target or its directories'
done
pass 'administrator can provision an arbitrary NSS user by name without sudo context'

run > /dev/null
for parent in by-uid projects sessions; do
    [[ $(cat "$AGENT_SANDBOX_ROOT/$parent/$TEST_CALLER_UID/existing-file") == 'persistent data' ]] ||
        fail 'reinitialization modified existing user data'
done
pass 'repeated initialization preserves existing directories and contents'

"$bash_bin" "$helper" "$TEST_CALLER_UID" > /dev/null
pass 'administrator can select the target by numeric uid'
"$bash_bin" "$helper" sandbox-test-alias > /dev/null
pass 'NSS aliases resolve to the canonical target identity'
env SUDO_UID=0 SUDO_GID=invalid SUDO_USER=another-user \
    "$bash_bin" "$helper" "$TEST_CALLER_NAME" > /dev/null
pass 'unrelated or hostile sudo caller variables do not change the target'

"$bash_bin" "$helper" --help > "$fixture/help-output"
[[ $(cat "$fixture/help-output") == *agent-sandbox-prepare* ]] || fail 'help is missing command usage'
pass 'help explains the administrator command'
expect_failure 'missing target rejected' 'usage:' "$bash_bin" "$helper"
expect_failure 'extra target rejected' 'usage:' "$bash_bin" "$helper" "$TEST_CALLER_NAME" extra
expect_failure 'unprivileged invocation rejected' 'run as an administrator (root)' \
    env TEST_EFFECTIVE_UID="$TEST_CALLER_UID" "$bash_bin" "$helper" "$TEST_CALLER_NAME"
expect_failure 'root target rejected' 'root does not need an agent sandbox' "$bash_bin" "$helper" root
expect_failure 'numeric root target rejected' 'root does not need an agent sandbox' "$bash_bin" "$helper" 0
expect_failure 'unknown user rejected' 'is not known to NSS' "$bash_bin" "$helper" unknown-user
expect_failure 'unknown uid rejected' 'is not known to NSS' "$bash_bin" "$helper" "$((TEST_CALLER_UID + 1))"
expect_failure 'malformed NSS uid rejected' 'invalid NSS identity' \
    env TEST_NSS_UID=invalid "$bash_bin" "$helper" "$TEST_CALLER_NAME"
expect_failure 'malformed NSS gid rejected' 'invalid NSS identity' \
    env TEST_NSS_GID=invalid "$bash_bin" "$helper" "$TEST_CALLER_NAME"
expect_failure 'empty NSS name rejected' 'uid/gid does not match NSS identity' \
    env TEST_NSS_NAME= "$bash_bin" "$helper" "$TEST_CALLER_NAME"
expect_failure 'inconsistent NSS uid rejected' 'uid/gid does not match NSS identity' \
    env TEST_ID_UID="$((TEST_CALLER_UID + 1))" "$bash_bin" "$helper" "$TEST_CALLER_NAME"
expect_failure 'inconsistent NSS gid rejected' 'uid/gid does not match NSS identity' \
    env TEST_ID_GID="$((TEST_CALLER_GID + 1))" "$bash_bin" "$helper" "$TEST_CALLER_NAME"

reset_tree
mkdir "$fixture/symlink-target"
printf 'untouched\n' > "$fixture/symlink-target/marker"
ln -s "$fixture/symlink-target" "$AGENT_SANDBOX_ROOT/by-uid/$TEST_CALLER_UID"
expect_failure 'symlink user directory rejected' 'not a non-symlink directory' run
[[ $(cat "$fixture/symlink-target/marker") == untouched ]] || fail 'symlink target was modified'

reset_tree
printf 'untouched\n' > "$AGENT_SANDBOX_ROOT/by-uid/$TEST_CALLER_UID"
expect_failure 'regular file at user directory rejected' 'not a non-symlink directory' run
[[ $(cat "$AGENT_SANDBOX_ROOT/by-uid/$TEST_CALLER_UID") == untouched ]] || fail 'existing file was modified'

reset_tree
mkdir -m 755 "$AGENT_SANDBOX_ROOT/by-uid/$TEST_CALLER_UID"
expect_failure 'user directory with permissive mode rejected' 'unexpected owner or mode' run

reset_tree
mkdir -m 700 "$AGENT_SANDBOX_ROOT/by-uid/$TEST_CALLER_UID"
expect_failure 'user directory with wrong owner rejected' 'unexpected owner or mode' \
    env TEST_STAT_OVERRIDE_PATH="$AGENT_SANDBOX_ROOT/by-uid/$TEST_CALLER_UID" \
        TEST_STAT_OVERRIDE_VALUE=0:0:700 "$bash_bin" "$helper" "$TEST_CALLER_NAME"

reset_tree
chmod 777 "$AGENT_SANDBOX_ROOT/projects"
expect_failure 'writable parent directory rejected' 'must be owned by root:root with mode 0711' run
[[ ! -e $AGENT_SANDBOX_ROOT/by-uid/$TEST_CALLER_UID ]] || fail 'helper wrote before validating all parents'

reset_tree
rmdir "$AGENT_SANDBOX_ROOT/projects"
ln -s "$fixture/symlink-target" "$AGENT_SANDBOX_ROOT/projects"
expect_failure 'symlink parent directory rejected' 'must be an existing, non-symlink directory' run
[[ ! -e $AGENT_SANDBOX_ROOT/by-uid/$TEST_CALLER_UID ]] || fail 'helper wrote before validating all parents'

reset_tree
expect_failure 'parent directory with wrong owner rejected' 'must be owned by root:root with mode 0711' \
    env TEST_STAT_OVERRIDE_PATH="$AGENT_SANDBOX_ROOT/sessions" \
        TEST_STAT_OVERRIDE_VALUE="$TEST_CALLER_UID:$TEST_CALLER_GID:711" "$bash_bin" "$helper" "$TEST_CALLER_NAME"

reset_tree
expect_failure 'sandbox root without mount point rejected' 'is not a mount point' \
    env TEST_IS_MOUNTPOINT=0 "$bash_bin" "$helper" "$TEST_CALLER_NAME"

reset_tree
ln -s "$AGENT_SANDBOX_ROOT" "$fixture/sandbox-alias"
expect_failure 'symlink sandbox root rejected' 'must be an existing canonical absolute path' \
    env AGENT_SANDBOX_ROOT="$fixture/sandbox-alias" "$bash_bin" "$helper" "$TEST_CALLER_NAME"

printf 'Prepare tests passed (real root-owned parent setup requires NixOS checks).\n'
