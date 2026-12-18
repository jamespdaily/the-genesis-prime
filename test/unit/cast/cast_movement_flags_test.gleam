//// The caster's subject for a gate on the unit's jump or move flag (prerequisite types 86 and 87).
//// Expected values come from these places.
//// - `unit.state_flags.source`: the player's word is the last kind 24 word of its client; type 86
////   reads bit 0x40 and type 87 bit 0x2 of it, cmp 1 passes when set and cmp 2 when clear.
//// - `genesis_prime/unit/spell/casting.caster_of`: the caster takes its word from the player's
////   movement, which keeps the whole word.

import character/world_entry_support
import genesis_prime/shared/quest/prerequisite
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/cast/tick as cast_tick
import genesis_prime/unit/movement/movement
import genesis_prime/unit/spell/casting
import genesis_prime/unit/state as unit_state
import gleam/option.{Some}
import shared/quest/prerequisite_support
import support/character_tables
import tools/owned_test

/// The caster of a character that has entered, whose client last sent this state flags word.
fn caster_with_word(flags flags: Int) -> cast_state.Caster {
  let character =
    world_entry_support.character(class: 2, faction: 166, level: 1)
  let #(_, entered) =
    world_entry_support.entry_holding(
      tables: character_tables.shared(),
      character:,
      items: world_entry_support.novice_items(character:),
    )
  let assert Ok(moved) =
    movement.moved(
      state: entered.movement,
      moves: movement.Moves(client_clock: 0x1234, commands: [
        movement.StateFlags(flags:),
      ]),
    )
    as "the word is within the client's 18 bits"
  casting.caster_of(
    tables: character_tables.shared(),
    entered: unit_state.State(..entered, movement: moved),
  )
}

fn verdict(
  subject subject: prerequisite.Subject,
  type_id type_id: Int,
  comparison comparison: Int,
) -> prerequisite.Verdict {
  prerequisite.check(
    prerequisite: prerequisite_support.single(id: 1, condition: #(
      type_id,
      comparison,
      0,
      0,
    )),
    subject:,
  )
}

pub fn the_caster_subject_carries_the_players_last_word_test() -> Nil {
  use <- owned_test.run(5000)
  let moving_and_jumping =
    cast_tick.subject_of(cast: cast_state.new(), caster: caster_with_word(0x42))
  assert moving_and_jumping.state_flags == Some(0x42)
    as "the subject holds the word the player's client sent last"
  assert verdict(subject: moving_and_jumping, type_id: 86, comparison: 1)
    == prerequisite.Passes
    as "0x42 holds bit 0x40, so a jump gate asking for it set passes"
  assert verdict(subject: moving_and_jumping, type_id: 86, comparison: 2)
    == prerequisite.Fails
    as "and one asking for it clear fails"
  assert verdict(subject: moving_and_jumping, type_id: 87, comparison: 1)
    == prerequisite.Passes
    as "0x42 holds bit 0x2, so a move gate asking for it set passes"
  let still =
    cast_tick.subject_of(cast: cast_state.new(), caster: caster_with_word(0))
  assert still.state_flags == Some(0)
    as "a player whose word is 0 is held, not unread"
  assert verdict(subject: still, type_id: 86, comparison: 2)
    == prerequisite.Passes
    as "no jump bit: a gate asking for it clear passes"
  assert verdict(subject: still, type_id: 87, comparison: 2)
    == prerequisite.Passes
    as "no move bit: a gate asking for it clear passes"
  let walking =
    cast_tick.subject_of(cast: cast_state.new(), caster: caster_with_word(0x2))
  assert verdict(subject: walking, type_id: 86, comparison: 1)
    == prerequisite.Fails
    as "the move bit alone is not the jump bit"
}
