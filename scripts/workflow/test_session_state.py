"""scripts/workflow/session_state.py: how it finds the milestone parents whose newest "Where it stands"
comment it shows.

Run: python3.13 -I -m unittest discover -s scripts/workflow -p 'test_session_state.py'
"""

import os
import shutil
import stat
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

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


class GithubLogin(unittest.TestCase):
    """The SessionStart hook runs by itself, so gh's active login (a work account on Jim's laptop) must
    never decide who asks GitHub: each gh call carries jamespdaily's token or is not made."""

    # A stand-in `gh` on PATH: it logs the token it was given and the arguments, answers `auth token`
    # with $FAKE_TOKEN (exit 1 when that is empty: gh holds no token for the login), and everything
    # else with the empty JSON the hook reads.
    FAKE_GH = r"""#!/bin/bash
printf '%s|%s\n' "${GH_TOKEN-unset}" "$*" >>"$FAKE_LOG"
if [ "$1 $2" = "auth token" ]; then
  if [ -n "${FAKE_TOKEN-}" ]; then echo "$FAKE_TOKEN"; exit 0; fi
  exit 1
fi
if [ "$1" = issue ]; then echo '{"comments": []}'; else echo '[]'; fi
"""
    ASK = "unset|auth token --user jamespdaily"

    def setUp(self):
        session_state.login_token.cache_clear()
        folder = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, folder, ignore_errors=True)
        fake = folder / "gh"
        fake.write_text(self.FAKE_GH)
        fake.chmod(fake.stat().st_mode | stat.S_IXUSR)
        self.log = folder / "calls"
        self.log.write_text("")
        self.folder = folder

    def environment(self, **extra):
        return {"PATH": f"{self.folder}:/usr/bin:/bin", "FAKE_LOG": str(self.log), **extra}

    def calls(self):
        return self.log.read_text().splitlines()

    def ask_github(self):
        """The three gh calls the hook makes: the pull requests, an issue's comments, the milestones."""
        session_state.open_pull_requests()
        session_state.milestone_comment(5)
        session_state.where_it_stands()

    def test_each_gh_call_carries_the_token_of_jamespdaily_when_the_environment_has_none(self):
        with mock.patch.dict(os.environ, self.environment(FAKE_TOKEN="personal"), clear=True):
            self.ask_github()
        asked = [call for call in self.calls() if call != self.ASK]
        self.assertEqual([call.split("|")[0] for call in asked], ["personal"] * 3, self.calls())
        self.assertEqual(self.calls().count(self.ASK), 1, "the token is asked once and kept")

    def test_a_token_in_the_environment_is_used_as_it_is_and_gh_is_not_asked_for_one(self):
        with mock.patch.dict(os.environ, self.environment(GH_TOKEN="given", FAKE_TOKEN="personal"), clear=True):
            self.ask_github()
        self.assertEqual([call.split("|")[0] for call in self.calls()], ["given"] * 3, self.calls())

    def test_with_no_login_for_jamespdaily_the_part_is_unreachable_and_no_gh_call_is_made(self):
        with mock.patch.dict(os.environ, self.environment(), clear=True):
            lines = session_state.part("pull requests", session_state.pull_requests)
        self.assertEqual(lines, ["pull requests: unreachable"])
        self.assertEqual(self.calls(), [self.ASK])


if __name__ == "__main__":
    unittest.main()
