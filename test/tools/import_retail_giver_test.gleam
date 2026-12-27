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
////   tied to a world by the client's MapZoneWorldJoin: MapZone names are map names, and a map
////   that joins exactly one world is tied to it.
//// - The spawn table (migration 0008): a row of a source other than `world_database` has no source
////   row, and `retail_record` is a content source. The table keeps no reason text (migration
////   0053), so the page address, the capture and the guessed facing are columns of the row, as
////   the retail drop list's page address and capture are (migration 0056).
//// - The retail drop import (`import_retail_drops_test`): a run records itself, retires the rows
////   it no longer produces or has changed, writes the rest in one transaction, and a second run of
////   the same input retires and writes nothing.
//// - The real join is counted over the local Jabbithole record, the client's Creature2, Quest2,
////   WorldZone, MapZone and MapZoneWorldJoin tables and the world database's spawn rows: 1,538 quests
////   have a creature giver and no giver with a stored row; the counts of those that stand and of
////   each reason for leaving one out are named in `retail_giver_support` (`first_position_*`). CI has the client and the world database but not Jabbithole, so
////   those tests run only where `GENESIS_JABBITHOLE_DIR` names the record.

import data/world/terrain_support
import genesis_prime/character/quest/click_objective
import genesis_prime/character/quest/kill_objective
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place
import genesis_prime/data/world/terrain
import genesis_prime/map/objective_spawn
import genesis_prime/root/content/terrain as content_terrain
import genesis_prime/shared/creature/creature_faction
import genesis_prime/shared/creature/creature_quest
import genesis_prime/shared/creature/spawn
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/order
import gleam/pair
import gleam/result
import gleam/set
import gleam/string
import shared/creature/spawn_support
import simplifile
import support/character_tables
import support/client_tables
import support/collect_placement_support as collect
import support/content_support
import support/retail_giver_support as support
import support/world_content_support
import tools/coverage/giver_class
import tools/import_retail_giver
import tools/jabbithole_location.{Location, Page}
import tools/owned_test
import tools/retail_giver_import.{Counts, DryRun, Write}
import tools/retail_giver_spawn.{
  type Inputs, type Why, AtItsCircle, Crowd, Inputs, Kill, LeftOut,
  MapNotTiedToOneWorld, Need, NoGroundRead, Plan, Quest, Receiver, Stacked,
  Standing, Stands, Stored, Talk, TwoGiverCreatures, TwoPositions, Use,
}
import unitest

fn plan_of(inputs inputs: Inputs) -> retail_giver_spawn.Plan {
  retail_giver_spawn.plan(inputs:)
}

fn stands_for_the_scene() -> List(retail_giver_spawn.Outcome) {
  [Stands(quest_id: support.quest_id, creature_id: support.giver)]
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

/// One row of the tie table: what it says, the worlds the client's join gives each map name
/// (trimmed and lower-cased), the zone name the quest has, whether the stored creature's row and
/// page stand beside the giver's map (what a tie by namesake would read), and the outcome: the
/// world the giver stands in, or why it is left out.
type Tie {
  Tie(
    says: String,
    maps: List(#(String, List(Int))),
    zone_name: String,
    namesake: Bool,
    expected: Result(Int, Why),
  )
}

pub fn a_map_is_tied_by_the_clients_join_only_when_it_joins_one_world_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows = [
    Tie(
      "a map that joins one world (Northern Wastes: MapZone 41, join row 40, world 1658) is tied to it",
      [#("alderwood", [1658])],
      "Alderwood",
      False,
      Ok(1658),
    ),
    Tie(
      "a name of four MapZones of one world (The Nexus Virtuality: MapZones 542, 544 to 546, join rows 514, 518 to 520) is the one world",
      [#("alderwood", [3460])],
      "Alderwood",
      False,
      Ok(3460),
    ),
    Tie(
      "a map that joins two worlds (Stormtalon's Lair: MapZone 19, join rows 18 and 116) is not tied",
      [#("alderwood", [382, 2147])],
      "Alderwood",
      False,
      Error(MapNotTiedToOneWorld),
    ),
    Tie(
      "a map name no MapZone has is not tied",
      [#("thornmere", [8])],
      "Alderwood",
      False,
      Error(MapNotTiedToOneWorld),
    ),
    Tie(
      "a MapZone with no join row (7 of the client's names have none) is not tied",
      [#("alderwood", [])],
      "Alderwood",
      False,
      Error(MapNotTiedToOneWorld),
    ),
    Tie(
      "a zone name in other case and with spaces round it names the map the join keys by its lower-case trimmed name",
      [#("alderwood", [7])],
      "  AlderWood ",
      False,
      Ok(7),
    ),
    Tie(
      "a stored namesake beside the page in world 7 is not read: the join's world 8 is the giver's (Strain Maw: namesake in 1061, MapZone 281 joins 1064)",
      [#("alderwood", [8])],
      "Alderwood",
      True,
      Ok(8),
    ),
    Tie(
      "the namesake's world is not read for a map that joins two worlds either",
      [#("alderwood", [7, 8])],
      "Alderwood",
      True,
      Error(MapNotTiedToOneWorld),
    ),
    Tie(
      "no stored creature of the giver's map at all: the join needs none (138 quests)",
      [#("alderwood", [7])],
      "Alderwood",
      False,
      Ok(7),
    ),
  ]
  list.each(rows, fn(row) {
    let scene = support.tied_to(scene: support.inputs(), maps: row.maps)
    let inputs =
      Inputs(
        ..scene,
        quests: [Quest(..support.quest(), zone_name: row.zone_name)],
        stored: case row.namesake {
          True -> scene.stored
          False -> []
        },
        pages: case row.namesake {
          True -> [support.anchor_page(), support.giver_page()]
          False -> [support.giver_page()]
        },
      )
    let plan = plan_of(inputs:)
    case row.expected {
      Ok(world_id) -> {
        assert plan.outcomes == stands_for_the_scene() as row.says
        let assert [stand] = plan.stands as row.says
        assert stand.row.world_id == world_id as row.says
      }
      Error(why) -> {
        assert plan == support.left_out(why:) as row.says
      }
    }
  })
}

pub fn the_ground_is_asked_for_only_the_worlds_of_maps_a_judged_quest_names_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene =
    support.tied_to(scene: support.inputs(), maps: [
      #("alderwood", [7]),
      #("thornmere", [8]),
      #("stormtalon's lair", [382, 2147]),
      #("elsewhere", [99]),
    ])
  let inputs =
    Inputs(..scene, quests: [
      // judged, on a map of one world
      support.quest(),
      // a giver with a stored row serves its quest, which no one judges
      Quest(
        id: support.second_quest_id,
        zone_id: support.second_zone,
        zone_name: support.second_zone_name,
        parent_names: [],
        creatures: [support.anchor],
      ),
      // judged, on a map of two worlds, where no stand can be tied
      Quest(
        id: support.third_quest_id,
        zone_id: 19,
        zone_name: "Stormtalon's Lair",
        parent_names: [],
        creatures: [support.giver],
      ),
    ])
  assert retail_giver_spawn.worlds(inputs:) == [support.world]
    as "the ground is read of the one world of a map a judged quest names, not of the worlds of every map"
}

pub fn the_map_names_of_the_clients_map_zones_give_the_worlds_their_join_rows_name_test() -> Nil {
  use <- owned_test.run(60_000)
  let names =
    dict.from_list([
      #(19, "Stormtalon's Lair"),
      #(20, "   "),
      #(21, ""),
      #(281, "Strain Maw"),
      #(542, "The Nexus Virtuality"),
      #(544, "the nexus virtuality "),
      #(545, " THE NEXUS VIRTUALITY"),
      #(546, "The Nexus Virtuality"),
      #(600, "A MapZone With No Join Row"),
    ])
  let joins = [
    #(19, 382),
    #(19, 2147),
    #(20, 5),
    #(21, 6),
    #(281, 1064),
    #(542, 3460),
    #(544, 3460),
    #(545, 3460),
    #(546, 3460),
    #(999, 7),
  ]
  assert retail_giver_spawn.map_worlds_of(map_names: names, joins:)
    == support.joined(maps: [
      #("stormtalon's lair", [382, 2147]),
      #("strain maw", [1064]),
      #("the nexus virtuality", [3460]),
    ])
    as "a name is trimmed and lower-cased; two rows of one MapZone give two worlds; four MapZones of one name and world give one; an empty name, a MapZone with no row and a row of no MapZone give nothing"
}

pub fn a_giver_name_matching_two_giver_creatures_in_the_zone_is_left_out_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene = support.inputs()
  // creatures 9611 and 9612 are both named Hollow Warden and both give the quest: the one page
  // joins to both, and the page does not say which stands
  let both =
    Inputs(..scene, quests: [
      Quest(..support.quest(), creatures: [support.giver, support.namesake]),
    ])
  assert plan_of(inputs: both) == support.left_out(why: TwoGiverCreatures)
    as "two giver creatures of the page's name leave the quest out"
  assert plan_of(inputs: scene).outcomes == stands_for_the_scene()
    as "the one giver of the name stands"
  // two givers of different names, of which one has a page on the quest's map, are one giver
  let other_name =
    Inputs(..scene, quests: [
      Quest(..support.quest(), creatures: [support.giver, support.second_anchor]),
    ])
  assert plan_of(inputs: other_name).outcomes == stands_for_the_scene()
    as "a second giver with no page on the map does not leave the quest out"
  // two quests, one given by each of the two creatures, join the one page and the one place: the
  // page does not say which creature stands, so both stand there, and the plan lists them as
  // two creatures of one name written at one place
  let one_each =
    Inputs(..scene, quests: [
      support.quest(),
      Quest(..support.quest(), id: support.second_quest_id, creatures: [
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
        Quest(..support.quest(), id: support.third_quest_id, creatures: [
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
  let two_pages = Inputs(..scene, pages: [support.giver_page(), apart])
  assert plan_of(inputs: two_pages) == support.left_out(why: TwoPositions)
    as "two pages of the name at two places leave the quest out"
  // two pages of the name whose first locations are one place are one position
  let again =
    Page(
      ..support.giver_page(),
      url: "http://www.jabbithole.com/npcs/hollow-warden-again-300",
    )
  let same_place =
    plan_of(inputs: Inputs(..scene, pages: [support.giver_page(), again]))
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
  let one_page = plan_of(inputs: Inputs(..scene, pages: [listed]))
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
      Stored(SpawnId(2), support.giver, entity_type, 99, 5.0, 0.0, 5.0),
      ..scene.stored
    ]
    assert plan_of(inputs: Inputs(..scene, stored:))
      == Plan(outcomes: [], needs: [], stands: [])
      as {
        "a stored row of unit type "
        <> string.inspect(entity_type)
        <> " serves the quest: no stand and no outcome"
      }
  })
}

pub fn a_giver_stored_only_inside_a_built_expedition_still_stands_outside_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene = support.inputs()
  // Fragment Zero (World 3180) stores Freight Supervisor Lola, who also stands at its transports.
  let inside =
    Inputs(..scene, stored: [
      Stored(SpawnId(2), support.giver, 0, 3180, 5.0, 0.0, 5.0),
      ..scene.stored
    ])
  assert plan_of(inputs: inside).outcomes == stands_for_the_scene()
    as "a row inside an expedition serves no quest outside it"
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
    == support.left_out(why: support.no_ground)
    as "a place with no chunk of ground leaves the quest out, not at height 0"
  assert plan_of(inputs: Inputs(..scene, grounds: dict.new()))
    == support.left_out(why: support.no_ground)
    as "a world with no ground read leaves it out too"
  // the client's join ties the map to world 1658 (Northern Wastes), whose ground no one read:
  // the map is tied, and the quest is left out for the want of ground, not stood at height 0
  let unread =
    Inputs(
      ..support.tied_to(scene:, maps: [#("alderwood", [1658])]),
      grounds: scene.grounds,
    )
  assert plan_of(inputs: unread)
    == support.left_out(why: NoGroundRead(
      world_id: 1658,
      x: support.page_x,
      z: support.page_z,
    ))
    as "a map the client ties to a world with no ground read leaves the quest out"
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

pub fn a_written_row_takes_the_unit_type_the_circle_placement_gives_its_creature_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene = support.inputs()
  let assert Ok(creature) = dict.get(scene.creatures, support.giver)
    as "the fixture holds the creature"
  // #(Creature2 CreationTypeEnum, the unit type the world database stores for such a creature:
  // its 10s as 10, its 11s as 11 and its 20s as 32)
  list.each([#(0, 0), #(10, 10), #(11, 11), #(20, 32)], fn(row) {
    let #(creation_type_enum, unit_type) = row
    let planted = creature2.Creature2(..creature, creation_type_enum:)
    let inputs =
      Inputs(
        ..scene,
        creatures: dict.insert(scene.creatures, support.giver, planted),
      )
    let assert [planned] = plan_of(inputs:).stands as "the giver stands"
    assert planned.row.entity_type == unit_type
      as { "a creature of creation type " <> int.to_string(creation_type_enum) }
  })
}

pub fn every_written_row_of_the_real_import_has_its_creatures_unit_type_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(world_content_support.present())
  use <- unitest.guard(support.jabbithole_present())
  let database = support.real_written()
  let written = support.written_ids(database:)
  let rows =
    content_support.stored_spawns(database:)
    |> list.filter(fn(row) { set.contains(written, row.id) })
  assert list.length(rows) == support.first_position_stands
    as "the real import wrote the counted stands"
  let tables = client_tables.with_content_tables()
  let wrong =
    list.filter_map(rows, fn(row) {
      let assert Ok(creature) =
        creature2.get(tables:, id: Creature2Id(row.creature_id))
        as "the client holds the creature of a written row"
      // the world database stores a creature's CreationTypeEnum as its unit type, but 18 as
      // 19 and 20 as 32
      let unit_type = case creature.creation_type_enum {
        18 -> 19
        20 -> 32
        number -> number
      }
      case row.entity_type == unit_type {
        True -> Error(Nil)
        False -> Ok(#(row.creature_id, row.entity_type, unit_type))
      }
    })
  assert wrong == []
    as "each written row has the unit type of its creature: #(creature, written, wanted)"
}

pub fn a_stand_of_the_real_record_beside_a_stored_namesake_stands_at_its_height_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(world_content_support.present())
  use <- unitest.guard(support.jabbithole_present())
  let real = support.real()
  // Creature2 71073 and 71301 "Professor Rhoda Wellspring": the page's first location is
  // (3757, -1251) in World 51, 1.2 units from the world database's row of her namesake
  // 61412, which stands at height -1108.519, 379 units under the terrain
  list.each([71_073, 71_301], fn(creature_id) {
    let assert [stand] =
      list.filter(real.plan.stands, fn(stand) {
        stand.row.creature_id == creature_id
      })
      as "she stands at one place"
    assert float.loosely_equals(stand.row.y, -1108.519, 0.01)
      as { "creature " <> int.to_string(creature_id) <> " at her height" }
    assert stand.at_namesake_height
  })
  assert list.count(real.plan.stands, fn(stand) { stand.at_namesake_height })
    == support.first_position_namesake_height_stands
    as "the counted stands take a stored namesake's height"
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
  let with_pages = fn(pages) { Inputs(..scene, pages: pages) }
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

// ---------------------------------------------------------------- the command

pub fn missing_ground_names_a_file_and_never_another_flag_test() -> Nil {
  use <- owned_test.run(60_000)
  // #(the arguments, what `--missing-ground` names)
  let rows = [
    #(["--list"], Ok(None)),
    #(["--missing-ground", "places.csv", "--list"], Ok(Some("places.csv"))),
    #(["--missing-ground"], Error(Nil)),
    #(["--missing-ground", "--list"], Error(Nil)),
  ]
  list.each(rows, fn(row) {
    assert import_retail_giver.missing_ground_file(arguments: row.0) == row.1
      as { string.join(row.0, " ") }
  })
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
  let assert Ok(third) = run([recaptured]) as "the third run finishes"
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

pub fn an_import_run_twice_writes_the_same_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene = support.inputs()
  // a giver, and a receiver of another quest that nothing else stands, at one more page
  let inputs =
    Inputs(
      ..scene,
      needs: [
        Need(
          role: Receiver,
          quest: Quest(
            ..support.quest(),
            id: support.second_quest_id,
            creatures: [
              support.second_anchor,
            ],
          ),
        ),
      ],
      pages: [
        support.page(
          name: "Second Man",
          map: support.zone_name,
          x: support.page_x,
          z: support.page_z,
        ),
        ..scene.pages
      ],
    )
  let database = support.planted()
  let assert Ok(first) =
    run_on(database:, scene: inputs, mode: Write(accept_smaller: False))
    as "the first run writes"
  assert first.counts
    == Counts(inserted: 2, changed: 0, retired: 0, unchanged: 0)
    as "the giver's row and the receiver's"
  let assert Ok(second) =
    run_on(database:, scene: inputs, mode: Write(accept_smaller: False))
    as "the second run writes"
  assert second.counts
    == Counts(inserted: 0, changed: 0, retired: 0, unchanged: 2)
    as "nothing is inserted, changed or retired: the rows the import wrote are not stored rows to it"
  assert second.plan == first.plan as "and the plan is the same"
  assert retail_rows(database:) == 2 as "two rows in all"
}

pub fn real_givers_of_farside_and_whitevale_stand_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(world_content_support.present())
  use <- unitest.guard(support.jabbithole_present())
  // Farside's quests are in zones 1412 and 1413, whose parent the retail maps name; Whitevale's
  // sub-zone quests are the same case; their ground is extracted for the listed places. Each
  // giver stands after the import: at a row written from its page, or at a client circle.
  let outcomes = support.real().plan.outcomes
  let after = content_support.stored_spawns(database: support.real_written())
  let units = list.append(after, placed_units(after))
  list.each([6149, 6156, 6160, 3930, 3939], fn(quest_id) {
    let assert Ok(creature_id) =
      list.find_map(outcomes, fn(outcome) {
        case outcome {
          Stands(quest_id: found, creature_id:)
            | AtItsCircle(quest_id: found, creature_id:, ..)
            if found == quest_id
          -> Ok(creature_id)
          _ -> Error(Nil)
        }
      })
      as { "the giver of quest " <> int.to_string(quest_id) <> " is placed" }
    assert list.any(units, fn(unit) { unit.creature_id == creature_id })
      as { "the giver of quest " <> int.to_string(quest_id) <> " stands" }
  })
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
  use <- owned_test.run(60_000)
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
      Inputs(..support.inputs(), pages: [support.giver_page_of(locations:)])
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

/// The rows of the import an earlier run wrote that stay active, and those a run retired.
fn active_rows(database database: String, in_world world_id: Int) -> Int {
  content_support.count(
    database:,
    sql: "select count(*) from spawn where source = 'retail_record' and import_id is not null and retired_by_import is null and world_id = "
      <> int.to_string(world_id),
  )
}

fn retired_rows(database database: String, in_world world_id: Int) -> Int {
  content_support.count(
    database:,
    sql: "select count(*) from spawn where source = 'retail_record' and import_id is not null and retired_by_import is not null and world_id = "
      <> int.to_string(world_id),
  )
}

/// The scene where a stored creature's row and page stand beside the giver's map, which a tie by
/// namesake read: its world is the one the client's join gives, as in the real record's 20 maps
/// the two agree on.
fn with_namesake() -> Inputs {
  let scene = support.inputs()
  Inputs(..scene, pages: [support.anchor_page(), support.giver_page()])
}

pub fn a_rerun_over_rows_a_namesake_tie_placed_retires_and_writes_nothing_when_the_join_gives_the_same_place_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = support.planted()
  let assert Ok(first) =
    run_on(
      database:,
      scene: with_namesake(),
      mode: Write(accept_smaller: False),
    )
    as "the first run, where the namesake and the join agree, finishes"
  assert first.counts
    == Counts(inserted: 1, changed: 0, retired: 0, unchanged: 0)
    as "it writes the giver's row in world 7"
  // the same stand with no namesake page in the file: the join alone gives world 7 and the place
  let assert Ok(second) =
    run_on(
      database:,
      scene: support.inputs(),
      mode: Write(accept_smaller: False),
    )
    as "the second run finishes"
  assert second.counts
    == Counts(inserted: 0, changed: 0, retired: 0, unchanged: 1)
    as "the join's stand is the row already written: nothing is retired or written"
  assert active_rows(database:, in_world: 7) == 1
    && retired_rows(database:, in_world: 7) == 0
    as "the row is active in world 7 and none is retired"
}

pub fn a_stand_the_join_puts_in_another_world_retires_the_old_row_and_writes_one_new_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = support.planted()
  let assert Ok(_) =
    run_on(
      database:,
      scene: with_namesake(),
      mode: Write(accept_smaller: False),
    )
    as "the first run writes the giver's row in world 7"
  // the namesake's row and page still say world 7; the client's join says world 8 (Strain Maw:
  // namesake in 1061, join 1064)
  let moved =
    support.tied_to(scene: with_namesake(), maps: [#("alderwood", [8])])
  let assert Ok(second) =
    run_on(database:, scene: moved, mode: Write(accept_smaller: False))
    as "the second run finishes"
  assert second.counts
    == Counts(inserted: 1, changed: 0, retired: 1, unchanged: 0)
    as "the row of world 7 is retired and one row of world 8 is written"
  assert active_rows(database:, in_world: 8) == 1
    && active_rows(database:, in_world: 7) == 0
    && retired_rows(database:, in_world: 7) == 1
    as "so the giver has one active row, in world 8, and the old one stays, retired"
  assert content_support.count(
      database:,
      sql: "select count(*) from spawn where source = 'retail_record' and import_id is not null and retired_by_import is null",
    )
    == 1
    as "and no active duplicate"
}

pub fn a_run_over_a_table_with_no_stored_row_stops_and_says_why_the_giver_would_look_unserved_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = support.planted()
  content_support.change(database:, sql: "delete from spawn")
  assert run_on(
      database:,
      scene: support.inputs(),
      mode: Write(accept_smaller: False),
    )
    |> result_error
    == Ok(retail_giver_import.NoStoredSpawns)
    as "a table with no row the import did not write stops the run"
  assert retail_giver_import.describe(
      failure: retail_giver_import.NoStoredSpawns,
    )
    == "the spawn table holds no row the import did not write, so every quest giver would look unserved and be written beside the one the world database stands: run tools/import_world_data first; nothing was written"
    as "the sentence gives the reason the refusal still holds, not a map tie"
}

// ---------------------------------------------------------------- the real record

pub fn the_join_stands_the_counted_quests_of_the_counted_giver_creatures_test() -> Nil {
  use <- owned_test.run(60_000)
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
        AtItsCircle(..) | LeftOut(..) -> Error(Nil)
      }
    })
    |> set.from_list
  assert set.size(creatures) == support.first_position_creatures
    as "the standing quests have the counted giver creatures"
  assert list.length(real.plan.stands) == support.first_position_stands
    as "which stand at the counted places, a creature that gives quests on two maps standing on each"
}

pub fn the_stands_of_the_real_record_are_in_the_worlds_the_clients_join_gives_their_maps_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(world_content_support.present())
  use <- unitest.guard(support.jabbithole_present())
  let real = support.real()
  let counted =
    list.group(real.plan.stands, fn(stand) { stand.row.world_id })
    |> dict.to_list
    |> list.map(fn(entry) { #(entry.0, list.length(entry.1)) })
    |> list.sort(by: fn(one, other) { int.compare(one.0, other.0) })
  // the seven worlds the stands were in before the join keep theirs, so no row moves; the ground
  // files of the other worlds add the stands in those
  let #(in_known_worlds, in_newly_tied_worlds) =
    list.partition(counted, fn(entry) {
      list.key_find(support.first_position_stands_by_world, entry.0)
      != Error(Nil)
    })
  assert in_known_worlds == support.first_position_stands_by_world
    as "the stands in the seven worlds are the counted ones in each"
  assert in_newly_tied_worlds == support.newly_tied_stands_by_world
    as "the other stands are the counted ones in the worlds the client's join tied"
  list.each(real.plan.stands, fn(stand) {
    let map = string.lowercase(string.trim(stand.location.map))
    assert dict.get(real.inputs.map_worlds, map)
      == Ok(set.from_list([stand.row.world_id]))
      as {
        "the stand of creature "
        <> int.to_string(stand.row.creature_id)
        <> " is in the one world the client's join gives its map "
        <> map
      }
  })
}

pub fn the_quests_the_join_ties_to_worlds_no_stand_was_in_are_counted_by_world_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(world_content_support.present())
  use <- unitest.guard(support.jabbithole_present())
  let real = support.real()
  // a giver quest stands at its stand's world, or waits for the ground of the world it names
  let worlds =
    list.filter_map(real.plan.outcomes, fn(outcome) {
      case outcome {
        Stands(quest_id:, ..) ->
          list.find(real.plan.stands, fn(stand) {
            list.contains(stand.quests, quest_id)
          })
          |> result.map(fn(stand) { stand.row.world_id })
        LeftOut(why: NoGroundRead(world_id:, ..), ..) -> Ok(world_id)
        AtItsCircle(..) | LeftOut(..) -> Error(Nil)
      }
    })
  let by_world =
    list.group(worlds, fn(world_id) { world_id })
    |> dict.to_list
    |> list.map(fn(entry) { #(entry.0, list.length(entry.1)) })
    |> list.filter(fn(entry) {
      list.key_find(support.first_position_stands_by_world, entry.0)
      == Error(Nil)
    })
    |> list.sort(by: fn(one, other) { int.compare(one.0, other.0) })
  assert by_world == support.newly_tied_quests_by_world
    as "the giver quests of the worlds no stored namesake tied a map to, by world"
}

pub fn the_coverage_run_prints_the_counts_of_the_join_over_the_real_record_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(world_content_support.present())
  use <- unitest.guard(support.jabbithole_present())
  let rendered = giver_class.render(plan: support.real().plan)
  let counts = support.first_position_counts
  list.each(
    [
      #(giver_class.standing_label(mark: None), counts.standing),
      #(giver_class.at_its_circle_label, counts.at_its_circle),
      #(
        giver_class.reason_label(why: MapNotTiedToOneWorld),
        counts.map_not_tied,
      ),
      #(giver_class.reason_label(why: support.no_ground), counts.no_ground_read),
    ],
    fn(entry) {
      assert string.contains(
        rendered,
        "- " <> entry.0 <> ": " <> int.to_string(entry.1) <> " quests",
      )
        as { "the coverage prints " <> entry.0 <> " with the counted quests" }
    },
  )
}

pub fn a_need_a_click_or_kill_circle_serves_gets_no_retail_row_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(world_content_support.present())
  let context = support.real_context()
  let database = world_content_support.imported_database()
  let assert Ok(load) = context.load(content_support.connect(database:))
    as "the content rows of the placement read"
  let assert Ok(circled) =
    load.circles(content_support.stored_spawns(database:))
    as "the placement is made"
  // #(what, Quest2 id, the part, a creature of the part that this kind of circle alone places).
  // No part is served by a checklist, choice or collect circle alone over these tables.
  let rows = [
    #("a click circle (Creature2 22115)", 4828, Use(7778), 22_115),
    #("a kill circle (Creature2 51440)", 6591, Talk(10_523), 51_440),
  ]
  list.each(rows, fn(row) {
    let #(what, quest_id, role, creature_id) = row
    let assert Ok(need) =
      list.find(context.needs, fn(need) {
        need.quest.id == quest_id && need.role == role
      })
      as { what <> ": the tables give the need" }
    assert list.contains(need.quest.creatures, creature_id)
      as { what <> ": it names the creature" }
    let quest =
      Quest(
        id: quest_id,
        zone_id: support.zone,
        zone_name: support.zone_name,
        parent_names: [],
        creatures: [creature_id],
      )
    let scene =
      Inputs(
        ..support.inputs(),
        quests: [],
        needs: [Need(role:, quest:)],
        creatures: context.creatures,
        names: dict.from_list([#(creature_id, "Hollow Warden")]),
        looks: context.looks,
      )
    assert list.length(plan_of(inputs: scene).stands) == 1
      as { what <> ": with no circle the page stands it" }
    assert plan_of(inputs: Inputs(..scene, circled:)).needs == []
      as { what <> ": the circle serves it, so it gets no row" }
  })
}

pub fn the_namesake_list_counts_the_creatures_and_quests_standing_within_25_units_of_a_same_name_creature_test() -> Nil {
  use <- owned_test.run(60_000)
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
  // the two the issue names: creature 48079 stands beside 48069; 37872, whose page's place is
  // beside a creature of its name, stands at its circle
  assert list.contains(namesakes.stored.creatures, 48_079)
    as "creature 48079, whose twin 48069 gives and receives no quest, is listed"
  assert !list.contains(namesakes.stored.creatures, 37_872)
    as "creature 37872, which a circle of World 1061 places, gets no row and is not listed"
}

pub fn the_stacks_count_the_places_of_one_name_and_of_other_names_and_the_vetting_list_test() -> Nil {
  use <- owned_test.run(60_000)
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
  use <- owned_test.run(60_000)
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
  list.each(real.plan.stands, fn(stand) {
    let row = stand.row
    let assert Ok(ground) = dict.get(grounds, row.world_id)
      as "the load holds a ground for the row's world"
    let assert Ok(height) = terrain.height_at(ground:, x: row.x, z: row.z)
      as "the row's place has a ground chunk"
    assert stand.at_namesake_height
      || float.loosely_equals(row.y, height, tolerating: 0.001)
      as "and the row holds its height, but for a stored namesake's"
  })
  assert list.all(rows, fn(row) { row.y != 0.0 }) as "no row is at height 0"
  // the squares the load already read before the import: those of the world database's rows
  let read_before =
    real.stored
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

pub fn the_real_record_marks_the_counted_quests_and_leaves_the_rest_unmarked_test() -> Nil {
  use <- owned_test.run(60_000)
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
        AtItsCircle(..) | LeftOut(..) -> Error(Nil)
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
    as "which together are the counted creatures, a creature standing on two maps in both"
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
  // the marked stands are an even count, and the two marks in the middle are the same
  assert list.drop(counts, list.length(counts) / 2 - 1) |> list.take(2)
    == [
      support.first_position_median_locations,
      support.first_position_median_locations,
    ]
    as "and the median of the marks is the counted one"
}

pub fn the_creatures_that_only_call_are_the_ones_listed_and_each_quest_they_give_is_called_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.every_table()
  let creatures =
    creature2.all(tables)
    |> list.map(fn(creature) { #(creature.id, creature) })
    |> dict.from_list
  let calls = retail_giver_import.calls_that_ring(tables:)
  let found = retail_giver_spawn.call_only(creatures:, calls:)
  // Creature2 rows with their notes (`description`). A new match shows here first.
  let listed = [
    #(11_285, "Deradune - 2 - Quest Giver - Tongo Sepp - Comm Call Quest Giver"),
    #(18_743, "Sergeant Kara - Galeras - Tract 4 - Comm.Call Only (No Spawn)"),
    #(20_395, "Galeras - 1 - Q5101 - Quest Giver - Corporal Zeke - No Spawn"),
    #(20_757, "Q4795 - Sergeant Kara - Galeras T2 (Comm Giver Only)"),
    #(20_759, "Q4794 - Sergeant Kara - Galeras T2 (Comm Giver Only)"),
    #(20_999, "Avra Darkos - Whitevale - Tract 1 - Comm Only - Quest Giver"),
    #(
      21_658,
      "Black Hoods Secret Agent - Quest Giver - Whitevale Tract 1 COMM ONLY Q5263",
    ),
    #(21_806, "Q4956 - Sergeant Kara - Galeras T2 (Comm Giver Only)"),
    #(
      22_127,
      "Q4798 - Sergeant Kara - Galeras - Tract 2 - Quest Giver - No Spawn",
    ),
    #(
      23_998,
      "Deradune - 2 - Quest Giver - Q5509 - Lord Voricus (NoSpawn) - Tall Rock Point",
    ),
    #(25_088, "Auroria - 1 - Quest NPC - Director Kalea - Comm-Only - CCH"),
    #(25_779, "[SK] Dorian Walker - Comm Calls"),
    #(25_781, "[SK] Artemis Zin - Comm Calls"),
    #(
      25_811,
      "Q5822 - Mondo Zax - Deradune - Tract 2 - Hillscourge (NoSpawn Quest Giver)",
    ),
    #(26_779, "Auroria - 2 - Q6005 - Vectra - Comm Call - Quest Giver - TWH"),
    #(27_215, "Auroria - 2 - Doodad - Comm Call - Q3904 - TWH"),
    #(29_696, "Commander Durek - Wilderrun Q6384 - Quest Giver Comm Call"),
    #(
      31_534,
      "Q6627 - Arwick Redleaf - Celestion - Tract 1 (Quest Giver) (NoSpawn)",
    ),
    #(
      31_918,
      "Guardian Zelcon - Mechari Female - Quest Giver Comm Call Only - Ellevar T1E3 - KLW",
    ),
    #(37_434, "Axis Pheydra - Stormtalon - e145 - Comm Call NPC"),
    #(39_809, "Avra Darkos - Kel Voreth - Comm Call NPC"),
    #(39_831, "Toric Antevian - Kel Voreth - Comm Call NPC"),
    #(
      45_306,
      "Deradune - 3 - Quest NPC - Gravewatcher Drakuz - Leviathan's Rest - Communicator Only",
    ),
    #(48_664, "Drusera Instances - Quest Giver (Comm Only) - Drusera - GLA"),
    #(49_505, "[TS] e166 - Spirit-Mother Selene's Echo - Comm Calls"),
    #(
      54_073,
      "Harmonious Elder Com call - Balancing Act Quest Giver - Grimvault 3.4 - RVN",
    ),
    #(
      56_354,
      "Toric Antevian - Auroria - Q9227 - Quest Giver - NOT Spawned In World",
    ),
    #(
      57_062,
      "Housing of the Future - Protostar Housing Specialist - QG Comm Call - CM1",
    ),
    #(
      59_724,
      "Housing of the Future - Protostar Housing Specialist - QG Comm Call - CM1",
    ),
    #(59_878, "Nerissa Artan - COMM ONLY Quest NPC - Grimvault - T1E3 - MLB1"),
    #(
      59_879,
      "Ashella Sunfell - COMM ONLY Quest NPC - Grimvault T1E3 - MLB1/CSC1",
    ),
    #(
      59_954,
      "Doctor Claremont - COMM ONLY - Quest NPC - Dominion Camp - Grimvault T3E2 - MLB7",
    ),
    #(
      59_955,
      "Professor Morrison - COMM ONLY Quest NPC - Exiles Camp - Grimvault T3E2 - MLB7",
    ),
    #(
      65_328,
      "Commander Kriton - Quest Giver NPC - COMM ONLY - Grimvault T4E3 - MLB9",
    ),
    #(69_953, "Tour Guide Jakke - Comm Call Only - Quest Giver Q5312 - KLW"),
    #(69_954, "Tour Guide Aexa - Comm Call Only - Quest Giver Q9878 - KLW/KDM"),
    #(
      73_090,
      "Genesis Key Questline - Quest Giver (Comm Only) - Drusera - HCon",
    ),
    #(75_757, "The Caretaker - Eldan Gauntlets - CommCall - KDM"),
  ]
  assert list.sort(set.to_list(found), int.compare)
    == list.map(listed, fn(row) { row.0 })
  list.each(listed, fn(row) {
    let #(id, note) = row
    let assert Ok(creature) = dict.get(creatures, id) as note
    assert string.trim(creature.description) == note
    assert list.all(
      creature_quest.distinct_given_quest_ids(creature),
      fn(quest) { set.contains(calls, #(quest, id)) },
    )
      as { note <> ": each quest starts by its call" }
  })
  // Creature2 24627 says "comm call Quest Giver" and gives 5650 and 7015 by its call, but no
  // CommunicatorMessages row delivers its third quest, 7016, so it stands. 64826 says "COMMS
  // ONLY" and its quest 9632 lacks the flag a call needs, so its call never rings.
  assert !set.contains(calls, #(7016, 24_627))
    && !set.contains(calls, #(9632, 64_826))
}

pub fn every_quest_with_a_way_to_start_keeps_one_when_the_callers_get_no_row_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(world_content_support.present())
  use <- unitest.guard(support.jabbithole_present())
  let real = support.real()
  let calls =
    retail_giver_import.calls_that_ring(tables: client_tables.every_table())
  let called = set.map(calls, pair.first)
  let has_a_way = fn(plan: retail_giver_spawn.Plan) {
    list.filter_map(plan.outcomes, fn(outcome) {
      case outcome {
        Stands(quest_id:, ..) | AtItsCircle(quest_id:, ..) -> Ok(quest_id)
        LeftOut(..) -> Error(Nil)
      }
    })
    |> set.from_list
    |> set.union(called)
  }
  let before =
    has_a_way(plan_of(inputs: Inputs(..real.inputs, call_only: set.new())))
  assert set.difference(from: before, minus: has_a_way(real.plan)) == set.new()
    as "no quest loses its only way to start"
}

/// The units the load's placement stands beside these stored rows. No ground is read: it moves
/// a unit's height, never its id.
fn placed_units(stored: List(spawn.Row)) -> List(spawn.Row) {
  objective_spawn.place(
    tables: client_tables.with_content_tables(),
    stored:,
    factions: creature_faction.none(),
    kinds: spawn_support.turret_kinds(),
    kills: content_support.objective_ids(table: kill_objective.table),
    clicks: content_support.objective_ids(table: click_objective.table),
    grounds: dict.new(),
  )
  |> objective_spawn.rows_of
}

/// QuestObjective 18830 and 18842 count Creature2 28736, the Veteran Selene, at marker 43969 in
/// World 1271, and TargetGroup 3211, which the dungeon's PublicEventObjective 492 counts, holds
/// her and 28735, the Normal one, whom World 1271 stores.
pub fn a_boss_whose_other_version_is_stored_is_settled_so_the_import_writes_her_no_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let placed =
    objective_spawn.place(
      tables:,
      stored: [
        collect.stored(tables:, id: 5, creature_id: 28_735, world_id: 1271),
      ],
      factions: creature_faction.none(),
      kinds: spawn_support.turret_kinds(),
      kills: set.new(),
      clicks: set.new(),
      grounds: dict.new(),
    )
  let veteran = #(1271, 28_736)
  assert !set.contains(creatures_in(objective_spawn.rows_of(placed)), veteran)
    as "no circle stands the Veteran beside the Normal one"
  assert set.contains(retail_giver_import.settled_pairs(placed:), veteran)
    as "and the import leaves her to the Normal one too"
}

/// The world and creature of each of these spawn rows.
fn creatures_in(rows: List(spawn.Row)) -> set.Set(#(Int, Int)) {
  set.from_list(list.map(rows, fn(row) { #(row.world_id, row.creature_id) }))
}

/// The (world, creature) pairs that have a unit over these spawn rows: the rows' own and the
/// ones the load's placement stands beside them.
fn units_over(rows: List(spawn.Row)) -> set.Set(#(Int, Int)) {
  creatures_in(list.append(rows, placed_units(rows)))
}

pub fn every_giver_at_its_circle_and_every_served_need_has_a_unit_after_the_import_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(world_content_support.present())
  use <- unitest.guard(support.jabbithole_present())
  let real = support.real()
  let units =
    units_over(content_support.stored_spawns(database: support.real_written()))
  // Quest2 6433 is given by Creature2 29951 and 6443 by 29953 (questIdGiven), both in World
  // 1421. A sibling creature receives the same quests (44222, 44223) and gets a retail row.
  list.each([#(6433, 29_951), #(6443, 29_953)], fn(quest) {
    assert set.contains(units, #(1421, quest.1))
      as { "the giver of quest " <> int.to_string(quest.0) <> " has a unit" }
  })
  let without_a_giver =
    list.filter_map(real.plan.outcomes, fn(outcome) {
      case outcome {
        AtItsCircle(quest_id:, creature_id:, world_id:) ->
          case set.contains(units, #(world_id, creature_id)) {
            True -> Error(Nil)
            False -> Ok(#(quest_id, creature_id))
          }
        Stands(..) | LeftOut(..) -> Error(Nil)
      }
    })
  assert without_a_giver == []
    as "each giver left to its circle has a unit in its page's world"
  // a need the plan has no outcome for is one it calls served
  let judged =
    set.from_list(
      list.map(real.plan.needs, fn(need) { #(need.outcome.quest_id, need.role) }),
    )
  let creatures = set.map(units, pair.second)
  let without_a_creature =
    list.filter_map(real.inputs.needs, fn(need) {
      let served = !set.contains(judged, #(need.quest.id, need.role))
      let has_unit = list.any(need.quest.creatures, set.contains(creatures, _))
      case served && !has_unit {
        True -> Ok(#(need.quest.id, need.role))
        False -> Error(Nil)
      }
    })
  // The three count Creature2 28736, the Veteran Selene, who is left to the stored Normal one
  // (`settled_pairs`); `dungeon_event` states them as a gap.
  assert without_a_creature
    == [#(9346, Kill(17_828)), #(9849, Kill(18_830)), #(9850, Kill(18_842))]
    as "each other need the import calls served has a creature with a unit"
}

pub fn the_written_rows_take_no_circle_creature_out_of_its_world_and_fill_the_worlds_they_open_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(world_content_support.present())
  use <- unitest.guard(support.jabbithole_present())
  let database = support.real_written()
  let written = support.written_ids(database:)
  let after = content_support.stored_spawns(database:)
  let #(givers, before) =
    list.partition(after, fn(row) { set.contains(written, row.id) })
  // What the circles would place in the worlds the rows open, with no row of the import's: a
  // row of no creature in each serves the world and stands nothing.
  let assert [any, ..] = before as "the world database stands rows"
  let without =
    creatures_in(
      placed_units(list.append(
        before,
        list.map(support.first_position_opened_worlds, fn(world_id) {
          spawn.Row(..any, id: SpawnId(0), creature_id: 0, world_id:)
        }),
      )),
    )
  let taken =
    set.difference(from: without, minus: units_over(after))
    |> set.to_list
    |> list.sort(fn(one, other) {
      int.compare(one.0, other.0)
      |> order.break_tie(int.compare(one.1, other.1))
    })
  assert taken == []
    as "a creature a circle places in a world still has a unit there"
  let opened_worlds =
    set.difference(
      from: spawn_support.creature_worlds(rows: givers),
      minus: spawn_support.creature_worlds(rows: before),
    )
  assert opened_worlds == set.from_list(support.first_position_opened_worlds)
    as "the written rows are the first stored spawns of the counted worlds"
  // A written row opens a world no stored spawn was in to the units the placement stands only
  // beside a stored one.
  let by_id = fn(rows: List(spawn.Row)) {
    placed_units(rows)
    |> list.map(fn(row) { #(row.id, row.world_id) })
    |> dict.from_list
  }
  let opened = dict.drop(by_id(after), dict.keys(by_id(before)))
  assert dict.size(opened) == support.first_position_opened_units
    as "the counted units are placed that were not before the import"
  assert set.is_subset(set.from_list(dict.values(opened)), of: opened_worlds)
    as "each of them in one of those worlds, so no other world gains a unit"
}

pub fn every_marked_stand_of_the_real_record_carries_its_pages_location_count_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(world_content_support.present())
  use <- unitest.guard(support.jabbithole_present())
  let assert Ok(pages) =
    jabbithole_location.read(text: support.jabbithole_text())
    as "the record is read"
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
    let assert Ok(page) = list.find(pages, fn(page) { page.url == url })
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
