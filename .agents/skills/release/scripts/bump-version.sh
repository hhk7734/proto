#!/usr/bin/env bash
set -euo pipefail

fail() {
    echo "$*" >&2
    exit 1
}

if [[ $# != 1 || ! $1 =~ ^v?((0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-rc\.[1-9][0-9]*)?)$ ]]; then
    fail "Usage: bump-version.sh <vX.Y.Z|vX.Y.Z-rc.N>"
fi

sem_version="${BASH_REMATCH[1]}"
base_version="${sem_version%%-*}"

repo_root="$(git rev-parse --show-toplevel)"
cmake_file="${repo_root}/gen/cpp/CMakeLists.txt"
cargo_file="${repo_root}/gen/rust/Cargo.toml"
ts_dir="${repo_root}/gen/typescript"

node -e '
const fs = require("fs");
const [cmakePath, cargoPath, baseVersion, semVersion] = process.argv.slice(1);

const cmakeSrc = fs.readFileSync(cmakePath, "utf8");
const cmakeRe = /^set\(lproto_VERSION [^\r\n)]+\)/m;
if (!cmakeRe.test(cmakeSrc)) {
  throw new Error("Could not find set(lproto_VERSION ...) in " + cmakePath);
}
fs.writeFileSync(cmakePath, cmakeSrc.replace(cmakeRe, `set(lproto_VERSION ${baseVersion})`));

const cargoSrc = fs.readFileSync(cargoPath, "utf8");
const cargoRe = /^version = "[^"\r\n]+"/m;
if (!cargoRe.test(cargoSrc)) {
  throw new Error("Could not find version = \"...\" in " + cargoPath);
}
fs.writeFileSync(cargoPath, cargoSrc.replace(cargoRe, `version = "${semVersion}"`));
' "${cmake_file}" "${cargo_file}" "${base_version}" "${sem_version}"

npm --prefix "${ts_dir}" version --no-git-tag-version --allow-same-version "${sem_version}" >/dev/null

printf 'Bumped versions: sem=%s cmake=%s\n' "${sem_version}" "${base_version}"
