"""scripts/workflow/session_state.py: how it finds the milestone parents whose newest "Where it stands"
comment it shows.

Run: python3.13 -I -m unittest discover -s scripts/workflow -p 'test_session_state.py'
"""

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import session_state  # noqa: E402


class MilestoneParents(unittest.TestCase):
    def test_an_open_milestone_names_its_parent_in_its_description(self):
        milestones = [
            {"state": "open", "description": "Spell depth. Parent issue: #328. Done when: it casts."},
            {"state": "open", "description": "Tooling backlog. Parent issue: #332. Done when: Never closed."},
        ]
        self.assertEqual(session_state.milestone_parents(milestones), [328, 332])

    def test_a_closed_milestone_and_one_without_a_parent_are_left_out(self):
        milestones = [
            {"state": "closed", "description": "Old. Parent issue: #9. Done when: x."},
            {"state": "open", "description": "No parent named here."},
            {"state": "open", "description": None},
            {"state": "open", "description": "Run it. Parent issue: #5."},
        ]
        self.assertEqual(session_state.milestone_parents(milestones), [5])


if __name__ == "__main__":
    unittest.main()
