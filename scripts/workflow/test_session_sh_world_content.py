"""The playing-live skill's session.sh empties the run database's world content by the one SQL file
beside it, which the content load test (test/root/content/content_load_test.gleam) applies too, so
that a change to what the script removes is a change the manifest rule's test sees.

Run: python3.13 -I -m unittest discover -s scripts/workflow -p 'test_session_sh_world_content.py'
"""

import unittest
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parent.parent.parent / ".claude/skills/playing-live/scripts"


class SessionScriptEmptiesWorldContent(unittest.TestCase):
    def test_session_sh_runs_the_one_sql_file_and_no_inline_spawn_delete(self):
        text = (SCRIPTS / "session.sh").read_text()
        self.assertIn("empty_world_content.sql", text)
        self.assertNotIn("delete from spawn", text.lower())


if __name__ == "__main__":
    unittest.main()
