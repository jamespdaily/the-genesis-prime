//// Where a quest's creatures stand by the retail record (`tools/retail_giver_spawn`): a giver
//// found on its parent zone's map, and the receivers and kill, talk and use targets nothing
//// else stands. The scene is `support/retail_giver_support`'s. Expected values come from these
//// places.
//// - The client's WorldZone.parentZoneId names the zone above a zone (zones 1412 and 1413 have
////   parent 936, "Farside", the retail map's name). Matching a parent's name, and the nearest
////   zone with a page winning, are the server's choices, as the rows' retail mark states.
//// - The client says who receives a quest (Creature2 `questIdReceive00` to 24) and what a
////   kill, talk or use objective names (QuestObjective types 2, 8 and 16, 3 and 12).
//// - A client circle places a creature better than a retail page does, so a giver a circle
////   places in its page's world, and a need a circle serves in any world, get no row. Which
////   circles place what is the server's own placement, given to the rule as sets of (world,
////   creature).

import genesis_prime/data/table/loader/store
import gleam/dict
import gleam/int
import gleam/list
import gleam/set.{type Set}
import support/retail_giver_support as support
import tools/owned_test
import tools/retail_giver_spawn.{
  type Inputs, type Need, type Role, AtItsCircle, Inputs, Kill, LeftOut, Need,
  NeedOutcome, NoGroundRead, Plan, Quest, Receiver, Stands, Stored, Talk,
  TwoGiverCreatures, TwoPositions, Use,
}

fn plan_of(inputs inputs: Inputs) -> retail_giver_spawn.Plan {
  retail_giver_spawn.plan(inputs:)
}

/// The scene's quest in a zone of this name under the zone "Alderwood".
fn under_alderwood(zone_name zone_name: String) -> retail_giver_spawn.Quest {
  Quest(..support.quest(), zone_name:, parent_names: [support.zone_name])
}

pub fn a_giver_on_its_parent_zones_map_stands_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene = support.inputs()
  // the quest's zone is no map's name, or has no name at all: its parent's map holds the page
  list.each(["Alderwood Surface", ""], fn(zone_name) {
    let inputs = Inputs(..scene, quests: [under_alderwood(zone_name:)])
    let plan = plan_of(inputs:)
    assert plan.outcomes
      == [Stands(quest_id: support.quest_id, creature_id: support.giver)]
      as { "the giver of a quest of zone '" <> zone_name <> "' stands" }
    let assert [stand] = plan.stands as "at one place"
    assert stand.row.world_id == support.world
      && stand.row.area_id == support.zone
      as "in the world of the parent's map, in the quest's own zone"
    assert retail_giver_spawn.worlds(inputs:) == [support.world]
      as "the ground of the parent map's world is read"
  })
  // a zone above the parent counts as well
  let grandchild =
    Quest(..support.quest(), zone_name: "Alderwood Caves", parent_names: [
      "Alderwood Deeps",
      support.zone_name,
    ])
  assert plan_of(inputs: Inputs(..scene, quests: [grandchild])).outcomes
    == [Stands(quest_id: support.quest_id, creature_id: support.giver)]
    as "the second zone above holds the page"
  let nameless = Quest(..support.quest(), zone_name: "", parent_names: [""])
  assert plan_of(inputs: Inputs(..scene, quests: [nameless]))
    == support.left_out(why: retail_giver_spawn.NoZoneName)
    as "no zone of the chain has a name"
}

pub fn the_nearest_zone_with_a_page_wins_over_its_parent_test() -> Nil {
  use <- owned_test.run(60_000)
  // the giver has a page on the maps of worlds 8 ("Thornmere") and 7 ("Alderwood")
  let scene = support.two_maps(first: 1, second: 1)
  // the quest's own zone is no map's name: of the two zones above it that are, the nearer wins
  let nephew =
    Quest(..support.quest(), zone_name: "Alderwood Caves", parent_names: [
      support.second_zone_name,
      support.zone_name,
    ])
  let assert [nearer] =
    plan_of(inputs: Inputs(..scene, quests: [nephew])).stands
    as "the giver stands once"
  assert nearer.row.world_id == support.second_world
    as "at the page of the nearer zone's map"
  let child = under_alderwood(zone_name: support.second_zone_name)
  let plan = plan_of(inputs: Inputs(..scene, quests: [child]))
  let assert [stand] = plan.stands as "the giver stands once"
  assert stand.row.world_id == support.second_world
    && stand.row.x == support.second_page_x
    as "at the page of the quest's own zone's map, not of its parent's"
  // the nearest zone with a page decides: its two places do not fall back to the parent
  let torn =
    Inputs(..scene, quests: [child], pages: [
      support.page(
        name: "Hollow Warden",
        map: support.second_zone_name,
        x: support.second_page_x +. 50.0,
        z: support.second_page_z,
      ),
      ..scene.pages
    ])
  assert plan_of(inputs: torn) == support.left_out(why: TwoPositions)
    as "two places on the nearest map leave the quest out"
}

pub fn a_parent_map_with_two_creatures_or_two_places_leaves_the_quest_out_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene = support.inputs()
  let child = under_alderwood(zone_name: "Alderwood Surface")
  let both = Quest(..child, creatures: [support.giver, support.namesake])
  assert plan_of(inputs: Inputs(..scene, quests: [both]))
    == support.left_out(why: TwoGiverCreatures)
    as "two creatures of the page's name on the parent's map"
  let elsewhere =
    support.page(
      name: "Hollow Warden",
      map: support.zone_name,
      x: support.page_x +. 10.0,
      z: support.page_z,
    )
  assert plan_of(
      inputs: Inputs(..scene, quests: [child], pages: [elsewhere, ..scene.pages]),
    )
    == support.left_out(why: TwoPositions)
    as "two places on the parent's map"
}

// ---------------------------------------------------------------- givers a circle places

/// A quest of the second world's zone that `creature` gives.
fn thornmere_quest(
  id id: Int,
  creature creature: Int,
) -> retail_giver_spawn.Quest {
  Quest(
    id:,
    zone_id: support.second_zone,
    zone_name: support.second_zone_name,
    parent_names: [],
    creatures: [creature],
  )
}

pub fn a_giver_a_client_circle_places_in_its_pages_world_gets_no_retail_row_test() -> Nil {
  use <- owned_test.run(60_000)
  // the giver's page is in world 7, which holds a stored row
  let one = support.inputs()
  // the giver also gives a quest on the map of world 8, which holds none, and "Second Man"
  // gives a third quest there
  let two = support.two_maps(first: 1, second: 1)
  let three =
    Inputs(
      ..two,
      quests: list.append(two.quests, [
        thornmere_quest(
          id: support.third_quest_id,
          creature: support.second_anchor,
        ),
      ]),
      pages: [
        support.page(
          name: "Second Man",
          map: support.second_zone_name,
          x: support.second_page_x,
          z: support.second_page_z,
        ),
        ..two.pages
      ],
    )
  let in_seven = set.from_list([#(support.world, support.giver)])
  let in_eight = set.from_list([#(support.second_world, support.giver)])
  let both_in_eight =
    set.insert(in_eight, #(support.second_world, support.second_anchor))
  let stands = fn(quest_id, creature_id) { Stands(quest_id:, creature_id:) }
  let yields = fn(quest_id, creature_id, world_id) {
    AtItsCircle(quest_id:, creature_id:, world_id:)
  }
  let first = stands(support.quest_id, support.giver)
  // #(what, the inputs, the outcome of each quest)
  let rows = [
    #(
      "a circle places the giver in its page's world",
      Inputs(..one, standing: in_seven),
      [yields(support.quest_id, support.giver, support.world)],
    ),
    #(
      "a circle places it in another world only",
      Inputs(..one, standing: in_eight),
      [first],
    ),
    #(
      "a circle would place it in a world that holds a stored row",
      Inputs(..one, openable: in_seven),
      [yields(support.quest_id, support.giver, support.world)],
    ),
    #(
      "every candidate row of a world with no stored row would yield: they stay",
      Inputs(..three, openable: both_in_eight),
      [
        first,
        stands(support.second_quest_id, support.giver),
        stands(support.third_quest_id, support.second_anchor),
      ],
    ),
    #(
      "one candidate of that world does not yield: the others do",
      Inputs(..three, openable: in_eight),
      [
        first,
        yields(support.second_quest_id, support.giver, support.second_world),
        stands(support.third_quest_id, support.second_anchor),
      ],
    ),
    #(
      "a circle places the giver where no ground is read",
      Inputs(..one, standing: in_seven, grounds: dict.new()),
      [yields(support.quest_id, support.giver, support.world)],
    ),
  ]
  list.each(rows, fn(row) {
    let #(what, inputs, outcomes) = row
    let plan = plan_of(inputs:)
    assert plan.outcomes == outcomes as what
    let standing_quests =
      list.filter_map(outcomes, fn(outcome) {
        case outcome {
          Stands(quest_id:, ..) -> Ok(quest_id)
          AtItsCircle(..) | LeftOut(..) -> Error(Nil)
        }
      })
    assert list.flat_map(plan.stands, fn(stand) { stand.quests })
      |> list.sort(int.compare)
      == standing_quests
      as { what <> ": a row is written for the standing quests alone" }
    assert retail_giver_spawn.ground_list(plan:) == ""
      as { what <> ": a giver at its circle waits for no ground" }
  })
}

// ---------------------------------------------------------------- receivers and targets

/// The needs of one part of a quest, as the client's tables of the fixture give them, the
/// quest's zone named "Alderwood".
fn needs_in_tables(
  tables tables: store.Tables,
  quest_id quest_id: Int,
  zone_id zone_id: Int,
  role role: Role,
) -> List(Need) {
  retail_giver_spawn.needs_of(
    tables:,
    creatures: support.creatures(),
    zone_names: dict.from_list([#(zone_id, support.zone_name)]),
  )
  |> list.filter(fn(need) { need.quest.id == quest_id && need.role == role })
}

pub fn a_receiver_or_target_nothing_stands_is_placed_by_its_page_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = support.tables()
  // #(what, Quest2 id, its WorldZone, the part, the creature whose page is in the record)
  let rows = [
    #("receiver (Creature2 9611 questIdReceive)", 3170, 1215, Receiver, 9611),
    #("kill (QuestObjective 8248, type 2)", 5593, 622, Kill(8248), 24_054),
    #("kill group (5119, type 8, group 2695)", 3918, 455, Kill(5119), 4148),
    #("talk (QuestObjective 4744, type 3)", 3668, 35, Talk(4744), 12_484),
    #("use (QuestObjective 4888, type 12)", 3673, 35, Use(4888), 12_521),
  ]
  list.each(rows, fn(row) {
    let #(what, quest_id, zone_id, role, creature_id) = row
    let needs = needs_in_tables(tables:, quest_id:, zone_id:, role:)
    let assert [need] = needs as { what <> ": the tables give the need" }
    assert list.contains(need.quest.creatures, creature_id)
      as { what <> ": it names the creature" }
    let scene = support.inputs()
    let plan =
      plan_of(
        inputs: Inputs(
          ..scene,
          quests: [],
          needs:,
          names: dict.from_list([#(creature_id, "Hollow Warden")]),
        ),
      )
    assert plan.needs
      == [NeedOutcome(role:, outcome: Stands(quest_id:, creature_id:))]
      as { what <> ": it stands" }
    let assert [stand] = plan.stands as { what <> ": at one place" }
    assert stand.quests == []
      && stand.needs == [#(quest_id, role)]
      && stand.row.creature_id == creature_id
      && stand.row.x == support.page_x
      && stand.row.z == support.page_z
      as { what <> ": at the page's place, for the quest's need" }
  })
}

/// A need of the scene's quest that the giver creature fills.
fn need(role role: Role) -> Need {
  Need(role:, quest: support.quest())
}

/// The circles' pairs that place these creatures in this world.
fn circles(
  world world: Int,
  creatures creatures: List(Int),
) -> Set(#(Int, Int)) {
  list.map(creatures, fn(creature) { #(world, creature) }) |> set.from_list
}

pub fn a_receiver_the_world_database_or_a_circle_serves_gets_no_retail_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene = Inputs(..support.inputs(), quests: [])
  let nothing = Plan(outcomes: [], needs: [], stands: [])
  let stored = Inputs(..scene, needs: [need(role: Receiver)])
  assert list.length(plan_of(inputs: stored).stands) == 1
    as "a receiver nothing serves stands"
  let both =
    Quest(..support.quest(), creatures: [support.giver, support.namesake])
  let namesake_stored =
    Inputs(
      ..scene,
      stored: [Stored(support.namesake, 0, 99, 5.0, 5.0), ..scene.stored],
      needs: [Need(role: Receiver, quest: both)],
    )
  assert plan_of(inputs: namesake_stored) == nothing
    as "a stored row of any creature that fills the part serves it, in any world"
  // the scene's stored row is in world 7, so a circle that needs a served world counts there
  let giver_in_seven = circles(world: support.world, creatures: [support.giver])
  let giver_in_eight =
    circles(world: support.second_world, creatures: [support.giver])
  list.each([Receiver, Kill(1), Talk(2), Use(3)], fn(role) {
    list.each(
      [
        Inputs(..scene, standing: giver_in_seven),
        Inputs(..scene, standing: giver_in_eight),
        Inputs(..scene, openable: giver_in_seven),
      ],
      fn(circled) {
        assert plan_of(inputs: Inputs(..circled, needs: [need(role:)]))
          == nothing
          as "a circle places the creature, so the page is not read"
      },
    )
  })
  assert plan_of(
      inputs: Inputs(
        ..scene,
        standing: circles(world: support.world, creatures: [support.namesake]),
        needs: [Need(role: Receiver, quest: both)],
      ),
    )
    == nothing
    as "a circle of any creature that fills the part serves it"
  let elsewhere = Quest(..support.quest(), id: support.second_quest_id)
  assert plan_of(
      inputs: Inputs(..scene, standing: giver_in_seven, needs: [
        need(role: Receiver),
        Need(role: Receiver, quest: elsewhere),
      ]),
    )
    == nothing
    as "a creature a client circle places gets no retail row for any quest"
  let unserved =
    Inputs(..scene, openable: giver_in_eight, needs: [need(role: Receiver)])
  assert list.length(plan_of(inputs: unserved).stands) == 1
    as "a circle in a world with no spawn places nothing"
  // a retail giver's row in world 8 serves that world's circles from then on
  let two = support.two_maps(first: 1, second: 1)
  let opened =
    Inputs(
      ..two,
      openable: circles(world: support.second_world, creatures: [
        support.second_anchor,
      ]),
      needs: [
        Need(
          role: Receiver,
          quest: Quest(..support.quest(), creatures: [support.second_anchor]),
        ),
      ],
    )
  assert plan_of(inputs: opened).needs == []
    as "the circle's world holds a retail giver"
}

pub fn a_stand_with_no_ground_is_listed_with_its_world_and_place_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene = support.two_maps(first: 1, second: 1)
  let receiver =
    Need(
      role: Receiver,
      quest: Quest(..support.quest(), id: support.third_quest_id),
    )
  let plan =
    plan_of(inputs: Inputs(..scene, needs: [receiver], grounds: dict.new()))
  assert plan.needs
    == [
      NeedOutcome(
        role: Receiver,
        outcome: LeftOut(
          quest_id: support.third_quest_id,
          why: support.no_ground,
        ),
      ),
    ]
    as "the need keeps the world and place it lacks ground at"
  assert list.contains(
    plan.outcomes,
    LeftOut(
      quest_id: support.second_quest_id,
      why: NoGroundRead(world_id: 8, x: 700.0, z: 800.0),
    ),
  )
  assert retail_giver_spawn.ground_list(plan:)
    == "7,300.0,400.0\n8,700.0,800.0\n"
    as "one line for each world and place, once, as the extractor's --also reads it"
}
