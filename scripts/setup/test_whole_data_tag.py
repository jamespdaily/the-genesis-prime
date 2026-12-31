"""The tests that use the whole-data switch carry the `world_data` tag.

`whole_data.sweep` guards a test that reads every row of the world database, which runs only in the
nightly job; a test that uses it without `unitest.tag("world_data")` runs in a shard of the pull
request run instead. This is a static read of the test files, so ./check fast runs it (the quick set
of Python tests) and CI's tools job runs it.

Run: python3.13 -I -m unittest discover -s scripts/setup -p 'test_whole_data_tag.py'
"""

import re
import unittest
from pathlib import Path

REPOSITORY = Path(__file__).resolve().parent.parent.parent

# The tests tagged `world_data` that read every row of the world database run only where
# GENESIS_WHOLE_DATA is 1: the nightly job. Each file holds exactly this many of them, so a guard added to
# a test that runs on a pull request, or taken off a sweep, is a deliberate edit of this table.
WHOLE_DATA_TESTS = {
    "test/root/terrain_real_test.gleam": 8,
    "test/map/objective_spawn_test.gleam": 10,
    "test/root/content/content_load_test.gleam": 2,
    "test/shared/creature/creature_route_data_test.gleam": 3,
    "test/root/creature_ground_path_real_test.gleam": 4,
    "test/character/quest/quest_advance_tables_test.gleam": 4,
    "test/shared/creature/creature_special_test.gleam": 5,
    "test/shared/combat/damage_target_vital_test.gleam": 1,
    "test/shared/creature/creature_attack_test.gleam": 1,
    "test/tools/coverage/creature_set_reach_test.gleam": 1,
    "test/tools/coverage_test.gleam": 1,
    "test/unit/cast/cast_press_creature_test.gleam": 1,
    "test/root/spell_sweep_wire_test.gleam": 11,
    "test/tools/coverage/coverage_pool_test.gleam": 2,
    "test/shared/creature/creature_attack_guess_tables_test.gleam": 2,
    "test/shared/creature/spawn_test.gleam": 1,
    "test/character/item/equip_digit_test.gleam": 1,
    "test/root/content/content_creature_drop_test.gleam": 1,
    "test/root/game_connection_cast_viewers_test.gleam": 1,
    "test/character/quest/creature_set_objectives_test.gleam": 3,
    "test/data/table/collect_source_tables_test.gleam": 1,
    "test/shared/combat/cast_player_change_test.gleam": 1,
    "test/shared/spell/spell_plan_later_test.gleam": 1,
    "test/shared/spell/cast_proc_test.gleam": 1,
}


def whole_data_tests(path: Path) -> list[str]:
    """The text of each test function of a Gleam file that is guarded by `whole_data.sweep`."""
    functions = re.split(r"(?m)^(?=pub fn )", path.read_text())
    return [text for text in functions if "whole_data.sweep(" in text]


class WholeDataTagTest(unittest.TestCase):
    def test_the_tests_that_use_the_whole_data_switch_carry_the_world_data_tag(self):
        for name, least in WHOLE_DATA_TESTS.items():
            with self.subTest(name):
                tests = whole_data_tests(REPOSITORY / name)
                self.assertEqual(len(tests), least)
                for text in tests:
                    self.assertIn('unitest.tag("world_data")', text, text.splitlines()[0])
        for path in (REPOSITORY / "test").rglob("*_test.gleam"):
            for text in whole_data_tests(path):
                with self.subTest(str(path)):
                    self.assertIn('unitest.tag("world_data")', text, text.splitlines()[0])


if __name__ == "__main__":
    unittest.main()
