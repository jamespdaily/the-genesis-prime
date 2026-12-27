//// The pet bar's Go To Location (`cast.go_to`): a 0x96 press of the client's Spell4 41693 at a
//// point (`opcode.0x96`, `Spell4.41693`: cooldown 500 ms, range 45 m, refused while dead or
//// stunned), answered as an instant cast, whose go tells the owner's bots the point. The
//// first bot goes to the point and the second 2.5 m to its side (after bezgelor).

import genesis_prime/data/message/cast_bar_shortcut.{CastBarShortcut}
import genesis_prime/data/message/crowd_control_state.{Stun}
import genesis_prime/data/message/float32
import genesis_prime/data/world/start_place
import genesis_prime/shared/creature/creature_path
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state.{type Caster, type Effect, type State} as cast_state
import genesis_prime/unit/summon/summoned_unit
import gleam/float
import gleam/list
import gleam/option.{Some}
import support/pet_support
import support/spell_tables
import tools/owned_test
import unit/cast/cast_support as support

/// A 0x96 of the Go To button at these coordinates.
fn press(
  cast_id cast_id: Int,
  x x: Float,
  y y: Float,
  z z: Float,
) -> cast_bar_shortcut.CastBarShortcut {
  CastBarShortcut(
    client_cast_id: cast_id,
    slot: 3,
    bar: 1,
    target_unit_id: 0,
    x: float32.to_bits(x),
    y: float32.to_bits(y),
    z: float32.to_bits(z),
  )
}

/// A press of the Go To button `metres` east of the caster, and what is written once its go
/// is answered.
fn pressed(
  state state: State,
  caster caster: Caster,
  metres metres: Float,
  at ms: Int,
  spell spell: Bool,
) -> #(State, List(Effect)) {
  sent(state:, caster:, press: east(caster:, metres:), at: ms, spell:)
}

/// The press of the Go To button at the point `metres` east of the caster.
fn east(
  caster caster: Caster,
  metres metres: Float,
) -> cast_bar_shortcut.CastBarShortcut {
  let place = caster.place
  press(
    cast_id: 5,
    x: start_place.x(place) +. metres,
    y: start_place.y(place),
    z: start_place.z(place),
  )
}

/// What is written once the go of this press of the caster's is answered.
fn sent(
  state state: State,
  caster caster: Caster,
  press press: cast_bar_shortcut.CastBarShortcut,
  at ms: Int,
  spell spell: Bool,
) -> #(State, List(Effect)) {
  let spell = case spell {
    True -> Ok(spell_tables.client_spell(41_693))
    False -> Error(Nil)
  }
  let assert Ok(#(state, effects)) =
    cast.go_to(cast: state, press:, spell:, caster:, now: support.at(ms:))
    as "the press is taken"
  support.answered_as(caster:, state:, effects:, at: ms, struck: [], rolls: [])
}

pub fn go_to_is_answered_as_an_instant_cast_and_moves_each_bot_test() -> Nil {
  use <- owned_test.run(60_000)
  let caster = support.caster()
  let #(_, effects) =
    pressed(
      state: cast_state.new(),
      caster:,
      metres: 10.0,
      at: 10_000,
      spell: True,
    )
  assert support.written_ids(effects:) == [0x7fd, 0x7f4, 0x7fe]
  let assert [spot] =
    list.filter_map(effects, fn(effect) {
      case effect {
        cast_state.Completed(from: cast_state.GoTo(spot:)) -> Ok(spot)
        _ -> Error(Nil)
      }
    })
    as "the go tells the character the point"
  // The message holds 32 bit floats, so the point is near the one pressed.
  assert float.loosely_equals(
    creature_path.distance(from: caster.place, to: spot),
    with: 10.0,
    tolerating: 0.01,
  )
  // Each bot holds its place of the point.
  let point = pet_support.here(9.0, 4.0)
  let alone =
    summoned_unit.go_to(state: pet_support.one_bot(), point:)
    |> pet_support.orders_of(pet_support.first_bot)
  assert alone.spot == Some(point)
  let pair = summoned_unit.go_to(state: pet_support.two_bots(), point:)
  assert pet_support.orders_of(pair, pet_support.first_bot).spot == Some(point)
  let assert Some(beside) =
    pet_support.orders_of(pair, pet_support.second_bot).spot
  assert creature_path.distance(from: point, to: beside) == 2.5
  assert start_place.z(beside) == start_place.z(point)
    as "square to the owner's facing"
}

pub fn go_to_is_refused_with_a_result_whenever_it_cannot_run_test() -> Nil {
  use <- owned_test.run(60_000)
  let caster = support.caster()
  let stunned = cast_state.Caster(..caster, held: [Stun])
  let there = east(caster:, metres: 10.0)
  list.each(
    [
      #("no bot", caster, there, False),
      #("a dead owner", support.dead_caster(), there, True),
      #("too far", caster, east(caster:, metres: 50.0), True),
      #("stunned", stunned, there, True),
      #(
        "a unit named",
        caster,
        CastBarShortcut(..there, target_unit_id: 50),
        True,
      ),
      // The bits of a float32 that is not a number.
      #(
        "a point that is no finite number",
        caster,
        CastBarShortcut(..there, x: 0x7FC0_0000),
        True,
      ),
    ],
    fn(row) {
      let #(name, caster, press, spell) = row
      let #(_, effects) =
        sent(state: cast_state.new(), caster:, press:, at: 10_000, spell:)
      assert support.written_ids(effects:) == [0x7fc] as name
    },
  )
  let #(state, effects) =
    pressed(
      state: cast_state.new(),
      caster:,
      metres: 10.0,
      at: 10_000,
      spell: True,
    )
  assert support.written_ids(effects:) == [0x7fd, 0x7f4, 0x7fe]
    as "the one that runs"
  let #(_, again) =
    pressed(state:, caster:, metres: 10.0, at: 10_100, spell: True)
  assert support.written_ids(effects: again) == [0x7fc] as "cooling down"
}
