//// The retail quest giver import: the reader of Jabbithole's locations
//// (`tools/jabbithole_location`), the rule that says where each giver the world database does
//// not stand is to stand (`tools/retail_giver_spawn`), the writer's run over a database
//// (`tools/retail_giver_import`) and the join over the client's tables and the real record.
//// Expected values come from these places.
//// - Jabbithole's `npcs.jsonl`: a page's `locations` list gives each place a map name, an x and a
////   z, and no height or facing; a `variant` page repeats the plain page's name.
//// - The client's tables say who gives a quest (Creature2 `questIdGiven00` to 24), the zone a
////   quest is in (Quest2 WorldZone, whose name text is the zone's name) and each creature's
////   display, outfit and faction (Creature2); they hold no place for a creature. The rule's
////   header sets the join: a giver's name and the page's first map against the zone's name, a map
////   tied to a world by the creatures the world database stands within 25 units of their pages.
//// - The spawn table (migration 0008): a row of a source other than `world_database` has no source
////   row, and `retail_record` is a content source. The table keeps no reason text (migration
////   0053), so the page address, the capture and the guessed facing are columns of the row, as
////   the retail drop list's page address and capture are (migration 0056).
//// - The retail drop import (`import_retail_drops_test`): a run records itself, retires the rows
////   it no longer produces or has changed, writes the rest in one transaction, and a second run of
////   the same input retires and writes nothing.
//// - The real join (tests 11 to 14) is counted over the local Jabbithole record, the client's
////   Creature2, Quest2 and WorldZone tables and the world database's spawn rows: 1,538 quests
////   have a creature giver and no giver with a stored row; the counts of those that stand and of
////   each reason for leaving one out are named in `retail_giver_support` (`first_position_*`). CI has the client and the world database but not Jabbithole, so
////   those tests run only where `GENESIS_JABBITHOLE_DIR` names the record.

import data/world/terrain_support
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place
import genesis_prime/data/world/terrain
import genesis_prime/root/content/terrain as content_terrain
import genesis_prime/shared/creature/spawn
import gleam/dict
import gleam/float
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import gleam/string
import support/client_tables
import support/content_support
import support/retail_giver_support as support
import support/world_content_support
import tools/jabbithole_location.{Location, Page}
import tools/owned_test
import tools/retail_giver_import.{Counts, DryRun, Write}
import tools/retail_giver_spawn.{
  type Inputs, Inputs, LeftOut, MapNotTiedToOneWorld, NoGroundRead, Plan, Quest,
  Stands, Stored, TwoGiverCreatures, TwoPositions,
}
import unitest

fn plan_of(inputs inputs: Inputs) -> retail_giver_spawn.Plan {
  retail_giver_spawn.plan(inputs:)
}

fn stands_for_the_scene() -> List(retail_giver_spawn.Outcome) {
  [Stands(quest_id: support.quest_id, creature_id: support.giver)]
}

fn left_out(why why: retail_giver_spawn.Why) -> retail_giver_spawn.Plan {
  Plan(outcomes: [LeftOut(quest_id: support.quest_id, why:)], stands: [])
}

// ---------------------------------------------------------------- the reader

pub fn a_page_with_one_location_is_read_with_its_map_name_x_and_z_test() -> Nil {
  use <- owned_test.run(60_000)
  let page =
    support.page(name: "Hollow Warden", map: "Alderwood", x: 300.0, z: 400.0)
  // a variant of the creature repeats the name, and a page with no location has no place to read
  let veteran =
    support.page(name: "Hollow Warden", map: "Alderwood", x: 5.0, z: 5.0)
  let nowhere =
    Page(..page, url: "http://www.jabbithole.com/npcs/none-0", locations: [])
  // a creature that stands in several places lists them all, on more than one map, in the
  // order the page gives them
  let roamer =
    Page(
      ..support.page(name: "Roamer", map: "Alderwood", x: 10.0, z: 20.0),
      locations: [
        Location(map: "Alderwood", x: 10.0, z: 20.0),
        Location(map: "Alderwood", x: 30.0, z: 40.0),
        Location(map: "Thornmere", x: 50.0, z: 60.0),
      ],
    )
  let text =
    string.join(
      [
        support.line(page:, variant: None),
        support.line(page: veteran, variant: Some("veteran")),
        support.line(page: nowhere, variant: None),
        support.line(page: roamer, variant: None),
      ],
      "\n",
    )
    <> "\n"
  assert jabbithole_location.read(text:) == Ok([page, roamer])
    as "the plain pages with a location are read with their name, address, capture and every location's map, x and z, in the order listed"
  let assert Error(refusal) =
    jabbithole_location.read(
      text: support.file(pages: [page]) <> "{not json}\n",
    )
    as "a line that is not JSON refuses the file"
  assert refusal.line == 2 as "naming its line"
}

// ---------------------------------------------------------------- the rule

pub fn a_page_whose_map_name_is_not_tied_to_one_world_is_left_out_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene = support.inputs()
  // no creature the world database stands has a page on the map, so no world is tied to it
  let none = Inputs(..scene, stored: [], pages: [support.giver_page()])
  assert plan_of(inputs: none) == left_out(why: MapNotTiedToOneWorld)
    as "a map no stored creature ties is not tied to a world"
  // a second creature's page on the same map is within 25 units of a row in world 8: two worlds
  let second =
    support.page(name: "Second Man", map: support.zone_name, x: 205.0, z: 200.0)
  let two_worlds =
    Inputs(
      ..scene,
      stored: [
        Stored(support.second_anchor, 0, support.second_world, 200.0, 200.0),
        ..scene.stored
      ],
      pages: [second, ..scene.pages],
    )
  assert plan_of(inputs: two_worlds) == left_out(why: MapNotTiedToOneWorld)
    as "a map two worlds claim is not tied to one"
  // a page 50 units from the row is beyond the 25 a tie takes
  let far =
    Inputs(..scene, pages: [
      support.page(
        name: "Anchor Man",
        map: support.zone_name,
        x: 150.0,
        z: 100.0,
      ),
      support.giver_page(),
    ])
  assert plan_of(inputs: far) == left_out(why: MapNotTiedToOneWorld)
    as "a page beyond 25 units from the nearest stored row ties nothing"
  // a creature whose page lists two locations has no one place to compare with its row
  let roaming =
    Inputs(..scene, pages: [
      Page(..support.anchor_page(), locations: [
        Location(map: support.zone_name, x: 110.0, z: 100.0),
        Location(map: support.zone_name, x: 900.0, z: 900.0),
      ]),
      support.giver_page(),
    ])
  assert plan_of(inputs: roaming) == left_out(why: MapNotTiedToOneWorld)
    as "a page that lists two locations ties no map, whatever the choice of a position for a giver's page"
  assert plan_of(inputs: scene).outcomes == stands_for_the_scene()
    as "the scene's map, tied to world 7 by Anchor Man 10 units from its row, lets the giver stand"
}

pub fn a_giver_name_matching_two_giver_creatures_in_the_zone_is_left_out_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene = support.inputs()
  // creatures 9611 and 9612 are both named Hollow Warden and both give the quest: the one page
  // joins to both, and the page does not say which stands
  let both =
    Inputs(..scene, quests: [
      Quest(..support.quest(), givers: [support.giver, support.namesake]),
    ])
  assert plan_of(inputs: both) == left_out(why: TwoGiverCreatures)
    as "two giver creatures of the page's name leave the quest out"
  assert plan_of(inputs: scene).outcomes == stands_for_the_scene()
    as "the one giver of the name stands"
  // two givers of different names, of which one has a page on the quest's map, are one giver
  let other_name =
    Inputs(..scene, quests: [
      Quest(..support.quest(), givers: [support.giver, support.second_anchor]),
    ])
  assert plan_of(inputs: other_name).outcomes == stands_for_the_scene()
    as "a second giver with no page on the map does not leave the quest out"
}

pub fn a_page_with_two_positions_is_left_out_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene = support.inputs()
  // two plain pages of the name whose first locations are two places
  let apart =
    support.page(name: "HOLLOW WARDEN", map: "ALDERWOOD", x: 350.0, z: 420.0)
  let two_pages =
    Inputs(..scene, pages: [support.anchor_page(), support.giver_page(), apart])
  assert plan_of(inputs: two_pages) == left_out(why: TwoPositions)
    as "two pages of the name at two places leave the quest out"
  // two pages of the name whose first locations are one place are one position
  let again =
    Page(
      ..support.giver_page(),
      url: "http://www.jabbithole.com/npcs/hollow-warden-again-300",
    )
  let same_place =
    plan_of(
      inputs: Inputs(..scene, pages: [
        support.anchor_page(),
        support.giver_page(),
        again,
      ]),
    )
  assert same_place.outcomes == stands_for_the_scene()
    && list.length(same_place.stands) == 1
    as "two pages of the name at one place give the one stand"
  // one page that lists two locations is one position: the first is the stand
  let first = Location(map: "ALDERWOOD", x: support.page_x, z: support.page_z)
  let listed =
    Page(..support.giver_page(), locations: [
      first,
      Location(map: "ALDERWOOD", x: 350.0, z: 420.0),
    ])
  let one_page =
    plan_of(inputs: Inputs(..scene, pages: [support.anchor_page(), listed]))
  let assert [stand] = one_page.stands
    as "a page of two locations gives the giver one stand"
  assert stand.location == first && stand.locations == 2
    as "the stand is at the first location of the 2 the page lists"
  assert jabbithole_location.position(page: listed) == Ok(first)
    as "the one function that chooses a page's place gives the first location listed"
}

pub fn a_giver_with_a_stored_row_of_any_type_is_not_written_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene = support.inputs()
  assert plan_of(inputs: scene).outcomes == stands_for_the_scene()
    as "with no stored row of the giver it stands"
  // a row of the giver in any world, at any place, of any unit type serves its quests
  list.each([0, 2, 13], fn(entity_type) {
    let stored = [
      Stored(support.giver, entity_type, 99, 5.0, 5.0),
      ..scene.stored
    ]
    assert plan_of(inputs: Inputs(..scene, stored:))
      == Plan(outcomes: [], stands: [])
      as {
        "a stored row of unit type "
        <> string.inspect(entity_type)
        <> " serves the quest: no stand and no outcome"
      }
  })
}

pub fn a_giver_whose_position_has_no_ground_read_is_left_out_never_given_height_zero_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene = support.inputs()
  let assert [stand] = plan_of(inputs: scene).stands
    as "with a chunk of ground at the place the giver stands"
  assert support.is_the_ground_height(found: stand.row.y) && stand.row.y != 0.0
    as "at the ground's height there"
  // a ground with a chunk elsewhere, and a world with no ground at all
  let elsewhere =
    terrain_support.ground_with_chunks([
      #(-300.0, 400.0, terrain_support.raw_of(height: support.ground_height)),
    ])
  assert plan_of(
      inputs: Inputs(
        ..scene,
        grounds: dict.from_list([#(support.world, elsewhere)]),
      ),
    )
    == left_out(why: NoGroundRead)
    as "a place with no chunk of ground leaves the quest out, not at height 0"
  assert plan_of(inputs: Inputs(..scene, grounds: dict.new()))
    == left_out(why: NoGroundRead)
    as "a world with no ground read leaves it out too"
}

pub fn a_written_row_takes_display_outfit_and_faction_from_the_creature_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene = support.inputs()
  let assert [stand] = plan_of(inputs: scene).stands as "the giver stands"
  let row = stand.row
  // Creature2 9611: display group 28746 gives display 26524, outfit group 9897 gives outfit
  // 9194, and its faction is 170
  assert row.creature_id == support.giver
  assert row.display_info_id == 26_524
    as "the display is the first of the creature's display group"
  assert row.outfit_info_id == 9194
    as "the outfit is the first of the creature's outfit group"
  assert row.faction_id == 170 && row.base_faction_id == 170
    as "the faction is the creature's"
  assert row.world_id == support.world && row.area_id == support.zone
    as "the row is in the tied world and the quest's zone"
  assert row.x == support.page_x && row.z == support.page_z
    as "at the page's x and z"
  let assert Ok(creature) =
    creature2.get(tables: support.tables(), id: Creature2Id(support.giver))
    as "the fixture holds the creature"
  let assert Ok(place) =
    start_place.place(
      world_id: support.world,
      world_zone_id: support.zone,
      x: support.page_x,
      y: row.y,
      z: support.page_z,
      facing: start_place.unturned,
    )
  assert row
    == spawn.creature_row(
      looks: scene.looks,
      factions: scene.factions,
      id: SpawnId(0),
      creature:,
      place:,
      level: None,
    )
    as "the row is what any creature the server stands is"
}

// ---------------------------------------------------------------- the writer

pub fn a_written_row_states_source_retail_record_the_page_url_the_capture_and_the_guessed_facing_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = support.planted()
  let scene = support.inputs()
  let text = support.file(pages: scene.pages)
  let before = retail_rows(database:)
  let assert Ok(done) =
    retail_giver_import.run(
      db: content_support.connect(database:),
      text:,
      file_size: fn() { support.size_of(text:) },
      context: support.context(inputs: scene),
      mode: Write(accept_smaller: False),
    )
    as "the run finishes"
  assert list.length(done.plan.stands) == 1
    && retail_rows(database:) == before + 1
    as "the giver's one stand is written as one row"
  assert content_support.count(
      database:,
      sql: "select count(*) from spawn where source = 'retail_record' and creature_id = 9611 and page_url = '"
        <> support.giver_page().url
        <> "' and captured = '"
        <> support.captured
        <> "' and facing_guess",
    )
    == 1
    as "the row names the page's address and the capture's stamp, and says its facing is a guess"
  assert content_support.count(
      database:,
      sql: "select count(*) from spawn where source = 'retail_record' and source_row is null and creature_id = 9611 and world_id = 7 and area_id = 700 and rotation_x = 0 and rotation_y = 0 and rotation_z = 0 and x = 300 and z = 400",
    )
    == 1
    as "the row has no source row, the tied world, the quest's zone, the page's place and yaw 0"
}

pub fn a_second_run_replaces_the_rows_it_wrote_and_leaves_world_database_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = support.planted()
  let scene = support.inputs()
  let run = fn(pages) {
    let text = support.file(pages:)
    retail_giver_import.run(
      db: content_support.connect(database:),
      text:,
      file_size: fn() { support.size_of(text:) },
      context: support.context(inputs: scene),
      mode: Write(accept_smaller: False),
    )
  }
  let world_database_before = world_database_rows(database:)
  let retail_before = retail_rows(database:)
  let assert Ok(first) = run(scene.pages) as "the first run finishes"
  assert first.counts
    == Counts(inserted: 1, changed: 0, retired: 0, unchanged: 0)
    as "the first run writes the giver's row"
  let assert Ok(second) = run(scene.pages) as "the second run finishes"
  assert second.counts
    == Counts(inserted: 0, changed: 0, retired: 0, unchanged: 1)
    as "the same input writes and retires nothing"
  assert retail_rows(database:) == retail_before + 1
    as "so the table still holds one row of the import"
  // a page captured again replaces the row: the old one is retired, a new one written
  let recaptured = Page(..support.giver_page(), captured: "20180101000000")
  let assert Ok(third) = run([support.anchor_page(), recaptured])
    as "the third run finishes"
  assert third.counts
    == Counts(inserted: 0, changed: 1, retired: 0, unchanged: 0)
    as "a changed capture changes the row"
  assert retail_rows(database:) == retail_before + 2
    as "the old row stays, retired, beside the new one"
  assert content_support.count(
      database:,
      sql: "select count(*) from spawn where source = 'retail_record' and retired_by_import is null",
    )
    == 1
    as "one active row"
  assert world_database_rows(database:) == world_database_before
    as "the rows of the world database are as they were"
}

pub fn the_writer_refuses_a_page_file_whose_size_is_not_the_one_the_run_read_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = support.planted()
  let scene = support.inputs()
  let text = support.file(pages: scene.pages)
  let size = support.size_of(text:)
  let before = retail_rows(database:)
  assert retail_giver_import.run(
      db: content_support.connect(database:),
      text:,
      file_size: fn() { size + 1 },
      context: support.context(inputs: scene),
      mode: Write(accept_smaller: False),
    )
    |> result_error
    == Ok(retail_giver_import.PageFileChanged(read: size, now: size + 1))
    as "a file that grew while the run read it is refused, naming both sizes"
  assert retail_rows(database:) == before as "and nothing is written"
  assert content_support.count(
      database:,
      sql: "select count(*) from retail_giver_import",
    )
    == 0
    as "nor is a run recorded"
  let assert Ok(_) =
    retail_giver_import.run(
      db: content_support.connect(database:),
      text:,
      file_size: fn() { size },
      context: support.context(inputs: scene),
      mode: DryRun,
    )
    as "a dry run over the same size is accepted"
  Nil
}

fn result_error(
  done: Result(retail_giver_import.Done, retail_giver_import.Failure),
) -> Result(retail_giver_import.Failure, Nil) {
  case done {
    Error(failure) -> Ok(failure)
    Ok(_) -> Error(Nil)
  }
}

fn retail_rows(database database: String) -> Int {
  content_support.count(
    database:,
    sql: "select count(*) from spawn where source = 'retail_record'",
  )
}

fn world_database_rows(database database: String) -> Int {
  content_support.count(
    database:,
    sql: "select count(*) from spawn where source = 'world_database'",
  )
}

// ---------------------------------------------------------------- the real record

pub fn the_join_reproduces_152_quests_and_82_giver_creatures_test() -> Nil {
  use <- owned_test.run(600_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(world_content_support.present())
  use <- unitest.guard(support.jabbithole_present())
  let real = support.real()
  assert retail_giver_spawn.counts(outcomes: real.plan.outcomes)
    == support.first_position_counts
    as "of the quests with a creature giver and no giver with a stored row, the counted ones stand and the rest are left out for the reasons counted"
  let creatures =
    list.filter_map(real.plan.outcomes, fn(outcome) {
      case outcome {
        Stands(creature_id:, ..) -> Ok(creature_id)
        LeftOut(..) -> Error(Nil)
      }
    })
    |> set.from_list
  assert set.size(creatures) == support.first_position_creatures
    as "the standing quests have the counted giver creatures"
  assert list.length(real.plan.stands) == support.first_position_stands
    as "which stand at the counted places, a creature that gives quests on two maps standing on each"
}

pub fn the_namesake_list_counts_15_creatures_and_22_quests_standing_within_25_units_of_a_same_name_creature_test() -> Nil {
  use <- owned_test.run(600_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(world_content_support.present())
  use <- unitest.guard(support.jabbithole_present())
  let real = support.real()
  let namesakes =
    retail_giver_spawn.namesakes(inputs: real.inputs, plan: real.plan)
  assert list.length(namesakes.creatures)
    == support.first_position_namesake_creatures
    as "the counted giver creatures stand within 25 units of a creature of their name"
  assert list.length(namesakes.quests) == support.first_position_namesake_quests
    as "and they give the counted quests"
}

pub fn every_written_position_has_a_ground_chunk_and_its_square_is_read_by_the_load_test() -> Nil {
  use <- owned_test.run(600_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(world_content_support.present())
  use <- unitest.guard(support.jabbithole_present())
  let real = support.real()
  let rows = list.map(real.plan.stands, fn(stand) { stand.row })
  assert rows != [] as "the rule writes rows"
  // the load asks the ground of each row's square and refuses a square with no file
  let tables = client_tables.every_table()
  let assert Ok(grounds) =
    content_terrain.grounds(
      tables:,
      rows:,
      read: content_terrain.folder_reader(terrain_support.real_folder()),
    )
    as "the load reads the square of every written row"
  list.each(rows, fn(row) {
    let assert Ok(ground) = dict.get(grounds, row.world_id)
      as "the load holds a ground for the row's world"
    let assert Ok(height) = terrain.height_at(ground:, x: row.x, z: row.z)
      as "the row's place has a ground chunk"
    assert float.loosely_equals(row.y, height, tolerating: 0.001)
      as "and the row holds its height"
  })
  assert list.all(rows, fn(row) { row.y != 0.0 }) as "no row is at height 0"
}
