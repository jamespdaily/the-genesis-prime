//// The ground at start (`genesis_prime/root/content/terrain`): the folder of ground files
//// read as the extractor wrote it (`<asset>/<rr><cc>.heights`, the area's row and
//// column as two lower-case hex digits each, 184,864 bytes a file; scripts/data/terrain_extract.py's
//// header), the load's check that every square a spawn stands in has its file, and
//// the load's refusal that puts no term of a judged row when a file is missing.

import data/world/terrain_support
import genesis_prime/data/content/manifest
import genesis_prime/data/content/refusal.{Refusal, RowId}
import genesis_prime/data/table/id.{WorldId, WorldLocation2Id}
import genesis_prime/data/table/world
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/terrain
import genesis_prime/map/objective_spawn_report
import genesis_prime/root/content/content
import genesis_prime/root/content/terrain as content_terrain
import genesis_prime/shared/creature/spawn.{type Row}
import gleam/bit_array
import gleam/dict
import gleam/int
import gleam/list
import gleam/string
import shared/creature/spawn_support
import simplifile
import support/character_tables
import support/collect_placement_support as collect
import support/content_support
import support/database_support
import support/owned_key
import tools/owned_test
import unitest

/// A spawn of World 3460 (asset NewPlayerExperience) at the place, in the area of
/// row 0x34 and column 0x47 when it is (3600, -6100): 64 + floor(-6100 / 512) = 52
/// and 64 + floor(3600 / 512) = 71 (area_file.cell).
fn spawn_at(x x: Float, z z: Float) -> Row {
  spawn.Row(..spawn_support.beast_row(number: 1), x:, z:)
}

pub fn the_folder_reader_reads_each_heights_file_and_ignores_the_rest_test() -> Nil {
  use <- owned_test.run(60_000)
  let first = terrain_support.uniform_file(raw: 10_000)
  let second = terrain_support.uniform_file(raw: 20_000)
  use folder <- terrain_support.planted_folder([
    #("Eastern/3447.heights", first),
    #("Eastern/3448.heights", second),
    #("Eastern/notes.txt", <<"a stray file">>),
    #("state.json", <<"{}">>),
  ])
  let assert Ok(ground) = content_terrain.folder_reader(folder)("Eastern", [])
    as "a folder of ground files reads"
  assert list.sort(dict.keys(ground.areas), int.compare)
    == [52 * 128 + 71, 52 * 128 + 72]
    as "the files 3447 and 3448 are the areas (0x34, 0x47) and (0x34, 0x48), keys row * 128 + column, and nothing else is read"
  // Area (0x34, 0x47) holds x 3584 to 4096 and z -6144 to -5632 (area_file.cell).
  assert terrain_support.is_height_of(
    terrain.height_at(ground:, x: 3600.0, z: -6100.0),
    raw: 10_000,
  )
    as "the first file's chunks answer in its own area"
  assert terrain_support.is_height_of(
    terrain.height_at(ground:, x: 4100.0, z: -6100.0),
    raw: 20_000,
  )
    as "the second file's chunks answer in the next column's area"
}

/// A folder the load refuses: its files, and the words the refusal of World 3460
/// names.
type Refused {
  Refused(
    name: String,
    files: List(#(String, BitArray)),
    names: String,
    read_fails_as: String,
  )
}

fn read_error_kind(error: content_terrain.ReadError) -> String {
  case error {
    content_terrain.FolderUnreadable(..) -> "an unreadable folder"
    content_terrain.FileUnreadable(..) -> "an unreadable file"
    content_terrain.NotAnAreaName(..) -> "a name that is no area"
    content_terrain.NotAGroundFile(..) -> "a file of the wrong size"
  }
}

pub fn a_folder_the_server_cannot_use_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let flat = terrain_support.flat_file()
  let short = bit_array_without_last_byte(flat)
  let cases = [
    Refused(
      "the asset's folder is missing",
      [#("Western/4040.heights", flat)],
      "NewPlayerExperience",
      "an unreadable folder",
    ),
    Refused(
      "a ground file one byte short is never read as ground",
      [#("NewPlayerExperience/4040.heights", short)],
      "4040.heights",
      "a file of the wrong size",
    ),
    Refused(
      "a file whose column is 0x80 is outside the 128 columns and is not merged with the next row's column 0",
      [
        #("NewPlayerExperience/4040.heights", flat),
        #("NewPlayerExperience/4080.heights", flat),
        #("NewPlayerExperience/4100.heights", flat),
      ],
      "4080.heights",
      "a name that is no area",
    ),
  ]
  list.each(cases, fn(held) {
    use folder <- terrain_support.planted_folder(held.files)
    let refused =
      content_terrain.grounds(
        tables: character_tables.content_tables(),
        rows: [spawn_at(x: 0.0, z: 0.0)],
        read: content_terrain.folder_reader(folder),
      )
    let assert Error([Refusal(table:, row:, rule:)]) = refused as held.name
    assert table == "terrain" && row == RowId(3460) as held.name
    assert string.contains(rule, held.names) as held.name
    let assert Error(error) =
      content_terrain.folder_reader(folder)("NewPlayerExperience", [])
      as held.name
    assert read_error_kind(error) == held.read_fails_as as held.name
  })
}

fn bit_array_without_last_byte(bytes: BitArray) -> BitArray {
  let assert Ok(short) =
    bit_array.slice(bytes, 0, bit_array.byte_size(bytes) - 1)
    as "a file has bytes"
  short
}

pub fn a_spawn_square_needs_its_file_and_a_neighbour_does_not_test() -> Nil {
  use <- owned_test.run(60_000)
  let row = spawn_at(x: 3600.0, z: -6100.0)
  let flat = terrain_support.flat_file()
  let read = fn(files) {
    use folder <- terrain_support.planted_folder(files)
    content_terrain.grounds(
      tables: character_tables.content_tables(),
      rows: [row],
      read: content_terrain.folder_reader(folder),
    )
  }
  let assert Ok(grounds) = read([#("NewPlayerExperience/3447.heights", flat)])
    as "the spawn's own file is enough: a neighbour's is not required"
  let assert Ok(ground) = dict.get(grounds, 3460) as "World 3460 has a ground"
  assert terrain_support.is_height_of(
    terrain.height_at(ground:, x: 3600.0, z: -6100.0),
    raw: terrain_support.flat_raw,
  )
    as "the spawn's own square has ground"
  assert terrain.height_at(ground:, x: 4100.0, z: -6100.0)
    == Error(terrain.NoFile)
    as "the neighbour's square has no file and answers no ground"
  let assert Error([Refusal(table: "terrain", row: RowId(3460), rule:)]) =
    read([#("NewPlayerExperience/3448.heights", flat)])
    as "a spawn whose own file is missing is refused whatever its neighbour holds"
  assert string.contains(rule, "3447.heights")
    as "the refusal names the file of the spawn's square"
}

pub fn the_worlds_with_no_ground_share_one_term_test() -> Nil {
  use <- owned_test.run(10_000)
  let key = owned_key.new_fixture_key()
  let ground =
    terrain.Ground(
      areas: dict.from_list([#(130, terrain.Area(usable: <<1>>, file: <<2>>))]),
    )
  let bare = terrain.empty()
  content_terrain.put(
    key:,
    grounds: dict.from_list([#(51, ground), #(22, bare), #(1, bare)]),
  )
  assert list.map([51, 22, 1], fn(world_id) {
      content_terrain.world(key:, world_id:)
    })
    == [ground, bare, bare]
  assert owned_key.terms_under(key) == 2
    as "one term holds the ground of World 51 and one the worlds with none, because a test erases each term its worlds stored"
}

pub fn a_load_with_a_spawn_square_missing_puts_no_terrain_term_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let assert [square, ..] =
    content_support.stored_spawns(database:)
    |> list.filter(fn(row) { row.world_id == 3460 })
    |> list.filter_map(fn(row) { terrain.square_of(x: row.x, z: row.z) })
    as "a migrated database seeds spawns in World 3460"
  let #(loaded, key) =
    content_support.load_terrain(
      database:,
      terrain: terrain_support.flat_reader_without(dropped: [square]),
    )
  let assert Error(content.Refused(refusals:)) = loaded
    as "a spawn square with no file stops the start"
  assert list.any(refusals, fn(refused) {
    refused.table == "terrain"
    && string.contains(
      refusal.describe(refused),
      terrain_support.file_name(row: square.0, column: square.1),
    )
  })
    as "the refusals include the terrain one, naming the missing file"
  // The load's own checks read the built dungeons through the tables, so their two terms
  // are put before any row is judged; a refused load stops the start, and nothing reads them.
  assert content_support.terms(key) == [#("dungeon", 0), #("dungeon_event", 0)]
    as "a refused load puts no term of a row it judges: only the built dungeons' two, which the judging reads"
}

pub fn the_load_digests_the_ground_files_it_reads_in_sorted_order_and_a_changed_byte_changes_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let row = spawn_at(x: 3600.0, z: -6100.0)
  let flat = terrain_support.flat_file()
  let digest_of = fn(files) {
    use folder <- terrain_support.planted_folder(files)
    let assert Ok(grounds) =
      content_terrain.grounds(
        tables:,
        rows: [row],
        read: content_terrain.folder_reader(folder),
      )
      as "the planted ground reads"
    content_terrain.digest(tables:, grounds:)
  }
  let own = #("NewPlayerExperience/3447.heights", flat)
  let digest = digest_of([own])
  assert manifest.is_sha256(digest)
    as "the digest is a SHA-256 in lower-case hex"
  assert digest_of([own]) == digest as "the same files give the same digest"
  let other_byte = bit_array.append(bit_array_without_last_byte(flat), <<255>>)
  assert digest_of([#("NewPlayerExperience/3447.heights", other_byte)])
    != digest
    as "one byte changed gives another digest"
  assert digest_of([own, #("Unnamed/3447.heights", other_byte)]) == digest
    as "a file of an asset no World row names is not read, so it does not count"
  assert digest_of([own, #("NewPlayerExperience/3448.heights", flat)]) != digest
    as "a file of the named asset that the load reads counts, a neighbour's too"
  // The same two areas inserted in either order: the digest is over the areas in order.
  let first = #(52, 71, flat)
  let second = #(52, 72, other_byte)
  let in_order =
    dict.from_list([#(3460, terrain_support.ground_of([first, second]))])
  let reversed =
    dict.from_list([#(3460, terrain_support.ground_of([second, first]))])
  assert content_terrain.digest(tables:, grounds: in_order)
    == content_terrain.digest(tables:, grounds: reversed)
    as "the order the areas were read or listed in does not change the digest"
  assert content_terrain.digest(tables:, grounds: in_order)
    != content_terrain.digest(
      tables:,
      grounds: dict.from_list([
        #(3460, terrain_support.ground_of([first, #(52, 72, flat)])),
      ]),
    )
    as "a change in any one area changes it"
}

pub fn every_receiver_circle_that_stands_has_its_ground_square_read_or_a_stated_gap_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("gaps")
  let tables = character_tables.content_tables()
  // The circles Quest2's WorldLocation2IdReceiver gives the receivers that stand outside World
  // 3460 in the fixture: 13029 and 12817 (world 51), 51457 (world 22), 19369 and 38571 (world
  // 1387), 29526 (world 426) and 40355 (world 990); 19614 (world 1387) lies within one circle's
  // radius of 19369, so its receiver stands at 19369 and its own square is not asked for. Each world holds
  // one stored row at (0, 0), whose own square is the only one a stored row needs.
  let circles = [13_029, 12_817, 51_457, 19_369, 38_571, 29_526, 40_355]
  let rows =
    collect.holding_spawns_in(tables:, worlds: [3460, 51, 22, 1387, 426, 990])
  let square_of = fn(circle_id) {
    let assert Ok(circle) =
      world_location2.get(tables:, id: WorldLocation2Id(circle_id))
      as "the fixture holds the circle"
    let assert Ok(square) =
      terrain.square_of(x: circle.position0, z: circle.position2)
      as "the circle is in a ground square"
    #(circle.world_id, square.0 * 128 + square.1)
  }
  let has_square = fn(grounds: dict.Dict(Int, terrain.Ground), circle_id) {
    let #(world_id, key) = square_of(circle_id)
    let assert Ok(ground) = dict.get(grounds, world_id)
      as "the world has a ground"
    dict.has_key(ground.areas, key)
  }
  let assert Ok(grounds) =
    content_terrain.grounds(tables:, rows:, read: terrain_support.flat_reader())
    as "the ground reads"
  list.each(circles, fn(circle_id) {
    assert has_square(grounds, circle_id)
      as { "the square of circle " <> int.to_string(circle_id) <> " is read" }
  })
  // A circle whose ground file does not exist is no refusal: the receiver stands at the
  // circle's own height, and the gaps say so.
  let #(_, dropped) = square_of(13_029)
  let assert Ok(without) =
    content_terrain.grounds(
      tables:,
      rows:,
      read: terrain_support.flat_reader_without(dropped: [
        #(dropped / 128, dropped % 128),
      ]),
    )
    as "a circle's missing ground file does not refuse the load"
  assert !has_square(without, 13_029) as "the circle with no file has no square"
  assert has_square(without, 19_369) as "the other circles keep theirs"
  assert list.any(objective_spawn_report.gaps(), fn(entry) {
    string.contains(entry.missing, "no ground file")
  })
    as "the gaps name the circles with no ground file"
}

pub fn the_ground_read_includes_the_new_circles_squares_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  // The circles of the talk and use objectives 7721 (WorldLocation2 16042, world 51) and 8788
  // (19961, world 1387). Only World 3460 holds a stored row, at (0, 0), so neither world holds
  // a spawn and neither square is needed: both are asked of the reader.
  let rows = collect.holding_spawns_in(tables:, worlds: [3460])
  let square_of = fn(circle_id) {
    let assert Ok(circle) =
      world_location2.get(tables:, id: WorldLocation2Id(circle_id))
      as "the fixture holds the circle"
    let assert Ok(square) =
      terrain.square_of(x: circle.position0, z: circle.position2)
      as "the circle is in a ground square"
    #(circle.world_id, square.0 * 128 + square.1)
  }
  let has_square = fn(grounds: dict.Dict(Int, terrain.Ground), circle_id) {
    let #(world_id, key) = square_of(circle_id)
    let assert Ok(ground) = dict.get(grounds, world_id)
      as "the world has a ground"
    dict.has_key(ground.areas, key)
  }
  let assert Ok(grounds) =
    content_terrain.grounds(tables:, rows:, read: terrain_support.flat_reader())
    as "the ground reads"
  assert has_square(grounds, 16_042)
    as "world 51, which holds no stored spawn, has the square of circle 16042"
  assert has_square(grounds, 19_961)
    as "world 1387, which holds no stored spawn, has the square of circle 19961"
  // A square with no file is no refusal.
  let #(_, dropped) = square_of(19_961)
  let assert Ok(without) =
    content_terrain.grounds(
      tables:,
      rows:,
      read: terrain_support.flat_reader_without(dropped: [
        #(dropped / 128, dropped % 128),
      ]),
    )
    as "a circle's missing ground file does not refuse the load"
  assert !has_square(without, 19_961) as "the circle with no file has no square"
  assert has_square(without, 16_042) as "the other circle keeps its square"
  // An asset that cannot be read is no refusal for a world that holds no spawn: its ground
  // is empty.
  let assert Ok(world_1387) = world.get(tables:, id: WorldId(1387))
    as "the fixture holds World 1387"
  let flat = terrain_support.flat_reader()
  let unreadable = fn(asset, squares) {
    case asset == content_terrain.asset(world: world_1387) {
      True ->
        Error(content_terrain.FolderUnreadable(
          folder: asset,
          reason: simplifile.Enoent,
        ))
      False -> flat(asset, squares)
    }
  }
  let assert Ok(partial) =
    content_terrain.grounds(tables:, rows:, read: unreadable)
    as "an unreadable asset of a world with no stored spawn does not refuse the load"
  let assert Ok(empty) = dict.get(partial, 1387) as "the world has a ground"
  assert dict.is_empty(empty.areas) as "an empty one"
}

pub fn a_circle_world_whose_asset_fails_to_read_for_any_reason_but_a_missing_folder_refuses_the_load_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  // World 1387 holds circles and no stored spawn (as in the test above), so only its circles
  // ask for ground. A folder that does not exist is the asset's extractor not having run for
  // it, and its ground is empty; any other failure to read is a fault the load reports.
  let rows = collect.holding_spawns_in(tables:, worlds: [3460])
  let assert Ok(world_1387) = world.get(tables:, id: WorldId(1387))
    as "the fixture holds World 1387"
  let flat = terrain_support.flat_reader()
  let failing = fn(error) {
    fn(asset, squares) {
      case asset == content_terrain.asset(world: world_1387) {
        True -> Error(error)
        False -> flat(asset, squares)
      }
    }
  }
  let asset = content_terrain.asset(world: world_1387)
  list.each(
    [
      content_terrain.FolderUnreadable(folder: asset, reason: simplifile.Eacces),
      content_terrain.FileUnreadable(
        file: asset <> "/0000.heights",
        reason: simplifile.Eio,
      ),
      content_terrain.NotAnAreaName(file: asset <> "/zz.heights"),
      content_terrain.NotAGroundFile(file: asset <> "/0000.heights"),
    ],
    fn(error) {
      let assert Error(refusals) =
        content_terrain.grounds(tables:, rows:, read: failing(error))
        as "a read failure other than a missing folder refuses the load"
      assert list.any(refusals, fn(refusal) {
        refusal.row == RowId(1387)
        && string.contains(refusal.rule, content_terrain.describe_read(error:))
      })
        as "the refusal names the world and the failure"
    },
  )
}
