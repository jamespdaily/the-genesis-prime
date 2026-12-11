"""Tests of session_character.py, the character option of session.sh.

Run: python3 -I -m unittest discover -s .claude/skills/playing-live/scripts -p 'test_*.py'
"""

import contextlib
import csv
import io
import itertools
import re
import unittest
from pathlib import Path

import session_character

REPOSITORY = Path(__file__).resolve().parents[4]
CHARACTER_CREATION = REPOSITORY / "test" / "fixture" / "client_tables" / "CharacterCreation.tsv"
BOT_SQL = REPOSITORY / "dev" / "bots" / "sitting_bot" / "sql"


def plan(spec):
    """session_character.py plan <spec>: (status, stdout, stderr)."""
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        status = session_character.main(["session_character.py", "plan", spec])
    return status, out.getvalue(), err.getvalue()


def words(text):
    """The text with each run of white space as one space, so SQL laid out differently compares equal."""
    return re.sub(r"\s+", " ", text)


def start_place_source():
    return (REPOSITORY / "src" / "genesis_prime" / "data" / "world" / "start_place.gleam").read_text(encoding="utf-8")


def equip_string_source():
    return (REPOSITORY / "dev" / "tools" / "equip_string.gleam").read_text(encoding="utf-8")


class CharacterOptionTest(unittest.TestCase):
    def test_the_session_character_option_names_faction_class_level_and_place(self):
        character = session_character.parse("faction=exile,class=esper,level=50,place=Sitting Botter")
        self.assertEqual(
            character,
            session_character.Character(faction_id=167, class_id=3, level=50, place="Sitting Botter"),
        )
        status, statement, err = plan("faction=exile,class=esper,level=50,place=Sitting Botter")
        self.assertEqual((status, err), (0, ""))
        for wanted in ("race_id = 1", "class_id = 3", "faction_id = 167", "level = 50", "experience = null", "health = null"):
            self.assertIn(wanted, statement)
        # The character the select screen lists first (list_characters.sql: order by character_id), whose
        # row the client's Enter plays; the account is the psql variable session.sh passes, and the place is
        # the statement's own quoted text.
        self.assertIn("order by character_id limit 1", statement)
        self.assertIn(":'account'", statement)
        self.assertIn("'Sitting Botter'", statement)
        self.assertNotIn(":'place'", statement)

        # Its combinations: both factions and six classes, each a human CharacterCreation row of the client.
        with open(CHARACTER_CREATION, encoding="utf-8") as table:
            rows = {(int(r["factionId"]), int(r["classId"]), int(r["raceId"])) for r in csv.DictReader(table, delimiter="\t")}
        pairs = list(itertools.product(("exile", "dominion"), ("warrior", "engineer", "esper", "medic", "stalker", "spellslinger")))
        for faction, class_name in pairs:
            with self.subTest(faction=faction, class_name=class_name):
                character = session_character.parse(f"faction={faction},class={class_name},level=1,place=Sitting Botter")
                self.assertIn((character.faction_id, character.class_id, session_character.HUMAN), rows)

        # What names no character the client allows is refused.
        for bad in (
            "faction=orc,class=esper,level=50,place=Sitting Botter",
            "faction=exile,class=bard,level=50,place=Sitting Botter",
            "faction=exile,class=esper,level=0,place=Sitting Botter",
            "faction=exile,class=esper,level=51,place=Sitting Botter",
            "faction=exile,class=esper,level=fifty,place=Sitting Botter",
            "faction=exile,class=esper,level=50",
            "faction=exile,class=esper,level=50,place=",
            "faction=exile,class=esper,level=50,place=A,place=B",
            "faction=exile,class=esper,level=50,place=Sitting Botter,race=3",
            "exile,esper,50,Sitting Botter",
        ):
            with self.subTest(spec=bad):
                with self.assertRaises(ValueError):
                    session_character.parse(bad)

    def test_the_session_character_option_finds_the_place_name_in_any_case_as_the_name_index_does(self):
        # The sitting bot finds a character by name as character's unique index does (any case, under the ICU
        # root collation: migration 0005, dev/bots/sitting_bot/sql/account_character.sql), so place=sitting
        # botter names the character Sitting Botter.
        status, statement, err = plan("faction=exile,class=esper,level=50,place=sitting botter")
        self.assertEqual((status, err), (0, ""))
        self.assertIn("""lower(name collate "und-x-icu") = lower('sitting botter' collate "und-x-icu")""", statement)
        self.assertNotIn("name = 'sitting botter'", statement)

    def test_the_session_character_option_quotes_a_place_name_as_text_the_statement_cannot_leave(self):
        status, statement, err = plan("faction=exile,class=esper,level=50,place=a'; drop table t; --")
        self.assertEqual((status, err), (0, ""))
        self.assertIn("lower('a''; drop table t; --' collate", statement)

    def test_the_session_character_statement_matches_the_names_and_clears_the_level_as_the_sitting_bot_does(self):
        # The statement keeps two rules the sitting bot's own SQL states (its files are $n-numbered query
        # texts the bot's generated code runs, so they cannot be run here): a name is matched as the unique
        # index matches it, and a level change clears the saved experience and health. A change to either
        # there fails here until the statement follows.
        status, statement, err = plan("faction=exile,class=esper,level=50,place=Sitting Botter")
        self.assertEqual((status, err), (0, ""))
        name_match = re.compile(r'lower\((\S*name) collate "und-x-icu"\) = lower\((.+?) collate "und-x-icu"\)')
        for source in ("account_character", "character_place"):
            with self.subTest(name_match=source):
                found = name_match.search((BOT_SQL / f"{source}.sql").read_text(encoding="utf-8"))
                self.assertIsNotNone(found)
                self.assertTrue(re.fullmatch(r"(character\.)?name", found.group(1)), found.group(1))
                self.assertRegex(found.group(2), r"^\$[0-9]$")
        self.assertIsNotNone(name_match.search(statement))
        for source in ("equip_bot_character", "set_bot_level"):
            with self.subTest(clears=source):
                self.assertIn("experience = null, health = null", words((BOT_SQL / f"{source}.sql").read_text(encoding="utf-8")))
        self.assertIn("experience = null, health = null", words(statement))

    def test_the_equip_plan_defines_the_character_the_tool_prints_for_and_empties_what_it_has_earned(self):
        spec = "faction=exile,class=esper,level=50,place=Sitting Botter"
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            status = session_character.main(["session_character.py", "plan-equip", spec])
        statement = out.getvalue()
        self.assertEqual((status, err.getvalue()), (0, ""))
        # tools/equip_string's character: race 1, gender 0, path 0, and none of what a character earns,
        # read from the tool's own constants.
        tool = equip_string_source()
        race = re.search(r"const pinned_race = (\d+)", tool).group(1)
        gender = re.search(r"const pinned_gender = (\d+)", tool).group(1)
        path = re.search(r"^\s+path: (\d+),$", tool, re.MULTILINE).group(1)
        self.assertEqual((race, gender, path), (str(session_character.HUMAN), "0", "0"))
        for wanted in (f"race_id = {race}", f"gender = {gender}", f"path = {path}", "class_id = 3",
                       "faction_id = 167", "level = 50"):
            self.assertIn(wanted, statement)
        # The character table's own check (migration 0077) holds that the unlocked mask has the active
        # path's bit, so a statement that sets the path sets the mask with it (a live sitting met the
        # refusal when only the path was set).
        migration = (REPOSITORY / "priv" / "migrations" / "0077_character_unlocked_paths.sql").read_text(encoding="utf-8")
        self.assertIn("check ((unlocked_paths & (1 << path::int)) <> 0)", migration)
        self.assertIn(f"unlocked_paths = {1 << int(path)}", statement)
        # Its place: the origin of the training world's zone 0, not the named character's, as the tool
        # places its character.
        place = start_place_source()
        self.assertIn(f"pub const training_world = {session_character.TRAINING_WORLD}\n", place)
        self.assertIn("world_id: start_place.training_world,", tool)
        origin = re.search(r"world_zone_id: (\d+),\s+x: (-?[\d.]+),\s+y: (-?[\d.]+),\s+z: (-?[\d.]+),", tool)
        self.assertEqual(origin.groups(), ("0", "0.0", "0.0", "0.0"))
        for wanted in (f"world_id = {session_character.TRAINING_WORLD}, world_zone_id = {origin.group(1)}",
                       "position_x = 0, position_y = 0, position_z = 0",
                       "rotation_yaw = 0, rotation_pitch = 0, rotation_roll = 0"):
            self.assertIn(wanted, statement)
        self.assertNotIn("place.position_x", statement)
        self.assertIn("place.position_x", session_character.update_statement(session_character.parse(spec)))
        migrations = "".join(path.read_text(encoding="utf-8") for path in (REPOSITORY / "priv" / "migrations").glob("*.sql"))
        for table in session_character.EQUIP_CLEARED_TABLES:
            with self.subTest(table=table):
                self.assertIn(f"create table {table} (", migrations)
                self.assertIn(f"delete from {table}\n", statement)
        # The arguments of tools/equip_string.
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            status = session_character.main(["session_character.py", "profile", spec])
        self.assertEqual((status, out.getvalue()), (0, "167 3 50\n"))


if __name__ == "__main__":
    unittest.main()
