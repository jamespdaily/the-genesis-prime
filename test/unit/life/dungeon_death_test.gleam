//// A death in a dungeon, by the unit's own rule (`genesis_prime/unit/life/life`). Expected
//// values come from these places.
//// - `opcode.0x1b3`: the window's choices are GameLib.RezType flags, 1 Wake Here and 2
////   Holocrypt. `opcode.0x15a`: the choice the player sends back is one of those values.
//// - A dungeon offers the Holocrypt alone, and it goes to the dungeon's start: this
////   project's marked guesses.
//// - `World 1336`: the Ruins of Kel Voreth, a dungeon. `WorldLocation2 40297`: its start.

import character/world_entry_support
import genesis_prime/character/message as character_message
import genesis_prime/data/message/choose_resurrection.{ChooseResurrection}
import genesis_prime/data/message/resurrection_window
import genesis_prime/data/table/id.{WorldLocation2Id}
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/socket/frame.{Frame}
import genesis_prime/platform/step/step.{LogWarning}
import genesis_prime/unit/life/life
import genesis_prime/unit/life/life_effect
import genesis_prime/unit/life/player_life
import genesis_prime/unit/movement/movement
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/state as unit_state
import gleam/list
import root/unit_take_support
import support/fixture_tables
import support/place_support
import tools/owned_test
import unit/life/player_life_support

/// 0x15a's choices.
const wake_here = 1

const holocrypt = 2

/// The dungeon's start, WorldLocation2 40297.
fn dungeon_start() -> Place {
  let assert Ok(row) =
    world_location2.get(
      tables: fixture_tables.shared(),
      id: WorldLocation2Id(40_297),
    )
  let assert Ok(place) = start_place.of_row(row:)
  place
}

/// A place far inside the dungeon.
fn deep_inside() -> Place {
  place_support.at(
    world_id: 1336,
    world_zone_id: 1662,
    x: 400.0,
    y: -870.0,
    z: 300.0,
  )
}

/// A dead player of level 22 whose body lies at `place`, as it is after a relog there.
fn dead_at(place place: Place) -> unit_state.State {
  let unit = unit_take_support.entered_as(class_id: 4, level: 22)
  unit_state.State(
    ..unit,
    entered_at: place,
    movement: movement.entered(place:),
    life: player_life_support.dead(),
  )
}

/// A dead player in World 3460, an open world.
fn dead_outside() -> unit_state.State {
  let unit = unit_take_support.entered_as(class_id: 4, level: 22)
  unit_state.State(..unit, life: player_life_support.dead())
}

fn chose(
  unit unit: unit_state.State,
  choice choice: Int,
) -> #(unit_state.State, List(Out)) {
  life.life_message(
    entered: unit,
    unit_settings: world_entry_support.unit_settings(),
    now: world_entry_support.now(),
    chosen: ChooseResurrection(
      unit_id: unit.unit_id,
      choice:,
      caster_unit_id: 0,
    ),
  )
}

/// The choices of the window the unit writes for its dead player.
fn offered(unit: unit_state.State) -> Int {
  let assert [out.Write(Frame(body:, ..))] =
    life_effect.life_effects(
      entered: unit,
      unit_settings: world_entry_support.unit_settings(),
      now: world_entry_support.now(),
      effects: [
        player_life.ToClient(player_life.OwnResurrectionWindow(dead: True)),
      ],
    )
  let assert Ok(window) = resurrection_window.decode(body)
  window.choices
}

/// The place the unit asks its character to move to.
fn moved_to(outs: List(Out)) -> Place {
  let assert Ok(out.ToCharacter(character_message.MapChange(
    move: character_message.Move(place:, ..),
    ..,
  ))) = list.last(outs)
    as "the move is the last thing the unit does"
  place
}

pub fn a_death_in_a_dungeon_offers_only_the_holocrypt_test() -> Nil {
  use <- owned_test.run(30_000)
  let inside = dead_at(place: deep_inside())
  assert offered(inside) == holocrypt
  assert offered(dead_outside()) == wake_here + holocrypt
    as "an open world offers both"

  let #(after, outs) = chose(unit: inside, choice: wake_here)
  assert after == inside
    as "a Wake Here the window did not offer changes nothing"
  let assert [out.Log(level: LogWarning, ..)] = outs

  let #(after, _) = chose(unit: dead_outside(), choice: wake_here)
  assert player_life.state(after.life) == player_life.Alive
}

pub fn the_holocrypt_of_a_dungeon_goes_to_its_start_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(after, outs) =
    chose(unit: dead_at(place: deep_inside()), choice: holocrypt)
  assert player_life.state(after.life) == player_life.Alive
  assert moved_to(outs) == dungeon_start()
}
