---
name: release
description: >
  Use when the user asks to cut a proto release, publish a release candidate,
  create version tags, or draft proto release notes. Triggers include /release,
  /release rc, and 릴리스 in the context of publishing a hhk7734/proto version.
---

# Release proto

Publish a verified release of `hhk7734/proto`. Every release publishes three Git tags:

- `vX.Y.Z` (or `vX.Y.Z-rc.N` for a release candidate): annotated tag on the release commit on `main`. Used by Python (`setuptools_scm`), Rust (Cargo Git dependency), and C++ (CMake / vcpkg).
- `gen/go/vX.Y.Z` (or `gen/go/vX.Y.Z-rc.N`): annotated tag on the same release commit on `main`. Used by Go module consumers (`go get`).
- `gen/typescript/vX.Y.Z` (or `gen/typescript/vX.Y.Z-rc.N`): annotated tag on a single orphan commit that holds the built `gen/typescript` package (`package.json`, `dist/`, and `LICENSE`). Used by JavaScript and TypeScript package managers (`npm`, `pnpm`, `yarn`, `bun`).

A stable release also publishes a GitHub Release for `vX.Y.Z` with curated release notes. A release candidate stops after pushing and verifying all three tags and reports the GitHub `/tree/<tag>` link.

## Choose the version

1. Use a stable version for `/release` and a release candidate for `/release rc`. A request that only asks for release notes or a version recommendation stops after preparation.
2. For any publishing request, run `.agents/skills/release/scripts/check-release-tools.sh`. Check `gh auth status` when publishing a stable release or reading PR metadata. If PR metadata is unavailable during preparation, use local commits and diffs and report the gap. If a required publishing tool is missing, stop and report it before making any changes.
3. Confirm that `origin` points to `hhk7734/proto`. Fetch `main` and tags with `git fetch --tags origin refs/heads/main:refs/remotes/origin/main`, and inspect remote tags with `git ls-remote --refs --tags origin`. Treat remote tags as the source of truth.
4. Record the full `origin/main` commit SHA. Find the highest stable `vX.Y.Z` tag by numeric version and confirm its commit is in `origin/main`'s history. Review commits and commit bodies from that tag to `origin/main`. With no stable tag, review the full history and default to `v0.1.0`. If there are no new commits since the last stable release, report that there is nothing new to release.
5. Choose the version bump from the changes in range (unless the user gave a valid explicit version that respects tag format and ordering rules):
   - A `feat` commit raises the minor version.
   - A breaking change (marked with `!`, a `BREAKING CHANGE` footer, or found in the `.proto` or generated API diff) raises the minor version before `1.0.0` and the major version from `1.0.0` onward.
   - Other changes raise the patch version.
   - Reset lower numbers when raising a higher one.
6. Choose a base version higher than the last stable version. For an RC, add `-rc.1`, or increase the highest existing candidate number for that base version. For a stable release, compare changes against the previous stable tag even when promoting an RC.

## Prepare notes and validate

1. Review all commits, merged PR descriptions, and diffs from the previous stable tag to `origin/main`. Check the commit count so truncated output does not hide changes. Pay special attention to `.proto` schema changes and breaking wire or API changes.
2. For a stable release, draft the release notes following [release-note-format.md](references/release-note-format.md) and save them to a temporary file outside the repository (for example in `${TMPDIR:-/tmp}`). For an RC, write a concise tag message summarizing changes since the previous candidate or stable baseline.
3. Validate the release candidate commit on a clean checkout of `origin/main`:
   - Confirm the working tree is clean and on `main` at `origin/main`.
   - Run `mise fmt --check` and `mise tasks validate` if `mise` is available.
   - Run `npm --prefix gen/typescript ci && npm --prefix gen/typescript run build`.
   - Run any available language checks (`go vet ./...` in `gen/go`, `cargo check` in `gen/rust`) and report any skipped check whose toolchain is not installed.
   - Fix any failed check through the normal `main` workflow before releasing.

## Bump versions and build the TypeScript tag

1. Refresh `origin/main` and remote tags just before writing. Confirm `origin/main` has not moved and that none of `v<ver>`, `gen/go/v<ver>`, or `gen/typescript/v<ver>` exist on `origin`.
2. Check the version fields in `gen/cpp/CMakeLists.txt`, `gen/rust/Cargo.toml`, and `gen/typescript/package.json` at `origin/main`:
   - If they do not match the target version, run `.agents/skills/release/scripts/bump-version.sh "$release_tag"`.
   - Commit the version bump on `main`:

     ```sh
     git add gen/cpp/CMakeLists.txt gen/rust/Cargo.toml gen/typescript/package.json gen/typescript/package-lock.json
     git commit -m "feat: bump version to ${release_tag#v}"
     ```

   - Record the new full commit SHA as `release_sha`.
   - If the version fields at `origin/main` already match the target version (for example when resuming an interrupted publish), use `origin/main` as `release_sha`.
3. Build, package, smoke-test, and create the local `gen/typescript/$release_tag` tag from `release_sha`:

   ```sh
   .agents/skills/release/scripts/build-ts-tag.sh "$release_tag" "$release_sha"
   ```

   This script archives `release_sha`, builds `gen/typescript`, packs `dist/`, `package.json`, and `LICENSE` into an orphan commit, creates the local annotated tag `gen/typescript/$release_tag`, and verifies installation and imports in CommonJS, ESM, and TypeScript (`node`, `nodenext`, and `bundler`). Stop if this script fails.

## Publish and verify

1. Publish only within the user's request. Honor any request to review the version or release notes before pushing.
2. Create the local annotated tags on `release_sha`:

   ```sh
   git tag -a "$release_tag" -m "$tag_message" "$release_sha"
   git tag -a "gen/go/$release_tag" -m "Go module $release_tag" "$release_sha"
   ```

3. Push `main` (if a version bump commit was created) and push all three tags explicitly without `--follow-tags`:

   ```sh
   git push origin "HEAD:refs/heads/main"
   git push --no-follow-tags origin \
     "refs/tags/$release_tag:refs/tags/$release_tag" \
     "refs/tags/gen/go/$release_tag:refs/tags/gen/go/$release_tag" \
     "refs/tags/gen/typescript/$release_tag:refs/tags/gen/typescript/$release_tag"
   ```

4. Verify all three tags on `origin`:

   ```sh
   git ls-remote --exit-code origin \
     "refs/tags/$release_tag" \
     "refs/tags/$release_tag^{}" \
     "refs/tags/gen/go/$release_tag" \
     "refs/tags/gen/go/$release_tag^{}" \
     "refs/tags/gen/typescript/$release_tag" \
     "refs/tags/gen/typescript/$release_tag^{}"
   ```

   Confirm that both `$release_tag^{}` and `gen/go/$release_tag^{}` match `release_sha`, and that `gen/typescript/$release_tag^{}` matches the TypeScript orphan commit printed by `build-ts-tag.sh`. For an RC, report the three tags and the GitHub `/tree/$release_tag` link and stop here.
5. For a stable release, create a draft GitHub Release with the saved notes, verify it, and then publish it:

   ```sh
   gh release create "$release_tag" \
     --repo hhk7734/proto \
     --verify-tag \
     --draft \
     --title "$release_tag" \
     --notes-file "$notes_path"
   gh release view "$release_tag" --repo hhk7734/proto --json url,tagName,isDraft,isPrerelease,body
   gh release edit "$release_tag" --repo hhk7734/proto --draft=false
   gh release view "$release_tag" --repo hhk7734/proto --json url,tagName,isDraft,isPrerelease
   ```

6. Report the release URL, all three tag names, the release commit SHA, and the checks that ran.

## Resume an interrupted publish

Treat published tags as permanent. Never rewrite or force-push a tag that already exists on `origin`; fix mistakes in a new version.

1. Inspect `origin/main`, remote tags (`v<ver>`, `gen/go/v<ver>`, `gen/typescript/v<ver>`), and `gh release view "$release_tag" --repo hhk7734/proto`.
2. If `v<ver>` is already on `origin`, use its peeled commit (`refs/tags/v<ver>^{}`) as `release_sha`.
   - Push `gen/go/v<ver>` pointing to `release_sha` if it is missing on `origin`.
   - Run `build-ts-tag.sh "$release_tag" "$release_sha"` and push `gen/typescript/v<ver>` if it is missing on `origin`.
   - If the GitHub Release is missing, create and publish it from step 5. If a draft exists, inspect its notes, update if needed, and publish it.
3. If no tags exist on `origin` yet and `main` moved before pushing, delete unpublished local tags with `git tag -d`, reset or rebase onto `origin/main`, and restart from validation.
