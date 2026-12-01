"""No tracked file names a script by the folder it used to live in.

Every shell and Python tool lives under scripts/{setup,workflow,data}; a path such as
`setup_check/` or `dev/with_env` in a tracked file points at nothing.

Run: python3.13 -I -m unittest discover -s scripts/setup -p 'test_no_old_script_path_remains.py'
"""

import re
import subprocess
import unittest
from pathlib import Path

REPOSITORY = Path(__file__).resolve().parent.parent.parent

# The scripts that moved out of dev/ (what stayed there is Gleam sources).
MOVED_FROM_DEV = (
    "apply_migrations", "card", "ci_gate", "client_data", "codex_review", "hooks",
    "live_watch", "merge_lock", "merge_when_green", "migration_base", "play_service",
    "pr_wait", "repeat_tests", "rule_fire", "session_state", "similar_functions",
    "step_measure", "terrain_extract", "test_list_check", "where_it_stands", "with_env",
)

OLD_PATH = re.compile(
    r"(?<![\w./-])(setup_check/|dev/(?:" + "|".join(MOVED_FROM_DEV) + r")(?!\w))"
)


def old_paths(name: str, text: str) -> list[str]:
    """Each place in `text` that names an old script path, as `name:line: path`."""
    return [
        f"{name}:{number}: {match.group(1)}"
        for number, line in enumerate(text.splitlines(), 1)
        for match in OLD_PATH.finditer(line)
    ]


# A migration's bytes are recorded by hash and never edited, so its comment keeps the path it was written with.
MIGRATIONS = "priv/migrations/"


def tracked_files() -> list[str]:
    listing = subprocess.run(
        ["git", "ls-files", "-z"], cwd=REPOSITORY, check=True, capture_output=True
    ).stdout
    return [name for name in listing.decode().split("\0") if name and not name.startswith(MIGRATIONS)]


class NoOldScriptPathRemains(unittest.TestCase):
    def test_no_old_script_path_remains(self):
        found = []
        for name in tracked_files():
            path = REPOSITORY / name
            if path == Path(__file__).resolve() or not path.is_file():
                continue
            try:
                text = path.read_text(encoding="utf-8")
            except UnicodeDecodeError:
                continue
            found += old_paths(name, text)
        self.assertEqual([], found, "paths of scripts that moved")

    def test_the_search_finds_a_planted_old_path(self):
        planted = "run dev/" + "with_env gleam test\n. setup_check" + "/environment.sh\n"
        self.assertEqual(2, len(old_paths("planted", planted)))
        self.assertEqual([], old_paths("kept", "scripts/workflow/with_env\nbuild/dev/erlang\n"))


if __name__ == "__main__":
    unittest.main()
