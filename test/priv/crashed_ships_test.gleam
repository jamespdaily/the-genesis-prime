//// The crews of the two crashed ships of Western Grimvault, the place file `crashed_ships`.
//// Expected values come from these places.
//// - `QuestObjective` 17925 (quest 9405) and 17945 (quest 9406): 17 of `TargetGroup` 8783;
////   17926 (quest 9405): 15 of `TargetGroup` 8789.
//// - The ships: WorldZone 2081 (the Fist of Azrion) and 2309 (the Widowmaker) of World 1061.
////   Their doors: WorldLocation2 32779 and 38258.
//// - The entry deck lies at y -1538 to -1528, as the client's map of World 1061 has it: the
////   hold lies under it and the other decks above.
//// - `test/fixture/crashed_ship_floors.tsv`: the floors the client's files give at the place of
////   each of the crew, lowest first, made with
////   `scripts/data/dungeon_scan.py floors 1061 x,z ...`.
//// - Jabbithole's pages: a Legionnaire is on the pages of the Fist of Azrion, a Trooper on
////   those of the Widowmaker.
//// - The marker rule's units at a door are its kill units (`objective_spawn.Placed.rows`).
//// - The creatures the quests name alone, which stand on a deck no player reaches: Kothacheyah
////   46450, Project: Broon 40897 and Corrupted Ship Waste 50667 (the Fist), Tekli 46817 (the
////   Widowmaker).
//// - The Luring Flares, Creature2 38200 (quest 7681, the Fist) and 40389 (quest 8095, the
////   Widowmaker). Jabbithole's pages luring-flare-291 and luring-flare-292 see each once, at
////   x 1501, z -4261 and x 1996, z -4263.
//// - `QuestObjective` 17952 and 17951 (type 12, use a flare) mark the ships' doors.

import genesis_prime/data/table/id.{QuestObjectiveId, WorldLocation2Id}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/quest_objective
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/target_group
import genesis_prime/shared/creature/spawn.{type Row}
import gleam/float
import gleam/int
import gleam/list
import gleam/string
import simplifile
import support/character_tables
import support/collect_placement_support as collect
import support/content_support
import support/database_support
import support/fixture_tables
import support/route_notice_support
import support/route_world_data
import support/whole_data
import tools/owned_test
import unitest

const fist = 2081

const widowmaker = 2309

/// Creature2.factionId of the crew, the Strain's; the consoles of the file are not of it.
const crew_faction = 978

/// The crew of both ships: the stands of the place file's faction.
fn crew() -> List(Row) {
  let database =
    database_support.new_database_with_places(on: database_support.shared())
  let file =
    content_support.ids(
      database:,
      sql: "select id from content.spawn where place = 'crashed_ships'",
    )
  let crew =
    content_support.stored_spawns(database:)
    |> list.filter(fn(row) {
      let SpawnId(number) = row.id
      row.faction_id == crew_faction && list.contains(file, number)
    })
  assert crew != [] as "the place file stands a crew"
  crew
}

fn aboard(crew: List(Row), ship: Int) -> List(Row) {
  list.filter(crew, fn(row) { row.area_id == ship })
}

pub fn the_entry_deck_of_each_ship_holds_the_units_its_goals_count_test() -> Nil {
  use <- owned_test.run(60_000)
  let crew = crew()
  let tables = fixture_tables.shared()
  assert list.all(crew, fn(row) { row.y >. -1538.0 && row.y <. -1528.0 })
    as "every one of the crew is on the entry deck"
  list.each([17_925, 17_926, 17_945], fn(objective_id) {
    let assert Ok(objective) =
      quest_objective.get(tables:, id: QuestObjectiveId(objective_id))
    let members = target_group.listed_creatures(tables:, group: objective.data)
    list.each([fist, widowmaker], fn(ship) {
      let counted =
        list.count(aboard(crew, ship), fn(row) {
          list.contains(members, row.creature_id)
        })
      assert counted >= objective.count
        as { int.to_string(objective_id) <> " aboard " <> int.to_string(ship) }
    })
  })
}

pub fn no_ten_metres_of_the_entry_deck_hold_more_than_seven_of_the_crew_test() -> Nil {
  use <- owned_test.run(60_000)
  let crew = crew()
  list.each([fist, widowmaker], fn(ship) {
    let stands = aboard(crew, ship)
    // Measured from where each of the crew stands.
    list.each(stands, fn(middle) {
      let near =
        list.count(stands, fn(other) {
          within(ten: 10.0, x: middle.x, z: middle.z, row: other)
        })
      assert near <= 7
        as {
          int.to_string(near)
          <> " within 10 of "
          <> string.inspect(#(ship, middle.x, middle.z))
        }
    })
  })
}

/// Whether the row is within `radius` of the place on x and z.
fn within(ten radius: Float, x x: Float, z z: Float, row row: Row) -> Bool {
  route_notice_support.within(
    place: #(row.x, 0.0, row.z),
    target: #(x, 0.0, z),
    range: radius,
  )
}

/// The floors the client's files give at each place, by x and z.
fn floors() -> List(#(Float, Float, List(Float))) {
  let assert Ok(text) = simplifile.read("test/fixture/crashed_ship_floors.tsv")
    as "the list is committed"
  let assert [_header, ..lines] = string.split(string.trim_end(text), "\n")
  list.map(lines, fn(line) {
    let assert [x, z, heights] = string.split(line, "\t") as line
    #(
      route_world_data.number(x),
      route_world_data.number(z),
      list.map(string.split(heights, " "), route_world_data.number),
    )
  })
}

pub fn each_of_the_crew_stands_on_a_floor_of_the_clients_map_test() -> Nil {
  use <- owned_test.run(60_000)
  let floors = floors()
  let close = fn(one, other) {
    float.loosely_equals(one, with: other, tolerating: 0.01)
  }
  let off =
    list.filter(crew(), fn(row) {
      !list.any(floors, fn(place) {
        close(place.0, row.x)
        && close(place.1, row.z)
        && list.any(place.2, close(_, row.y))
      })
    })
    |> list.map(fn(row) { #(row.creature_id, row.x, row.y, row.z) })
  assert off == []
}

/// The creatures of the kill units the marker rule stands within 10 of a door, one for
/// each unit, in the order of their ids.
fn at_door(tables: store.Tables, placed: List(Row), door: Int) -> List(Int) {
  let assert Ok(marker) =
    world_location2.get(tables:, id: WorldLocation2Id(door))
  list.filter(placed, fn(row) {
    row.world_id == marker.world_id
    && within(ten: 10.0, x: marker.position0, z: marker.position2, row:)
  })
  |> list.map(fn(row) { row.creature_id })
  |> list.sort(int.compare)
}

pub fn the_ship_doors_keep_only_the_targets_named_alone_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [
    whole_data.client_tables(),
    whole_data.world_database(),
  ])
  let world = collect.places_and_world_database()
  let placed = collect.placed_beside(world:, stored: world.stored).rows
  let at = at_door(world.tables, placed, _)
  assert #(at(32_779), at(38_258)) == #([40_897, 46_450, 50_667], [46_817])
}

pub fn a_troopers_kind_stands_in_the_widowmaker_and_a_legionnaires_in_the_fist_test() -> Nil {
  use <- owned_test.run(60_000)
  let crew = crew()
  // #(the kind, its ship): Infested and Mutated Legionnaire and Trooper.
  list.each(
    [
      #(46_465, fist),
      #(46_468, fist),
      #(46_463, widowmaker),
      #(46_467, widowmaker),
    ],
    fn(kind) {
      let #(creature, ship) = kind
      assert list.filter(crew, fn(row) { row.creature_id == creature })
        |> list.map(fn(row) { row.area_id })
        |> list.unique
        == [ship]
    },
  )
}

/// The stored spawns of the two Luring Flares.
fn flares() -> List(Row) {
  let database =
    database_support.new_database_with_places(on: database_support.shared())
  content_support.stored_spawns(database:)
  |> list.filter(fn(row) { list.contains([38_200, 40_389], row.creature_id) })
}

pub fn the_luring_flares_stand_inside_the_ships_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = flares()
  // #(the flare, its ship, the retail sighting's x and z)
  list.each(
    [
      #(38_200, fist, 1501.0, -4261.0),
      #(40_389, widowmaker, 1996.0, -4263.0),
    ],
    fn(flare) {
      let #(creature, ship, x, z) = flare
      let assert [row] =
        list.filter(stored, fn(row) { row.creature_id == creature })
        as "the flare stands once"
      assert row.world_id == 1061 && row.area_id == ship as "in its ship"
      assert row.y >. -1538.0 && row.y <. -1528.0 as "on the entry deck"
      assert within(ten: 1.0, x:, z:, row:) as "where retail saw it"
    },
  )
}

pub fn no_luring_flare_stands_at_a_ships_door_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let placed = collect.placed_over(tables:, stored: flares())
  let flares_at = fn(door) {
    at_door(tables, placed.stand_rows, door)
    |> list.filter(list.contains([38_200, 40_389], _))
  }
  assert #(flares_at(32_779), flares_at(38_258)) == #([], [])
}
