//// The crews, the jump pads, the consoles, the Beam Tether Anchors and the Dominion's captain
//// of the two crashed ships of Western Grimvault, the place file `crashed_ships`.
//// Expected values come from these places.
//// - `QuestObjective` 17925 (quest 9405) and 17945 (quest 9406): 17 of `TargetGroup` 8783;
////   17926 (quest 9405): 15 of `TargetGroup` 8789.
//// - The ships: WorldZone 2081 (the Fist of Azrion) and 2309 (the Widowmaker) of World 1061.
////   Their doors: WorldLocation2 32779 and 38258.
//// - The entry deck lies at y -1538 to -1528, the second deck at -1490 to -1486 and the top
////   deck, with the Sick Bay, at -1427 to -1425, as the client's map of World 1061 has them:
////   the hold lies under the entry deck.
//// - The jump pads, Creature2 38965 (CreationTypeEnum 11): their places and their sphere of
////   4.6 m are bezgelor 3211739ae's, 17 a ship without the four on floating pallets.
//// - How high a pad throws is not settled (45 to 90 m). 71 m is a marked guess: the share of
////   the arc a client once showed for a Jumpshroom.
//// - The arrival places of the ships' consoles: WorldLocation2 30459, 32610, 30497, 38044.
//// - The attackers of the Luring Flares' holdouts are the `soldier_event_attacker` rows of
////   events 397 and 445: 673 retail sightings of theirs in the ships lie within 30 m of the
////   flare.
//// - `test/fixture/crashed_ship_floors.tsv`: the floors the client's files give at the place of
////   each of the crew, lowest first, made with
////   `scripts/data/dungeon_scan.py floors 1061 x,z ...`.
//// - Jabbithole's pages: a Legionnaire is on the pages of the Fist of Azrion, a Trooper on
////   those of the Widowmaker.
//// - The marker rule's units at a door are its kill units (`objective_spawn.Placed.rows`).
//// - Of the creatures the quests name alone, Corrupted Ship Waste 50667 (the Fist) has no deck
////   a player reaches: all its retail places are in the hold.
//// - The Luring Flares, Creature2 38200 (quest 7681, the Fist) and 40389 (quest 8095, the
////   Widowmaker). Jabbithole's pages luring-flare-291 and luring-flare-292 see each once, at
////   x 1501, z -4261 and x 1996, z -4263.
//// - `QuestObjective` 17952 and 17951 (type 12, use a flare) mark the ships' doors.
//// - The consoles into the Departments, Creature2 38482 (YYZ, from the Sick Bay, WorldZone
////   2448) and 46796 (5150, WorldZone 2513), and the Fist's terminal 38368.
//// - A Department's goals: `QuestObjective` 13955, 13983 and 17928 (YYZ) and 14635, 14637
////   and 17944 (5150), with their TargetGroup 4910, 6502 and 8792. The units are the world
////   database's, within 150 of the console's landing.
//// - The Beam Tether Anchors, Creature2 39073 (QuestObjectives 15119 and 15840, reward panes
////   8784 and 7332): 24 a ship. Jabbithole's pages beam-tether-anchor-291, -292 and -70 see
////   27 places in the metres of a ship or of its twin. Three of each ship stand on floating
////   pallets at x 1295.5, 1340.5 and 1387.5 (1795.5 to 1887.5) and z -4022.7, where the
////   client's map has no floor.
//// - The Dominion's captain, Creature2 37790 on the top deck (`WorldLocation2 40290`,
////   QuestDirection 716) and, saved, 42418 on the entry deck (`WorldLocation2 34064`,
////   QuestDirection 729).

import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  Creature2Id, QuestObjectiveId, WorldLocation2Id,
}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/quest_objective
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/target_group
import genesis_prime/map/objective_spawn
import genesis_prime/root/content/zone_exit as content_zone_exit
import genesis_prime/shared/creature/spawn.{type Row}
import gleam/float
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import support/character_tables
import support/collect_placement_support as collect
import support/content_support
import support/database_support
import support/fixture_tables
import support/floor_list
import support/route_notice_support
import support/whole_data
import tools/owned_test
import unitest

const fist = 2081

const widowmaker = 2309

/// Creature2.factionId of the crew, the Strain's; the consoles of the file are not of it.
const crew_faction = 978

/// Creature2 38965, the jump pad.
const jump_pad = 38_965

/// How far along x the Widowmaker lies from the Fist.
const apart = 500.0

type Deck {
  Entry
  Second
  Top
}

/// The deck of a height, none for a height of no deck.
fn deck_of(y: Float) -> Result(Deck, Nil) {
  case y {
    _ if y >. -1538.0 && y <. -1528.0 -> Ok(Entry)
    _ if y >. -1490.0 && y <. -1486.0 -> Ok(Second)
    _ if y >. -1427.0 && y <. -1425.0 -> Ok(Top)
    _ -> Error(Nil)
  }
}

fn on_deck(rows: List(Row), deck: Deck) -> List(Row) {
  list.filter(rows, fn(row) { deck_of(row.y) == Ok(deck) })
}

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

/// The stored spawns of the creatures.
fn stored_of(creatures: List(Int)) -> List(Row) {
  let database =
    database_support.new_database_with_places(on: database_support.shared())
  content_support.stored_spawns(database:)
  |> list.filter(fn(row) { list.contains(creatures, row.creature_id) })
}

/// The stands, as #(creature, x, y, z), that are on no floor the client's map gives there.
fn off_the_floors(rows: List(Row)) -> List(#(Int, Float, Float, Float)) {
  let floors = floor_list.read(path: "test/fixture/crashed_ship_floors.tsv")
  list.filter(rows, fn(row) {
    !list.any(floors, fn(place) {
      close(place.0, row.x)
      && close(place.1, row.z)
      && list.any(place.2, close(_, row.y))
    })
  })
  |> list.map(fn(row) { #(row.creature_id, row.x, row.y, row.z) })
}

fn close(one: Float, other: Float) -> Bool {
  float.loosely_equals(one, with: other, tolerating: 0.01)
}

/// Whether each stand of the Fist has a twin in the Widowmaker.
fn twinned(
  fist fist: List(Row),
  widowmaker widowmaker: List(Row),
  height height: Float,
) -> Bool {
  list.all(fist, fn(row) {
    list.any(widowmaker, fn(twin) {
      close(twin.x, row.x +. apart)
      && float.loosely_equals(twin.y, with: row.y, tolerating: height)
      && close(twin.z, row.z)
    })
  })
}

/// Every unit the server places itself.
fn every_placed(placed: objective_spawn.Placed) -> List(Row) {
  list.flatten([
    placed.rows,
    placed.stand_rows,
    placed.click_rows,
    placed.checklist_rows,
  ])
}

fn aboard(crew: List(Row), ship: Int) -> List(Row) {
  list.filter(crew, fn(row) { row.area_id == ship })
}

pub fn the_entry_deck_of_each_ship_holds_the_units_its_goals_count_test() -> Nil {
  use <- owned_test.run(60_000)
  let crew = crew()
  let tables = fixture_tables.shared()
  assert list.all(crew, fn(row) { result.is_ok(deck_of(row.y)) })
    as "every one of the crew is on a deck"
  let crew = on_deck(crew, Entry)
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

pub fn no_ten_metres_of_a_deck_hold_more_than_seven_of_the_crew_test() -> Nil {
  use <- owned_test.run(60_000)
  let crew = crew()
  // The upper decks' crews are in zones of their own, so a ship is told by its x.
  list.each([crew_of_the_fist(crew), crew_of_the_widowmaker(crew)], fn(ship) {
    list.each([Entry, Second, Top], fn(deck) {
      let stands = on_deck(ship, deck)
      assert stands != [] as { "a crew stands on " <> string.inspect(deck) }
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
            <> string.inspect(#(deck, middle.x, middle.z))
          }
      })
    })
  })
}

/// The Fist lies west of x 1690 and the Widowmaker east of it.
fn crew_of_the_fist(rows: List(Row)) -> List(Row) {
  list.filter(rows, fn(row) { row.x <. 1690.0 })
}

fn crew_of_the_widowmaker(rows: List(Row)) -> List(Row) {
  list.filter(rows, fn(row) { row.x >=. 1690.0 })
}

/// Whether the row is within `radius` of the place on x and z.
fn within(ten radius: Float, x x: Float, z z: Float, row row: Row) -> Bool {
  route_notice_support.within(
    place: #(row.x, 0.0, row.z),
    target: #(x, 0.0, z),
    range: radius,
  )
}

pub fn each_of_the_crew_stands_on_a_floor_of_the_clients_map_test() -> Nil {
  use <- owned_test.run(60_000)
  assert off_the_floors(crew()) == []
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
  assert #(at(32_779), at(38_258)) == #([50_667], [])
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
  stored_of([38_200, 40_389])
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

/// The stored spawns of the jump pad.
fn pads() -> List(Row) {
  stored_of([jump_pad])
}

pub fn each_ship_has_the_same_seventeen_pads_test() -> Nil {
  use <- owned_test.run(60_000)
  let pads = pads()
  let fist_pads = crew_of_the_fist(pads)
  let widowmaker_pads = crew_of_the_widowmaker(pads)
  assert #(list.length(fist_pads), list.length(widowmaker_pads)) == #(17, 17)
  assert twinned(fist: fist_pads, widowmaker: widowmaker_pads, height: 0.01)
  let assert Ok(creature) =
    creature2.get(tables: fixture_tables.shared(), id: Creature2Id(jump_pad))
  assert list.all(pads, fn(pad) {
    pad.world_id == 1061 && pad.entity_type == creature.creation_type_enum
  })
  assert creature.creation_type_enum == 11
}

pub fn no_arrival_place_lies_on_a_jump_pad_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let pads = pads()
  assert pads != [] as "the pads stand"
  list.each([30_459, 32_610, 30_497, 38_044], fn(location_id) {
    let assert Ok(arrival) =
      world_location2.get(tables:, id: WorldLocation2Id(location_id))
    assert !list.any(pads, fn(pad) {
      route_notice_support.within(
        place: #(pad.x, pad.y, pad.z),
        target: #(arrival.position0, arrival.position1, arrival.position2),
        range: 4.6,
      )
    })
      as int.to_string(location_id)
  })
}

pub fn each_deck_is_within_a_throw_of_a_pad_below_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let pads = pads()
  let crew = crew()
  // The x and z of the pads of the Fist a way up takes, and the deck it ends on. The first
  // pad of each way but the last stands on the entry deck; the last way starts on the
  // second deck.
  let ways = [
    #([#(1316.0, -4100.5)], Second),
    #([#(1316.0, -4100.5), #(1312.3, -4084.7), #(1312.0, -4097.6)], Top),
    #([#(1503.0, -4113.0), #(1506.0, -4096.5), #(1511.4, -4104.2)], Top),
    #([#(1527.0, -4032.0)], Top),
  ]
  list.each(
    [#(0.0, crew_of_the_fist(crew)), #(apart, crew_of_the_widowmaker(crew))],
    fn(ship) {
      let #(offset, aboard) = ship
      list.each(ways, fn(way) {
        let #(places, deck) = way
        let heights =
          list.map(places, fn(place) {
            let assert [pad] =
              list.filter(pads, fn(pad) {
                within(ten: 0.1, x: place.0 +. offset, z: place.1, row: pad)
              })
              as { "a pad stands at " <> string.inspect(place) }
            pad.y
          })
        // The highest floor of the deck's crew: the farthest climb.
        let assert Ok(floor) =
          on_deck(aboard, deck)
          |> list.map(fn(row) { row.y })
          |> list.max(float.compare)
          as "a crew stands on the deck"
        list.each(list.window_by_2(list.append(heights, [floor])), fn(climb) {
          let rise = climb.1 -. climb.0
          assert rise >. 0.0 && rise <=. 71.0
            as string.inspect(#(offset, places, rise))
        })
      })
    },
  )
}

pub fn no_attacker_of_the_luring_flare_stands_in_the_ships_test() -> Nil {
  use <- owned_test.run(60_000)
  let database =
    database_support.new_database_with_places(on: database_support.shared())
  let attackers =
    content_support.ids(
      database:,
      sql: "select distinct creature_id from content.soldier_event_attacker where event_id in (397, 445)",
    )
  assert attackers != [] as "the holdouts have attackers"
  let aboard =
    content_support.stored_spawns(database:)
    |> list.filter(fn(row) {
      row.world_id == 1061
      && row.x >. 1150.0
      && row.x <. 2100.0
      && row.z >. -4650.0
      && row.z <. -3900.0
    })
  assert on_deck(crew(), Top) != [] as "the crews of the upper decks stand"
  assert list.filter(aboard, fn(row) {
      list.contains(attackers, row.creature_id)
    })
    == []
}

pub fn the_consoles_and_the_terminal_stand_inside_and_not_at_the_door_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [
    whole_data.client_tables(),
    whole_data.world_database(),
  ])
  let world = collect.places_and_world_database()
  let placed = collect.placed_beside(world:, stored: world.stored)
  let by_the_marker_rule = every_placed(placed)
  // #(the unit, its zone)
  list.each([#(38_482, 2448), #(46_796, 2513), #(38_368, fist)], fn(unit) {
    let #(creature, zone) = unit
    let assert [row] =
      list.filter(world.stored, fn(row) { row.creature_id == creature })
      as { "one stored stand of " <> int.to_string(creature) }
    assert row.world_id == 1061 && row.area_id == zone
      as int.to_string(creature)
    assert row.y >. -1427.0 && row.y <. -1423.0 as int.to_string(creature)
    assert !list.any(by_the_marker_rule, fn(row) { row.creature_id == creature })
      as int.to_string(creature)
  })
}

pub fn each_department_holds_the_units_its_goals_count_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [
    whole_data.client_tables(),
    whole_data.world_database(),
  ])
  let world = collect.places_and_world_database()
  let assert Ok(exits) =
    content_zone_exit.rows(content_support.connect(database: world.database))
    as "the query ran"
  // #(the console into the Department, the goals done inside)
  list.each(
    [
      #(38_482, [13_955, 13_983, 17_928]),
      #(46_796, [14_635, 14_637, 17_944]),
    ],
    fn(department) {
      let #(console, goals) = department
      let assert [exit] =
        list.filter(exits, fn(row) { row.creature_id == console })
        as "the console leads somewhere"
      let assert Ok(landing) =
        world_location2.get(
          tables: world.tables,
          id: WorldLocation2Id(exit.world_location2_id),
        )
      let inside =
        list.filter(world.stored, fn(row) {
          row.world_id == landing.world_id
          && route_notice_support.within(
            place: #(row.x, row.y, row.z),
            target: #(landing.position0, landing.position1, landing.position2),
            range: 150.0,
          )
        })
      list.each(goals, fn(objective_id) {
        let assert Ok(objective) =
          quest_objective.get(
            tables: world.tables,
            id: QuestObjectiveId(objective_id),
          )
        // A kill goal names its creature, the others a TargetGroup.
        let members = case objective_id {
          13_983 | 14_637 -> [objective.data]
          _ ->
            target_group.listed_creatures(
              tables: world.tables,
              group: objective.data,
            )
        }
        let counted =
          list.count(inside, fn(row) { list.contains(members, row.creature_id) })
        assert counted >= objective.count
          as {
            int.to_string(objective_id) <> " counts " <> int.to_string(counted)
          }
      })
    },
  )
}

/// Creature2 39073, the Beam Tether Anchor.
const anchor = 39_073

pub fn each_ship_has_the_same_24_anchors_on_a_floor_test() -> Nil {
  use <- owned_test.run(60_000)
  let anchors = stored_of([anchor])
  let fist_anchors = crew_of_the_fist(anchors)
  let widowmaker_anchors = crew_of_the_widowmaker(anchors)
  assert #(list.length(fist_anchors), list.length(widowmaker_anchors))
    == #(24, 24)
  // Each stands on its own ship's floor, and the two ships' floors differ by centimetres.
  assert twinned(
    fist: fist_anchors,
    widowmaker: widowmaker_anchors,
    height: 0.1,
  )
  assert list.all(fist_anchors, fn(row) { row.area_id == fist })
  assert list.all(widowmaker_anchors, fn(row) { row.area_id == widowmaker })
  assert list.all(anchors, fn(row) { row.world_id == 1061 })
  assert off_the_floors(anchors) == []
}

pub fn no_anchor_stands_over_the_pallets_test() -> Nil {
  use <- owned_test.run(60_000)
  let anchors = stored_of([anchor])
  assert anchors != [] as "the anchors stand"
  // The three floating pallets of the Fist and, `apart` east of them, the Widowmaker's.
  let pallets =
    list.flat_map([1295.5, 1340.5, 1387.5], fn(x) { [x, x +. apart] })
  assert list.filter(anchors, fn(row) {
      list.any(pallets, fn(x) { within(ten: 10.0, x:, z: -4022.7, row:) })
    })
    == []
}

pub fn the_captain_stands_on_the_decks_and_not_at_the_door_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let captains = stored_of([37_790, 42_418])
  // #(the captain, the WorldLocation2 that names the place, its deck)
  list.each([#(37_790, 40_290, Top), #(42_418, 34_064, Entry)], fn(captain) {
    let #(creature, location, deck) = captain
    let assert [row] =
      list.filter(captains, fn(row) { row.creature_id == creature })
      as "the captain stands once"
    let assert Ok(named) =
      world_location2.get(tables:, id: WorldLocation2Id(location))
    assert row.world_id == named.world_id && row.area_id == named.world_zone_id
    assert close(row.x, named.position0)
      && close(row.y, named.position1)
      && close(row.z, named.position2)
    assert deck_of(row.y) == Ok(deck)
  })
  assert off_the_floors(captains) == []
  // The server stands neither of them at the door outside, or anywhere else.
  assert every_placed(collect.placed_over(tables:, stored: captains))
    |> list.filter(fn(row) { list.contains([37_790, 42_418], row.creature_id) })
    == []
}
