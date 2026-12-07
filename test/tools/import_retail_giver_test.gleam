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
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set
import gleam/string
import simplifile
import support/client_tables
import support/content_support
import support/retail_giver_support as support
import support/world_content_support
import tools/jabbithole_location.{Location, Page}
import tools/owned_test
import tools/retail_giver_import.{Counts, DryRun, Write}
import tools/retail_giver_spawn.{
  type Inputs, Crowd, Inputs, LeftOut, MapNotTiedToOneWorld, NoGroundRead, Plan,
  Quest, Stacked, Standing, Stands, Stored, TwoGiverCreatures, TwoPositions,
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
  // two quests, one given by each of the two creatures, join the one page and the one place: the
  // page does not say which creature stands, so both stand there, and the plan lists them as
  // two creatures of one name written at one place
  let one_each =
    Inputs(..scene, quests: [
      support.quest(),
      Quest(..support.quest(), id: support.second_quest_id, givers: [
        support.namesake,
      ]),
    ])
  let both_stand = plan_of(inputs: one_each)
  assert list.length(both_stand.stands) == 2
    as "each creature stands at the page's place for its own quest"
  assert retail_giver_spawn.namesakes(inputs: one_each, plan: both_stand).same_name
    == Stacked(
      places: 1,
      crowd: Crowd(creatures: [support.giver, support.namesake], quests: [
        support.quest_id,
        support.second_quest_id,
      ]),
      standings: [
        Standing(
          creature_id: support.giver,
          name: "Hollow Warden",
          world_id: support.world,
          x: support.page_x,
          z: support.page_z,
          quests: [support.quest_id],
          mark: None,
        ),
        Standing(
          creature_id: support.namesake,
          name: "Hollow Warden",
          world_id: support.world,
          x: support.page_x,
          z: support.page_z,
          quests: [support.second_quest_id],
          mark: None,
        ),
      ],
    )
    as "two creatures of one name at one place are the same-name stack, one standing each"
  // a creature of another name at the same place is a stack of other names, counted, not listed
  // with the same name
  let third =
    Inputs(
      ..one_each,
      quests: [
        Quest(..support.quest(), id: support.third_quest_id, givers: [
          support.second_anchor,
        ]),
        ..one_each.quests
      ],
      pages: [
        support.page(
          name: "Second Man",
          map: support.zone_name,
          x: support.page_x,
          z: support.page_z,
        ),
        ..one_each.pages
      ],
    )
  let three =
    retail_giver_spawn.namesakes(inputs: third, plan: plan_of(inputs: third))
  assert three.other_names.places == 1
    && three.other_names.crowd
    == Crowd(
      creatures: [support.second_anchor, support.giver, support.namesake],
      quests: [
        support.quest_id,
        support.second_quest_id,
        support.third_quest_id,
      ],
    )
    as "three creatures of two names at one place are one place of other names"
  assert three.vetting == three.same_name.crowd
    as "the vetting list holds the stacked creatures of one name, not those of other names"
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
  assert stand.location == first && stand.mark == Some(2)
    as "the stand is at the first location of the 2 the page lists, and is marked 2"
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

pub fn the_location_mark_of_a_stand_is_the_count_of_its_pages_locations_when_it_lists_more_than_one_test() -> Nil {
  use <- owned_test.run(60_000)
  // the mark of a count: none for one location, the count from two
  list.each(
    [#(1, None), #(2, Some(2)), #(4, Some(4)), #(82, Some(82))],
    fn(row) {
      assert retail_giver_spawn.location_mark(locations: row.0) == row.1
        as { "a page of " <> int.to_string(row.0) <> " locations" }
    },
  )
  let scene = support.inputs()
  let with_pages = fn(pages) {
    Inputs(..scene, pages: [support.anchor_page(), ..pages])
  }
  let two_quests =
    Inputs(..with_pages([support.giver_page_of(locations: 3)]), quests: [
      support.quest(),
      Quest(..support.quest(), id: support.second_quest_id),
    ])
  let apart =
    Page(..support.giver_second_page_of(locations: 3), locations: [
      Location(map: "ALDERWOOD", x: 350.0, z: 420.0),
      Location(map: "ALDERWOOD", x: 360.0, z: 420.0),
      Location(map: "ALDERWOOD", x: 370.0, z: 420.0),
    ])
  // each row: the inputs, then each stand's world, quests and mark, stated by hand
  let rows = [
    #(
      "a page of one location gives no mark",
      with_pages([support.giver_page_of(locations: 1)]),
      [#(support.world, [support.quest_id], None)],
    ),
    #(
      "a page of two locations, the least a mark takes, gives mark 2",
      with_pages([support.giver_page_of(locations: 2)]),
      [#(support.world, [support.quest_id], Some(2))],
    ),
    #(
      "a page of three locations gives mark 3",
      with_pages([support.giver_page_of(locations: 3)]),
      [#(support.world, [support.quest_id], Some(3))],
    ),
    #("two quests at one place are one stand with one mark", two_quests, [
      #(support.world, [support.quest_id, support.second_quest_id], Some(3)),
    ]),
    #(
      "a creature on two maps has a mark for each stand",
      support.two_maps(first: 3, second: 2),
      [
        #(support.world, [support.quest_id], Some(3)),
        #(support.second_world, [support.second_quest_id], Some(2)),
      ],
    ),
    #(
      "a creature on two maps has no mark on the stand of its one-location page",
      support.two_maps(first: 1, second: 4),
      [
        #(support.world, [support.quest_id], None),
        #(support.second_world, [support.second_quest_id], Some(4)),
      ],
    ),
    #(
      "two pages at one place with different counts give the first in the file's count",
      with_pages([
        support.giver_page_of(locations: 3),
        support.giver_second_page_of(locations: 5),
      ]),
      [#(support.world, [support.quest_id], Some(3))],
    ),
    #(
      "and the other order gives the other count",
      with_pages([
        support.giver_second_page_of(locations: 5),
        support.giver_page_of(locations: 3),
      ]),
      [#(support.world, [support.quest_id], Some(5))],
    ),
    #(
      "two pages at two places stand no one and mark none",
      with_pages([support.giver_page_of(locations: 3), apart]),
      [],
    ),
  ]
  list.each(rows, fn(row) {
    let plan = plan_of(inputs: row.1)
    let found =
      list.map(plan.stands, fn(stand) {
        #(
          stand.row.world_id,
          list.sort(stand.quests, by: int.compare),
          stand.mark,
        )
      })
      |> list.sort(by: fn(a, b) { int.compare(a.0, b.0) })
    assert found == row.2 as row.0
    list.each(row.2, fn(expected) {
      list.each(expected.1, fn(quest_id) {
        assert retail_giver_spawn.quest_mark(stands: plan.stands, quest_id:)
          == expected.2
          as { row.0 <> ": the mark of quest " <> int.to_string(quest_id) }
      })
    })
  })
  // the quest of the two places is left out, with no stand to mark
  let left =
    plan_of(inputs: with_pages([support.giver_page_of(locations: 3), apart]))
  assert left.outcomes
    == [LeftOut(quest_id: support.quest_id, why: TwoPositions)]
    as "the left-out quest has the reason and no stand"
  assert retail_giver_spawn.quest_mark(
      stands: left.stands,
      quest_id: support.quest_id,
    )
    == None
    as "and no mark"
}

pub fn the_import_report_counts_the_marked_and_the_unmarked_stands_of_a_done_run_test() -> Nil {
  use <- owned_test.run(60_000)
  let report_of = fn(inputs) {
    retail_giver_import.report(
      done: support.done_of(inputs:),
      list_all: False,
      dry_run: False,
    )
  }
  let stands_line = fn(report: String) {
    let assert Ok(line) =
      string.split(report, "\n")
      |> list.find(string.starts_with(_, "Stands: "))
      as "the report has its stands line"
    line
  }
  let mixed = report_of(support.mixed())
  assert stands_line(mixed)
    == "Stands: 3 rows of 3 creatures, each at the first location its page lists"
    as "the stands line counts the rows and the creatures, and not the marks"
  assert string.contains(
    mixed,
    "  - marked (a server guess, location 1 of N): 3 quests, 2 stands\n  - unmarked (the page lists one location): 2 quests, 1 stands\n",
  )
    as "two stands of a page of four locations are marked and the stand of a page of one is not, in the giver line"
  assert list.length(string.split(mixed, "(a server guess, location 1 of N)"))
    == 2
    as "and the split is printed once"
  let scene = report_of(support.inputs())
  assert stands_line(scene)
    == "Stands: 1 rows of 1 creatures, each at the first location its page lists"
    as "the scene's one-location page stands one row"
  assert string.contains(
    scene,
    "  - marked (a server guess, location 1 of N): 0 quests, 0 stands\n  - unmarked (the page lists one location): 1 quests, 1 stands\n",
  )
    as "and gives no marked stand"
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
      file: support.page_file,
      file_size: support.size_reader(text:),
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
      sql: "select count(*) from spawn where source = 'retail_record' and source_row is null and creature_id = 9611 and world_id = 7 and area_id = 700 and rotation_x = 0 and rotation_y = 0 and rotation_z = 0 and x = 300 and z = 400 and location_guess_of is null",
    )
    == 1
    as "the row has no source row, the tied world, the quest's zone, the page's place, yaw 0 and, its page listing one location, no mark"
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
      file: support.page_file,
      file_size: support.size_reader(text:),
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
      sql: "select count(*) from spawn where source = 'retail_record' and import_id is not null and retired_by_import is null",
    )
    == 1
    as "one active row"
  assert world_database_rows(database:) == world_database_before
    as "the rows of the world database are as they were"
}

pub fn a_creature_row_whose_unit_type_changed_is_replaced_on_a_rerun_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = support.planted()
  let scene = support.inputs()
  let text = support.file(pages: scene.pages)
  let run = fn(inputs: Inputs) {
    retail_giver_import.run(
      db: content_support.connect(database:),
      text:,
      file: support.page_file,
      file_size: support.size_reader(text:),
      context: support.context(inputs:),
      mode: Write(accept_smaller: False),
    )
  }
  let assert Ok(first) = run(scene) as "the first run finishes"
  assert first.counts
    == Counts(inserted: 1, changed: 0, retired: 0, unchanged: 0)
    as "the first run writes the giver's row"
  // the client's table now makes the giver a turret (Creature2 CreationTypeEnum 13): the row a
  // creature stands as carries unit type 13, and nothing else of it changes
  let assert Ok(giver) = dict.get(scene.creatures, support.giver)
    as "the fixture holds the giver"
  let turret =
    Inputs(
      ..scene,
      creatures: dict.insert(
        scene.creatures,
        support.giver,
        creature2.Creature2(..giver, creation_type_enum: 13),
      ),
    )
  let assert Ok(second) = run(turret) as "the second run finishes"
  assert second.counts
    == Counts(inserted: 0, changed: 1, retired: 0, unchanged: 0)
    as "a changed unit type changes the row, as a changed capture does"
  assert content_support.count(
      database:,
      sql: "select count(*) from spawn where source = 'retail_record' and retired_by_import is null and entity_type = 13",
    )
    == 1
    as "so the active row is the turret's"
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
      file: support.page_file,
      file_size: fn(_) { Ok(size + 1) },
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
      file: support.page_file,
      file_size: fn(_) { Ok(size) },
      context: support.context(inputs: scene),
      mode: DryRun,
    )
    as "a dry run over the same size is accepted"
  Nil
}

pub fn a_page_file_that_cannot_be_read_stops_the_run_with_the_read_error_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = support.planted()
  let scene = support.inputs()
  let text = support.file(pages: scene.pages)
  let before = retail_rows(database:)
  assert retail_giver_import.run(
      db: content_support.connect(database:),
      text:,
      file: support.page_file,
      file_size: fn(_) { Error(simplifile.Enoent) },
      context: support.context(inputs: scene),
      mode: Write(accept_smaller: False),
    )
    |> result_error
    == Ok(retail_giver_import.PageFileUnreadable(
      file: support.page_file,
      error: simplifile.Enoent,
    ))
    as "a file the size cannot be read of stops the run with the read error and the file's name, not as a changed file"
  assert retail_rows(database:) == before as "and nothing is written"
  assert string.contains(
    retail_giver_import.describe(
      failure: retail_giver_import.PageFileUnreadable(
        file: support.page_file,
        error: simplifile.Enoent,
      ),
    ),
    support.page_file,
  )
    as "the failure's text names the file"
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
    sql: "select count(*) from spawn where source = 'retail_record' and import_id is not null",
  )
}

fn world_database_rows(database database: String) -> Int {
  content_support.count(
    database:,
    sql: "select count(*) from spawn where source = 'world_database'",
  )
}

/// A run of the writer over this scene's pages and context on the database.
fn run_on(
  database database: String,
  scene scene: Inputs,
  mode mode: retail_giver_import.Mode,
) -> Result(retail_giver_import.Done, retail_giver_import.Failure) {
  let text = support.file(pages: scene.pages)
  retail_giver_import.run(
    db: content_support.connect(database:),
    text:,
    file: support.page_file,
    file_size: support.size_reader(text:),
    context: support.context(inputs: scene),
    mode:,
  )
}

/// The active rows of the import that hold this mark (`none` for no mark).
fn active_rows_marked(database database: String, mark mark: String) -> Int {
  content_support.count(
    database:,
    sql: "select count(*) from spawn where source = 'retail_record' and import_id is not null and retired_by_import is null and coalesce(location_guess_of::text, 'none') = '"
      <> mark
      <> "'",
  )
}

pub fn a_written_row_of_a_many_position_page_stores_its_location_count_and_a_one_position_row_stores_none_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = support.planted()
  let assert Ok(done) =
    run_on(
      database:,
      scene: support.mixed(),
      mode: Write(accept_smaller: False),
    )
    as "the run finishes"
  assert done.counts
    == Counts(inserted: 3, changed: 0, retired: 0, unchanged: 0)
    as "it writes the three stands"
  assert content_support.count(
      database:,
      sql: "select count(*) from spawn where source = 'retail_record' and creature_id in (9611, 9612) and location_guess_of = 4",
    )
    == 2
    as "the two rows of the page of four locations hold 4"
  assert content_support.count(
      database:,
      sql: "select count(*) from spawn where source = 'retail_record' and creature_id = 4148 and location_guess_of is null",
    )
    == 1
    as "the row of the page of one location holds none"
  assert content_support.count(
      database:,
      sql: "select count(*) from spawn where location_guess_of is not null",
    )
    == 2
    as "no other row holds a mark"
}

pub fn a_second_run_with_the_same_pages_leaves_every_marked_row_unchanged_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = support.planted()
  let scene = support.mixed()
  let assert Ok(_) =
    run_on(database:, scene:, mode: Write(accept_smaller: False))
    as "the first run finishes"
  assert active_rows_marked(database:, mark: "4") == 2
    as "the first run stored the mark of the two rows"
  let assert Ok(second) =
    run_on(database:, scene:, mode: Write(accept_smaller: False))
    as "the second run finishes: the read-size check counts the unchanged rows"
  assert second.counts
    == Counts(inserted: 0, changed: 0, retired: 0, unchanged: 3)
    as "the same pages write and retire nothing"
  assert active_rows_marked(database:, mark: "4") == 2
    && active_rows_marked(database:, mark: "none") == 1
    as "so the marked rows are as they were"
  assert retail_rows(database:) == 3 as "and no row was added"
}

pub fn a_changed_location_count_replaces_the_row_on_a_rerun_test() -> Nil {
  use <- owned_test.run(120_000)
  // each row: what it says, the locations the page lists in the first run and the second, whether
  // an earlier import's row is made to hold no mark between them, and the mark the active row
  // holds after
  let rows = [
    #("one location to three", 1, 3, False, "3"),
    #("three locations to one", 3, 1, False, "none"),
    #("three locations to five", 3, 5, False, "5"),
    #(
      "a row an earlier import left with no mark on a page of three",
      3,
      3,
      True,
      "3",
    ),
  ]
  list.each(rows, fn(row) {
    let database = support.planted()
    let scene = fn(locations) {
      Inputs(..support.inputs(), pages: [
        support.anchor_page(),
        support.giver_page_of(locations:),
      ])
    }
    let assert Ok(first) =
      run_on(database:, scene: scene(row.1), mode: Write(accept_smaller: False))
      as { row.0 <> ": the first run finishes" }
    assert first.counts
      == Counts(inserted: 1, changed: 0, retired: 0, unchanged: 0)
      as { row.0 <> ": the first run writes the row" }
    case row.3 {
      True ->
        content_support.change(
          database:,
          sql: "update spawn set location_guess_of = null where source = 'retail_record'",
        )
      False -> Nil
    }
    let assert Ok(second) =
      run_on(database:, scene: scene(row.2), mode: Write(accept_smaller: False))
      as { row.0 <> ": the second run finishes" }
    assert second.counts
      == Counts(inserted: 0, changed: 1, retired: 0, unchanged: 0)
      as { row.0 <> ": the row is replaced" }
    assert retail_rows(database:) == 2
      as { row.0 <> ": the old row stays, retired, beside the new one" }
    assert active_rows_marked(database:, mark: row.4) == 1
      as { row.0 <> ": the active row holds " <> row.4 }
  })
}

pub fn a_dry_run_writes_no_row_and_no_mark_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = support.planted()
  let before = retail_rows(database:)
  let assert Ok(done) = run_on(database:, scene: support.mixed(), mode: DryRun)
    as "the dry run finishes"
  assert done.counts
    == Counts(inserted: 3, changed: 0, retired: 0, unchanged: 0)
    && done.run == None
    as "it counts the rows it would write and records no run"
  let #(marked, _) = retail_giver_spawn.by_mark(stands: done.plan.stands)
  assert list.length(done.plan.stands) == 3 && list.length(marked) == 2
    as "two of the three stands are marked"
  assert retail_rows(database:) == before as "it writes no row"
  assert content_support.count(
      database:,
      sql: "select count(*) from spawn where location_guess_of is not null",
    )
    == 0
    as "so no row holds a mark"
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

pub fn the_namesake_list_counts_16_creatures_and_23_quests_standing_within_25_units_of_a_same_name_creature_test() -> Nil {
  use <- owned_test.run(600_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(world_content_support.present())
  use <- unitest.guard(support.jabbithole_present())
  let real = support.real()
  let namesakes =
    retail_giver_spawn.namesakes(inputs: real.inputs, plan: real.plan)
  assert list.length(namesakes.stored.creatures)
    == support.first_position_namesake_creatures
    as "the counted giver creatures stand within 25 units of a stored creature of their name, whether or not that creature gives a quest"
  assert list.length(namesakes.stored.quests)
    == support.first_position_namesake_quests
    as "and they give the counted quests"
  // the two the issue names: creature 48079 stands beside 48069, and 37872 beside a creature of
  // its name
  assert list.contains(namesakes.stored.creatures, 48_079)
    as "creature 48079, whose twin 48069 gives and receives no quest, is listed"
  assert list.contains(namesakes.stored.creatures, 37_872)
    as "creature 37872 is listed"
}

pub fn the_stacks_count_13_places_of_one_name_and_3_places_of_other_names_and_the_vetting_list_holds_38_creatures_test() -> Nil {
  use <- owned_test.run(600_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(world_content_support.present())
  use <- unitest.guard(support.jabbithole_present())
  let real = support.real()
  let namesakes =
    retail_giver_spawn.namesakes(inputs: real.inputs, plan: real.plan)
  let same = namesakes.same_name
  assert same.places == support.first_position_same_name_places
    as "the import writes the counted places with two or more creatures of one name"
  assert list.length(same.crowd.creatures)
    == support.first_position_same_name_creatures
    as "of the counted creatures"
  assert list.length(same.crowd.quests)
    == support.first_position_same_name_quests
    as "giving the counted quests"
  assert set.from_list(
      list.map(same.standings, fn(standing) { standing.creature_id }),
    )
    == set.from_list(same.crowd.creatures)
    as "each of them has a standing line"
  assert list.all(same.standings, fn(standing) {
    standing.name != "" && standing.quests != []
  })
    as "that names it and the quests it serves there"
  let other = namesakes.other_names
  assert other.places == support.first_position_other_name_places
    as "the import writes the counted places with creatures of different names"
  assert list.length(other.crowd.creatures)
    == support.first_position_other_name_creatures
    as "of the counted creatures"
  assert list.length(other.crowd.quests)
    == support.first_position_other_name_quests
    as "giving the counted quests"
  assert list.length(namesakes.vetting.creatures)
    == support.first_position_vetting_creatures
    as "the vetting list holds the stored namesakes and the stacked creatures of one name, once each"
  assert list.length(namesakes.vetting.quests)
    == support.first_position_vetting_quests
    as "with the counted quests"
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
  // the squares the load already read before the import: those of the world database's rows
  let read_before =
    world_content_support.stored_rows()
    |> list.filter_map(fn(row) { square_in_world(row:) })
    |> set.from_list
  let #(in_read, in_added) =
    list.partition(rows, fn(row) {
      case square_in_world(row:) {
        Ok(square) -> set.contains(read_before, square)
        Error(Nil) -> False
      }
    })
  assert list.length(in_read) == support.first_position_stands_in_read_squares
    as "the counted stands are in squares the load already reads"
  assert list.length(in_added) == support.first_position_stands_in_added_squares
    as "and the counted stands are in squares only the written rows stand in, whose ground files the load now reads too"
}

/// The world and area square (row and column) a spawn row stands in.
fn square_in_world(row row: spawn.Row) -> Result(#(Int, #(Int, Int)), Nil) {
  terrain.square_of(x: row.x, z: row.z)
  |> result.map(fn(square) { #(row.world_id, square) })
}

pub fn the_real_record_marks_103_quests_and_leaves_49_unmarked_test() -> Nil {
  use <- owned_test.run(600_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(world_content_support.present())
  use <- unitest.guard(support.jabbithole_present())
  let real = support.real()
  let standing =
    list.filter_map(real.plan.outcomes, fn(outcome) {
      case outcome {
        Stands(quest_id:, creature_id:) ->
          Ok(#(
            creature_id,
            retail_giver_spawn.quest_mark(stands: real.plan.stands, quest_id:),
          ))
        LeftOut(..) -> Error(Nil)
      }
    })
  let #(marked, unmarked) =
    list.partition(standing, fn(quest) { quest.1 != None })
  assert list.length(marked) == support.first_position_marked_quests
    as "the quests whose giver's page lists two or more locations are marked"
  assert list.length(unmarked) == support.first_position_unmarked_quests
    as "the quests whose giver's page lists one are not"
  let creatures_of = fn(quests: List(#(Int, option.Option(Int)))) {
    set.from_list(list.map(quests, fn(quest) { quest.0 }))
  }
  assert set.size(creatures_of(marked))
    == support.first_position_marked_creatures
    as "the marked quests have the counted giver creatures"
  assert set.size(creatures_of(unmarked))
    == support.first_position_unmarked_creatures
    as "the unmarked quests have the counted creatures"
  assert set.size(set.union(creatures_of(marked), creatures_of(unmarked)))
    == support.first_position_creatures
    as "which together are the counted 82, a creature standing on two maps in both"
  let #(marked_stands, unmarked_stands) =
    retail_giver_spawn.by_mark(stands: real.plan.stands)
  assert list.length(marked_stands) == support.first_position_marked_stands
    && list.length(unmarked_stands) == support.first_position_unmarked_stands
    as "the counted stands are marked and the rest are not"
  let counts =
    list.filter_map(marked_stands, fn(stand) {
      option.to_result(stand.mark, Nil)
    })
    |> list.sort(by: int.compare)
  assert list.first(counts) == Ok(support.first_position_least_locations)
    && list.last(counts) == Ok(support.first_position_most_locations)
    as "a mark counts from the least to the most locations of a page"
  let middle = list.length(counts) / 2
  assert list.take(list.drop(counts, middle - 1), 2)
    == [
      support.first_position_median_locations,
      support.first_position_median_locations,
    ]
    as "and the median of the 58 marks is the counted one"
}

pub fn every_marked_stand_of_the_real_record_carries_its_pages_location_count_test() -> Nil {
  use <- owned_test.run(600_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(world_content_support.present())
  use <- unitest.guard(support.jabbithole_present())
  let real = support.real()
  let database = support.real_written()
  let rows =
    content_support.psql(
      database:,
      sql: "select page_url || '|' || coalesce(location_guess_of::text, '') from spawn where source = 'retail_record' and import_id is not null and retired_by_import is null order by id",
    )
    |> string.split("\n")
    |> list.filter(fn(line) { line != "" })
  assert list.length(rows) == support.first_position_stands
    as "the real import wrote the counted stands"
  list.each(rows, fn(row) {
    let assert [url, stored] = string.split(row, "|") as "the row has two parts"
    let assert Ok(page) =
      list.find(real.inputs.pages, fn(page) { page.url == url })
      as { "the row's page " <> url <> " is in the record" }
    let wanted = case
      retail_giver_spawn.location_mark(locations: list.length(page.locations))
    {
      Some(count) -> int.to_string(count)
      None -> ""
    }
    assert stored == wanted
      as { "the row of " <> url <> " holds its page's location count" }
  })
  assert list.count(rows, fn(row) { !string.ends_with(row, "|") })
    == support.first_position_marked_stands
    as "and the counted rows hold a mark"
}
