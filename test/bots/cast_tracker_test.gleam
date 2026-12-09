//// What the sitting bot's cast tracker (`bots/sitting_bot/cast_tracker`) keeps of the casts
//// it is told: each cast of any caster from its 0x07FF to its 0x07FE, with the Creature2
//// id the creature book held for the caster at the start. The two rules that read casts
//// (`fight_checks.took_cast` and `cast_checks.took`) each kept their own copy of this
//// before the tracker, with the same effects and the same book, so the rows are the
//// cases those copies handled; the effects are the ones `effects.read` gives for the
//// 0x07FF, 0x07F4 and 0x07FE.

import bots/sitting_bot/cast_tracker.{type Tracker, Cast}
import bots/sitting_bot/creature_book
import bots/sitting_bot/effects.{type Effect}
import gleam/list
import gleam/option.{None, Some}
import support/sitting_effect_support
import tools/owned_test

const guard_unit_id = 0x2001

const person_unit_id = 0x4001

/// The Ellevar Guard (Creature2 30280) and Commander Durek (Creature2 11066).
const ellevar_guard = 30_280

const durek = 11_066

/// Spell4 2764, a rifle shot: any spell does, as the tracker keeps the id it was told.
const rifle = 2764

/// A book that holds the unit as the creature.
fn holding(
  unit_id unit_id: Int,
  creature_id creature_id: Int,
) -> creature_book.Book {
  let #(book, _added) =
    creature_book.shown(book: creature_book.new(), unit_id:, creature_id:)
  book
}

/// The tracker after the effects are told in order, each read against the book as it is
/// at that step: a step is an effect and the book it finds.
fn told(steps steps: List(#(Effect, creature_book.Book))) -> Tracker {
  list.fold(steps, cast_tracker.new(), fn(tracker, step) {
    cast_tracker.took(tracker:, effect: step.0, creatures: step.1)
  })
}

fn started(caster_unit_id caster_unit_id: Int) -> Effect {
  sitting_effect_support.cast_started(
    cast_id: 1,
    spell4_id: rifle,
    caster_unit_id:,
  )
}

fn finished(caster_unit_id caster_unit_id: Int) -> Effect {
  effects.CastFinished(cast_id: 1, spell4_id: rifle, caster_unit_id:)
}

pub fn a_cast_the_tracker_took_is_found_with_its_caster_and_the_creature_the_book_held_at_its_start_until_its_finish_test() -> Nil {
  use <- owned_test.run(5000)
  let guard_held = holding(unit_id: guard_unit_id, creature_id: ellevar_guard)
  let nobody_held = creature_book.new()
  // A caster the book does not hold: the cast is kept, with no creature id.
  assert cast_tracker.cast_of(
      tracker: told([#(started(person_unit_id), nobody_held)]),
      cast_id: 1,
    )
    == Ok(Cast(
      caster_unit_id: person_unit_id,
      creature_id: None,
      spell4_id: rifle,
    ))
    as "a caster the book does not hold gives no creature id"
  // A held creature's cast is found after the creature left the book, with the id the
  // book held at the start.
  let left = creature_book.gone(book: guard_held, unit_id: guard_unit_id)
  let tracker =
    told([
      #(started(guard_unit_id), guard_held),
      #(
        sitting_effect_support.cast_went(cast_id: 1, spell4_id: rifle, rows: []),
        left,
      ),
    ])
  assert cast_tracker.cast_of(tracker:, cast_id: 1)
    == Ok(Cast(
      caster_unit_id: guard_unit_id,
      creature_id: Some(ellevar_guard),
      spell4_id: rifle,
    ))
    as "a held creature's cast is found after its go and after the creature left the book, with the id held at its start"
  // A finish drops the cast.
  assert cast_tracker.cast_of(
      tracker: told([
        #(started(guard_unit_id), guard_held),
        #(finished(guard_unit_id), guard_held),
      ]),
      cast_id: 1,
    )
    == Error(Nil)
    as "a finish drops the cast"
  // A cast id nobody started finds nothing.
  assert cast_tracker.cast_of(tracker:, cast_id: 9) == Error(Nil)
    as "an unknown cast id finds nothing"
  assert cast_tracker.cast_of(tracker: cast_tracker.new(), cast_id: 1)
    == Error(Nil)
    as "a tracker told nothing finds nothing"
  // The caster's unit id reused by another unit after the start: the cast keeps the id the
  // book held at the start, not the one it holds now.
  let reused = holding(unit_id: guard_unit_id, creature_id: durek)
  let tracker =
    told([
      #(started(guard_unit_id), guard_held),
      #(
        sitting_effect_support.cast_went(cast_id: 1, spell4_id: rifle, rows: []),
        reused,
      ),
    ])
  assert cast_tracker.cast_of(tracker:, cast_id: 1)
    == Ok(Cast(
      caster_unit_id: guard_unit_id,
      creature_id: Some(ellevar_guard),
      spell4_id: rifle,
    ))
    as "a cast whose caster id another unit reused after the start keeps the creature id held at the start"
}
