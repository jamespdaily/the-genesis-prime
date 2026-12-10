"""The character option of session.sh: which character a session plays.

    --character faction=exile,class=esper,level=50,place=Sitting Botter

Not written yet.
"""

from dataclasses import dataclass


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
    raise NotImplementedError("parse")


def update_statement(character, account):
    """The SQL that makes the account's first listed character this one, and the psql variables it names."""
    raise NotImplementedError("update_statement")
