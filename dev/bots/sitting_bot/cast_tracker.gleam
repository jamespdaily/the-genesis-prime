//// The casts under way that the sitting bot has been told: a stub that keeps none.

import bots/sitting_bot/creature_book
import bots/sitting_bot/effects.{type Effect}
import gleam/dict.{type Dict}
import gleam/option.{type Option}

/// A cast from its 0x07FF: who cast it, the Creature2 id the creature book held for the
/// caster then (none for a unit the book did not hold) and its spell.
pub type Cast {
  Cast(caster_unit_id: Int, creature_id: Option(Int), spell4_id: Int)
}

/// The casts started and not yet finished.
pub opaque type Tracker {
  Tracker(casts: Dict(Int, Cast))
}

/// A tracker that has been told nothing.
pub fn new() -> Tracker {
  Tracker(casts: dict.new())
}

/// The tracker after an effect the bot is told.
pub fn took(
  tracker tracker: Tracker,
  effect _effect: Effect,
  creatures _creatures: creature_book.Book,
) -> Tracker {
  tracker
}

/// The cast the tracker holds under this cast id.
pub fn cast_of(
  tracker tracker: Tracker,
  cast_id cast_id: Int,
) -> Result(Cast, Nil) {
  dict.get(tracker.casts, cast_id)
}
