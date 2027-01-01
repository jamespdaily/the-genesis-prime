//// What the tests of the retail quest giver import share: lines of Jabbithole's `npcs.jsonl` as
//// the file writes them (a page's top-level `locations` list holds one map name, one x and one
//// z for each place), and the planted scene the rule and the writer are tried on.
////
//// The scene (world 7): the client's join ties the map "alderwood" to world 7 alone. Quest 3170
//// is in WorldZone 700 named "Alderwood" and creature 9611 "Hollow Warden" gives it; its page,
//// written in capitals, lists one location on "ALDERWOOD" at (300, 400), where the world has
//// ground 120 units high. The stored creature 4989 "Anchor Man" stands at (100, 100) in world 7
//// (a spawn row the world database holds); `anchor_page` is its page, 10 units from the row.

import data/world/terrain_support
import envoy
import genesis_prime/data/client_folder
import genesis_prime/data/table/creature2
import genesis_prime/data/table/loader/store
import genesis_prime/data/world/dungeon
import genesis_prime/data/world/spawn_id.{type SpawnId, SpawnId}
import genesis_prime/data/world/terrain.{type Ground}
import genesis_prime/root/content/spawn as content_spawn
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
import gleam/set.{type Set}
import gleam/string
import pog
import simplifile
import support/character_tables
import support/client_tables
import support/content_support
import support/database_support
import support/world_content_support
import tools/jabbithole_location.{type Location, type Page, Location, Page}
import tools/retail_giver_import
import tools/retail_giver_spawn.{
  type Inputs, type Quest, type Stored, Inputs, LeftOut, NoGroundRead, Plan,
  Quest, Stored,
}

/// The stored creature of the scene's world.
pub const anchor = 4989

/// The creature that gives the scene's quest.
pub const giver = 9611

/// A second creature of the giver's name.
pub const namesake = 9612

/// A second creature of the scene, named "Second Man".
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

/// Why the scene's giver is left out when its world has no ground at the page's place.
pub const no_ground = NoGroundRead(world_id: world, x: page_x, z: page_z)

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

/// The page of the stored creature, beside its row: the evidence a tie by namesake would read,
/// which the rule does not.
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
  Quest(id: quest_id, zone_id: zone, zone_name:, parent_names: [], creatures: [
    giver,
  ])
}

/// The ground with a chunk at the giver's place and nowhere else.
pub fn ground() -> Ground {
  terrain_support.ground_with_chunks([
    #(page_x, page_z, terrain_support.raw_of(height: ground_height)),
  ])
}

/// The worlds of maps by their names, each name trimmed and lower-cased as the rule compares it.
pub fn joined(
  maps maps: List(#(String, List(Int))),
) -> dict.Dict(String, Set(Int)) {
  list.map(maps, fn(map) { #(map.0, set.from_list(map.1)) })
  |> dict.from_list
}

/// The scene with the client's join giving these maps these worlds, and a ground at the giver's
/// place in each world they name (the scene's own ground, 120 units high).
pub fn tied_to(
  scene scene: Inputs,
  maps maps: List(#(String, List(Int))),
) -> Inputs {
  Inputs(
    ..scene,
    map_worlds: joined(maps:),
    grounds: list.flat_map(maps, fn(map) { map.1 })
      |> list.fold(scene.grounds, fn(grounds, world_id) {
        dict.insert(grounds, world_id, ground())
      }),
  )
}

/// The plan of a scene whose one quest is left out for this reason.
pub fn left_out(why why: retail_giver_spawn.Why) -> retail_giver_spawn.Plan {
  Plan(outcomes: [LeftOut(quest_id:, why:)], needs: [], stands: [])
}

/// A server that starts the creature of every row.
pub fn every_one(rows rows: List(spawn.Row)) -> Result(Set(Int), failure) {
  Ok(content_spawn.standing(rows))
}

/// A stored row of the scene: a creature as a NonPlayer at (x, z) of a world, at height 0.
pub fn stored_row(
  row_id row_id: Int,
  creature creature: Int,
  world_id world_id: Int,
  x x: Float,
  z z: Float,
) -> Stored {
  Stored(SpawnId(row_id), creature, 0, world_id, x, 0.0, z)
}

/// The scene, the rule's inputs.
pub fn inputs() -> Inputs {
  let tables = tables()
  Inputs(
    quests: [quest()],
    needs: [],
    creatures: creatures(),
    names: dict.from_list([
      #(anchor, "Anchor Man"),
      #(giver, "Hollow Warden "),
      #(namesake, "Hollow Warden"),
      #(second_anchor, "Second Man"),
    ]),
    stored: [stored_row(1, anchor, world, 100.0, 100.0)],
    map_worlds: joined(maps: [#("alderwood", [world])]),
    pages: [giver_page()],
    grounds: dict.from_list([#(world, ground())]),
    looks: spawn.looks(tables:),
    factions: creature_faction.none(),
    call_only: set.new(),
    unstarted: set.new(),
    circled: set.new(),
    built_worlds: dungeon.worlds(tables),
  )
}

/// The scene where the giver also gives a quest on a second map, which the client's join ties to
/// the second world, with the giver's pages on the two maps.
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
        parent_names: [],
        creatures: [giver],
      ),
    ],
    map_worlds: joined(maps: [
      #("alderwood", [world]),
      #("thornmere", [second_world]),
    ]),
    pages: [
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
  let of = fn(id, creatures) {
    Quest(id:, zone_id: zone, zone_name:, parent_names: [], creatures:)
  }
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

/// The context the writer takes for these inputs: the same quests, creatures, names and ground.
pub fn context(inputs inputs: Inputs) -> retail_giver_import.Context {
  retail_giver_import.Context(
    quests: inputs.quests,
    needs: inputs.needs,
    creatures: inputs.creatures,
    names: inputs.names,
    map_worlds: inputs.map_worlds,
    looks: inputs.looks,
    factions: inputs.factions,
    call_only: inputs.call_only,
    built_worlds: inputs.built_worlds,
    grounds: fn(_worlds) { inputs.grounds },
    // the scene's creatures stand at no circle, and the server starts every one
    load: fn(_db) {
      Ok(retail_giver_import.Load(
        circles: fn(_stored) { Ok(set.new()) },
        started: every_one,
      ))
    },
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
// row are the sum of the counts, 1,538. A giver a client circle places in its page's world gets
// no row (`at_its_circle`). A stand is a giver's, or a receiver's or target's
// (`Need`). The counts follow the ground files: they are read with the squares the import lists
// as missing taken (`terrain_extract.py --also`), and World 1537 holds one listed place where
// the client's own file has no height.

/// The quests of each outcome: how many stand, how many are at a client circle and how many are
/// left out for each reason.
pub const first_position_counts =
  retail_giver_spawn.Counts(
    standing: 163,
    at_its_circle: 414,
    no_zone_name: 362,
    no_page_on_the_map: 513,
    // Quest2 5586 is not counted: migration 0191 stores a stand of one of its givers. Nor are
    // the Caretakers' quests, whose givers migration 0204 stands.
    two_giver_creatures: 36,
    two_positions: 13,
    map_not_tied: 2,
    no_ground_read: 0,
    not_started: 0,
    call_only: 30,
  )

/// The giver creatures of the standing quests.
pub const first_position_creatures = 109

/// The places the standing creatures stand at: a creature that gives quests on two maps stands on
/// each.
pub const first_position_stands = 152

/// The stands that take the height of a stored row of a creature of the same name.
pub const first_position_namesake_height_stands = 29

/// The stands of the real record by world, in world order, of the worlds the stored namesakes
/// tied before the client's join, each of which the join ties the same maps to.
pub const first_position_stands_by_world = [
  #(22, 48),
  #(51, 45),
  #(870, 5),
  #(990, 2),
  #(1061, 21),
  #(1387, 4),
]

/// The giver quests that stand, or wait for ground, in a world no stored namesake tied a map to,
/// by world in world order.
pub const newly_tied_quests_by_world = [
  #(1421, 19),
  #(1658, 8),
  #(2979, 7),
  #(2997, 2),
  #(3045, 2),
]

/// The stands in the worlds of `newly_tied_quests_by_world`, by world in world order: with those
/// of `first_position_stands_by_world` they are every stand.
pub const newly_tied_stands_by_world = [
  #(1336, 1),
  #(1421, 14),
  #(1658, 3),
  #(2979, 4),
  #(2997, 3),
  #(3045, 2),
]

/// Of those stands, the ones in an area square (a world and a 512-unit square) some stored row of
/// the world database already stands in, which the load reads the ground of without them, and the
/// ones in a square only they stand in.
pub const first_position_stands_in_read_squares = 117

pub const first_position_stands_in_added_squares = 35

/// The worlds no stored spawn is in before the import and a written row is in after it. The
/// placement stands kill, click, collect and receiver units only in a world that holds a stored
/// spawn (`objective_spawn.served_worlds`), so the import's rows make it fill these.
pub const first_position_opened_worlds = [1421, 1658, 2979, 2997, 3045]

/// The units placed after the import and not before it: the kill, click, collect and receiver
/// units of the opened worlds, and those of World 22 the written rows now open a circle to.
pub const first_position_opened_units = 618

/// The giver creatures that stand within 25 units of a stored row of a creature of their name,
/// and the quests they give.
pub const first_position_namesake_creatures = 27

pub const first_position_namesake_quests = 38

/// The places where this run writes two or more creatures of one name at one place, those
/// creatures and the quests they give there.
pub const first_position_same_name_places = 18

pub const first_position_same_name_creatures = 36

pub const first_position_same_name_quests = 47

/// The places where this run writes two or more creatures of different names at one place, those
/// creatures and the quests they give there.
pub const first_position_other_name_places = 2

pub const first_position_other_name_creatures = 4

pub const first_position_other_name_quests = 4

/// The creatures and quests of the vetting list: the stored namesakes and the same-name stacks,
/// each counted once.
pub const first_position_vetting_creatures = 55

pub const first_position_vetting_quests = 79

/// Of the standing giver quests, the ones whose stand is marked (a page that lists two or more
/// locations) and the ones that are not (a page of one), the giver creatures of each, the
/// marked and unmarked stands (givers', receivers' and targets'), and the least, the most and
/// the median of the locations of the marked stands.
pub const first_position_marked_quests = 111

pub const first_position_unmarked_quests = 52

pub const first_position_marked_creatures = 71

pub const first_position_unmarked_creatures = 38

pub const first_position_marked_stands = 97

pub const first_position_unmarked_stands = 55

pub const first_position_least_locations = 2

pub const first_position_most_locations = 100

pub const first_position_median_locations = 6

/// What the rule made of the real record over the client's tables and the world database's
/// stored rows (`stored`).
pub type Real {
  Real(inputs: Inputs, plan: retail_giver_spawn.Plan, stored: List(spawn.Row))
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
      language_file: client_folder.language_path(),
      folder: terrain_support.real_folder(),
    )
    as "the client's tables, text and ground read"
  context
}

/// The rule over the real record, the client's tables and the world database's stored rows,
/// worked once for the run. The rows are read back from an import alone: a whole content load
/// would give the same rows and take the first test that asks past its deadline.
pub fn real() -> Real {
  database_support.once("retail_giver_real", fn() {
    let assert Ok(pages) = jabbithole_location.read(text: jabbithole_text())
      as "npcs.jsonl is read"
    let database = world_content_support.imported_database()
    let stored = content_support.stored_spawns(database:)
    let context = real_context()
    let assert Ok(load) = context.load(content_support.connect(database:))
      as "the content rows of the load read"
    let assert Ok(#(inputs, plan)) =
      retail_giver_import.planned(context:, stored:, load:, pages:)
      as "the placement is made"
    Real(inputs:, plan:, stored:)
  })
}

/// The giver import's write of the real record's rows over this database, which holds the
/// world database's spawn rows.
pub fn write_the_real_record(database database: String) -> Nil {
  write_the_real_record_on(db: content_support.connect(database:))
}

/// As `write_the_real_record`, over a connection.
pub fn write_the_real_record_on(db db: pog.Connection) -> Nil {
  let text = jabbithole_text()
  let assert Ok(_) =
    retail_giver_import.run(
      db:,
      text:,
      file: page_file,
      file_size: size_reader(text:),
      context: real_context(),
      mode: retail_giver_import.Write(accept_smaller: False),
    )
    as "the giver import runs over the world database's rows"
  Nil
}

/// The ids of the spawn rows the giver import wrote in this database.
pub fn written_ids(database database: String) -> Set(SpawnId) {
  content_support.ids(
    database:,
    sql: "select id from spawn where source = 'retail_record' and import_id is not null and retired_by_import is null",
  )
  |> list.map(SpawnId)
  |> set.from_list
}

/// A database where the world database's spawn rows are imported and the giver import has
/// written the real record's rows over them, made once for the run: its readers change nothing.
pub fn real_written() -> String {
  database_support.once("retail_giver_real_written", fn() {
    let database = world_content_support.imported_database()
    write_the_real_record(database:)
    database
  })
}
