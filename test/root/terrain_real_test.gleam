//// The server's ground read from the real ground files (scripts/data/terrain_extract.py's
//// folder) against the retail spawns of the world database, which hold the
//// positions the client lacks. It runs where the client, the world data and the folder
//// are present (tag `world_data`). The sweeps over every spawn run only with `GENESIS_WHOLE_DATA=1` (the nightly).

import data/world/terrain_support
import envoy
import genesis_prime/character/quest/click_objective
import genesis_prime/character/quest/kill_objective
import genesis_prime/character/residence/residence_map
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import genesis_prime/data/table/quest_objective
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/start_place
import genesis_prime/data/world/terrain.{type Ground}
import genesis_prime/map/marker_ring
import genesis_prime/map/objective_spawn
import genesis_prime/map/objective_spawn_report
import genesis_prime/root/content/terrain as content_terrain
import genesis_prime/shared/creature/spawn.{type Row}
import genesis_prime/shared/quest/objective_link
import genesis_prime/shared/quest/quest_row
import gleam/dict.{type Dict}
import gleam/dynamic/decode
import gleam/float
import gleam/int
import gleam/json
import gleam/list
import gleam/result
import gleam/set
import gleam/string
import gleam_community/maths
import shared/creature/spawn_support
import simplifile
import support/client_tables
import support/collect_placement_support
import support/content_support
import support/database_support
import support/game_wire_support
import support/whole_data
import support/world_content_support
import tools/import_world_data
import tools/owned_test
import unitest

/// Every spawn row of the world database, through the real folder, against what the
/// client's own data says:
/// - every stored row has the file of its square (a spawn's square with no file
///   would stop the start);
/// - the 481 retail creatures of World 426's landing area (x 3600 to 4700, z -6000
///   to -5000): 11 stand in a hole cell, and the other 470 stand at the ground's
///   height to within 0.001 at the median and 1.2 at the 90th percentile
///   (area_file.ground_height's measure: 0.00027 and 1.101, the rest on props);
/// - the creatures standing in a chunk with no layer 0 (the client's shared default,
///   0x1402e5c40) are 17, all in World 3460, whose y is about -447 on objects;
/// - a chunk border reads the same from both chunks (0x14037d790: the border
///   vertices are shared), for 100 borders in each of the Western and Eastern files.
pub fn the_real_ground_answers_the_retail_spawns_of_every_served_world_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [
    whole_data.client_tables(),
    whole_data.world_database(),
    whole_data.real_ground(),
  ])
  let assert Ok(world_data) = envoy.get("GENESIS_WORLD_DATA")
    as "the guard saw the variable"
  let database = database_support.new_database(on: database_support.shared())
  let assert Ok(_) =
    import_world_data.import_spawns(
      db: content_support.connect(database:),
      folder: world_data,
    )
    as "the world database imports"
  let stored = content_support.stored_spawns(database:)
  let assert Ok(grounds) =
    content_terrain.grounds(
      tables: client_tables.with_content_tables(),
      rows: stored,
      read: content_terrain.folder_reader(terrain_support.real_folder()),
    )
    as "every spawn row of the world database has its ground file"
  // Every stored row is asked for its ground file above; the creatures counted below leave out
  // the later places, whose stands the import tool's floors judge.
  let later = content_support.later_places(database:)
  let creatures =
    list.filter(stored, fn(row: Row) {
      row.entity_type == 0 && !list.contains(later, row.world_id)
    })
  let ground_of = fn(world_id) {
    let assert Ok(ground) = dict.get(grounds, world_id)
      as "every World row has a ground"
    ground
  }
  landing_area_of_world_426(ground_of(426), creatures)
  assert no_layer_by_world(ground_of:, creatures:)
    == [#(382, 51), #(1232, 20), #(3460, 17)]
    as "the creatures in a chunk with no layer 0 are the 51 of Stormtalon's Lair (World 382, 20 of them the Pell of its optional goal, migration 0169), the 20 of Infestation (World 1232) and 17 in World 3460 (the worlds with none are left out)"
  list.each([22, 51], fn(world_id) {
    chunk_borders_agree(ground_of(world_id), samples: 100)
  })
}

/// What the placement made over the real tables, world database and ground files: every
/// placed row, kill and click, the markers of the objectives, and the ground of each world.
type RealPlacement {
  RealPlacement(
    rows: List(Row),
    stands: List(Row),
    checklist: List(Row),
    markers: List(world_location2.WorldLocation2),
    grounds: Dict(Int, Ground),
    stored: List(Row),
  )
}

/// The (world id, row, column) of the circle centre squares the real folder's `state.json` names as
/// having no area file in the client's index (`circle_squares_with_no_area_file`).
fn circle_squares_with_no_area_file() -> List(#(Int, Int, Int)) {
  let assert Ok(text) =
    simplifile.read(terrain_support.real_folder() <> "/state.json")
    as "the real folder holds the extractor's state.json"
  let square = {
    use world_id <- decode.field(0, decode.int)
    use row <- decode.field(1, decode.int)
    use column <- decode.field(2, decode.int)
    decode.success(#(world_id, row, column))
  }
  let assert Ok(squares) =
    json.parse(
      text,
      decode.at(["circle_squares_with_no_area_file"], decode.list(square)),
    )
    as "state.json names the circle squares with no area file"
  squares
}

/// The content load's placement over the real tables and these grounds, when `stored` are the
/// stored rows.
fn placed_with_grounds(
  tables tables: table_store.Tables,
  stored stored: List(Row),
  grounds grounds: Dict(Int, Ground),
) -> objective_spawn.Placed {
  objective_spawn.place(
    tables:,
    stored:,
    factions: spawn_support.the_boss_is_given_233(tables:),
    kinds: spawn_support.turret_kinds(),
    kills: content_support.objective_ids(table: kill_objective.table),
    clicks: content_support.objective_ids(table: click_objective.table),
    grounds:,
  )
}

fn placed_over_the_real_ground() -> RealPlacement {
  let database = world_content_support.imported_database()
  let stored = content_support.stored_spawns(database:)
  let tables = client_tables.with_content_tables()
  let assert Ok(grounds) =
    content_terrain.grounds(
      tables:,
      rows: stored,
      read: content_terrain.folder_reader(terrain_support.real_folder()),
    )
    as "every spawn row of the world database has its ground file"
  let placed = placed_with_grounds(tables:, stored:, grounds:)
  let markers =
    quest_objective.all(tables)
    |> list.flat_map(fn(objective) { quest_row.marker_ids(objective:) })
    |> list.unique
    |> list.filter_map(fn(marker_id) {
      world_location2.get(tables:, id: id.WorldLocation2Id(marker_id))
    })
  RealPlacement(
    rows: objective_spawn.rows_of(placed),
    stands: placed.stand_rows,
    checklist: placed.checklist_rows,
    markers:,
    grounds:,
    stored:,
  )
}

/// The creatures a kill or click objective's marker places on the marker's ring, over
/// the real ground files. For each marker whose centre stands on the ground (its
/// height within 2 of the ground read at the centre, the band the client lifts a unit
/// by), every placed row on the marker's half-radius ring whose place has a ground read
/// stands within 0.001 of that read when the read is within the ring's radius plus 2
/// of the marker's height (a slope no steeper than 45 degrees from the centre, and the
/// client's lift), and within 0.001 of the marker's own height when it is not; so no
/// ring row stands farther from the marker's height than that band.
/// World 22's markers 29628 and 45150 (ring radii 79.9 and 115, height -798.837) have
/// rings that reach raw 0x1FFF cells, a floor 225 below the marker.
pub fn a_ring_creature_of_a_surface_marker_stands_on_the_real_ground_within_the_ring_band_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [
    whole_data.client_tables(),
    whole_data.world_database(),
    whole_data.real_ground(),
  ])
  let RealPlacement(rows:, markers:, grounds:, ..) =
    placed_over_the_real_ground()
  let on_surface_rings =
    ring_rows_in_worlds(markers:, rows:, grounds:, standing: OnTheGround)
    |> list.filter_map(fn(ring_row) {
      let #(row, marker) = ring_row
      let assert Ok(ground) = dict.get(grounds, marker.world_id)
        as "a marker with ring rows is in a world with a ground"
      terrain.height_at(ground:, x: row.x, z: row.z)
      |> result.map(fn(height) { #(row, marker, height) })
      |> result.replace_error(Nil)
    })
  assert on_surface_rings != []
    as "some placed rows stand on the ring of a surface marker, at a place with a ground read"
  let stands_wrongly =
    list.filter(on_surface_rings, fn(ring_row) {
      let #(row, marker, ground) = ring_row
      let expected = case
        float.absolute_value(ground -. marker.position1)
        <=. marker.radius /. 2.0 +. 2.0
      {
        True -> ground
        False -> marker.position1
      }
      float.absolute_value(row.y -. expected) >=. 0.001
    })
    |> list.map(fn(ring_row) {
      let #(row, marker, ground) = ring_row
      #(marker.id, row.creature_id, row.y, marker.position1, ground)
    })
  assert stands_wrongly == []
    as "a ring row of a surface marker stands on the ground read at its place when that read is within the ring's radius plus 2 of the marker's height, and at the marker's height when it is not"
  // The stored rows of World 22 hold members of the groups of these two markers' objectives,
  // so the markers stand their crowds only where no member is stored: here beside one row of
  // Creature2 4064, which no kill objective counts.
  let tables = client_tables.with_content_tables()
  let bare_row =
    collect_placement_support.stored(
      tables:,
      id: 1,
      creature_id: collect_placement_support.filler,
      world_id: 22,
    )
  let bare = placed_with_grounds(tables:, stored: [bare_row], grounds:)
  let at_pinned_markers =
    ring_rows_in_worlds(
      markers:,
      rows: objective_spawn.rows_of(bare),
      grounds:,
      standing: OnTheGround,
    )
    |> list.filter(fn(ring_row) {
      let #(row, marker) = ring_row
      let assert Ok(ground) = dict.get(grounds, marker.world_id)
        as "a marker with ring rows is in a world with a ground"
      list.contains([29_628, 45_150], marker.id)
      && result.is_ok(terrain.height_at(ground:, x: row.x, z: row.z))
    })
  assert at_pinned_markers != []
    as "World 22's markers 29628 and 45150 hold ring rows at a place with a ground read"
  assert list.all(at_pinned_markers, fn(ring_row) {
    let #(row, marker) = ring_row
    float.absolute_value(row.y -. marker.position1)
    <=. marker.radius /. 2.0 +. 2.0
  })
    as "those rows stand within the ring's radius plus 2 of the marker's height, -798.837, not on the floor of raw 0x1FFF, -1024.094"
}

/// A marker below or above the ground at its centre (an interior, a cave, a prop) is not
/// asked to stand on the ground: every placed row on its ring, over the real ground
/// files, keeps the marker's height whatever ground lies under or over the slot.
pub fn a_ring_creature_of_a_marker_off_the_ground_keeps_the_markers_height_over_the_real_ground_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [
    whole_data.client_tables(),
    whole_data.world_database(),
    whole_data.real_ground(),
  ])
  let RealPlacement(rows:, markers:, grounds:, ..) =
    placed_over_the_real_ground()
  let off_the_ground_rings =
    ring_rows_in_worlds(markers:, rows:, grounds:, standing: OffTheGround)
  assert off_the_ground_rings != []
    as "some placed rows stand on the ring of a marker above or below its centre's ground"
  assert list.filter(off_the_ground_rings, fn(ring_row) {
      let #(row, marker) = ring_row
      float.absolute_value(row.y -. marker.position1) >=. 0.001
    })
    |> list.map(fn(ring_row) {
      let #(row, marker) = ring_row
      #(marker.id, row.creature_id, row.y, marker.position1)
    })
    == []
    as "a ring row of a marker above or below its centre's ground keeps the marker's height"
}

/// The rows of a marker that stand at its centre, with the marker, when the marker stands on
/// the ground (`ring_rows_of`'s `OnTheGround`).
fn centre_rows_of(
  marker marker: world_location2.WorldLocation2,
  rows rows: List(Row),
  grounds grounds: Dict(Int, Ground),
) -> List(Row) {
  let assert Ok(centre) = start_place.of_row(row: marker)
    as "a marker with a placed row has a start place"
  case standing_of(marker:, grounds:) {
    Ok(OnTheGround) ->
      list.filter(rows, fn(row: Row) {
        row.world_id == marker.world_id
        && terrain_support.distance(
          across: row.x -. start_place.x(centre),
          down: row.z -. start_place.z(centre),
        )
        <. 0.001
      })
    Ok(OffTheGround) | Error(Nil) -> []
  }
}

/// A marker whose centre is within 2 m of the ground read (the lift the client gives a unit)
/// stands every unit that stands at its centre on the ground read there; the ring's slots are
/// the band test's. A marker whose centre is more than 2 m off the ground read, or has none, is
/// not asked to. Over the real tables, ground files and world database.
pub fn every_placed_unit_of_a_marker_on_the_ground_stands_on_the_ground_read_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [
    whole_data.client_tables(),
    whole_data.world_database(),
    whole_data.real_ground(),
  ])
  let RealPlacement(rows:, markers:, grounds:, ..) =
    placed_over_the_real_ground()
  let at_centres =
    list.flat_map(markers, fn(marker) {
      centre_rows_of(marker:, rows:, grounds:)
      |> list.map(fn(row) { #(row, marker) })
    })
  assert at_centres != []
    as "some placed rows stand at the centre of a marker on the ground"
  let off_the_ground =
    list.filter_map(at_centres, fn(centre_row) {
      let #(row, marker) = centre_row
      let assert Ok(ground) = dict.get(grounds, marker.world_id)
        as "a marker with a row on the ground has a ground"
      let assert Ok(read) = terrain.height_at(ground:, x: row.x, z: row.z)
        as "a marker on the ground has a read at its centre"
      case float.absolute_value(row.y -. read) >=. 0.001 {
        True -> Ok(#(marker.id, row.creature_id, row.y, read))
        False -> Error(Nil)
      }
    })
  assert off_the_ground == []
    as "a unit at the centre of a marker that stands on the ground stands on the ground read there"
}

/// The ground read at a placed row's place, over the real tables, ground files and world
/// database: the rows with no read there (a hole cell, a chunk with no layer) are the counts the
/// gaps name (`objective_spawn.gaps`): of every placed row, and of the receiver, talk, use and
/// choice stands outside World 3460 by world, and those in a world no stored spawn is in. The
/// extractor takes the squares each quest circle's disc reaches, so a stand in World 51 has its
/// file, and the stands in a world no stored spawn is in that have none are in squares the
/// client's index lists no area file for: each of the 38 stands stands in a (world, square) that
/// the extractor's `state.json` names among the circles' centre squares with no area file (27
/// squares of the 46 it names). The checklist units are counted beside them: all of Worlds 790,
/// 1064 and 1629 stand in squares with no area file.
pub fn the_placed_rows_with_no_ground_read_at_their_place_are_the_counts_the_gaps_name_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("gaps")
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [
    whole_data.client_tables(),
    whole_data.world_database(),
    whole_data.real_ground(),
  ])
  let RealPlacement(rows:, stands:, checklist:, grounds:, stored:, ..) =
    placed_over_the_real_ground()
  let stored_worlds = spawn_support.creature_worlds(rows: stored)
  let has_no_read = fn(row: Row) {
    let assert Ok(ground) = dict.get(grounds, row.world_id)
      as "a placed row's world has a ground"
    result.is_error(terrain.height_at(ground:, x: row.x, z: row.z))
  }
  let receivers = list.filter(stands, fn(row: Row) { row.world_id != 3460 })
  let receivers_without_read_in = fn(world_id) {
    list.count(receivers, fn(row: Row) {
      row.world_id == world_id && has_no_read(row)
    })
  }
  let has_no_file = fn(row: Row) {
    let assert Ok(ground) = dict.get(grounds, row.world_id)
      as "a placed row's world has a ground"
    let assert Ok(square) = terrain.square_of(x: row.x, z: row.z)
      as "a placed row is in a ground square"
    !dict.has_key(ground.areas, square.0 * 128 + square.1)
  }
  let receivers_without_file_in = fn(world_id) {
    list.count(receivers, fn(row: Row) {
      row.world_id == world_id && has_no_file(row)
    })
  }
  // Two of the rows stand in the Ruins of Kel Voreth (World 1336), which holds stored spawns, so
  // the markers there are served: the quest receiver 47082 and 59545, whom objective 18148 has
  // killed.
  // The stands of a world no stored spawn is in: 259 receiver stands and 617 talk, use and
  // choice stands stand outside World 3460; 323 of them are in worlds with no stored spawn.
  let in_no_stored_world =
    list.filter(receivers, fn(row: Row) {
      !set.contains(stored_worlds, row.world_id)
    })
  let squares_without_file =
    list.filter(in_no_stored_world, has_no_file)
    |> list.map(fn(row: Row) {
      #(row.world_id, terrain.square_of(x: row.x, z: row.z))
    })
    |> list.unique
  let no_file_in_the_index = circle_squares_with_no_area_file()
  assert list.length(no_file_in_the_index) == 46
    as "the extractor's state.json names 46 circle centre squares the client's index holds no area file for"
  assert list.all(squares_without_file, fn(place) {
    let #(world_id, square) = place
    let assert Ok(#(row, column)) = square
      as "a placed row is in a ground square"
    list.contains(no_file_in_the_index, #(world_id, row, column))
  })
    as "each stand with no area file in the folder is in a circle square the client's index holds no area file for, so the folder is not missing a file the index has"
  // Of the placed rows, Creature2 29398 and 29400 stand in World 22 at the markers of quest
  // 6440's objectives 9915 and 9916, whose use names no creature and which they link, and the
  // click table's objective 9002 places none (migration 0137); each of the three has a read.
  assert [
      list.length(rows),
      list.count(rows, has_no_read),
      list.length(receivers),
      list.count(receivers, has_no_read),
      receivers_without_read_in(51),
      receivers_without_read_in(1061),
      receivers_without_file_in(51),
      receivers_without_file_in(1061),
      list.length(in_no_stored_world),
      list.count(in_no_stored_world, has_no_file),
      list.count(in_no_stored_world, has_no_read),
      list.length(squares_without_file),
      list.length(checklist),
      list.count(checklist, has_no_read),
      list.count(checklist, has_no_file),
    ]
    == [2351, 270, 876, 106, 2, 4, 0, 0, 323, 38, 98, 27, 724, 123, 93]
    as "placed rows, those with no read at their place, receiver, talk, use and choice stands outside World 3460, those with no read, in World 51 and in World 1061, those whose ground square has no file, in World 51 and in World 1061, those in a world no stored spawn is in, with no file among them, with no read among them, the squares the ones with no file stand in, and the checklist units, those with no read and those with no file"
  assert list.any(objective_spawn_report.gaps(), fn(entry) {
    string.contains(
      entry.missing,
      "270 of the 2,351 placed rows have no read at their place, 123 of them checklist units; of the 876 receiver and step stands outside World 3460, 106 have no read",
    )
  })
    as "a gap states the counts"
}

/// The 1 m two units of one creature keep apart is the server's marked guess: 260 of the 15,671
/// stored retail rows (1.7 percent) have a same-creature sibling within 1 m. No two placed rows
/// of one creature in one world stand closer, the receivers included: a receiver does not stand
/// at a circle that lies within the circle's radius of another it stands at. The tolerance is
/// the 32-bit float a position is.
pub fn no_two_placed_units_of_one_creature_stand_within_a_metre_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [
    whole_data.client_tables(),
    whole_data.world_database(),
    whole_data.real_ground(),
  ])
  let RealPlacement(rows:, ..) = placed_over_the_real_ground()
  let too_close =
    list.group(rows, fn(row: Row) { #(row.world_id, row.creature_id) })
    |> dict.to_list
    |> list.flat_map(fn(group) {
      list.combination_pairs(group.1)
      |> list.filter_map(fn(pair) {
        let #(one, other) = pair
        let apart =
          terrain_support.distance(
            across: one.x -. other.x,
            down: one.z -. other.z,
          )
        case apart <. 1.0 -. 0.001 {
          True -> Ok(#(one.id, other.id, one.creature_id, apart))
          False -> Error(Nil)
        }
      })
    })
  assert too_close == []
    as "no two placed rows of one creature in one world stand within 1 m"
}

/// The ring of a marker widens only for the most units of one creature, not for every
/// creature it stands: Jim approved only that units of one creature stand 1 m apart. The
/// three radius-1 markers of today's tables that stand a crowd, each with its slots, the most
/// units of one creature there and the radius that creature needs (ring radius, then rows
/// on it): 32779 76 slots, 8, 1.307; 38258 40, 8, 1.307; 33429 42, 16, 2.563. The checklist
/// units of the three (32 at 32779, 21 at
/// 38258 and 20 at 33429, 16 of them Creature2 41696) are what hold the most of one creature
/// there, so the whole ring is as wide as they need. The receivers and the talk, use and
/// choice creatures stand one each on the ring and widen nothing (10 at 32779, 3 at 38258
/// and 4 at 33429: measured over the real tables).
pub fn the_ring_of_a_radius_one_marker_widens_for_one_creatures_units_only_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [
    whole_data.client_tables(),
    whole_data.world_database(),
    whole_data.real_ground(),
  ])
  let RealPlacement(rows:, markers:, ..) = placed_over_the_real_ground()
  let cases = [
    #(32_779, 76, 1.0 /. { 2.0 *. maths.sin(maths.pi() /. 8.0) }),
    #(38_258, 40, 1.0 /. { 2.0 *. maths.sin(maths.pi() /. 8.0) }),
    #(33_429, 42, 1.0 /. { 2.0 *. maths.sin(maths.pi() /. 16.0) }),
  ]
  let wrong =
    list.filter_map(cases, fn(row) {
      let #(marker_id, slots, reach) = row
      let assert Ok(marker) =
        list.find(markers, fn(marker) { marker.id == marker_id })
        as "the marker stands a creature"
      let on_the_ring =
        list.count(rows, fn(row: Row) {
          row.world_id == marker.world_id
          && float.absolute_value(
            terrain_support.distance(
              across: row.x -. marker.position0,
              down: row.z -. marker.position2,
            )
            -. reach,
          )
          <. 0.002
        })
      case on_the_ring == slots {
        True -> Error(Nil)
        False -> Ok(#(marker_id, slots, reach, on_the_ring))
      }
    })
  assert wrong == []
    as "each of the three markers stands every slot on the ring its most-held creature needs"
}

/// One objective's ask of a creature at a marker: the quest it belongs to and the units it
/// needs there.
type Ask {
  Ask(quest_id: Int, marker_id: Int, creature_id: Int, units: Int)
}

/// What an objective asks of a creature at a marker, as the client's rows give it: a kill
/// objective of type 2 asks its count, a click objective that a creature's link ties
/// (`objective_link.links`) asks one unit.
fn asks_of_the_client(tables tables: table_store.Tables) -> List(Ask) {
  let objective_at = fn(quest: quest2.Quest2, index) {
    list.drop(quest_row.objective_ids(quest:), index)
    |> list.first
    |> result.try(fn(objective_id) {
      quest_objective.get(tables:, id: id.QuestObjectiveId(objective_id))
    })
  }
  let kills =
    quest2.all(tables)
    |> list.flat_map(fn(quest) {
      quest_row.objective_ids(quest:)
      |> list.filter_map(fn(objective_id) {
        quest_objective.get(tables:, id: id.QuestObjectiveId(objective_id))
      })
      |> list.filter(fn(objective) {
        objective.type_ == 2
        && list.length(quest_row.marker_ids(objective:)) == 1
      })
      |> list.flat_map(fn(objective) {
        quest_row.marker_ids(objective:)
        |> list.map(fn(marker_id) {
          Ask(
            quest_id: quest.id,
            marker_id:,
            creature_id: objective.data,
            units: objective.count,
          )
        })
      })
    })
  let clicks =
    creature2.all(tables)
    |> list.filter(fn(creature) { objective_link.has_link(row: creature) })
    |> list.flat_map(fn(creature) {
      objective_link.links(tables:, creature_id: id.Creature2Id(creature.id))
      |> list.filter_map(fn(link) {
        let #(quest_id, index) = link
        use quest <- result.try(quest2.get(tables:, id: id.Quest2Id(quest_id)))
        use objective <- result.map(objective_at(quest, index))
        #(quest_id, objective)
      })
      |> list.filter(fn(pair) { { pair.1 }.type_ == 5 })
      |> list.flat_map(fn(pair) {
        quest_row.marker_ids(objective: pair.1)
        |> list.map(fn(marker_id) {
          Ask(quest_id: pair.0, marker_id:, creature_id: creature.id, units: 1)
        })
      })
    })
  list.append(kills, clicks)
}

/// A creature that two objectives of one quest ask of one marker, a kill and a click or two
/// kills, stands as many units as the largest of their counts, whatever other quests ask
/// (the units a quest needs are the most one of its objectives needs, and a unit serves every
/// quest at the marker). Over the client's quest rows, the real world database and ground
/// files, for the pairs whose creature has no stored row in the marker's world and whose
/// objectives are not dealt over several markers. The kill-plus-click pair on one marker and
/// creature is quest 6591's Pyrius Octavian (Creature2 51440, marker 40836) alone.
pub fn a_marker_and_creature_are_placed_once_for_each_unit_the_quest_needs_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [
    whole_data.client_tables(),
    whole_data.world_database(),
    whole_data.real_ground(),
  ])
  let RealPlacement(rows:, stored:, ..) = placed_over_the_real_ground()
  let tables = client_tables.with_content_tables()
  let asks = asks_of_the_client(tables:)
  let held =
    list.map(stored, fn(row: Row) { #(row.world_id, row.creature_id) })
    |> set.from_list
  let stored_worlds = spawn_support.creature_worlds(rows: stored)
  let by_place =
    list.group(asks, fn(ask: Ask) { #(ask.marker_id, ask.creature_id) })
  let wrong =
    dict.to_list(by_place)
    |> list.filter_map(fn(place) {
      let #(#(marker_id, creature_id), place_asks) = place
      let two_in_one_quest =
        list.group(place_asks, fn(ask: Ask) { ask.quest_id })
        |> dict.values
        |> list.any(fn(quest_asks) { list.length(quest_asks) >= 2 })
      use marker <- result.try(world_location2.get(
        tables:,
        id: id.WorldLocation2Id(marker_id),
      ))
      let expected =
        list.fold(place_asks, 0, fn(most, ask: Ask) { int.max(most, ask.units) })
      case
        two_in_one_quest
        && set.contains(stored_worlds, marker.world_id)
        && !set.contains(held, #(marker.world_id, creature_id))
      {
        False -> Error(Nil)
        True -> {
          let placed =
            list.count(rows, fn(row: Row) {
              row.world_id == marker.world_id
              && row.creature_id == creature_id
              && terrain_support.distance(
                across: row.x -. marker.position0,
                down: row.z -. marker.position2,
              )
              <=. float.max(marker.radius, 6.0)
            })
          case placed == expected {
            True -> Error(Nil)
            False -> Ok(#(marker_id, creature_id, expected, placed))
          }
        }
      }
    })
  assert wrong == []
    as "each creature two objectives of one quest ask of a marker stands as many units as the larger count"
}

/// The rows of the migrations that the server chose, not the client or a record: today the 27
/// Virtual Defense Daguns of 0008_spawn.sql (Creature2 73465, World 3460), each at a retail
/// beast's offset from marker 51739 applied to marker 52898. Migration 0060 sets each one's
/// height to the ground read at its place, so each stands within 0.001 of the read (the three
/// decimals it writes, and the float32 column). A row of World 1229, the Skyplot, stands on a
/// plot's deck, a model the terrain does not hold (the ground there is 7.5 m under the plot), so
/// its height is held to the plot's own entry. Any other such row stands within the 2 m the
/// client lifts a unit by.
pub fn every_server_choice_spawn_row_stands_within_the_client_lift_of_the_ground_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(envoy.get("GENESIS_WORLD_DATA") != Error(Nil))
  use <- unitest.guard(terrain_support.real_folder_present())
  let database = database_support.new_database(on: database_support.shared())
  let stored = content_support.stored_spawns(database:)
  let assert Ok(grounds) =
    content_terrain.grounds(
      tables: client_tables.with_content_tables(),
      rows: stored,
      read: content_terrain.folder_reader(terrain_support.real_folder()),
    )
    as "every spawn row has its ground file"
  let chosen =
    content_support.psql(
      database:,
      // A platform with a path stands on the path, not on the ground: the lifts of Core
      // Floor 2 stand hundreds of metres under the terrain. The load refuses one off its path.
      sql: "select world_id, x, y, z, creature_id from spawn where source = 'server_choice' and not (entity_type = 11 and exists (select 1 from spawn_route where spawn_id = spawn.id)) order by id",
    )
    |> string.split("\n")
    |> list.filter(fn(line) { line != "" })
    |> list.map(fn(line) {
      let assert [world_id, x, y, z, creature_id] = string.split(line, "|")
        as "a row of five columns"
      let assert Ok(world_id) = int.parse(world_id) as "an integer"
      let assert Ok(creature_id) = int.parse(creature_id) as "an integer"
      let assert [Ok(x), Ok(y), Ok(z)] =
        list.map([x, y, z], import_world_data.number)
        as "three numbers, a whole one without a point"
      #(world_id, x, y, z, creature_id)
    })
  assert list.count(chosen, fn(row) { row.4 == 73_465 && row.0 == 3460 }) == 27
    as "the 27 Virtual Defense Daguns of World 3460 are server-choice rows"
  let #(on_plots, on_ground) =
    list.partition(chosen, fn(row) { row.0 == residence_map.skyplot_world_id })
  assert list.all(on_plots, fn(row) {
    float.absolute_value(row.2 -. game_wire_support.skyplot_entry.1) <=. 2.0
  })
    as "a server-choice row of the Skyplot stands within 2 m of the height a player arrives at"
  let off_the_ground =
    list.filter_map(on_ground, fn(row) {
      let #(world_id, x, y, z, creature_id) = row
      let assert Ok(ground) = dict.get(grounds, world_id)
        as "a server-choice row is in a world with a ground"
      let dagun = creature_id == 73_465 && world_id == 3460
      let bound = case dagun {
        True -> 0.001
        False -> 2.0
      }
      case terrain.height_at(ground:, x:, z:) |> result.replace_error(Nil) {
        Ok(read) ->
          case float.absolute_value(y -. read) >. bound {
            True -> Ok(#(creature_id, x, z, y, read))
            False -> Error(Nil)
          }
        Error(Nil) ->
          case dagun {
            True -> Ok(#(creature_id, x, z, y, 0.0))
            False -> Error(Nil)
          }
      }
    })
  assert off_the_ground == []
    as "a server-choice row stands on the ground read at its place (a Dagun within 0.001, any other within 2 m)"
}

/// Whether a marker's centre stands on the ground: its height is within 2 of the ground
/// read there (the band the client lifts a unit by).
type Standing {
  OnTheGround
  OffTheGround
}

/// How the marker's centre stands against the ground read at it, within the client's 2 m lift
/// or not; no answer for a marker whose centre has no ground read.
fn standing_of(
  marker marker: world_location2.WorldLocation2,
  grounds grounds: Dict(Int, Ground),
) -> Result(Standing, Nil) {
  let assert Ok(centre) = start_place.of_row(row: marker)
    as "a marker with a placed row has a start place"
  use ground <- result.try(
    dict.get(grounds, marker.world_id) |> result.replace_error(Nil),
  )
  use under_centre <- result.try(
    terrain.height_at(
      ground:,
      x: start_place.x(centre),
      z: start_place.z(centre),
    )
    |> result.replace_error(Nil),
  )
  case float.absolute_value(start_place.y(centre) -. under_centre) <=. 2.0 {
    True -> Ok(OnTheGround)
    False -> Ok(OffTheGround)
  }
}

/// The rows on the ring of the marker (`on_a_ring_of`) that no other of the `markers` of its
/// world is nearer, each with the marker, when its centre has a ground read and stands as
/// `standing` says; none for a marker whose centre has no ground read. A row of another
/// marker's ring can lie at a radius this marker's ring has; the nearer marker's row is its.
fn ring_rows_of(
  marker marker: world_location2.WorldLocation2,
  markers markers: List(world_location2.WorldLocation2),
  rows rows: List(Row),
  grounds grounds: Dict(Int, Ground),
  standing standing: Standing,
) -> List(#(Row, world_location2.WorldLocation2)) {
  let assert Ok(centre) = start_place.of_row(row: marker)
    as "a marker with a placed row has a start place"
  let centre_x = start_place.x(centre)
  let centre_z = start_place.z(centre)
  case standing_of(marker:, grounds:) {
    Ok(found) if found == standing -> {
      let rings = rings_of(marker:)
      list.filter_map(rows, fn(row: Row) {
        let across =
          terrain_support.distance(
            across: row.x -. centre_x,
            down: row.z -. centre_z,
          )
        // The search of every marker comes last: few rows are on a ring, and the world has
        // thousands of rows and markers.
        case
          row.world_id == marker.world_id
          && on_a_ring_of(rings:, across:)
          && !list.any(markers, fn(other) {
            other.world_id == marker.world_id
            && terrain_support.distance(
              across: row.x -. other.position0,
              down: row.z -. other.position2,
            )
            <. across -. 0.001
          })
        {
          True -> Ok(#(row, marker))
          False -> Error(Nil)
        }
      })
    }
    Ok(_) | Error(Nil) -> []
  }
}

/// `ring_rows_of` for every marker, each asked only of the rows and markers of its own world.
fn ring_rows_in_worlds(
  markers markers: List(world_location2.WorldLocation2),
  rows rows: List(Row),
  grounds grounds: Dict(Int, Ground),
  standing standing: Standing,
) -> List(#(Row, world_location2.WorldLocation2)) {
  let rows_of_world = list.group(rows, fn(row: Row) { row.world_id })
  let markers_of_world = list.group(markers, fn(marker) { marker.world_id })
  list.flat_map(markers, fn(marker) {
    ring_rows_of(
      marker:,
      markers: result.unwrap(dict.get(markers_of_world, marker.world_id), []),
      rows: result.unwrap(dict.get(rows_of_world, marker.world_id), []),
      grounds:,
      standing:,
    )
  })
}

/// The radii of the marker's rings, one for each number of units of its most-held creature:
/// half the marker's radius, or the wider ones of a radius-1 marker's crowd (`ring_radius`).
fn rings_of(marker marker: world_location2.WorldLocation2) -> List(Float) {
  terrain_support.span(from: 1, to: 40)
  |> list.map(fn(units) {
    marker_ring.ring_radius(marker_radius: marker.radius, units:)
  })
  |> list.unique
}

/// Whether a row `across` from the marker's centre is on one of the marker's `rings`.
fn on_a_ring_of(rings rings: List(Float), across across: Float) -> Bool {
  list.any(rings, fn(ring) { float.absolute_value(across -. ring) <. 0.001 })
}

fn landing_area_of_world_426(ground: Ground, creatures: List(Row)) -> Nil {
  let landing =
    list.filter(creatures, fn(row: Row) {
      row.world_id == 426
      && row.x >=. 3600.0
      && row.x <=. 4700.0
      && row.z >=. -6000.0
      && row.z <=. -5000.0
    })
  assert list.length(landing) == 481
    as "World 426's retail creatures in the landing area"
  let answers =
    list.map(landing, fn(row) {
      #(row, terrain.height_at(ground:, x: row.x, z: row.z))
    })
  assert list.count(answers, fn(answer) { answer.1 == Error(terrain.Hole) })
    == 11
    as "11 creatures stand in hole cells"
  let misses =
    list.filter_map(answers, fn(answer) {
      answer.1
      |> result.map(fn(found) { float.absolute_value(answer.0.y -. found) })
      |> result.replace_error(Nil)
    })
    |> list.sort(float.compare)
  assert list.length(misses) == 470 as "the other creatures have ground"
  assert nth(misses, 235) <. 0.001
    as "the median miss is under 0.001 (measured 0.00027)"
  assert nth(misses, 423) <. 1.2
    as "the 90th percentile miss is under 1.2 (measured 1.101: creatures on props)"
}

fn nth(sorted: List(Float), at: Int) -> Float {
  let assert [found, ..] = list.drop(sorted, at) as "the list is long enough"
  found
}

/// For each world that has any, how many creatures stand where the ground has no
/// layer, in world order.
fn no_layer_by_world(
  ground_of ground_of: fn(Int) -> Ground,
  creatures creatures: List(Row),
) -> List(#(Int, Int)) {
  creatures
  |> list.map(fn(row) { row.world_id })
  |> list.unique
  |> list.sort(int.compare)
  |> list.filter_map(fn(world_id) {
    let ground = ground_of(world_id)
    let count =
      list.count(creatures, fn(row: Row) {
        row.world_id == world_id
        && terrain.height_at(ground:, x: row.x, z: row.z)
        == Error(terrain.NoLayer)
      })
    case count {
      0 -> Error(Nil)
      _ -> Ok(#(world_id, count))
    }
  })
}

/// Samples borders between two chunks of one area, spread over the ground's areas,
/// and checks the height on the border against the height 1e-9 below it. A sample in
/// a hole or a chunk the file lacks is passed over; most are not.
fn chunk_borders_agree(ground: Ground, samples samples: Int) -> Nil {
  let areas = list.sort(dict.keys(ground.areas), int.compare)
  let compared =
    list.index_map(areas, fn(key, at) { #(key, at) })
    |> list.take(samples)
    |> list.count(fn(held) {
      let #(key, at) = held
      let across =
        int.to_float({ key % 128 - 64 } * 512 + { at * 7 % 15 + 1 } * 32)
      let down = int.to_float({ key / 128 - 64 } * 512 + 1 + at * 37 % 500)
      let on = terrain.height_at(ground:, x: across, z: down)
      let under = terrain.height_at(ground:, x: across -. 1.0e-9, z: down)
      let agreement =
        result.try(on, fn(on) {
          result.map(under, float.loosely_equals(
            on,
            with: _,
            tolerating: 1.0e-6,
          ))
        })
      assert agreement != Ok(False)
        as "the two chunks agree on their shared border"
      agreement == Ok(True)
    })
  assert compared >= samples / 2
    as "most sampled borders have ground on both sides"
}
