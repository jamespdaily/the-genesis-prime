//// What the tests of the retail quest giver import share: lines of Jabbithole's `npcs.jsonl` as
//// the file writes them (a page's top-level `locations` list holds one map name, one x and one
//// z for each place), and the planted scene the rule and the writer are tried on.
////
//// The scene (world 7): the stored creature 4989 "Anchor Man" stands at (100, 100), and its page
//// lists one location on the map "Alderwood" at (110, 100), 10 units from the row, so
//// "Alderwood" is tied to world 7. Quest 3170 is in WorldZone 700 named "Alderwood" and creature
//// 9611 "Hollow Warden" gives it; its page, written in capitals, lists one location on
//// "ALDERWOOD" at (300, 400), where the world has ground 120 units high.

import data/world/terrain_support
import envoy
import genesis_prime/data/table/creature2
import genesis_prime/data/table/loader/store
import genesis_prime/data/world/terrain.{type Ground}
import genesis_prime/shared/creature/creature_faction
import genesis_prime/shared/creature/spawn
import gleam/bit_array
import gleam/dict
import gleam/float
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import simplifile
import support/character_tables
import support/client_tables
import support/content_support
import support/database_support
import support/world_content_support
import tools/import_world_data
import tools/jabbithole_location.{type Location, type Page, Location, Page}
import tools/retail_giver_import
import tools/retail_giver_spawn.{
  type Inputs, type Quest, type Stored, Inputs, Quest, Stored,
}
import tools/table_folder

/// The stored creature that ties the scene's map to its world.
pub const anchor = 4989

/// The creature that gives the scene's quest.
pub const giver = 9611

/// A second creature of the giver's name.
pub const namesake = 9612

/// A creature that ties the scene's map to a second world.
pub const second_anchor = 4148

/// The scene's world and the second one.
pub const world = 7

pub const second_world = 8

/// The scene's WorldZone, its name, its quest and the map the pages write for it.
pub const zone = 700

pub const zone_name = "Alderwood"

pub const quest_id = 3170

/// Two more quests of the scene's zone, for a second creature to give.
pub const second_quest_id = 3171

pub const third_quest_id = 3172

/// Two more, for the scene where a creature gives several quests at one place.
pub const fourth_quest_id = 3173

pub const fifth_quest_id = 3174

/// The scene's second WorldZone and its name, on the map the second world's creature ties.
pub const second_zone = 702

pub const second_zone_name = "Thornmere"

/// Where a giver's page puts it on the second map, and the height of the ground there.
pub const second_page_x = 700.0

pub const second_page_z = 800.0

pub const second_ground_height = 150.0

/// The stamp of the capture the scene's pages carry.
pub const captured = "20170902095552"

/// Where the giver's page puts it, and the height of the ground there.
pub const page_x = 300.0

pub const page_z = 400.0

pub const ground_height = 120.0

/// The client's tables of the fixture: 925 Creature2 rows.
pub fn tables() -> store.Tables {
  character_tables.content_tables()
}

/// The Creature2 rows of the fixture by id.
pub fn creatures() -> dict.Dict(Int, creature2.Creature2) {
  creature2.all(tables())
  |> list.map(fn(creature) { #(creature.id, creature) })
  |> dict.from_list
}

/// A plain page with one location.
pub fn page(
  name name: String,
  map map: String,
  x x: Float,
  z z: Float,
) -> Page {
  Page(
    name:,
    url: "http://www.jabbithole.com/npcs/"
      <> string.lowercase(string.replace(name, " ", "-"))
      <> "-"
      <> int.to_string(float.truncate(x)),
    captured:,
    locations: [Location(map:, x:, z:)],
  )
}

/// The page of the stored creature that ties the scene's map.
pub fn anchor_page() -> Page {
  page(name: "Anchor Man", map: zone_name, x: 110.0, z: 100.0)
}

/// The giver's page: the name in capitals, one location.
pub fn giver_page() -> Page {
  page(name: "HOLLOW WARDEN", map: "ALDERWOOD", x: page_x, z: page_z)
}

/// The giver's page with this many locations (one or more): the first at the giver's place and
/// each next 10 units further along x on the same map.
pub fn giver_page_of(locations count: Int) -> Page {
  Page(
    ..giver_page(),
    locations: spread(map: "ALDERWOOD", x: page_x, z: page_z, count:),
  )
}

/// This many locations on a map: the first at the place and each next 10 units further along x.
fn spread(
  map map: String,
  x x: Float,
  z z: Float,
  count count: Int,
) -> List(Location) {
  list.index_map(list.repeat(Nil, count), fn(_, index) {
    Location(map:, x: x +. int.to_float(index) *. 10.0, z:)
  })
}

/// A second page of the giver's name, at the same first location as `giver_page_of`, with this
/// many locations and an address of its own.
pub fn giver_second_page_of(locations count: Int) -> Page {
  Page(
    ..giver_page_of(locations: count),
    url: "http://www.jabbithole.com/npcs/hollow-warden-again-300",
  )
}

/// The page of the giver's name on the second map, with this many locations: the first at the
/// giver's place there and each next 10 units further along x.
pub fn giver_page_on_the_second_map(locations count: Int) -> Page {
  Page(
    ..giver_page(),
    url: "http://www.jabbithole.com/npcs/hollow-warden-700",
    locations: spread(
      map: "THORNMERE",
      x: second_page_x,
      z: second_page_z,
      count:,
    ),
  )
}

/// The scene's quest, given by the giver.
pub fn quest() -> Quest {
  Quest(id: quest_id, zone_id: zone, zone_name:, givers: [giver])
}

/// The ground with a chunk at the giver's place and nowhere else.
pub fn ground() -> Ground {
  terrain_support.ground_with_chunks([
    #(page_x, page_z, terrain_support.raw_of(height: ground_height)),
  ])
}

/// The scene, the rule's inputs.
pub fn inputs() -> Inputs {
  let tables = tables()
  Inputs(
    quests: [quest()],
    creatures: creatures(),
    names: dict.from_list([
      #(anchor, "Anchor Man"),
      #(giver, "Hollow Warden "),
      #(namesake, "Hollow Warden"),
      #(second_anchor, "Second Man"),
    ]),
    stored: [Stored(anchor, 0, world, 100.0, 100.0)],
    pages: [anchor_page(), giver_page()],
    grounds: dict.from_list([#(world, ground())]),
    looks: spawn.looks(tables:),
    factions: creature_faction.none(),
  )
}

/// The scene where the giver also gives a quest on a second map, tied to the second world by
/// the stored creature "Second Man" there, with the giver's pages on the two maps.
pub fn two_maps(first first: Int, second second: Int) -> Inputs {
  let scene = inputs()
  Inputs(
    ..scene,
    quests: [
      quest(),
      Quest(
        id: second_quest_id,
        zone_id: second_zone,
        zone_name: second_zone_name,
        givers: [giver],
      ),
    ],
    stored: [
      Stored(second_anchor, 0, second_world, 200.0, 200.0),
      ..scene.stored
    ],
    pages: [
      page(name: "Second Man", map: second_zone_name, x: 205.0, z: 200.0),
      anchor_page(),
      giver_page_of(locations: first),
      giver_page_on_the_second_map(locations: second),
    ],
    grounds: dict.insert(
      scene.grounds,
      second_world,
      terrain_support.ground_with_chunks([
        #(
          second_page_x,
          second_page_z,
          terrain_support.raw_of(height: second_ground_height),
        ),
      ]),
    ),
  )
}

/// The scene where two stands are marked and one is not: the giver gives two quests at its
/// place and the namesake one, from a page of four locations, and "Second Man" gives two quests
/// from a page of one location at the same place.
pub fn mixed() -> Inputs {
  let scene = inputs()
  let of = fn(id, givers) { Quest(id:, zone_id: zone, zone_name:, givers:) }
  Inputs(
    ..scene,
    quests: [
      of(quest_id, [giver]),
      of(second_quest_id, [namesake]),
      of(third_quest_id, [second_anchor]),
      of(fourth_quest_id, [giver]),
      of(fifth_quest_id, [second_anchor]),
    ],
    pages: [
      anchor_page(),
      giver_page_of(locations: 4),
      page(name: "Second Man", map: zone_name, x: page_x, z: page_z),
    ],
  )
}

/// What a run of the writer over these inputs would have done and printed: the plan, its
/// namesakes and no row counted.
pub fn done_of(inputs inputs: Inputs) -> retail_giver_import.Done {
  let plan = retail_giver_spawn.plan(inputs:)
  retail_giver_import.Done(
    plan:,
    namesakes: retail_giver_spawn.namesakes(inputs:, plan:),
    counts: retail_giver_import.Counts(
      inserted: 0,
      changed: 0,
      retired: 0,
      unchanged: 0,
    ),
    run: None,
  )
}

/// Whether a height is the ground's height at the giver's place, to within the blend's noise.
pub fn is_the_ground_height(found found: Float) -> Bool {
  terrain_support.is_height_of(
    found: Ok(found),
    raw: terrain_support.raw_of(height: ground_height),
  )
}

/// The stored creature rows these spawn rows are, as the rule reads them.
pub fn stored_of(rows rows: List(spawn.Row)) -> List(Stored) {
  list.map(rows, fn(row) {
    Stored(
      creature_id: row.creature_id,
      entity_type: row.entity_type,
      world_id: row.world_id,
      x: row.x,
      z: row.z,
    )
  })
}

/// The context the writer takes for these inputs: the same quests, creatures, names and ground.
pub fn context(inputs inputs: Inputs) -> retail_giver_import.Context {
  retail_giver_import.Context(
    quests: inputs.quests,
    creatures: inputs.creatures,
    names: inputs.names,
    looks: inputs.looks,
    factions: inputs.factions,
    grounds: fn(_worlds) { inputs.grounds },
  )
}

// ---------------------------------------------------------------- the file

/// The page as one line of the file, with the `variant` the line is labelled with (none: a plain
/// page).
pub fn line(page page: Page, variant variant: Option(String)) -> String {
  json.object([
    #("section", json.string("npcs")),
    #("zone", json.int(15)),
    #("variant", json.nullable(variant, json.string)),
    #("name", json.string(page.name)),
    #("captured", json.string(page.captured)),
    #("url", json.string(page.url)),
    #("info", json.object([])),
    #(
      "locations",
      json.array(page.locations, fn(location) {
        json.object([
          #("map", json.string(location.map)),
          #("x", json.float(location.x)),
          #("z", json.float(location.z)),
        ])
      }),
    ),
    #("tabs", json.object([])),
    #("text", json.string("")),
  ])
  |> json.to_string
}

/// The pages as the text of a file, one plain line each.
pub fn file(pages pages: List(Page)) -> String {
  string.join(list.map(pages, line(_, None)), "\n") <> "\n"
}

/// The name the writer is told the page file has.
pub const page_file = "npcs.jsonl"

/// The number of bytes of a text, the size the writer is told the file has.
pub fn size_of(text text: String) -> Int {
  bit_array.byte_size(<<text:utf8>>)
}

/// A reader of the page file's size that finds the text's size.
pub fn size_reader(
  text text: String,
) -> fn(String) -> Result(Int, simplifile.FileError) {
  fn(_file) { Ok(size_of(text:)) }
}

// ---------------------------------------------------------------- the database

/// Plants a stored row of the creature in a world at (x, z), of this unit type and source
/// (`world_database` takes the row id given, any other source none), copying the rest of its
/// values from the first row of the table.
pub fn plant_stored(
  database database: String,
  stored stored: Stored,
  world_database_row world_database_row: Option(Int),
) -> Nil {
  let source = case world_database_row {
    Some(row) -> "'world_database', " <> int.to_string(row)
    None -> "'server_choice', null"
  }
  content_support.change(
    database:,
    sql: "insert into spawn (source, source_row, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id) select "
      <> source
      <> ", "
      <> int.to_string(stored.entity_type)
      <> ", "
      <> int.to_string(stored.creature_id)
      <> ", "
      <> int.to_string(stored.world_id)
      <> ", 0, "
      <> float.to_string(stored.x)
      <> ", y, "
      <> float.to_string(stored.z)
      <> ", rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id from spawn limit 1",
  )
}

/// A database of the test's own with the scene's stored row planted as the world database
/// records it.
pub fn planted() -> String {
  let database = database_support.new_database(on: database_support.shared())
  list.each(inputs().stored, fn(stored) {
    plant_stored(database:, stored:, world_database_row: Some(910_001))
  })
  database
}

// ---------------------------------------------------------------- the real record

// What the join counts over the real record while a page's place is its first listed location
// (`jabbithole_location.position`): the one place these numbers live, so a change of that choice
// is a change here and in `position`. The quests with a creature giver and no giver with a stored
// row are the sum of the counts, 1,538.

/// The quests of each outcome: how many stand and how many are left out for each reason.
pub const first_position_counts =
  retail_giver_spawn.Counts(
    standing: 152,
    no_zone_name: 362,
    no_page_on_the_map: 854,
    two_giver_creatures: 17,
    two_positions: 13,
    map_not_tied: 140,
    no_ground_read: 0,
  )

/// The giver creatures of the standing quests.
pub const first_position_creatures = 82

/// The places the standing creatures stand at: a creature that gives quests on two maps stands on
/// each.
pub const first_position_stands = 85

/// Of those stands, the ones in an area square (a world and a 512-unit square) some stored row of
/// the world database already stands in, which the load reads the ground of without them, and the
/// ones in a square only they stand in.
pub const first_position_stands_in_read_squares = 73

pub const first_position_stands_in_added_squares = 12

/// The receiver stands (placed units, `spawn_id.is_placed`) the load places before the import
/// and no longer after it, counted over the pinned spawn file: a written row serves the quests
/// of a receiver stand, so the load stands the row and not the stand.
pub const first_position_served_receiver_stands = 38

/// The giver creatures that stand within 25 units of a stored row of a creature of their name,
/// and the quests they give.
pub const first_position_namesake_creatures = 16

pub const first_position_namesake_quests = 23

/// The places where this run writes two or more creatures of one name at one place, those
/// creatures and the quests they give there.
pub const first_position_same_name_places = 13

pub const first_position_same_name_creatures = 24

pub const first_position_same_name_quests = 51

/// The places where this run writes two or more creatures of different names at one place, those
/// creatures and the quests they give there.
pub const first_position_other_name_places = 3

pub const first_position_other_name_creatures = 6

pub const first_position_other_name_quests = 6

/// The creatures and quests of the vetting list: the stored namesakes and the same-name stacks,
/// each counted once.
pub const first_position_vetting_creatures = 38

pub const first_position_vetting_quests = 70

/// Of the 152 standing quests, the ones whose stand is marked (a page that lists two or more
/// locations) and the ones that are not (a page of one), the giver creatures of each (the
/// creature 37872 stands at both kinds, so the two counts add to 83 for 82 creatures), and the
/// least, the most and the median of the locations of the marked stands (the median of 58
/// counts is the 29th and 30th, both 4).
pub const first_position_marked_quests = 103

pub const first_position_unmarked_quests = 49

pub const first_position_marked_creatures = 58

pub const first_position_unmarked_creatures = 25

pub const first_position_marked_stands = 58

pub const first_position_unmarked_stands = 27

pub const first_position_least_locations = 2

pub const first_position_most_locations = 82

pub const first_position_median_locations = 4

/// What the rule made of the real record over the client's tables and the world database's
/// stored rows.
pub type Real {
  Real(inputs: Inputs, plan: retail_giver_spawn.Plan)
}

/// The path of Jabbithole's local `npcs.jsonl`, in `GENESIS_JABBITHOLE_DIR`.
fn jabbithole_path() -> Result(String, Nil) {
  envoy.get("GENESIS_JABBITHOLE_DIR")
  |> result.map(fn(folder) { folder <> "/npcs.jsonl" })
}

/// Whether the local record is there: CI has the client and the world database but not
/// Jabbithole, so a test of the real record skips without it.
pub fn jabbithole_present() -> Bool {
  case jabbithole_path() {
    Ok(path) -> simplifile.is_file(path) == Ok(True)
    Error(Nil) -> False
  }
}

/// The text of the local record.
pub fn jabbithole_text() -> String {
  let assert Ok(path) = jabbithole_path()
    as "the guard saw GENESIS_JABBITHOLE_DIR"
  let assert Ok(text) = simplifile.read(path) as "npcs.jsonl reads"
  text
}

/// The writer's context over the client's whole tables, its text file and the real ground.
pub fn real_context() -> retail_giver_import.Context {
  let assert Ok(context) =
    retail_giver_import.read_context(
      tables: client_tables.every_table(),
      language_file: table_folder.language_path(),
      folder: terrain_support.real_folder(),
    )
    as "the client's tables, text and ground read"
  context
}

/// The rule over the real record, the client's tables and the world database's stored rows,
/// worked once for the run.
pub fn real() -> Real {
  database_support.once("retail_giver_real", fn() {
    let assert Ok(pages) = jabbithole_location.read(text: jabbithole_text())
      as "npcs.jsonl is read"
    let inputs =
      retail_giver_import.inputs(
        context: real_context(),
        stored: stored_of(rows: world_content_support.stored_rows()),
        pages:,
      )
    Real(inputs:, plan: retail_giver_spawn.plan(inputs:))
  })
}

/// A database of the test's own where the world database's spawn rows are imported and the giver
/// import has written the real record's rows over them.
pub fn real_written() -> String {
  let assert Ok(world_data) = envoy.get("GENESIS_WORLD_DATA")
    as "the guard saw GENESIS_WORLD_DATA"
  let database = database_support.new_database(on: database_support.shared())
  let assert Ok(_) =
    import_world_data.import_spawns(
      db: content_support.connect(database:),
      folder: world_data,
    )
    as "the world database imports"
  let text = jabbithole_text()
  let assert Ok(_) =
    retail_giver_import.run(
      db: content_support.connect(database:),
      text:,
      file: page_file,
      file_size: size_reader(text:),
      context: real_context(),
      mode: retail_giver_import.Write(accept_smaller: False),
    )
    as "the giver import runs over the world database's rows"
  database
}
