//// The pads of the hidden caves as migration 0124 writes them, against the client's rows
//// and the ground, and the stored teleporter pads against the client's rows. Expected values
//// come from these places.
//// - `WorldZone.worldLocation2IdExit`: the marker a room is entered at.
//// - `QuestDirection` entries of quest 8354: the pad to take in each room of the Core.
//// - The Nursery's pairs and the Conduit's marker 34947: bezgelor's records.
//// - The ways out of Drusera's story worlds (`drusera_portals_test`).
//// - The ways back of the Core's (The Core's too) and the Phagelabs' pads, the way out of
////   Exo-Lab 71 and the Nursery hall's rows: this server's guesses.
//// - `QuestDirection` 600, of quest 8804: the door of Exo-Lab 71.
//// - `PublicEvent`: the world and the zone of each cave's event.
//// - `WorldLocation2`: each cave's exit marker and arrival marker (`pad_support.caves`).
//// - `WorldZone`: the zone above a cave is inside the zone the cave's zone is inside. Those of
////   events 534, 538, 539 and 548 are not: the client's area files give their squares another.
//// - `Creature2.CreationTypeEnum`: 20, a simple collidable, for Creature2 37865.
//// - The pads above are this server's guess, ground above the cave.

import data/world/terrain_support
import genesis_prime/data/content/refusal.{RowId}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  Creature2Id, PublicEventId, Quest2Id, QuestObjectiveId, RaceId, WorldZoneId,
}
import genesis_prime/data/table/public_event
import genesis_prime/data/table/quest2
import genesis_prime/data/table/quest_objective
import genesis_prime/data/table/world_location2
import genesis_prime/data/table/world_zone
import genesis_prime/data/world/cave_pads.{Pads}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place
import genesis_prime/data/world/terrain
import genesis_prime/root/content/cave_entrance
import genesis_prime/root/content/terrain as content_terrain
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/creature/static_object
import genesis_prime/shared/player/top_zone
import genesis_prime/shared/quest/place_count
import genesis_prime/unit/movement/pad
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/order
import gleam/string
import support/client_tables
import support/collect_placement_support
import support/content_support
import support/database_support
import support/fixture_tables
import support/portal_support
import support/quest_plan_support
import support/route_world_data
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
      x: content_support.number(x),
      y: content_support.number(y),
      z: content_support.number(z),
    )
  })
}

/// The teleporter pads that lead to each other, as WorldLocation2 markers: each pair is
/// stored both ways.
const teleporter_pairs = [
  // The pod under the Bio-Mech Facility, the Divergence and the floors of the Core.
  #(33_429, 33_438),
  #(33_437, 33_307),
  #(33_308, 33_446),
  #(33_447, 33_358),
  #(33_366, 33_431),
  #(33_432, 33_435),
  // The Inner Core Chamber and The Core, in World 1982.
  #(33_436, 33_753),
  // Phagelab Levels 1 to 3.
  #(33_463, 33_464),
  #(33_439, 33_440),
  #(33_441, 33_442),
  // The Nursery, from its hall to the Genesis Chamber.
  #(41_219, 41_222),
  #(41_223, 41_226),
  #(41_227, 41_229),
  #(41_244, 41_266),
  #(41_245, 41_251),
  #(41_246, 41_252),
  #(41_247, 41_253),
  #(41_248, 41_256),
  #(41_249, 41_255),
  #(41_250, 41_254),
  // The two Exo-Lab rooms and the Conduit.
  #(41_295, 41_302),
  #(42_417, 42_418),
  #(34_949, 34_947),
  #(40_998, 40_996),
  // The door of Exo-Lab 71 on Everstar Grove's hillside and the lab's exit marker.
  #(21_761, 21_763),
  // The pads of the quests of levels 8 to 17 and of the three sim cores.
  #(18_545, 20_522),
  #(18_762, 20_521),
  #(19_426, 20_523),
  #(24_937, 24_938),
  #(24_935, 24_936),
  #(25_080, 25_081),
  #(25_082, 25_083),
  #(25_084, 25_464),
  #(25_763, 25_764),
  #(41_154, 38_357),
  #(16_051, 16_000),
  #(25_326, 26_540),
  #(25_383, 26_552),
  #(25_453, 26_555),
  #(38_355, 38_356),
  #(41_717, 41_718),
  // The pad of the Strange Glade and the exit marker of the Luminai complex.
  #(32_354, 32_360),
]

/// The Nursery hall's two rows, each stored one way: the Crumbling Floor (40798) leads into
/// the hall, and the hall's arrival place (41220) leads out to the surface (41221). A way
/// back onto the floor would carry the player in again.
const hall_rows = [#(40_798, 41_220), #(41_220, 41_221)]

/// The stored teleporter rows as `#(from, to)`, in the order of the pad's marker and then
/// of the marker it leads to.
fn teleporter_rows() -> List(#(Int, Int)) {
  list.map(pad_support.stored_teleporter_rows(), fn(row) {
    #(row.from_world_location2_id, row.to_world_location2_id)
  })
  |> in_order
}

fn in_order(rows: List(#(Int, Int))) -> List(#(Int, Int)) {
  list.sort(rows, fn(a, b) {
    order.break_tie(int.compare(a.0, b.0), int.compare(a.1, b.1))
  })
}

fn marker(location_id: Int) -> world_location2.WorldLocation2 {
  collect_placement_support.circle_of(
    tables: fixture_tables.shared(),
    circle_id: location_id,
  )
}

/// Where the stored row of the pad at `from` leads.
fn landing_of(rows: List(#(Int, Int)), from from: Int) -> Int {
  let assert Ok(to) = list.key_find(rows, from)
    as { "a stored pad at WorldLocation2 " <> int.to_string(from) }
  to
}

/// The teleporter pod at the landing of Exo-Lab XC42 (29589) carries back to the floor in
/// Flamedancer Enclave (32715), and nothing carries a player onto it.
const one_way_rows = [#(29_589, 32_715)]

/// The way back from each story world of Drusera's quests: from its landing to the capital
/// marker the portals stand on, Thayd's (40023) and Illium's (40027), one way.
const story_rows = [
  #(38_712, 40_023),
  #(38_712, 40_027),
  #(38_927, 40_023),
  #(38_927, 40_027),
  #(39_878, 40_023),
  #(39_878, 40_027),
  #(42_563, 40_023),
  #(42_563, 40_027),
  #(48_762, 40_023),
  #(48_762, 40_027),
]

/// Every pair, both ways, the hall's two rows and the rows that lead one way.
fn every_teleporter_row() -> List(#(Int, Int)) {
  list.flat_map(teleporter_pairs, fn(pair) { [pair, #(pair.1, pair.0)] })
  |> list.append(hall_rows)
  |> list.append(one_way_rows)
  |> list.append(story_rows)
  |> in_order
}

pub fn the_stored_teleporter_pads_lead_to_each_other_test() -> Nil {
  use <- owned_test.run(30_000)
  assert teleporter_rows() == every_teleporter_row()
    as "each pair both ways, the Nursery hall's two rows, Exo-Lab XC42's one and the story worlds' ten"
}

// The Core, Exo-Lab XC42 and Drusera's five story worlds are worlds of their own
// (WorldLocation2 33753 is in World 1982, 29589 in World 1833, 38712 in World 2173), so their
// pads are the ones that change the map.
pub fn only_the_pads_of_the_core_exo_lab_xc42_and_the_story_worlds_lead_between_two_worlds_test() -> Nil {
  use <- owned_test.run(30_000)
  let rows = teleporter_rows()
  assert list.length(rows) == list.length(every_teleporter_row())
    as "the setup: every pad is stored"
  assert list.filter(rows, fn(row) {
      marker(row.0).world_id != marker(row.1).world_id
    })
    == in_order(list.append(
      [#(29_589, 32_715), #(33_436, 33_753), #(33_753, 33_436)],
      story_rows,
    ))
}

pub fn a_player_who_lands_in_the_lab_stays_until_a_step_off_test() -> Nil {
  use <- owned_test.run(30_000)
  let tables = fixture_tables.shared()
  let pads = pad_support.stored_teleporters()
  let player = portal_support.player(level: 45)
  let landing = quest_plan_support.place_of(29_589)
  // No race starts in World 1833, so its Holocrypt is the place the player entered at.
  assert start_place.holocrypt(
      tables:,
      faction_id: 167,
      race_id: RaceId(1),
      world_id: 1833,
    )
    == Error(Nil)
  let near = fn(x) { pad_support.off(place: landing, x:, y: 0.0, z: 0.0) }
  // #(what, from, to, what carries the player)
  [
    #("the first move after the landing", landing, near(0.5), None),
    #("a login on the pad", near(0.5), near(1.0), None),
    #("back from the Holocrypt, at the entry place", landing, landing, None),
    #("a step off the pad", landing, near(5.0), None),
    #(
      "and on again",
      near(5.0),
      landing,
      Some(pad.ToAnotherMap(place: quest_plan_support.place_of(32_715))),
    ),
  ]
  |> list.each(fn(row) {
    let #(what, from, to, carried) = row
    assert pad_support.walked(entered: player, pads:, from:, to:) == carried
      as what
  })
}

pub fn a_pad_of_the_core_lands_at_its_rooms_exit_marker_test() -> Nil {
  use <- owned_test.run(30_000)
  let rows = teleporter_rows()
  // #(room, the pad that leads in, its WorldZone)
  let rooms = [
    #("The Divergence", 33_429, 2299),
    #("Phagelab Level 1", 33_463, 2336),
    #("Core Floor 1", 33_437, 2274),
    #("Core Floor 2", 33_308, 2275),
    #("Core Floor 3", 33_447, 2276),
    #("Core Floor 4", 33_366, 2277),
    #("Inner Core Chamber", 33_432, 2278),
    #("The Core", 33_436, 2306),
  ]
  list.each(rooms, fn(room) {
    let #(name, pad, zone_id) = room
    let assert Ok(zone) =
      world_zone.get(tables: fixture_tables.shared(), id: WorldZoneId(zone_id))
      as name
    assert landing_of(rows, from: pad) == zone.world_location2_id_exit as name
  })
}

pub fn the_directions_of_a_quest_name_each_pad_on_the_way_test() -> Nil {
  use <- owned_test.run(30_000)
  let tables = fixture_tables.shared()
  let rows = teleporter_rows()
  // Quest 8354's last objective: its direction names the pad to take in each room.
  let assert Ok(quest) = quest2.get(tables:, id: Quest2Id(8354))
  let assert Ok(objective) =
    quest_objective.get(tables:, id: QuestObjectiveId(quest.objective05))
  let named =
    place_count.places(tables:, objective:)
    |> list.map(fn(place) { place.id })
  // #(the room the player is in, the pad the direction names there, the room it leads to)
  let way = [
    #(2299, 33_437, 2274),
    #(2274, 33_308, 2275),
    #(2275, 33_447, 2276),
    #(2276, 33_366, 2277),
    #(2277, 33_432, 2278),
  ]
  list.each(way, fn(step) {
    let #(room, pad, next) = step
    let name = "the pad at " <> int.to_string(pad)
    assert list.contains(named, pad) as name
    assert marker(pad).world_zone_id == room as name
    assert marker(landing_of(rows, from: pad)).world_zone_id == next as name
  })
  // Quest 8804's second goal, from outside Exo-Lab 71: its direction names the door, which
  // leads into the lab's zone 2569.
  let assert Ok(blooms) =
    quest_objective.get(tables:, id: QuestObjectiveId(15_807))
  assert list.contains(
    list.map(place_count.places(tables:, objective: blooms), fn(place) {
      place.id
    }),
    21_761,
  )
  assert marker(landing_of(rows, from: 21_761)).world_zone_id == 2569
}

pub fn no_landing_is_within_reach_of_another_pad_test() -> Nil {
  use <- owned_test.run(30_000)
  let pads = pad_support.stored_teleporters()
  assert list.length(pads.by_place) == list.length(every_teleporter_row())
    as "the setup: every pad is stored"
  let players =
    list.map([166, 167], fn(faction) {
      portal_support.player_of(faction:, level: 22)
    })
  list.each(pads.by_place, fn(teleporter) {
    // Every pad but the one at the landing, which leads back.
    let others =
      list.filter(pads.by_place, fn(other) { other.pad != teleporter.landing })
    let from =
      pad_support.off(place: teleporter.landing, x: 1000.0, y: 0.0, z: 0.0)
    list.each(players, fn(player) {
      assert pad_support.walked(
          entered: player,
          pads: Pads(..pads, by_place: others),
          from:,
          to: teleporter.landing,
        )
        == None
        as "a player who lands is not carried on at once"
    })
  })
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
        let dx = content_support.number(x) -. start_place.x(arrival)
        let dz = content_support.number(z) -. start_place.z(arrival)
        dx *. dx +. dz *. dz <=. 144.0
      })
    assert #(event_id, close) == #(event_id, [])
  })
}
