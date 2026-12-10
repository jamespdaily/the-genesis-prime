"""Tests of session_character.py, the character option of session.sh.

Run: python3 -I -m unittest discover -s .claude/skills/playing-live/scripts -p 'test_*.py'
"""

import csv
import itertools
import unittest
from pathlib import Path

import session_character

CHARACTER_CREATION = Path(__file__).resolve().parents[4] / "test" / "fixture" / "client_tables" / "CharacterCreation.tsv"


class CharacterOptionTest(unittest.TestCase):
    def test_the_session_character_option_names_faction_class_level_and_place(self):
        character = session_character.parse("faction=exile,class=esper,level=50,place=Sitting Botter")
        self.assertEqual(
            character,
            session_character.Character(faction_id=167, class_id=3, level=50, place="Sitting Botter"),
        )
        statement, variables = session_character.update_statement(character, account="play-account")
        for wanted in ("race_id = 1", "class_id = 3", "faction_id = 167", "level = 50", "experience = null", "health = null"):
            self.assertIn(wanted, statement)
        # The character the select screen lists first (list_characters.sql: order by character_id), whose
        # row the client's Enter plays; the place is another character's saved place, named by a variable.
        self.assertIn("order by character_id limit 1", statement)
        self.assertEqual(variables, {"account": "play-account", "place": "Sitting Botter"})
        self.assertNotIn("Sitting Botter", statement)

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
        character = session_character.parse("faction=exile,class=esper,level=50,place=sitting botter")
        self.assertEqual(character.place, "sitting botter")
        statement, variables = session_character.update_statement(character, account="play-account")
        self.assertEqual(variables["place"], "sitting botter")
        self.assertIn("""lower(name collate "und-x-icu") = lower(:'place' collate "und-x-icu")""", statement)
        self.assertNotIn("name = :'place'", statement)


if __name__ == "__main__":
    unittest.main()
