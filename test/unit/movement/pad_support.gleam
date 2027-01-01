//// The hidden caves' pads for the tests: each cave's markers, the pads of a test's unit and
//// connection settings.

import genesis_prime/data/message/client_control_granted
import genesis_prime/data/world/cave_pads.{type Pads}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/root/content/cave_entrance
import genesis_prime/unit/movement/movement
import genesis_prime/unit/movement/pad
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/state as unit_state
import gleam/list
import gleam/option.{type Option}
import support/character_tables
import support/content_support
import support/database_support
import support/fixture_tables

/// `Creature2.37865`: the pad.
pub const pad_creature = 37_865

/// Each hidden cave's event with its exit marker and its arrival marker (WorldLocation2).
pub const caves = [
  #(262, 29_370, 44_765),
  #(263, 29_371, 44_766),
  #(264, 29_372, 44_767),
  #(265, 29_373, 44_768),
  #(266, 29_374, 44_769),
  #(267, 29_375, 44_770),
  #(268, 29_376, 44_771),
  #(532, 43_571, 44_772),
  #(534, 43_552, 44_820),
  #(535, 43_553, 44_821),
  #(537, 43_590, 44_780),
  #(538, 43_577, 44_779),
  #(539, 43_575, 44_812),
  #(540, 43_576, 44_813),
  #(542, 43_443, 44_818),
  #(546, 43_510, 44_802),
  #(547, 43_516, 44_775),
  #(548, 43_608, 44_776),
  #(549, 43_611, 44_777),
  #(551, 43_841, 44_814),
  #(553, 43_596, 44_782),
  #(569, 43_437, 44_763),
]

/// The spawn ids of the two pads of `event_262_row`.
pub const surface_spawn = 1

pub const cave_spawn = 2

/// The spot of event 262's pad above its cave, this server's guess.
pub const surface = #(3290.48, -1018.72, -3900.7)

/// The row of event 262's two pads: the one above at `surface`, the one below at the cave's
/// exit marker, WorldLocation2 29370.
pub fn event_262_row() -> pad.Row {
  pad.Row(
    public_event_id: 262,
    arrival_world_location2_id: 44_765,
    surface_spawn_id: surface_spawn,
    surface_world_id: 51,
    surface_zone_id: 694,
    surface_x: surface.0,
    surface_y: surface.1,
    surface_z: surface.2,
    cave_spawn_id: cave_spawn,
    cave_world_id: 51,
  )
}

/// The pads of event 262 over the client's fixture tables.
pub fn pads() -> Pads {
  let assert Ok(pads) =
    pad.select(rows: [event_262_row()], tables: fixture_tables.shared())
    as "event 262's row selects"
  pads
}

/// The pads of no rows: no unit is a pad.
pub fn none() -> Pads {
  let assert Ok(none) =
    pad.select(rows: [], tables: character_tables.content_tables())
    as "no rows select"
  none
}

/// The six rows of the step_on_spell table, as `priv/migrations/0189_step_on_spells.sql`,
/// `0197_ship_pads.sql` and `0211_dust_devils.sql` store them: the dust devil's
/// with the client's reach, the Jumpshrooms' and the ships' jump pad's with bezgelor's.
pub fn step_on_rows() -> List(pad.StepOnRow) {
  [
    pad.StepOnRow(
      creature_id: 36_581,
      spell4_id: 39_913,
      height: 0.0,
      radius: 5.0,
    ),
    pad.StepOnRow(
      creature_id: 37_681,
      spell4_id: 40_649,
      height: 2.6,
      radius: 2.1,
    ),
    pad.StepOnRow(
      creature_id: 37_703,
      spell4_id: 40_649,
      height: 2.9,
      radius: 2.3,
    ),
    pad.StepOnRow(
      creature_id: 38_965,
      spell4_id: 41_115,
      height: 0.0,
      radius: 4.6,
    ),
    pad.StepOnRow(
      creature_id: 51_462,
      spell4_id: 52_236,
      height: 2.9,
      radius: 2.3,
    ),
    pad.StepOnRow(
      creature_id: 70_184,
      spell4_id: 79_488,
      height: 2.9,
      radius: 2.3,
    ),
  ]
}

/// The throws of the six rows over the client's fixture tables, with no pad.
pub fn caps() -> Pads {
  let assert Ok(by_creature) =
    pad.select_step_ons(rows: step_on_rows(), tables: fixture_tables.shared())
    as "the six rows select"
  cave_pads.Pads(..none(), by_creature:)
}

/// The teleporter rows the migrations store, as the load's query reads them.
pub fn stored_teleporter_rows() -> List(pad.TeleporterRow) {
  let database = database_support.new_database(on: database_support.shared())
  let assert Ok(rows) =
    cave_entrance.teleporter_rows(content_support.connect(database:))
    as "the load's query runs"
  rows
}

/// The teleporter pads of the stored rows over the client's fixture tables, with no cave's.
pub fn stored_teleporters() -> Pads {
  let assert Ok(by_place) =
    pad.select_teleporters(
      rows: stored_teleporter_rows(),
      tables: fixture_tables.shared(),
    )
    as "the load takes every row"
  cave_pads.Pads(..none(), by_place:)
}

/// The pad above event 262's cave, as a place.
pub fn surface_place() -> Place {
  let assert Ok(place) =
    start_place.place(
      world_id: 51,
      world_zone_id: 694,
      x: surface.0,
      y: surface.1,
      z: surface.2,
      facing: start_place.unturned,
    )
    as "World 51 is a world"
  place
}

/// `place` moved by the distances given.
pub fn off(place place: Place, x x: Float, y y: Float, z z: Float) -> Place {
  start_place.moved(
    place:,
    x: start_place.x(place) +. x,
    y: start_place.y(place) +. y,
    z: start_place.z(place) +. z,
  )
}

/// The echo values of the placements among `outs` (the 0x636 of each).
pub fn placements(outs: List(Out)) -> List(Int) {
  list.filter_map(out.frames(outs:), fn(frame) {
    case client_control_granted.decode(frame.body) {
      Ok(granted) if frame.message_id == client_control_granted.message_id ->
        Ok(granted.echo_value)
      _ -> Error(Nil)
    }
  })
}

/// What `pad.walked` gives for the player's move between two places of the world.
pub fn walked(
  entered entered: unit_state.State,
  pads pads: Pads,
  from from: Place,
  to to: Place,
) -> Option(pad.Carry) {
  let at = movement.placed(state: entered.movement, place: _)
  pad.walked(entered:, pads:, from: at(from), to: at(to), now_ms: 0)
}
