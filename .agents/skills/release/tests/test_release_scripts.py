#!/usr/bin/env python3
import json
import os
import pathlib
import shutil
import subprocess
import tempfile
import unittest


REPO_ROOT = pathlib.Path(__file__).resolve().parents[4]
SCRIPTS_DIR = REPO_ROOT / ".agents" / "skills" / "release" / "scripts"


def run(cmd, cwd, env=None):
    return subprocess.run(
        cmd,
        cwd=cwd,
        env=env,
        text=True,
        capture_output=True,
        check=True,
    )


class ReleaseScriptsTest(unittest.TestCase):
    def create_temp_repo(self, temp_dir: pathlib.Path) -> pathlib.Path:
        repo = temp_dir / "repo"
        run(["git", "clone", str(REPO_ROOT), str(repo)], cwd=temp_dir)
        run(["git", "config", "user.name", "Test User"], cwd=repo)
        run(["git", "config", "user.email", "test@example.com"], cwd=repo)
        run(["git", "config", "commit.gpgsign", "false"], cwd=repo)
        run(["git", "config", "tag.gpgsign", "false"], cwd=repo)
        run(["git", "config", "tag.forcesignannotated", "false"], cwd=repo)
        return repo

    def test_check_release_tools_succeeds(self):
        result = run([str(SCRIPTS_DIR / "check-release-tools.sh")], cwd=REPO_ROOT)
        self.assertEqual(result.returncode, 0)

    def test_check_release_tools_fails_when_command_missing(self):
        env = dict(os.environ)
        env["PATH"] = ""
        bash = shutil.which("bash")
        self.assertIsNotNone(bash)
        result = subprocess.run(
            [bash, str(SCRIPTS_DIR / "check-release-tools.sh")],
            cwd=REPO_ROOT,
            env=env,
            text=True,
            capture_output=True,
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Missing release tools:", result.stderr)

    def test_bump_version_stable_and_rc(self):
        with tempfile.TemporaryDirectory() as tmp:
            repo = self.create_temp_repo(pathlib.Path(tmp))

            run([str(SCRIPTS_DIR / "bump-version.sh"), "v0.5.0-rc.1"], cwd=repo)
            cmake_text = (repo / "gen/cpp/CMakeLists.txt").read_text()
            cargo_text = (repo / "gen/rust/Cargo.toml").read_text()
            pkg = json.loads((repo / "gen/typescript/package.json").read_text())
            lock = json.loads((repo / "gen/typescript/package-lock.json").read_text())

            self.assertIn("set(lproto_VERSION 0.5.0)", cmake_text)
            self.assertIn('version = "0.5.0-rc.1"', cargo_text)
            self.assertEqual(pkg["version"], "0.5.0-rc.1")
            self.assertEqual(lock["version"], "0.5.0-rc.1")
            self.assertEqual(lock["packages"][""]["version"], "0.5.0-rc.1")

            run([str(SCRIPTS_DIR / "bump-version.sh"), "0.5.0"], cwd=repo)
            cmake_text = (repo / "gen/cpp/CMakeLists.txt").read_text()
            cargo_text = (repo / "gen/rust/Cargo.toml").read_text()
            pkg = json.loads((repo / "gen/typescript/package.json").read_text())
            lock = json.loads((repo / "gen/typescript/package-lock.json").read_text())

            self.assertIn("set(lproto_VERSION 0.5.0)", cmake_text)
            self.assertIn('version = "0.5.0"', cargo_text)
            self.assertEqual(pkg["version"], "0.5.0")
            self.assertEqual(lock["version"], "0.5.0")
            self.assertEqual(lock["packages"][""]["version"], "0.5.0")

    def test_bump_version_rejects_invalid_versions(self):
        with tempfile.TemporaryDirectory() as tmp:
            repo = self.create_temp_repo(pathlib.Path(tmp))
            for bad in ["invalid", "v01.02.03", "v0.5.0-rc.0", "v0.5.0-beta.1"]:
                result = subprocess.run(
                    [str(SCRIPTS_DIR / "bump-version.sh"), bad],
                    cwd=repo,
                    text=True,
                    capture_output=True,
                )
                self.assertNotEqual(result.returncode, 0, msg=f"accepted {bad}")

    def test_build_ts_tag_creates_and_smoke_tests_orphan_tag(self):
        with tempfile.TemporaryDirectory() as tmp:
            repo = self.create_temp_repo(pathlib.Path(tmp))

            run([str(SCRIPTS_DIR / "bump-version.sh"), "v0.5.0"], cwd=repo)
            run(
                [
                    "git",
                    "add",
                    "gen/cpp/CMakeLists.txt",
                    "gen/rust/Cargo.toml",
                    "gen/typescript/package.json",
                    "gen/typescript/package-lock.json",
                ],
                cwd=repo,
            )
            run(["git", "commit", "-m", "feat: bump version to 0.5.0"], cwd=repo)
            release_sha = run(["git", "rev-parse", "HEAD"], cwd=repo).stdout.strip()

            result = run(
                [str(SCRIPTS_DIR / "build-ts-tag.sh"), "v0.5.0", release_sha],
                cwd=repo,
            )
            output = dict(
                line.split("=", 1)
                for line in result.stdout.strip().splitlines()
                if "=" in line
            )
            self.assertEqual(output["tag"], "gen/typescript/v0.5.0")
            self.assertRegex(output["commit"], r"^[0-9a-f]{40}$")
            self.assertRegex(output["tag_object"], r"^[0-9a-f]{40}$")

            parents = run(
                ["git", "rev-list", "--parents", "-n", "1", output["commit"]],
                cwd=repo,
            ).stdout.strip().split()
            self.assertEqual(len(parents), 1)

            files = run(
                ["git", "ls-tree", "-r", "--name-only", output["commit"]],
                cwd=repo,
            ).stdout.strip().splitlines()
            self.assertIn("package.json", files)
            self.assertIn("LICENSE", files)
            self.assertIn("dist/lproto/event/error_v1.js", files)
            self.assertIn("dist/lproto/event/error_v1.d.ts", files)
            self.assertNotIn("package-lock.json", files)
            self.assertFalse(any(f.startswith("src/") for f in files))

            dup = subprocess.run(
                [str(SCRIPTS_DIR / "build-ts-tag.sh"), "v0.5.0", release_sha],
                cwd=repo,
                text=True,
                capture_output=True,
            )
            self.assertNotEqual(dup.returncode, 0)
            self.assertIn("Local tag already exists", dup.stderr)

    def test_build_ts_tag_supports_rc_tag(self):
        with tempfile.TemporaryDirectory() as tmp:
            repo = self.create_temp_repo(pathlib.Path(tmp))

            run([str(SCRIPTS_DIR / "bump-version.sh"), "v0.5.0-rc.1"], cwd=repo)
            run(
                [
                    "git",
                    "add",
                    "gen/cpp/CMakeLists.txt",
                    "gen/rust/Cargo.toml",
                    "gen/typescript/package.json",
                    "gen/typescript/package-lock.json",
                ],
                cwd=repo,
            )
            run(["git", "commit", "-m", "feat: bump version to 0.5.0-rc.1"], cwd=repo)
            release_sha = run(["git", "rev-parse", "HEAD"], cwd=repo).stdout.strip()

            result = run(
                [str(SCRIPTS_DIR / "build-ts-tag.sh"), "v0.5.0-rc.1", release_sha],
                cwd=repo,
            )
            self.assertIn("tag=gen/typescript/v0.5.0-rc.1", result.stdout)

    def test_build_ts_tag_rejects_version_mismatch(self):
        with tempfile.TemporaryDirectory() as tmp:
            repo = self.create_temp_repo(pathlib.Path(tmp))
            release_sha = run(["git", "rev-parse", "HEAD"], cwd=repo).stdout.strip()
            result = subprocess.run(
                [str(SCRIPTS_DIR / "build-ts-tag.sh"), "v9.9.9", release_sha],
                cwd=repo,
                text=True,
                capture_output=True,
            )
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("does not match 9.9.9", result.stderr)


if __name__ == "__main__":
    unittest.main()
