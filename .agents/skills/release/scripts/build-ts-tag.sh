#!/usr/bin/env bash
set -euo pipefail

fail() {
    echo "$*" >&2
    exit 1
}

if [[ $# != 2 || ! $1 =~ ^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-rc\.[1-9][0-9]*)?$ || ! $2 =~ ^[0-9a-f]{40}$ ]]; then
    fail "Usage: build-ts-tag.sh <vX.Y.Z|vX.Y.Z-rc.N> <full-source-sha>"
fi

tag="$1"
sem_version="${tag#v}"
sha="$2"
ts_tag="gen/typescript/${tag}"

repo_root="$(git rev-parse --show-toplevel)"
git -C "${repo_root}" rev-parse --verify "${sha}^{commit}" >/dev/null || fail "Commit not found: ${sha}"
if git -C "${repo_root}" rev-parse --verify "refs/tags/${ts_tag}" >/dev/null 2>&1; then
    fail "Local tag already exists: ${ts_tag}"
fi

work_dir="$(mktemp -d)"
trap 'rm -rf -- "${work_dir}"' EXIT

mkdir -p "${work_dir}/src" "${work_dir}/pkg" "${work_dir}/consumer"
git -C "${repo_root}" archive "${sha}" | tar -x -C "${work_dir}/src"

pkg_version="$(node -e 'console.log(require(process.argv[1]).version)' "${work_dir}/src/gen/typescript/package.json")"
if [[ "${pkg_version}" != "${sem_version}" ]]; then
    fail "gen/typescript/package.json version (${pkg_version}) does not match ${sem_version}"
fi

npm --prefix "${work_dir}/src/gen/typescript" ci >/dev/null
npm --prefix "${work_dir}/src/gen/typescript" run build >/dev/null

tarball="$(cd "${work_dir}/src/gen/typescript" && npm pack --silent --pack-destination "${work_dir}")"
tar -xzf "${work_dir}/${tarball}" -C "${work_dir}/pkg"
cp "${work_dir}/src/LICENSE" "${work_dir}/pkg/package/LICENSE"

git_name="$(git -C "${repo_root}" config user.name || git -C "${repo_root}" show -s --format='%an' "${sha}")"
git_email="$(git -C "${repo_root}" config user.email || git -C "${repo_root}" show -s --format='%ae' "${sha}")"

git -C "${work_dir}/pkg/package" init --quiet -b release
git -C "${work_dir}/pkg/package" config user.name "${git_name}"
git -C "${work_dir}/pkg/package" config user.email "${git_email}"
git -C "${work_dir}/pkg/package" config commit.gpgsign false
git -C "${work_dir}/pkg/package" config tag.gpgsign false
git -C "${work_dir}/pkg/package" config tag.forcesignannotated false
git -C "${work_dir}/pkg/package" add -A
git -C "${work_dir}/pkg/package" commit --quiet --no-verify -m "release(typescript): ${tag}"
ts_commit="$(git -C "${work_dir}/pkg/package" rev-parse HEAD)"

git clone --quiet --bare "${repo_root}" "${work_dir}/remote.git"
git -C "${work_dir}/pkg/package" tag -a "${ts_tag}" -m "TypeScript package ${tag}" "${ts_commit}"
git -C "${work_dir}/pkg/package" push --quiet "${work_dir}/remote.git" "refs/tags/${ts_tag}"

cat > "${work_dir}/consumer/package.json" <<'EOF'
{
  "name": "lproto-smoke-test",
  "version": "0.0.0",
  "private": true
}
EOF
npm --prefix "${work_dir}/consumer" install --ignore-scripts "git+file://${work_dir}/remote.git#${ts_tag}" >/dev/null

(cd "${work_dir}/consumer" && node -e '
const { ErrorV1 } = require("lproto/event/error_v1");
const { GreeterClientImpl } = require("lproto/samaple/v1/helloworld");
const encoded = ErrorV1.encode(ErrorV1.create({ code: 404, message: "not found" })).finish();
const decoded = ErrorV1.decode(encoded);
if (decoded.code !== 404 || decoded.message !== "not found" || typeof GreeterClientImpl !== "function") {
  throw new Error("CJS smoke test failed");
}
')

(cd "${work_dir}/consumer" && node --input-type=module -e '
import { ErrorV1 } from "lproto/event/error_v1";
import { RequestV1 } from "lproto/event/long_running_task/request_v1.js";
const e = ErrorV1.decode(ErrorV1.encode(ErrorV1.create({ code: 200, message: "ok" })).finish());
const r = RequestV1.decode(RequestV1.encode(RequestV1.create({ id: "smoke" })).finish());
if (e.code !== 200 || r.id !== "smoke") {
  throw new Error("ESM smoke test failed");
}
')

cat > "${work_dir}/consumer/check.ts" <<'EOF'
import { ErrorV1 } from "lproto/event/error_v1";
import { ResponseV1 } from "lproto/event/long_running_task/response_v1";
import { GreeterClientImpl, HelloRequest } from "lproto/samaple/v1/helloworld";

const err: ErrorV1 = ErrorV1.create({ code: 1, message: "err" });
const res: ResponseV1 = ResponseV1.create({ id: "1", errors: [err] });
const req: HelloRequest = HelloRequest.create({ name: "world" });
void res;
void req;
void GreeterClientImpl;
EOF

cat > "${work_dir}/consumer/check-esm.mts" <<'EOF'
import { ErrorV1 } from "lproto/event/error_v1";
import { RequestV1 } from "lproto/event/long_running_task/request_v1.js";

const err: ErrorV1 = ErrorV1.create({ code: 1, message: "err" });
const req: RequestV1 = RequestV1.create({ id: "1" });
void err;
void req;
EOF

tsc_bin="${work_dir}/src/gen/typescript/node_modules/.bin/tsc"
"${tsc_bin}" --noEmit --strict --target es2020 --esModuleInterop --module commonjs --moduleResolution node "${work_dir}/consumer/check.ts"
"${tsc_bin}" --noEmit --strict --target es2020 --esModuleInterop --module nodenext --moduleResolution nodenext "${work_dir}/consumer/check.ts"
"${tsc_bin}" --noEmit --strict --target es2020 --esModuleInterop --module nodenext --moduleResolution nodenext "${work_dir}/consumer/check-esm.mts"
"${tsc_bin}" --noEmit --strict --target es2020 --esModuleInterop --module esnext --moduleResolution bundler "${work_dir}/consumer/check.ts"

git -C "${repo_root}" fetch --quiet --no-tags "${work_dir}/pkg/package" release
git -C "${repo_root}" tag -a "${ts_tag}" -m "TypeScript package ${tag}" "${ts_commit}"
tag_object="$(git -C "${repo_root}" rev-parse --verify "refs/tags/${ts_tag}^{tag}")"

printf 'tag=%s\ncommit=%s\ntag_object=%s\n' "${ts_tag}" "${ts_commit}" "${tag_object}"
