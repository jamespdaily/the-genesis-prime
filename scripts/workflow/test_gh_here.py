"""scripts/workflow/gh_here.sh: runs `gh` with the repository's own login token and passes the arguments on.

A planted `gh` is first on the PATH: `gh auth token --user LOGIN` prints PLANT_TOKEN (or fails with
PLANT_TOKEN_FAILS set); any other call writes the environment's GH_TOKEN and its arguments to
PLANT_DIR/seen, and every `auth token` call is kept in PLANT_DIR/asked.

Run: python3.13 -I -m unittest discover -s scripts/workflow -p 'test_gh_here.py'
"""

import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
SCRIPT = HERE / "gh_here.sh"

RUNNABLE = shutil.which("bash") is not None

GH_STUB = """#!/bin/bash
if [ "$1" = auth ] && [ "$2" = token ]; then
  echo "$*" >> "$PLANT_DIR/asked"
  if [ -n "${PLANT_TOKEN_FAILS:-}" ]; then echo "no token" >&2; exit 1; fi
  echo "$PLANT_TOKEN"
  exit 0
fi
{ echo "GH_TOKEN=${GH_TOKEN:-}"; echo "ARGS=$*"; } > "$PLANT_DIR/seen"
"""


@unittest.skipUnless(RUNNABLE, "needs bash")
class GhHereTest(unittest.TestCase):
    def setUp(self) -> None:
        self.dir = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.dir, True)
        bin_dir = self.dir / "bin"
        bin_dir.mkdir()
        stub = bin_dir / "gh"
        stub.write_text(GH_STUB)
        stub.chmod(0o755)
        self.bin = bin_dir

    def run_script(self, *args: str, **env: str) -> subprocess.CompletedProcess:
        environment = {
            "PATH": f"{self.bin}:/usr/bin:/bin",
            "PLANT_DIR": str(self.dir),
            "PLANT_TOKEN": "token-from-gh",
        }
        environment.update(env)
        return subprocess.run(
            [str(SCRIPT), *args], env=environment, capture_output=True, text=True, timeout=30
        )

    def test_gh_here_runs_gh_with_the_repositorys_own_login_token_test(self) -> None:
        run = self.run_script("issue", "view", "5", "--json", "title")
        self.assertEqual(run.returncode, 0, run.stderr)
        seen = (self.dir / "seen").read_text()
        self.assertIn("GH_TOKEN=token-from-gh", seen, "the token of the login gh holds is passed")
        self.assertIn("ARGS=issue view 5 --json title", seen, "the arguments follow unchanged")
        self.assertIn("auth token --user ", (self.dir / "asked").read_text(), "the login's token is asked for")

    def test_gh_here_leaves_a_token_already_set_alone_test(self) -> None:
        run = self.run_script("repo", "view", GH_TOKEN="already-set")
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertIn("GH_TOKEN=already-set", (self.dir / "seen").read_text())
        self.assertFalse((self.dir / "asked").exists(), "no token is asked for when one is set")

    def test_gh_here_stops_when_gh_holds_no_token_for_the_login_test(self) -> None:
        run = self.run_script("repo", "view", PLANT_TOKEN_FAILS="1")
        self.assertNotEqual(run.returncode, 0)
        self.assertIn("gh holds no login", run.stderr)
        self.assertFalse((self.dir / "seen").exists(), "no gh call is made without a token")


if __name__ == "__main__":
    unittest.main()
