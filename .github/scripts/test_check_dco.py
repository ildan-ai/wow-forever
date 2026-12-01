#!/usr/bin/env python3
"""Tests for the DCO checker script and the workflow that runs it.

Runs check_dco.py as a subprocess against throwaway git repos, so the checker
is exercised end to end. Stdlib only: no pytest, no PyYAML.
"""

from __future__ import annotations

import os
import subprocess
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SCRIPT = REPO_ROOT / ".github" / "scripts" / "check_dco.py"
WORKFLOW = REPO_ROOT / ".github" / "workflows" / "dco.yml"

GIT_ENV = {
    "GIT_AUTHOR_NAME": "Dev Author",
    "GIT_AUTHOR_EMAIL": "dev@example.org",
    "GIT_COMMITTER_NAME": "Dev Committer",
    "GIT_COMMITTER_EMAIL": "dev@example.org",
    "GIT_CONFIG_GLOBAL": "/dev/null",
    "GIT_CONFIG_SYSTEM": "/dev/null",
    "GIT_CONFIG_NOSYSTEM": "1",
}


def git_env(extra: dict[str, str] | None = None) -> dict[str, str]:
    env = dict(os.environ)
    env.update(GIT_ENV)
    if extra:
        env.update(extra)
    return env


class CheckDcoTest(unittest.TestCase):
    def setUp(self) -> None:
        self.repo = tempfile.TemporaryDirectory()
        self.addCleanup(self.repo.cleanup)
        self.path = Path(self.repo.name)
        self.git("init", "-q", "-b", "main")
        self.commit("base.txt", "base", author="root@example.org")

    def git(self, *args: str, author: str | None = None) -> subprocess.CompletedProcess:
        env = git_env()
        if author is not None:
            env["GIT_AUTHOR_EMAIL"] = author
        return subprocess.run(
            ["git", "-C", str(self.path), *args],
            capture_output=True, text=True, env=env, check=True,
        )

    def commit(self, filename: str, message: str, author: str = "dev@example.org") -> str:
        (self.path / filename).write_text(filename + "\n")
        self.git("add", filename)
        subprocess.run(
            ["git", "-C", str(self.path), "commit", "-q", "-m", message],
            capture_output=True, text=True,
            env=git_env({"GIT_AUTHOR_EMAIL": author}), check=True,
        )
        return self.git("rev-parse", "HEAD").stdout.strip()

    def run_checker(self, base: str, head: str) -> subprocess.CompletedProcess:
        return subprocess.run(
            ["python3", str(SCRIPT), base, head],
            capture_output=True, text=True, cwd=str(self.path),
        )

    def test_signed_commits_pass(self) -> None:
        sha = self.commit("a.txt", "add a\n\nSigned-off-by: Dev <dev@example.org>")
        result = self.run_checker("HEAD~1", sha)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_unsigned_commit_fails(self) -> None:
        self.commit("a.txt", "add a\n\nSigned-off-by: Dev <dev@example.org>")
        sha = self.commit("b.txt", "add b")
        result = self.run_checker("HEAD~2", sha)
        self.assertEqual(result.returncode, 1)
        self.assertIn(sha[:12], result.stdout)

    def test_signoff_for_other_email_fails(self) -> None:
        sha = self.commit("a.txt", "add a\n\nSigned-off-by: Other <other@example.org>")
        result = self.run_checker("HEAD~1", sha)
        self.assertEqual(result.returncode, 1)

    def test_email_match_ignores_case(self) -> None:
        sha = self.commit("a.txt", "add a\n\nSigned-off-by: Dev <DEV@Example.org>")
        result = self.run_checker("HEAD~1", sha)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_signoff_mid_line_does_not_count(self) -> None:
        sha = self.commit(
            "a.txt", "fix: a\n\nsee Signed-off-by: Dev <dev@example.org> above"
        )
        result = self.run_checker("HEAD~1", sha)
        self.assertEqual(result.returncode, 1)

    def test_unsigned_merge_commit_fails(self) -> None:
        self.git("checkout", "-q", "-b", "side")
        self.git("commit", "-q", "--allow-empty", "-m",
                 "side\n\nSigned-off-by: Dev <dev@example.org>")
        self.git("checkout", "-q", "main")
        self.git("commit", "-q", "--allow-empty", "-m",
                 "main\n\nSigned-off-by: Dev <dev@example.org>")
        self.git("merge", "-q", "--no-ff", "-m", "Merge side", "side")
        result = self.run_checker("HEAD~2", "HEAD")
        self.assertEqual(result.returncode, 1)

    def test_signed_merge_commit_passes(self) -> None:
        self.git("checkout", "-q", "-b", "side")
        self.git("commit", "-q", "--allow-empty", "-m",
                 "side\n\nSigned-off-by: Dev <dev@example.org>")
        self.git("checkout", "-q", "main")
        self.git("commit", "-q", "--allow-empty", "-m",
                 "main\n\nSigned-off-by: Dev <dev@example.org>")
        self.git("merge", "-q", "--no-ff", "--signoff", "-m", "Merge side", "side")
        result = self.run_checker("HEAD~2", "HEAD")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_no_arguments_is_usage_error(self) -> None:
        result = subprocess.run(
            ["python3", str(SCRIPT)], capture_output=True, text=True,
            cwd=str(self.path),
        )
        self.assertEqual(result.returncode, 2)


class WorkflowSafetyTest(unittest.TestCase):
    """The workflow must treat PR-supplied data as data, never as code."""

    def setUp(self) -> None:
        self.text = WORKFLOW.read_text()

    def test_pull_request_target_trigger(self) -> None:
        self.assertIn("pull_request_target:", self.text)

    def test_no_plain_pull_request_trigger(self) -> None:
        for line in self.text.splitlines():
            self.assertNotEqual(line.strip(), "pull_request:")

    def test_read_only_permissions(self) -> None:
        self.assertIn("permissions:\n  contents: read", self.text)

    def test_dependabot_exempt(self) -> None:
        self.assertIn(
            "if: github.event.pull_request.user.login != 'dependabot[bot]'",
            self.text,
        )

    def test_checkout_and_env_pins_balance(self) -> None:
        self.assertEqual(self.text.count("actions/checkout@"),
                         self.text.count("ref: ${{ github.event.pull_request.base.sha }}"))
        self.assertEqual(self.text.count("actions/checkout@"),
                         self.text.count("persist-credentials: false"))

    def test_no_pip_install(self) -> None:
        self.assertNotIn("pip install", self.text)

    def test_event_data_only_through_env(self) -> None:
        allowed = ("ref:", "PR_NUMBER:", "BASE_SHA:", "HEAD_SHA:", "if:")
        for line in self.text.splitlines():
            if "${{" in line:
                self.assertTrue(
                    line.strip().startswith(allowed),
                    f"untrusted expansion outside env: {line}",
                )


if __name__ == "__main__":
    unittest.main()
