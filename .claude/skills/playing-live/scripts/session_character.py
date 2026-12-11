"""The character option of session.sh: which character a session plays.

    session.sh --character faction=exile,class=esper,level=50,place=Sitting Botter <folder>

The option names four things, each once and in any order:

    faction  exile or dominion (CharacterCreation factionId 167 or 166)
    class    warrior, engineer, esper, medic, stalker or spellslinger (classId 1, 2, 3, 4, 5 or 7)
    level    a whole number from 1 to 50
    place    the name of a character of the account whose saved place (world, zone, position and
             rotation) the played character takes

The character is always a human (raceId 1): every faction and class above has a human row in the
client's CharacterCreation table, which test_session_character.py reads. The run plays the first
character the select screen lists, which is the account's first by character_id (list_characters.sql
orders by it, and the client's Enter plays the first in the list), so session.sh rewrites that row in
the run's own database copy with the statement below: race, class, faction and level as named, the
place of the named character, and experience and health cleared, so the server gives the level's
least experience and full health (the same clearing the sitting bot's level change uses). Its other
rows (items, actions, quests) are the ones of the character it was. A live sweep with this option (level
50 Exile Esper) saved a profile that the client reported as level 50, race 1, class 3, faction 167.

    python3 -I session_character.py check <spec>   exits 2, saying why, unless <spec> names a character
    python3 -I session_character.py plan <spec>    prints the SQL, which session.sh runs with the psql
                                                   variable account set to the play account's login name
    python3 -I session_character.py plan-equip <spec>
                                                   the same SQL, then the character is defined in full for
                                                   an equip sitting (below)
    python3 -I session_character.py profile <spec> prints "<faction id> <class id> <level>", the arguments
                                                   of tools/equip_string

An equip sitting (session.sh --equip) compares the client's equip answers with the server's, which
tools/equip_string computes for a character it defines in full: race 1, the profile's faction, class and
level, gender 0, path 0, no items, tradeskills, achievements or quests, and no residence (the House item),
standing at the origin of the training world's zone 0. plan-equip makes the played character that one: the
update also sets gender and path to 0 and the place to that origin (the place name then only has to name a
character, as it does for plan), and the rows of the character's item, tradeskill, achievement, quest and
residence tables are deleted. The tool's race, gender, path and place are read from its source by the test, which fails when they differ from these.

The place name is matched as the character table's unique index matches names (any case, under the ICU
root collation: migration 0005, dev/bots/sitting_bot/sql/account_character.sql), and the clearing of the
experience and health is the one dev/bots/sitting_bot/sql/set_bot_level.sql does. The statement is not those
files' text: they are $n-numbered queries the bot's generated code runs, one per step, and none sets the race
(equip_bot_character.sql) or copies the rotation (seat_character.sql zeroes it); test_session_character.py
fails when either rule changes there and not here. The statement ends in `returning`: session.sh requires exactly one returned row, so an account with no character or a place
that names no character stops the session before the client starts.
"""

import re
import sys
from dataclasses import dataclass

FACTIONS = {"exile": 167, "dominion": 166}
CLASSES = {"warrior": 1, "engineer": 2, "esper": 3, "medic": 4, "stalker": 5, "spellslinger": 7}
HUMAN = 1
# start_place.training_world (World.3460): tools/equip_string's pinned character stands at its origin.
TRAINING_WORLD = 3460
MAX_LEVEL = 50
KEYS = ("faction", "class", "level", "place")
# character.name is 1 to 32 characters (character_name_shown_by_the_client, migration 0002).
MAX_NAME = 32


@dataclass(frozen=True)
class Character:
    """The character a session plays: the CharacterCreation faction and class ids, the level, and the
    name of the character whose saved place it takes."""

    faction_id: int
    class_id: int
    level: int
    place: str


def parse(spec):
    """The Character the option's text names; ValueError, saying why, for text that names none the client allows."""
    given = {}
    for part in spec.split(","):
        key, equals, value = part.partition("=")
        if not equals or key not in KEYS:
            raise ValueError(f"{part!r} is not one of faction=, class=, level= or place=")
        if key in given:
            raise ValueError(f"{key} is named twice")
        given[key] = value
    for key in KEYS:
        if key not in given:
            raise ValueError(f"{key} is not named")
    if given["faction"] not in FACTIONS:
        raise ValueError(f"faction {given['faction']!r} is not one of {', '.join(FACTIONS)}")
    if given["class"] not in CLASSES:
        raise ValueError(f"class {given['class']!r} is not one of {', '.join(CLASSES)}")
    if not re.fullmatch(r"[0-9]{1,3}", given["level"]) or not 1 <= int(given["level"]) <= MAX_LEVEL:
        raise ValueError(f"level {given['level']!r} is not a whole number from 1 to {MAX_LEVEL}")
    place = given["place"]
    if not 1 <= len(place) <= MAX_NAME or not place.isprintable():
        raise ValueError(f"place {place!r} is not a character name of 1 to {MAX_NAME} printable characters")
    return Character(FACTIONS[given["faction"]], CLASSES[given["class"]], int(given["level"]), place)


def sql_text(text):
    """text as an SQL string literal: standard_conforming_strings is on, so only the quote itself is doubled
    (parse refuses a place with a character that is not printable)."""
    return "'" + text.replace("'", "''") + "'"


# The tables that hold what a character has earned or been given, which an equip sitting empties: the
# rows of tools/equip_string's character are none of these.
EQUIP_CLEARED_TABLES = ("character_item", "character_tradeskill", "character_achievement", "character_quest", "residence")


def update_statement(character, equip=False):
    """The SQL that makes the account's first listed character this one: the account is the psql variable
    account (the play account's login name). For an equip sitting it also sets gender and path to 0 (with
    the unlocked mask of path 0, which the table's check requires) and
    the place to the origin of the training world, which the named place's character must still exist for."""
    defined = "gender = 0, path = 0, unlocked_paths = 1,\n    " if equip else ""
    if equip:
        placed = f"""world_id = {TRAINING_WORLD}, world_zone_id = 0,
    position_x = 0, position_y = 0, position_z = 0,
    rotation_yaw = 0, rotation_pitch = 0, rotation_roll = 0"""
    else:
        placed = """world_id = place.world_id, world_zone_id = place.world_zone_id,
    position_x = place.position_x, position_y = place.position_y, position_z = place.position_z,
    rotation_yaw = place.rotation_yaw, rotation_pitch = place.rotation_pitch, rotation_roll = place.rotation_roll"""
    statement = f"""update character
set {defined}race_id = {HUMAN}, class_id = {character.class_id}, faction_id = {character.faction_id},
    level = {character.level}, experience = null, health = null,
    {placed}
from (
  select world_id, world_zone_id, position_x, position_y, position_z, rotation_yaw, rotation_pitch, rotation_roll
  from character
  where lower(name collate "und-x-icu") = lower({sql_text(character.place)} collate "und-x-icu")
    and account_id = (select account_id from account where login_name = :'account')
) as place
where character.character_id = (
  select character_id from character
  where account_id = (select account_id from account where login_name = :'account')
  order by character_id limit 1
)
returning character.character_id;
"""
    return statement


def clearing_statement():
    """The SQL that empties the tables of EQUIP_CLEARED_TABLES for the account's first listed character."""
    return "".join(
        f"""delete from {table}
where character_id = (
  select character_id from character
  where account_id = (select account_id from account where login_name = :'account')
  order by character_id limit 1
);
"""
        for table in EQUIP_CLEARED_TABLES
    )


def main(argv):
    command = argv[1] if len(argv) > 1 else None
    if (command, len(argv)) not in (("check", 3), ("plan", 3), ("plan-equip", 3), ("profile", 3)):
        print(__doc__.split("\n\n")[0], file=sys.stderr)
        return 2
    try:
        character = parse(argv[2])
    except ValueError as error:
        print(f"session_character: {error}", file=sys.stderr)
        return 2
    if command == "plan":
        print(update_statement(character), end="")
    elif command == "plan-equip":
        print(update_statement(character, equip=True) + clearing_statement(), end="")
    elif command == "profile":
        print(character.faction_id, character.class_id, character.level)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
