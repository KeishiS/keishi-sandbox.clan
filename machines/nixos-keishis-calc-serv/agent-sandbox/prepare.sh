#!/usr/bin/env bash
set -euo pipefail

die() {
    printf 'agent-sandbox-prepare: %s\n' "$*" >&2
    exit 1
}

if [[ $# == 1 && ( $1 == --help || $1 == -h ) ]]; then
    printf '%s\n' 'Usage: agent-sandbox-prepare USER_OR_UID' \
        "Run as an administrator to prepare the specified user's sandbox directories."
    exit 0
fi
[[ $# == 1 ]] || die "usage: agent-sandbox-prepare USER_OR_UID"
[[ $(id -u) == 0 ]] || die "run as an administrator (root)"

# 保存先はNixラッパーで固定し、対象ユーザーのUID/GIDはNSSから取得する。
readonly sandbox_root="${AGENT_SANDBOX_ROOT:?AGENT_SANDBOX_ROOT is not set}"
passwd_entry="$(getent passwd -- "$1")" || die "user $1 is not known to NSS"
IFS=: read -r resolved_name _ target_uid target_gid _ _ _ <<<"$passwd_entry"
case "$target_uid" in
    "" | *[!0-9]*) die "invalid NSS identity: uid" ;;
esac
case "$target_gid" in
    "" | *[!0-9]*) die "invalid NSS identity: gid" ;;
esac
[[ $target_uid != 0 ]] || die "root does not need an agent sandbox"
[[ -n $resolved_name && $(id -u -- "$resolved_name") == "$target_uid" && $(id -g -- "$resolved_name") == "$target_gid" ]] ||
    die "uid/gid does not match NSS identity for $resolved_name"

[[ $sandbox_root == /* && $sandbox_root != / && $(realpath -e -- "$sandbox_root") == "$sandbox_root" ]] ||
    die "sandbox root must be an existing canonical absolute path"
mountpoint -q -- "$sandbox_root" || die "$sandbox_root is not a mount point"

for path in "$sandbox_root" "$sandbox_root/by-uid" "$sandbox_root/projects" "$sandbox_root/sessions"; do
    [[ ! -L $path && -d $path ]] || die "$path must be an existing, non-symlink directory"
    [[ $(stat -c '%u:%g:%a' -- "$path") == 0:0:711 ]] ||
        die "$path must be owned by root:root with mode 0711"
done

for parent in "$sandbox_root/by-uid" "$sandbox_root/projects" "$sandbox_root/sessions"; do
    path="$parent/$target_uid"
    # 親ディレクトリはroot所有のままにし、既存領域の所有権を再帰的に変更しない。
    if mkdir --mode=0700 -- "$path" 2>/dev/null; then
        chown -- "$target_uid:$target_gid" "$path"
    else
        [[ ! -L $path && -d $path ]] || die "$path exists but is not a non-symlink directory"
    fi
    [[ $(stat -c '%u:%g:%a' -- "$path") == "$target_uid:$target_gid:700" ]] ||
        die "$path has an unexpected owner or mode (expected $target_uid:$target_gid, 0700)"
done
printf 'User: %s (uid %s)\nHome: %s\nProjects: %s\nSessions: %s\n' \
    "$resolved_name" "$target_uid" "$sandbox_root/by-uid/$target_uid" \
    "$sandbox_root/projects/$target_uid" "$sandbox_root/sessions/$target_uid"
