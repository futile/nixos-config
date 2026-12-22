#!/usr/bin/env python3
"""bd-remote: client and serve joined by a fake ssh, with a fake bd that reports what it got."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

SCRIPT = Path(__file__).parents[1] / "bin/bd-remote"
FAKE_BD = """#!{python}
import json, os, sys
if sys.argv[1] == "show": sys.exit(3)
print(json.dumps([os.getcwd(), sys.argv[1:], sys.stdin.read()]))
"""


class BdRemoteTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name).resolve()
        self.repo = self.home / "nixos"
        for repo in (self.repo, self.home / "other"):
            subprocess.run(["git", "init", "-q", repo], check=True)
        (self.home / "bin").mkdir()
        self.script("bd", FAKE_BD.format(python=sys.executable))
        self.script("ssh", f'#!/bin/sh\nexec {sys.executable} {SCRIPT} serve {self.home}/bin/bd\n')

    def script(self, name, text):
        path = self.home / "bin" / name
        path.write_text(text)
        path.chmod(0o755)

    def bd(self, *args, stdin="", cwd=None):
        env = {**os.environ, "HOME": str(self.home), "PATH": f"{self.home}/bin:{os.environ['PATH']}"}
        return subprocess.run(
            [sys.executable, SCRIPT, "client", "host", *args],
            input=stdin, cwd=cwd or self.repo, env=env, text=True, capture_output=True,
        )

    def received(self, *args, **kwargs):
        result = self.bd(*args, **kwargs)
        self.assertEqual(result.returncode, 0, result.stderr)
        return json.loads(result.stdout)

    def test_arguments_arrive_verbatim_in_the_same_repo(self):
        note = "- `just check` $HOME \"q\" 'q' \\ ü\nline 2; rm -rf /"
        args = ["update", "x-1", "--append-notes", note]
        sub = self.repo / "sub"
        sub.mkdir()
        self.assertEqual(self.received(*args, cwd=sub), [str(self.repo), args, ""])

    def test_worktree_uses_the_main_checkout(self):
        git = ["git", "-C", self.repo, "-c", "user.name=t", "-c", "user.email=t@t"]
        subprocess.run([*git, "commit", "-q", "--allow-empty", "-m", "x"], check=True)
        subprocess.run([*git, "worktree", "add", "-q", self.home / "wt"], check=True)
        self.assertEqual(self.received("ready", cwd=self.home / "wt")[0], str(self.repo))

    def test_local_files_and_stdin_become_text(self):
        (self.home / "body.md").write_text("from file\n")
        body = str(self.home / "body.md")
        self.assertEqual(self.received("create", "t", "--body-file", body)[1][2], "--description=from file\n")
        self.assertEqual(self.received("create", f"--design-file={body}")[1][1], "--design=from file\n")
        self.assertEqual(self.received("create", "--body-file", "-", stdin="in")[1][1], "--description=in")
        self.assertEqual(self.received("note", "x-1", "--stdin", stdin="in")[1:], [["note", "x-1", "--stdin"], "in"])

    def test_stdin_is_left_alone_unless_asked_for(self):
        self.assertEqual(self.received("ready", stdin="next loop line")[2], "")

    def test_exit_code_is_passed_on(self):
        self.assertEqual(self.bd("show", "x-1").returncode, 3)

    def test_requests_outside_issue_work_are_rejected(self):
        for args in (
            ["sql", "select 1"], ["--db", "show", "sql"], ["dolt", "stop"], [],
            ["list", "--db=/x"], ["note", "x", "--file", "/etc/passwd"], ["create", "-qf", "/x"],
            ["comments", "add", "x", "-f/x"], ["create", "t", "--metadata", "@/x"],
        ):
            with self.subTest(args=args):
                result = self.bd(*args)
                self.assertEqual((result.returncode, result.stdout), (1, ""))
                self.assertIn("bd-remote:", result.stderr)
        self.assertIn("no beads database", self.bd("ready", cwd=self.home / "other").stderr)


if __name__ == "__main__":
    unittest.main()
