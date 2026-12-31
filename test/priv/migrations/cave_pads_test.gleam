//// The pads of the hidden caves as migration 0124 writes them, against the client's rows
//// and the ground. Expected values come from these places.
//// - `PublicEvent`: the world and the zone of each cave's event.
//// - `WorldLocation2`: each cave's exit marker and arrival marker (`pad_support.caves`).
//// - `WorldZone`: the zone above a cave is inside the zone the cave's zone is inside. Those of
////   events 534, 538, 539 and 548 are not: the client's area files give their squares another.
//// - `Creature2.CreationTypeEnum`: 20, a simple collidable, for Creature2 37865.
//// - The pads above are this server's guess, ground above the cave.

import data/world/terrain_support
import genesis_prime/data/content/refusal.{RowId}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id, PublicEventId, WorldZoneId}
import genesis_prime/data/table/public_event
import genesis_prime/data/table/world_zone
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place
import genesis_prime/data/world/terrain
import genesis_prime/root/content/cave_entrance
import genesis_prime/root/content/terrain as content_terrain
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/creature/static_object
import genesis_prime/shared/player/top_zone
import genesis_prime/unit/movement/pad
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/string
import support/client_tables
import support/collect_placement_support
import support/content_support
import support/database_support
import support/fixture_tables
import support/quest_plan_support
import support/route_world_data
import tools/import_world_data
import tools/owned_test
import unit/movement/pad_support
import unitest

/// One pad: its event, whether it is the one in the cave, and its spawn row.
type Pad {
  Pad(
    event: Int,
    inside: Bool,
    creature_id: Int,
    entity_type: Int,
    world_id: Int,
    zone_id: Int,
    x: Float,
    y: Float,
    z: Float,
  )
}

fn number(text: String) -> Float {
  let assert Ok(value) = import_world_data.number(text) as "a number"
  value
}

fn pads(database database: String) -> List(Pad) {
  content_support.psql(
    database:,
    sql: "select e.public_event_id, (s.id = e.cave_spawn_id)::int, s.creature_id, s.entity_type, s.world_id, s.area_id, s.x, s.y, s.z from cave_entrance e join spawn s on s.id in (e.surface_spawn_id, e.cave_spawn_id) order by 1, 2",
  )
  |> string.split("\n")
  |> list.map(fn(line) {
    let assert [event, inside, creature, entity, world, zone, x, y, z] =
      string.split(line, "|")
      as "a row of nine columns"
    Pad(
      event: route_world_data.whole(event),
      inside: inside == "1",
      creature_id: route_world_data.whole(creature),
      entity_type: route_world_data.whole(entity),
      world_id: route_world_data.whole(world),
      zone_id: route_world_data.whole(zone),
      x: number(x),
      y: number(y),
      z: number(z),
    )
  })
}

pub fn the_stored_teleporter_pads_lead_to_each_other_test() -> Nil {
  use <- owned_test.run(30_000)
  let database = database_support.new_database(on: database_support.shared())
  let assert Ok(rows) =
    cave_entrance.teleporter_rows(content_support.connect(database:))
    as "the load's query runs"
  let assert Ok(pads) =
    pad.select_teleporters(rows:, tables: fixture_tables.shared())
    as "the load takes every row"
  let pod = quest_plan_support.place_of(33_429)
  let lab = quest_plan_support.place_of(33_464)
  assert list.map(pads, fn(teleporter) { #(teleporter.pad, teleporter.landing) })
    == [#(pod, lab), #(lab, pod)]
    as "the pod under the Bio-Mech Facility and the arrival place of Phagelab Level 1"
}

pub fn every_cave_has_a_pad_in_and_a_pad_out_test() -> Nil {
  use <- owned_test.run(30_000)
  let tables = fixture_tables.shared()
  let database = database_support.new_database(on: database_support.shared())
  let assert Ok(rows) = cave_entrance.rows(content_support.connect(database:))
    as "the load's query runs"
  let events = list.map(pad_support.caves, fn(cave) { cave.0 })
  assert list.map(rows, fn(row) { row.public_event_id }) == events
    as "a row for each of the 22 caves"
  assert list.map(rows, fn(row) { row.arrival_world_location2_id })
    == list.map(pad_support.caves, fn(cave) { cave.2 })
  let assert Ok(cave_pads) = pad.select(rows:, tables:)
    as "the load takes every row"
  // A player arrives in the event's own zone, which starts the event. The arrival markers of
  // events 265 and 268 are filed under zones 1054 and 989, on the ground above.
  list.each(rows, fn(row) {
    let name = "event " <> int.to_string(row.public_event_id)
    let assert Ok(event) =
      public_event.get(tables:, id: PublicEventId(row.public_event_id))
    let assert Ok(arrival) =
      dict.get(cave_pads.by_spawn, SpawnId(row.surface_spawn_id))
      as name
    assert start_place.world_zone_id(arrival) == event.world_zone_id as name
  })
  // Each of these rows is refused by its event's id, so the load stops.
  let assert [first, ..] = rows
  let refused = [
    #("a pad in another world", pad.Row(..first, surface_world_id: 22)),
    #(
      "no arrival marker",
      pad.Row(..first, arrival_world_location2_id: 999_999),
    ),
    #("no such event", pad.Row(..first, public_event_id: 999_999)),
  ]
  list.each(refused, fn(row) {
    let #(name, row) = row
    let assert Error([refusal]) = pad.select(rows: [row], tables:) as name
    assert refusal.row == RowId(row.public_event_id) as name
  })

  let pads = pads(database:)
  assert list.length(pads) == 44 as "two pads a cave"
  list.each(pad_support.caves, fn(cave) {
    let #(event_id, exit_marker, _) = cave
    let name = "event " <> int.to_string(event_id)
    let assert Ok(event) =
      public_event.get(tables:, id: PublicEventId(event_id))
    let assert [above, below] =
      list.filter(pads, fn(pad) { pad.event == event_id })
      as name
    assert !above.inside && below.inside as name
    assert above.world_id == event.world_id && below.world_id == event.world_id
      as name
    // The inner end at the client's marker.
    let marker = quest_plan_support.place_of(exit_marker)
    assert collect_placement_support.close(below.x, start_place.x(marker))
      && collect_placement_support.close(below.y, start_place.y(marker))
      && collect_placement_support.close(below.z, start_place.z(marker))
      as name
    assert below.zone_id == event.world_zone_id as name
    // The surface zone inside the parent zone.
    let assert Ok(zone) =
      world_zone.get(tables:, id: WorldZoneId(event.world_zone_id))
    let inside_parent =
      list.contains(
        top_zone.chain_or_zone(tables:, world_zone_id: above.zone_id),
        zone.parent_zone_id,
      )
    assert inside_parent == !list.contains([534, 538, 539, 548], event_id)
      as name
  })
}

pub fn a_pad_starts_as_a_simple_collidable_test() -> Nil {
  use <- owned_test.run(30_000)
  let tables = fixture_tables.shared()
  let database = database_support.new_database(on: database_support.shared())
  let assert Ok(row) =
    creature2.get(tables:, id: Creature2Id(pad_support.pad_creature))
  assert row.creation_type_enum == 20
  let pads = pads(database:)
  assert list.length(pads) == 44 as "two pads a cave"
  list.each(pads, fn(pad) {
    assert pad.creature_id == pad_support.pad_creature
    assert static_object.unit_type_of(entity_type: pad.entity_type)
      == Ok(static_object.SimpleCollidable)
  })
  // And the selection starts each as a unit of that type.
  let stored =
    content_support.stored_spawns(database:)
    |> list.filter(fn(row) { row.creature_id == pad_support.pad_creature })
  assert list.length(stored) == 44
  assert list.all(stored, fn(row) { spawn.starts_entity_type(row.entity_type) })
}

pub fn every_surface_pad_stands_on_the_ground_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(terrain_support.real_folder_present())
  let database = database_support.new_database(on: database_support.shared())
  let stored =
    content_support.stored_spawns(database:)
    |> list.filter(fn(row) { row.creature_id == pad_support.pad_creature })
  let assert Ok(grounds) =
    content_terrain.grounds(
      tables: client_tables.with_content_tables(),
      rows: stored,
      read: content_terrain.folder_reader(terrain_support.real_folder()),
    )
    as "every pad's square has its ground file"
  let above = list.filter(pads(database:), fn(pad) { !pad.inside })
  assert list.length(above) == 22
  let off_the_ground =
    list.filter_map(above, fn(pad) {
      let assert Ok(ground) = dict.get(grounds, pad.world_id)
      case terrain.height_at(ground:, x: pad.x, z: pad.z) {
        Ok(height) ->
          case float.absolute_value(pad.y -. height) <. 0.05 {
            True -> Error(Nil)
            False -> Ok(#(pad.event, pad.y, Ok(height)))
          }
        Error(reason) -> Ok(#(pad.event, pad.y, Error(reason)))
      }
    })
  assert off_the_ground == []
}

pub fn no_event_creature_stands_at_an_arrival_place_test() -> Nil {
  use <- owned_test.run(30_000)
  let database = database_support.new_database(on: database_support.shared())
  list.each(pad_support.caves, fn(cave) {
    let #(event_id, _, arrival_marker) = cave
    let arrival = quest_plan_support.place_of(arrival_marker)
    let units =
      content_support.psql(
        database:,
        sql: "select unit_number, x, z from public_event_unit where public_event_id = "
          <> int.to_string(event_id),
      )
      |> string.split("\n")
      |> list.filter(fn(line) { line != "" })
    let close =
      list.filter(units, fn(line) {
        let assert [_, x, z] = string.split(line, "|")
        let dx = number(x) -. start_place.x(arrival)
        let dz = number(z) -. start_place.z(arrival)
        dx *. dx +. dz *. dz <=. 144.0
      })
    assert #(event_id, close) == #(event_id, [])
  })
}
