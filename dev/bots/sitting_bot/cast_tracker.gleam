//// The casts under way that the sitting bot has been told, of any caster, kept from the
//// cast's start (0x07FF) to its finish (0x07FE), for the rules that judge casts.
////
//// ```
//// 0x07FF started ─▶ took ─▶ cast_of ─▶ fight_checks, cast_checks
//// 0x07FE finished ─▶ took   (the cast is dropped)
//// creature book ───────┘    (the creature the caster was when the cast started)
//// ```
////
//// - **The tracker keeps every cast and judges none.** A rule picks the casts it wants by
////   the creature id the cast was saved with: a unit the book did not hold has none, so a
////   person's cast never reaches a check that names a creature.
//// - **The creature id is the one the book held at the start.** A creature that leaves the
////   book while its cast is under way still has the cast judged as that creature's, and a
////   unit id that another unit takes over later does not change it.
//// - **The tracker is told an effect before the rules are**, so a rule that reads a cast's
////   go finds its start, and a finish drops the cast after the rules have read its go.

import bots/sitting_bot/creature_book
import bots/sitting_bot/effects.{type Effect}
import gleam/dict.{type Dict}
import gleam/option.{type Option}

/// A cast from its 0x07FF: who cast it, the Creature2 id the creature book held for the
/// caster then (none for a unit the book did not hold) and its spell.
pub type Cast {
  Cast(caster_unit_id: Int, creature_id: Option(Int), spell4_id: Int)
}

/// The casts started and not yet finished, by cast id.
pub opaque type Tracker {
  Tracker(casts: Dict(Int, Cast))
}

/// A tracker that has been told nothing.
pub fn new() -> Tracker {
  Tracker(casts: dict.new())
}

/// The tracker after an effect the bot is told: a cast that starts is kept with the
/// creature the book holds for its caster, and a cast that finishes is dropped.
pub fn took(
  tracker tracker: Tracker,
  effect effect: Effect,
  creatures creatures: creature_book.Book,
) -> Tracker {
  case effect {
    effects.CastStarted(cast_id:, spell4_id:, caster_unit_id:, ..) -> {
      let creature_id =
        creature_book.creature_of(book: creatures, unit_id: caster_unit_id)
        |> option.from_result
      Tracker(casts: dict.insert(
        tracker.casts,
        cast_id,
        Cast(caster_unit_id:, creature_id:, spell4_id:),
      ))
    }
    effects.CastFinished(cast_id:, ..) ->
      Tracker(casts: dict.delete(tracker.casts, cast_id))
    effects.PressRefused(..)
    | effects.PressConfirmed(..)
    | effects.CastWent(..)
    | effects.CastTicked(..)
    | effects.TargetsRemoved(..)
    | effects.OwnHealth(..)
    | effects.UnitStat(..)
    | effects.PropertiesChanged(..)
    | effects.ItemMoved(..)
    | effects.ItemsSwapped(..)
    | effects.ItemRefused(..)
    | effects.LookChanged(..) -> tracker
  }
}

/// The cast the tracker holds under this cast id.
pub fn cast_of(
  tracker tracker: Tracker,
  cast_id cast_id: Int,
) -> Result(Cast, Nil) {
  dict.get(tracker.casts, cast_id)
}
