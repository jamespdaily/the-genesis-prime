//// The zone the player's movement keeps (`genesis_prime/unit/movement/movement`): the last
//// WorldZone id the client reported, which the saved place holds. Expected
//// values come from these places.
//// - The facts `opcode.0xf2` and `opcode.0x63a`: 0xF2 carries the WorldZone id
////   the player unit stands in, and 0x63A the id it left and the id it entered.
//// - The fact `0x14036d040` (`ProbeWorldAt`) and `0x140388a30`
////   (`ProbeChunkArea`): the id the client reports is the zone the terrain under
////   its unit is in, read from the world's own chunks. The client does not check
////   it against its WorldZone table, so it can be 0 (no zone) or the id of a
////   zone with no WorldZone row, and the server keeps it as the client says it.
////   The bit stream holds 15 bits of it (0 to 32767), and a body the client's own
////   reader would refuse is the refusal.
//// - `opcode.0x637` and `opcode.0x63a`: a player who stands still sends no 0x637, so the map,
////   which counts places by zone, takes a changed zone from the report itself.

import character/world_entry_support
import genesis_prime/data/message/terrain_loaded.{TerrainLoaded}
import genesis_prime/data/message/world_zone_changed.{WorldZoneChanged}
import genesis_prime/data/world/start_place
import genesis_prime/map/message as map_message
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/movement/movement.{
  type State, Reported, ReportedByTerrainReady, ReportedByZoneChanged,
}
import genesis_prime/unit/movement/movement_step
import genesis_prime/unit/out
import genesis_prime/unit/readiness
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/tell as unit_tell
import gleam/int
import gleam/list
import root/unit_take_support
import support/character_support
import support/place_support

import tools/owned_test
import unit/life/player_life_support

/// The state after the client's 0xF2 with this zone.
fn terrain_ready(state state: State, zone zone: Int) -> State {
  let assert Ok(Reported(state:, world_zone_id:, by:)) =
    movement.take(
      state:,
      movement: intent_unit.TerrainReady(loaded: TerrainLoaded(
        world_zone_id: zone,
      )),
    )
    as "a 0xF2 of the client's own shape is accepted"
  assert world_zone_id == zone && by == ReportedByTerrainReady
    as "the report still says the zone the client gave"
  state
}

/// The state after the client's 0x63A from `old` to `new`.
fn zone_changed(state state: State, old old: Int, new new: Int) -> State {
  let assert Ok(Reported(state:, world_zone_id:, by:)) =
    movement.take(
      state:,
      movement: intent_unit.ZoneChanged(change: WorldZoneChanged(
        old_world_zone_id: old,
        new_world_zone_id: new,
      )),
    )
    as "a 0x63A of the client's own shape is accepted"
  assert world_zone_id == new
    && by == ReportedByZoneChanged(old_world_zone_id: old)
    as "the report still says the zone the client gave and the one it left"
  state
}

fn zone_of(state: State) -> Int {
  start_place.world_zone_id(movement.place(state:))
}

pub fn a_reported_zone_becomes_the_players_zone_test() -> Nil {
  use <- owned_test.run(5000)
  let start = character_support.entered()
  assert zone_of(start) == 6009 as "the zone the player entered with"
  let after_terrain = terrain_ready(state: start, zone: 4962)
  assert zone_of(after_terrain) == 4962
    as "opcode.0xf2: the zone the player unit stands in is the zone it is in"
  let after_change = zone_changed(state: after_terrain, old: 4962, new: 1411)
  assert zone_of(after_change) == 1411
    as "opcode.0x63a: the player has entered the zone the message names"
  assert movement.place(state: after_change)
    == place_support.at(
      world_id: 3460,
      world_zone_id: 1411,
      x: 1.0,
      y: 2.0,
      z: 3.0,
    )
    as "only the zone differs: the world, the position and the facing stay"
}

pub fn a_reported_zone_with_no_world_zone_row_is_kept_as_reported_test() -> Nil {
  use <- owned_test.run(5000)
  // 0x14036d040 and 0x140388a30: the client reports the zone of the terrain
  // under its unit and does not check it against its WorldZone table, so zone 0
  // and a zone no WorldZone row names are zones it can report. The server keeps
  // them as reported (the saved zone is the last one the client reported), and
  // what it refuses is a body the client's own reader would refuse.
  list.each([0, 99, 32_767], fn(zone) {
    assert zone_of(terrain_ready(state: character_support.entered(), zone:))
      == zone
      as {
        "zone " <> int.to_string(zone) <> ": 0xF2's zone is kept as reported"
      }
    assert zone_of(zone_changed(
        state: character_support.entered(),
        old: 6009,
        new: zone,
      ))
      == zone
      as {
        "zone "
        <> int.to_string(zone)
        <> ": 0x63A's new zone is kept as reported"
      }
  })
  Nil
}

/// What the map is told when the unit takes the client's 0x63A into the zone `new`.
fn map_told_of_zone(
  entered: unit_state.State,
  new new: Int,
) -> List(map_message.Told) {
  let #(_, outs, _) =
    movement_step.take(
      entered:,
      unit_settings: world_entry_support.unit_settings(),
      now: world_entry_support.now(),
      movement: intent_unit.ZoneChanged(change: WorldZoneChanged(
        old_world_zone_id: 1,
        new_world_zone_id: new,
      )),
    )
  list.filter_map(outs, fn(each) {
    case each {
      out.TellMap(request:) -> unit_tell.told_to_the_map(request:)
      _ -> Error(Nil)
    }
  })
}

pub fn a_zone_change_tells_the_map_the_kept_place_in_its_new_zone_test() -> Nil {
  use <- owned_test.run(20_000)
  let entered = unit_state.State(..unit_take_support.entered(), move_seq: 4)
  let moved =
    map_message.Moved(
      unit: entered.address,
      place: start_place.in_zone(place: entered.entered_at, world_zone_id: 2),
      seq: 4,
    )
  let with = fn(readiness) { unit_state.State(..entered, readiness:) }
  // Each row: the unit that takes the report, and what its map is told. A report of a dead
  // player is its ghost's, and one of a placed or loading unit can come from the old place,
  // as their moves do.
  use #(why, unit, told) <- list.each([
    #("loading terrain", with(readiness.ClientLoading), [moved]),
    #("ready", with(readiness.ClientReady), [moved]),
    #("dead", unit_state.State(..entered, life: player_life_support.dead()), []),
    #(
      "placed by the server",
      with(readiness.Placed(echo_value: 1, before: readiness.ClientReady)),
      [],
    ),
    #("loading after a Holocrypt", with(readiness.InWorldLoading), []),
  ])
  assert #(why, map_told_of_zone(unit, new: 2)) == #(why, told)
}
