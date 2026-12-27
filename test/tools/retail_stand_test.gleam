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
////   circles place what is the server's own placement, given to the rule as a function of the
////   spawn rows: a circle counts only if it still stands once the plan's rows are written. The
////   tests model the placement as circles that a spawn row takes away.

import genesis_prime/data/table/creature2
import genesis_prime/data/table/loader/store
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/shared/creature/creature_faction
import genesis_prime/shared/creature/spawn
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/set.{type Set}
import gleam/string
import shared/creature/spawn_support
import support/retail_giver_support as support
import tools/owned_test
import tools/retail_giver_import
import tools/retail_giver_spawn.{
  type Inputs, type Need, type Role, AtItsCircle, CallOnly, Inputs, Kill,
  LeftOut, Need, NeedOutcome, NoGroundRead, NotStarted, Plan, Quest, Receiver,
  Stands, Stored, Talk, TwoGiverCreatures, TwoPositions, Use,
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
  // the giver's page is in world 7
  let one = support.inputs()
  let in_seven = set.from_list([#(support.world, support.giver)])
  let in_eight = set.from_list([#(support.second_world, support.giver)])
  let stands = fn(quest_id, creature_id) { Stands(quest_id:, creature_id:) }
  let yields = fn(quest_id, creature_id, world_id) {
    AtItsCircle(quest_id:, creature_id:, world_id:)
  }
  let first = stands(support.quest_id, support.giver)
  // #(what, the inputs, the outcome of each quest)
  let rows = [
    #(
      "a circle places the giver in its page's world",
      Inputs(..one, circled: in_seven),
      [yields(support.quest_id, support.giver, support.world)],
    ),
    #(
      "a circle places it in another world only",
      Inputs(..one, circled: in_eight),
      [first],
    ),
    #(
      "a circle places the giver where no ground is read",
      Inputs(..one, circled: in_seven, grounds: dict.new()),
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

// ---------------------------------------------------------------- creatures that only call

pub fn a_creature_that_only_calls_gets_no_retail_row_in_any_part_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene =
    Inputs(..support.inputs(), needs: [
      Need(
        role: Receiver,
        quest: Quest(..support.quest(), id: support.third_quest_id, creatures: [
          support.giver,
        ]),
      ),
    ])
  let left_out = fn(quest_id) {
    LeftOut(quest_id:, why: CallOnly(support.giver))
  }
  let circled = set.from_list([#(support.world, support.giver)])
  let standing = plan_of(inputs: scene)
  assert list.length(standing.stands) == 1
    as "the giver stands by its page when it does not only call"
  let call_only = set.from_list([support.giver])
  assert plan_of(inputs: Inputs(..scene, call_only:))
    == Plan(
      outcomes: [left_out(support.quest_id)],
      needs: [
        NeedOutcome(role: Receiver, outcome: left_out(support.third_quest_id)),
      ],
      stands: [],
    )
    as "a creature that only calls stands neither as the giver nor as the receiver"
  assert plan_of(inputs: Inputs(..scene, call_only:, circled:)).outcomes
    == [
      AtItsCircle(
        quest_id: support.quest_id,
        creature_id: support.giver,
        world_id: support.world,
      ),
    ]
    as "one a client circle places stays at its circle"
}

pub fn a_creature_only_calls_when_its_note_says_so_and_each_quest_it_gives_is_called_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(any) = dict.get(support.inputs().creatures, beast)
    as "the fixture holds the Beast, which gives no quest"
  let both = [#(1, 7), #(2, 7)]
  // #(the note, the (quest, creature) pairs whose call rings, whether creature 7, the giver of
  // quests 1 and 2, only calls)
  let rows = [
    #("Sergeant Kara - Comm.Call Only (No Spawn)", both, True),
    #("Mondo Zax (NoSpawn Quest Giver)", both, True),
    #("Nerissa Artan - COMM ONLY Quest NPC", both, True),
    #("Director Kalea - Comm-Only - CCH", both, True),
    #("Juliana Copil - COMMS ONLY", both, True),
    #("Gravewatcher Drakuz - Communicator Only", both, True),
    #("Sergeant Kara (Comm Giver Only)", both, True),
    #("Harmonious Elder Com call - Quest Giver", both, True),
    #("Toric Antevian - Quest Giver - NOT Spawned In World", both, True),
    #("Agent Lex - Quest Giver", both, False),
    #("Agent Lex - comm call Quest Giver", [#(1, 7)], False),
    #("Agent Lex - comm call Quest Giver", [#(1, 7), #(2, 8)], False),
    #("Agent Lex - comm call Quest Giver", [], False),
  ]
  list.each(rows, fn(row) {
    let #(description, calls, only_calls) = row
    let creature =
      creature2.Creature2(
        ..any,
        id: 7,
        description:,
        quest_id_given00: 1,
        quest_id_given01: 2,
      )
    let found =
      retail_giver_spawn.call_only(
        creatures: dict.from_list([#(7, creature)]),
        calls: set.from_list(calls),
      )
    assert set.contains(found, 7) == only_calls as description
  })
  let gives_none =
    creature2.Creature2(..any, id: 7, description: "Comm Call Only")
  assert retail_giver_spawn.call_only(
      creatures: dict.from_list([#(7, gives_none)]),
      calls: set.new(),
    )
    == set.new()
    as "a creature that gives no quest is no giver that calls"
}

// ---------------------------------------------------------------- the circles that stand

/// A circle of the model placement: it places `creature` in `world` where the world has a
/// spawn row, until a row of the creature, or one of `also_taken_by` (each a world and a
/// creature), takes it.
type Circle {
  Circle(world: Int, creature: Int, also_taken_by: List(#(Int, Int)))
}

/// A stand-in for the server's placement (`objective_spawn.place`), whose spawn rows are the
/// scene's stored ones and the rows given.
fn placement(
  scene scene: Inputs,
  circles circles: List(Circle),
) -> fn(List(spawn.Row)) -> Result(Set(#(Int, Int)), failure) {
  fn(rows: List(spawn.Row)) {
    let spawns =
      list.append(
        list.map(scene.stored, fn(row) { #(row.world_id, row.creature_id) }),
        list.map(rows, fn(row) { #(row.world_id, row.creature_id) }),
      )
    let takes = fn(circle: Circle) {
      [#(circle.world, circle.creature), ..circle.also_taken_by]
      |> list.any(list.contains(spawns, _))
    }
    list.filter(circles, fn(circle) {
      list.any(spawns, fn(row) { row.0 == circle.world }) && !takes(circle)
    })
    |> list.map(fn(circle) { #(circle.world, circle.creature) })
    |> set.from_list
    |> Ok
  }
}

/// The plan of the scene over the model placement, as the import makes it.
fn settled_plan(
  scene scene: Inputs,
  circles circles: List(Circle),
) -> retail_giver_spawn.Plan {
  settled_plan_starting(scene:, circles:, started: support.every_one)
}

/// The plan of the scene over the model placement, where the server starts what `started`
/// says of the rows it is asked about.
fn settled_plan_starting(
  scene scene: Inputs,
  circles circles: List(Circle),
  started started: fn(List(spawn.Row)) -> Result(Set(Int), Nil),
) -> retail_giver_spawn.Plan {
  let assert Ok(#(_, plan)) =
    retail_giver_spawn.plan_with_standing_circles(
      inputs: scene,
      placed: placement(scene:, circles:),
      started:,
    )
    as "the model placement answers"
  plan
}

/// The load's own answer for the rows asked about, over the fixture's tables. The scene's
/// worlds 7 and 8 are no World rows, which the load refuses a row for, so the rows are asked
/// about in World 3460.
fn started_by_the_fixture_load(
  rows rows: List(spawn.Row),
) -> Result(Set(Int), Nil) {
  Ok(retail_giver_import.started_by_the_load(
    rows: list.map(rows, fn(row) { spawn.Row(..row, world_id: 3460) }),
    tables: support.tables(),
    kills: set.new(),
    kinds: spawn_support.kinds(),
    factions: creature_faction.none(),
  ))
}

// ---------------------------------------------------------------- creatures the server does not start

/// The Virtual Battle Beast, Creature2 73464, which gives and receives no quest.
const beast = 73_464

/// The scene with a talk need of a third quest on the Beast, which has the giver's name and so
/// its page; `changed` edits one creature's Creature2 row.
fn with_the_beast(
  creature_id creature_id: Int,
  changed changed: fn(creature2.Creature2) -> creature2.Creature2,
) -> Inputs {
  let scene = support.two_maps(first: 1, second: 1)
  let third =
    Quest(..support.quest(), id: support.third_quest_id, creatures: [beast])
  let assert Ok(creature) = dict.get(scene.creatures, beast)
    as "the fixture holds the Beast"
  // the Beast as a creature hostile to the players (Faction2 1441)
  let creatures =
    dict.insert(
      scene.creatures,
      beast,
      creature2.Creature2(..creature, faction_id: 1441),
    )
  let assert Ok(edited) = dict.get(creatures, creature_id)
    as "the fixture holds the creature to change"
  Inputs(
    ..scene,
    needs: [Need(role: Talk(1), quest: third)],
    names: dict.insert(scene.names, beast, "Hollow Warden"),
    creatures: dict.insert(creatures, creature_id, changed(edited)),
  )
}

pub fn a_creature_the_server_would_not_start_gets_no_retail_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let same = fn(creature) { creature }
  let friendly_to_both = fn(creature) {
    creature2.Creature2(..creature, faction_id: 219)
  }
  let unit_type_three = fn(creature) {
    creature2.Creature2(..creature, creation_type_enum: 3)
  }
  let given = [
    Stands(quest_id: support.quest_id, creature_id: support.giver),
    Stands(quest_id: support.second_quest_id, creature_id: support.giver),
  ]
  let talk = fn(outcome) { [NeedOutcome(role: Talk(1), outcome:)] }
  let beast_stands =
    talk(Stands(quest_id: support.third_quest_id, creature_id: beast))
  let not_started = fn(quest_id, creature_id) {
    LeftOut(quest_id:, why: NotStarted(creature_id))
  }
  // #(what, the scene, each giver's outcome, each need's, the creatures that stand)
  let rows = [
    #(
      "a hostile Beast and a giver of unit type 0 start",
      with_the_beast(beast, same),
      given,
      beast_stands,
      [support.giver, support.giver, beast],
    ),
    #(
      "a creature Friendly to both factions (Faction2 219) with no quest is left out by the load",
      with_the_beast(beast, friendly_to_both),
      given,
      talk(not_started(support.third_quest_id, beast)),
      [support.giver, support.giver],
    ),
    #(
      "the server starts no unit of type 3",
      with_the_beast(support.giver, unit_type_three),
      [
        not_started(support.quest_id, support.giver),
        not_started(support.second_quest_id, support.giver),
      ],
      beast_stands,
      [beast],
    ),
  ]
  list.each(rows, fn(row) {
    let #(what, scene, givers, needs, standing) = row
    let plan =
      settled_plan_starting(
        scene:,
        circles: [],
        started: started_by_the_fixture_load,
      )
    assert plan.outcomes == givers as what
    assert plan.needs == needs as what
    assert list.map(plan.stands, fn(stand) { stand.row.creature_id })
      == standing
      as { what <> ": a row is written for the ones that start alone" }
  })
  // the list names the creature the server would not start
  let scene = with_the_beast(support.giver, unit_type_three)
  let report =
    retail_giver_import.report(
      done: support.done_of(
        inputs: Inputs(..scene, unstarted: set.from_list([support.giver])),
      ),
      list_all: True,
      dry_run: True,
    )
  assert list.contains(
    string.split(report, "\n"),
    "quest 3170: left out, the server would not start the creature (creature 9611)",
  )
    as "the list has the line of a giver that does not start"
}

pub fn a_giver_the_server_would_not_start_opens_no_world_test() -> Nil {
  use <- owned_test.run(60_000)
  // the giver gives a quest in world 8 too, which holds no stored row; a circle there places
  // "Second Man", who receives a quest and has no page on either map
  let receiver =
    Quest(..support.quest(), id: support.third_quest_id, creatures: [
      support.second_anchor,
    ])
  let scene =
    Inputs(..support.two_maps(first: 1, second: 1), needs: [
      Need(role: Receiver, quest: receiver),
    ])
  let circle =
    Circle(
      world: support.second_world,
      creature: support.second_anchor,
      also_taken_by: [],
    )
  assert settled_plan(scene:, circles: [circle]).needs == []
    as "the giver's row in world 8 serves that world's circle"
  let plan =
    settled_plan_starting(scene:, circles: [circle], started: fn(_rows) {
      Ok(set.new())
    })
  assert plan.stands == [] as "no row for a giver that does not start"
  assert plan.needs
    == [
      NeedOutcome(
        role: Receiver,
        outcome: LeftOut(
          quest_id: support.third_quest_id,
          why: retail_giver_spawn.NoPageOnTheMap,
        ),
      ),
    ]
    as "so world 8 stays without a row and its circle places nobody"
}

// ---------------------------------------------------------------- the height

pub fn a_stand_beside_a_stored_namesake_takes_its_height_test() -> Nil {
  use <- owned_test.run(60_000)
  // the giver's page is at (300, 400) of world 7, on ground 120 units high; Creature2 9612
  // has the giver's name and 4989 ("Anchor Man") another
  let scene = support.inputs()
  let at = fn(row_id, creature, x, y) {
    Stored(SpawnId(row_id), creature, 0, support.world, x, y, support.page_z)
  }
  let near = fn(row_id, away, y) {
    at(row_id, support.namesake, support.page_x +. away, y)
  }
  // #(what, the stored rows beside the scene's, the height a namesake gives, or the ground's)
  let rows = [
    #("a namesake 5 units away", [near(2, 5.0, 42.0)], Some(42.0)),
    #("a namesake 6 units away", [near(2, 6.0, 42.0)], None),
    #(
      "a creature of another name 3 units away",
      [at(2, support.anchor, support.page_x +. 3.0, 42.0)],
      None,
    ),
    #(
      "the nearer of two namesakes",
      [near(2, 4.0, 42.0), near(3, 2.0, 43.0)],
      Some(43.0),
    ),
    #(
      "the lower row id of two namesakes as near",
      [near(3, 3.0, 43.0), near(2, -3.0, 42.0)],
      Some(42.0),
    ),
    #(
      "a namesake of another world",
      [
        Stored(
          SpawnId(2),
          support.namesake,
          0,
          support.second_world,
          support.page_x,
          42.0,
          support.page_z,
        ),
      ],
      None,
    ),
  ]
  list.each(rows, fn(row) {
    let #(what, beside, namesake_height) = row
    let inputs = Inputs(..scene, stored: list.append(scene.stored, beside))
    let assert [stand] = plan_of(inputs:).stands as { what <> ": it stands" }
    case namesake_height {
      Some(height) -> {
        assert stand.row.y == height as what
      }
      None -> {
        assert support.is_the_ground_height(found: stand.row.y) as what
      }
    }
    assert stand.at_namesake_height == option.is_some(namesake_height) as what
    assert stand.row.x == support.page_x && stand.row.z == support.page_z
      as { what <> ": the place stays the page's" }
  })
  // a place with such a namesake needs no ground
  let unread =
    Inputs(
      ..scene,
      stored: list.append(scene.stored, [near(2, 1.0, 42.0)]),
      grounds: dict.new(),
    )
  let assert [stand] = plan_of(inputs: unread).stands
    as "the giver stands where no ground is read"
  assert stand.row.y == 42.0
  let report =
    retail_giver_import.report(
      done: support.done_of(inputs: unread),
      list_all: False,
      dry_run: True,
    )
  assert list.contains(
    string.split(report, "\n"),
    "Namesake heights: 1 stands take the height of a stored row of a creature of the same name within 5 units in x and z, the others the ground's",
  )
    as "the report counts the stands at a namesake's height"
}

/// The scene's first quest, given by the giver (9611), and a second, given by "Second Man"
/// (4148), each with its page at one place of world 7.
fn two_givers() -> Inputs {
  Inputs(..support.mixed(), quests: [
    support.quest(),
    Quest(..support.quest(), id: support.second_quest_id, creatures: [
      support.second_anchor,
    ]),
  ])
}

pub fn a_giver_whose_circle_another_row_takes_keeps_its_retail_row_test() -> Nil {
  use <- owned_test.run(60_000)
  // both creatures receive a third quest, whose one circle stands the giver; "Second Man"
  // gives a quest of its own, and its row serves that receiver
  let both =
    Quest(..support.quest(), id: support.third_quest_id, creatures: [
      support.giver,
      support.second_anchor,
    ])
  let scene = Inputs(..two_givers(), needs: [Need(role: Receiver, quest: both)])
  let circle =
    Circle(world: support.world, creature: support.giver, also_taken_by: [
      #(support.world, support.second_anchor),
    ])
  let plan = settled_plan(scene:, circles: [circle])
  assert plan.outcomes
    == [
      Stands(quest_id: support.quest_id, creature_id: support.giver),
      Stands(
        quest_id: support.second_quest_id,
        creature_id: support.second_anchor,
      ),
    ]
    as "the second creature's row takes the circle, so the first gets a row of its own"
  assert list.map(plan.stands, fn(stand) { stand.row.creature_id })
    == [support.second_anchor, support.giver]
    as "a row is written for each"
}

pub fn a_giver_or_need_yields_only_to_a_circle_that_stands_once_the_rows_are_written_test() -> Nil {
  use <- owned_test.run(60_000)
  let one_map = two_givers()
  // the giver gives a quest in world 8 too, which holds no stored row
  let two = support.two_maps(first: 1, second: 1)
  // and "Second Man" gives a third quest there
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
  let namesake_quest =
    Quest(..support.quest(), id: support.third_quest_id, creatures: [
      support.namesake,
    ])
  let talk = Need(role: Talk(1), quest: namesake_quest)
  let circle = fn(creature, also_taken_by) {
    Circle(world: support.world, creature:, also_taken_by:)
  }
  let in_eight = fn(creature) {
    Circle(world: support.second_world, creature:, also_taken_by: [])
  }
  let second_row = #(support.world, support.second_anchor)
  let stands = fn(quest_id, creature_id) { Stands(quest_id:, creature_id:) }
  let yields = fn(quest_id, creature_id, world_id) {
    AtItsCircle(quest_id:, creature_id:, world_id:)
  }
  let first = stands(support.quest_id, support.giver)
  let second = stands(support.second_quest_id, support.second_anchor)
  let in_two = stands(support.second_quest_id, support.giver)
  let third = stands(support.third_quest_id, support.second_anchor)
  // #(what, the scene, the circles, each giver's outcome, each need's)
  let rows = [
    #(
      "a circle the second creature's row leaves standing: the giver yields",
      one_map,
      [circle(support.giver, [])],
      [yields(support.quest_id, support.giver, support.world), second],
      [],
    ),
    #(
      "a circle no giver or need concerns is taken: the rows are the same",
      one_map,
      [circle(support.giver, []), circle(22_115, [second_row])],
      [yields(support.quest_id, support.giver, support.world), second],
      [],
    ),
    #(
      "a circle is taken only by the row the circle before it gave",
      Inputs(
        ..one_map,
        quests: list.append(one_map.quests, [
          Quest(..namesake_quest, id: support.third_quest_id),
        ]),
      ),
      [
        circle(support.giver, [second_row]),
        circle(support.namesake, [#(support.world, support.giver)]),
      ],
      [first, second, stands(support.third_quest_id, support.namesake)],
      [],
    ),
    #(
      "the creature's row in another world takes it, as a checklist circle: a row in each",
      two,
      [circle(support.giver, [#(support.second_world, support.giver)])],
      [first, in_two],
      [],
    ),
    #(
      "a need whose circle stands is served",
      Inputs(..one_map, needs: [talk]),
      [circle(support.namesake, [])],
      [first, second],
      [],
    ),
    #(
      "a need whose circle a row takes is placed by its page",
      Inputs(..one_map, needs: [talk]),
      [circle(support.namesake, [second_row])],
      [first, second],
      [
        NeedOutcome(
          role: Talk(1),
          outcome: stands(support.third_quest_id, support.namesake),
        ),
      ],
    ),
    #(
      "every candidate row of a world with no stored row would yield: they stay",
      three,
      [in_eight(support.giver), in_eight(support.second_anchor)],
      [first, in_two, third],
      [],
    ),
    #(
      "one candidate of that world does not yield: the others do",
      three,
      [in_eight(support.giver)],
      [
        first,
        yields(support.second_quest_id, support.giver, support.second_world),
        third,
      ],
      [],
    ),
  ]
  list.each(rows, fn(row) {
    let #(what, scene, circles, outcomes, needs) = row
    let plan = settled_plan(scene:, circles:)
    assert plan.outcomes == outcomes as what
    assert plan.needs == needs as what
    let assert Ok(placed) =
      placement(scene:, circles:)(
        list.map(plan.stands, fn(stand) { stand.row }),
      )
      as "the model placement answers"
    assert list.all(plan.outcomes, fn(outcome) {
      case outcome {
        AtItsCircle(creature_id:, world_id:, ..) ->
          set.contains(placed, #(world_id, creature_id))
        Stands(..) | LeftOut(..) -> True
      }
    })
      as { what <> ": each giver that yielded stands beside the written rows" }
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
      stored: [
        support.stored_row(2, support.namesake, 99, 5.0, 5.0),
        ..scene.stored
      ],
      needs: [Need(role: Receiver, quest: both)],
    )
  assert plan_of(inputs: namesake_stored) == nothing
    as "a stored row of any creature that fills the part serves it, in any world"
  let giver_in_seven = circles(world: support.world, creatures: [support.giver])
  let giver_in_eight =
    circles(world: support.second_world, creatures: [support.giver])
  list.each([Receiver, Kill(1), Talk(2), Use(3)], fn(role) {
    list.each([giver_in_seven, giver_in_eight], fn(circled) {
      assert plan_of(inputs: Inputs(..scene, circled:, needs: [need(role:)]))
        == nothing
        as "a circle places the creature, so the page is not read"
    })
  })
  assert plan_of(
      inputs: Inputs(
        ..scene,
        circled: circles(world: support.world, creatures: [support.namesake]),
        needs: [Need(role: Receiver, quest: both)],
      ),
    )
    == nothing
    as "a circle of any creature that fills the part serves it"
  // the pages of a receiver give two creatures, one of which a giver's row of the plan stands
  let given =
    plan_of(
      inputs: Inputs(..support.inputs(), needs: [
        Need(role: Receiver, quest: both),
      ]),
    )
  assert list.length(given.stands) == 1 && given.needs == []
    as "a creature that stands by a giver's row serves the part: it is not left out"
  let elsewhere = Quest(..support.quest(), id: support.second_quest_id)
  assert plan_of(
      inputs: Inputs(..scene, circled: giver_in_seven, needs: [
        need(role: Receiver),
        Need(role: Receiver, quest: elsewhere),
      ]),
    )
    == nothing
    as "a creature a client circle places gets no retail row for any quest"
  // the scene's stored row is in world 7; world 8 holds none
  let circle = fn(world, creature) {
    Circle(world:, creature:, also_taken_by: [])
  }
  let receiver = Inputs(..scene, needs: [need(role: Receiver)])
  assert settled_plan(scene: receiver, circles: [
      circle(support.world, support.giver),
    ])
    == nothing
    as "a circle in a world with a stored row serves it"
  let unserved =
    settled_plan(scene: receiver, circles: [
      circle(support.second_world, support.giver),
    ])
  assert list.length(unserved.stands) == 1
    as "a circle in a world with no spawn places nothing"
  // a retail giver's row in world 8 serves that world's circles from then on
  let opened =
    Inputs(..support.two_maps(first: 1, second: 1), needs: [
      Need(
        role: Receiver,
        quest: Quest(..support.quest(), creatures: [support.second_anchor]),
      ),
    ])
  assert settled_plan(scene: opened, circles: [
      circle(support.second_world, support.second_anchor),
    ]).needs
    == []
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
