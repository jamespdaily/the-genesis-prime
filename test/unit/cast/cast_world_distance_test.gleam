//// The caster's subject for a gate on the player's distance to a map place (prerequisite
//// type 16). Expected values come from these places.
//// - `Prerequisite.prerequisiteTypeId.16.height`: the client measures from the unit's world
////   position, whose height is the y of the position its client last sent (kind 2 of 0x637).
//// - `genesis_prime/unit/spell/casting.caster_of`: the caster takes its place from the
////   player's movement, which keeps the position as sent.

import character/world_entry_support
import genesis_prime/data/message/float32
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/cast/tick as cast_tick
import genesis_prime/unit/movement/movement
import genesis_prime/unit/spell/casting
import genesis_prime/unit/state as unit_state
import gleam/option.{Some}
import support/character_tables
import tools/owned_test

fn single(value value: Float) -> float32.Bits {
  let assert Ok(bits) = float32.bits(number: float32.to_bits(value:))
    as "the bits of a 32-bit float are 32 bits"
  bits
}

/// The caster of a character that has entered, whose client last sent this position.
fn caster_at(x x: Float, y y: Float, z z: Float) -> cast_state.Caster {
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
        movement.Position(x: single(x), y: single(y), z: single(z)),
      ]),
    )
    as "a position on the world is accepted"
  casting.caster_of(
    tables: character_tables.shared(),
    entered: unit_state.State(..entered, movement: moved),
  )
}

pub fn the_caster_subject_carries_the_places_height_test() -> Nil {
  use <- owned_test.run(5000)
  assert cast_tick.subject_of(
      cast: cast_state.new(),
      caster: caster_at(x: 1929.25, y: -764.5, z: -2533.0),
    ).height
    == Some(-764.5)
    as "the subject holds the y the player's client sent last, the height type 16 measures from"
  assert cast_tick.subject_of(
      cast: cast_state.new(),
      caster: caster_at(x: 1929.25, y: 25.0, z: -2533.0),
    ).height
    == Some(25.0)
    as "and a new y replaces it, with the same x and z"
}
