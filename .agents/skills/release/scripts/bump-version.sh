#!/usr/bin/env bash
set -euo pipefail

fail() {
    echo "$*" >&2
    exit 1
}

if [[ $# != 1 || ! $1 =~ ^v?([0-9]+\.[0-9]+\.[0-9]+(-rc\.[1-9][0-9]*)?)$ ]]; then
    fail "Usage: bump-version.sh <vX.Y.Z|vX.Y.Z-rc.N>"
fi

sem_version="${BASH_REMATCH[1]}"
base_version="${sem_version%%-*}"

repo_root="$(git rev-parse --show-toplevel)"
cmake_file="${repo_root}/gen/cpp/CMakeLists.txt"
cargo_file="${repo_root}/gen/rust/Cargo.toml"
ts_dir="${repo_root}/gen/typescript"

sed -i -e "s/^set(lproto_VERSION .*)/set(lproto_VERSION ${base_version})/" "${cmake_file}"
sed -i -e "0,/^version = \".*\"/s//version = \"${sem_version}\"/" "${cargo_file}"
npm --prefix "${ts_dir}" version --no-git-tag-version --allow-same-version "${sem_version}" >/dev/null

printf 'Bumped versions: sem=%s cmake=%s\n' "${sem_version}" "${base_version}"
