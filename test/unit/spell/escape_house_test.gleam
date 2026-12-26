//// Escape House at the last go of its cast (`genesis_prime/unit/spell/casting`): the unit is
//// placed at the arrival place of the plot it is on and stays in its map, and its character is
//// asked nothing. Expected values come from these places.
//// - Spell4 41323 "Housing Escape - Teleport to safe area in front of house" and Spell4Base
////   25520 "Return to Teleporter": the button moves within the plot. They name no place, so
////   the place is a marked guess: HousingPropertyInfo 35's, WorldLocation2 17419 in World 1229.
//// - `0x14077faa0`: the client sends the cast in any world while the item is held.
//// - `opcode.0x83c`, `opcode.0x639`, `opcode.0x638`, `opcode.0x636`: a move within a world.

import bots/bot_frames
import bots/game_client
import character/world_entry_support
import genesis_prime/data/message/relayed_movement.{Position}
import genesis_prime/data/message/unit_movement
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/movement/movement
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/spell/casting
import genesis_prime/unit/state as unit_state
import gleam/list
import root/unit_take_support
import support/game_wire_support
import support/house_door_support
import support/place_support
import tools/owned_test
import unit/life/player_life_support

/// WorldLocation2 20537, where the exit pad stands: on the plot and not its arrival place.
fn at_the_pad() -> Place {
  place_support.at(
    world_id: 1229,
    world_zone_id: 1136,
    x: 1567.4266357421875,
    y: -707.1685180664062,
    z: 1323.069091796875,
  )
}

fn standing(map map: MapId, place place: Place) -> unit_state.State {
  let unit = unit_take_support.entered()
  unit_state.State(
    ..unit,
    map:,
    movement: movement.placed(state: unit.movement, place:),
  )
}

/// The unit and what it does as the last go of the button's cast raises its completion.
fn escaped(unit unit: unit_state.State) -> #(unit_state.State, List(Out)) {
  casting.cast_effects(
    entered: unit,
    unit_settings: unit_take_support.the_unit_settings(),
    now: world_entry_support.now(),
    effects: [cast_state.Completed(from: cast_state.Escape)],
  )
}

fn asks_the_character(outs outs: List(Out)) -> Bool {
  list.any(outs, fn(each) {
    case each {
      out.ToCharacter(..) -> True
      _ -> False
    }
  })
}

pub fn escape_house_puts_the_player_at_the_arrival_spot_of_the_plot_it_is_on_test() -> Nil {
  use <- owned_test.run(60_000)
  let arrival = world_entry_support.skyplot_place()
  // The unit holds no residence, so an owner's press and a visitor's differ by the map alone.
  let rows = [#("an owner on its plot", 7), #("a visitor on another's", 99)]
  list.each(rows, fn(row) {
    let #(name, instance) = row
    let map = MapId(world_id: 1229, instance:)
    let unit = standing(map:, place: at_the_pad())
    let #(after, outs) = escaped(unit:)
    assert after.map == map as name
    assert movement.place(state: after.movement) == arrival as name
    let frames = out.frames(outs:)
    assert list.map(frames, fn(frame) { frame.message_id })
      == [0x083C, 0x0639, 0x0638, 0x0636]
      as name
    let assert [placed] =
      bot_frames.decoded(frames, unit_movement.message_id, unit_movement.decode)
      as name
    let assert [Position(position), ..] = placed.commands as name
    assert game_wire_support.is_near(
      left: game_client.standing(position),
      right: game_wire_support.skyplot_entry,
    )
      as name
    assert !asks_the_character(outs:) as name
  })
}

pub fn escape_house_outside_a_plot_or_dead_moves_nobody_test() -> Nil {
  use <- owned_test.run(60_000)
  let plot = MapId(world_id: 1229, instance: 7)
  let rows = [
    #(
      "outside World 1229",
      standing(
        map: MapId(world_id: 51, instance: 0),
        place: place_support.left_for_a_plot(),
      ),
    ),
    #(
      "dead on a plot",
      unit_state.State(
        ..standing(map: plot, place: at_the_pad()),
        life: player_life_support.dead(),
      ),
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, unit) = row
    let #(after, outs) = escaped(unit:)
    assert after == unit as name
    assert out.frames(outs:) == [] as name
    let assert [out.Log(..)] = outs as name
  })
}

/// Inside a house: the Inside place of plug 295's house, far below the plot's ground.
fn inside_a_house() -> Place {
  let door = house_door_support.house_295().inside
  start_place.moved(
    place: world_entry_support.skyplot_place(),
    x: door.x,
    y: door.y,
    z: door.z,
  )
}

pub fn escape_house_from_inside_puts_the_living_player_on_the_plot_test() -> Nil {
  use <- owned_test.run(60_000)
  let plot = MapId(world_id: 1229, instance: 7)
  let inside = standing(map: plot, place: inside_a_house())
  let #(after, outs) = escaped(unit: inside)
  assert movement.place(state: after.movement)
    == world_entry_support.skyplot_place()
    as "the living player is on the plot"
  assert after.map == plot && !asks_the_character(outs:)
  let dead = unit_state.State(..inside, life: player_life_support.dead())
  let #(after, outs) = escaped(unit: dead)
  assert after == dead && out.frames(outs:) == [] as "the dead player stays"
}
