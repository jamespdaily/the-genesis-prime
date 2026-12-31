//// The dungeon tables' rows made into the records the rules walk
//// (`genesis_prime/data/world/dungeon_rows`). Ids are the client's rows: the Sanctuary of the
//// Swordmaiden (World 1271, PublicEvent 166), Skullcano (1263, 148), Kel Voreth (1336, 161),
//// Infestation (1232, 95) and Fragment Zero (3180, 680).

import genesis_prime/data/content/refusal.{Refusal, RowName}
import genesis_prime/data/table/id.{
  Creature2Id, Faction2Id, PublicEventId, PublicEventObjectiveId,
}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/spline2
import genesis_prime/data/table/spline2_node
import genesis_prime/data/world/dungeon
import genesis_prime/data/world/dungeon_event.{
  AfterGoal, Bonus, Counted, Door, Named, Weighed,
}
import genesis_prime/data/world/dungeon_rows.{
  type Rows, type Selected, AmbushRow, DoorGoalRow, DoorRow, DungeonRow,
  EntranceRow, EventRow, GoalRow, PadRow, PartRow, QuestGoalRow, Rows, Selected,
  WalkRow, WindowRow,
}
import genesis_prime/data/world/public_event
import genesis_prime/data/world/start_place
import genesis_prime/root/content/dungeon as content_dungeon
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import gleam/string
import support/character_tables
import support/content_support
import support/database_support
import support/dungeon_content
import support/fixture_tables
import support/owned_key
import support/planted_table.{Integer}
import tools/owned_test

/// No rows at all, which each scene adds to.
fn no_rows() -> Rows {
  Rows(
    dungeons: [],
    entrances: [],
    events: [],
    goals: [],
    pads: [],
    doors: [],
    door_goals: [],
    walks: [],
    parts: [],
    ambushes: [],
    windows: [],
    quest_goals: [],
  )
}

/// A dungeon's row with a finder map and no circle and no pit.
fn dungeon_row(
  world_id: Int,
  start: Int,
  exit: Int,
  finder_map: option.Option(Int),
) -> dungeon_rows.DungeonRow {
  DungeonRow(
    world_id:,
    start_location_id: start,
    exit_creature_id: exit,
    clicked: False,
    circle_x: None,
    circle_z: None,
    circle_radius: None,
    fall_height: None,
    finder_map_id: finder_map,
  )
}

fn event_row(
  event_id: Int,
  world_id: Int,
  timer: Int,
) -> dungeon_rows.EventRow {
  EventRow(
    event_id:,
    world_id:,
    timer_objective_id: Some(timer),
    timer_within_ms: Some(1000),
    medal_bronze: None,
    medal_silver: None,
    medal_gold: None,
  )
}

/// A counted goal of a step, or a bonus goal for no step.
fn goal_row(
  objective_id: Int,
  event_id: Int,
  step: option.Option(Int),
  position: Int,
) -> dungeon_rows.GoalRow {
  GoalRow(
    objective_id:,
    event_id:,
    step:,
    position:,
    kind: dungeon_rows.KillsOfItsGroup,
    creature_ids: [],
    creature_weights: None,
    location_id: None,
    landing_location_id: None,
    area_zone_id: None,
    area_x: None,
    area_z: None,
    area_radius: None,
    spent: False,
    held: False,
    walker_id: None,
    walk_mark: None,
    opens_with_id: None,
    opens_after_id: None,
    spell_ids: [],
    opens_near_radius: None,
    opens_near_location_id: None,
    opens_near_x: None,
    opens_near_z: None,
  )
}

/// Fragment Zero cut down to one row of each kind: every row is one the client's rows allow.
fn base() -> Rows {
  Rows(
    dungeons: [
      DungeonRow(..dungeon_row(3180, 48_725, 69_013, None), clicked: True),
    ],
    entrances: [
      EntranceRow(68_961, 3180, 1, 49_362, Some(166)),
      EntranceRow(69_012, 3180, 2, 49_337, Some(167)),
    ],
    events: [event_row(680, 3180, 4690)],
    goals: [
      GoalRow(..goal_row(4397, 680, Some(1), 1), kind: dungeon_rows.Arrival),
      GoalRow(
        ..goal_row(4425, 680, Some(2), 1),
        kind: dungeon_rows.DeathsOfNamed,
        creature_ids: [67_999, 68_000],
        held: True,
      ),
      GoalRow(
        ..goal_row(4421, 680, Some(3), 1),
        kind: dungeon_rows.Arrival,
        location_id: Some(48_716),
      ),
      GoalRow(
        ..goal_row(4655, 680, Some(4), 1),
        kind: dungeon_rows.WalkToMark,
        walker_id: Some(68_886),
        walk_mark: Some(dungeon_event.AtPause),
      ),
      GoalRow(
        ..goal_row(4641, 680, Some(5), 1),
        kind: dungeon_rows.UsesOfItsGroup,
        walker_id: Some(68_886),
        walk_mark: Some(dungeon_event.AtEnd),
      ),
      goal_row(4416, 680, None, 1),
      GoalRow(..goal_row(4584, 680, None, 2), opens_after_id: Some(4416)),
    ],
    pads: [PadRow(42_801, 3180, 48_672, Some(4425))],
    doors: [DoorRow(680, 65_769, 16_071_773_869_041, None)],
    door_goals: [
      DoorGoalRow(680, 65_769, 16_071_773_869_041, 4425),
    ],
    walks: [WalkRow(680, 68_886, 4655, False)],
    parts: [
      PartRow(680, 68_886, 1, Some(21_838), None, None),
      PartRow(680, 68_886, 2, None, None, Some(5000)),
      PartRow(680, 68_886, 3, None, Some(48_672), None),
    ],
    ambushes: [AmbushRow(680, 68_886, 1, 1, [69_062], 90_000)],
    windows: [WindowRow(680, 67_961, None, Some(4655))],
    quest_goals: [],
  )
}

fn selected(rows: Rows) -> Selected {
  let assert Ok(records) =
    dungeon_rows.select(rows:, tables: fixture_tables.shared())
    as "the rows load"
  records
}

pub fn stored_rows_become_the_dungeon_they_describe_test() -> Nil {
  use <- owned_test.run(10_000)
  // The Sanctuary's second step: three wings' bosses, in the order their rows are stored in.
  let sanctuary =
    selected(
      Rows(
        ..no_rows(),
        dungeons: [dungeon_row(1271, 34_428, 41_148, Some(12))],
        entrances: [EntranceRow(52_411, 1271, 1, 32_913, None)],
        events: [event_row(166, 1271, 3204)],
        goals: [
          goal_row(486, 166, Some(2), 3),
          goal_row(479, 166, Some(1), 1),
          goal_row(480, 166, Some(2), 2),
          goal_row(483, 166, Some(2), 1),
          goal_row(492, 166, Some(3), 1),
        ],
      ),
    )
  let assert [record] = sanctuary.events
  assert record.steps
    == [
      [Counted(PublicEventObjectiveId(479))],
      [
        Counted(PublicEventObjectiveId(483)),
        Counted(PublicEventObjectiveId(480)),
        Counted(PublicEventObjectiveId(486)),
      ],
      [Counted(PublicEventObjectiveId(492))],
    ]
    as "three goals of one step open together in their stored order"

  let fragment_zero = selected(base())
  let assert [record] = fragment_zero.events
  assert record.bonus
    == [
      Bonus(Counted(PublicEventObjectiveId(4416)), dungeon_event.WithEvent),
      Bonus(
        Counted(PublicEventObjectiveId(4584)),
        AfterGoal(PublicEventObjectiveId(4416)),
      ),
    ]
    as "a tier comes after the goal it waits for"

  // An arrival counts in its row's further area: a zone, a circle or none.
  let areas =
    selected(
      goals(base(), fn(row) {
        case row.objective_id {
          4397 -> GoalRow(..row, area_zone_id: Some(4623))
          4421 ->
            GoalRow(
              ..row,
              area_x: Some(9680.8),
              area_z: Some(-6098.5),
              area_radius: Some(16.0),
            )
          _ -> row
        }
      }),
    )
  let assert [record] = areas.events
  assert list.filter_map(dungeon_event.goals(record), fn(goal) {
      case goal {
        dungeon_event.Arrived(further:, ..) -> Ok(further)
        _ -> Error(Nil)
      }
    })
    == [
      Some(dungeon_event.InZone(4623)),
      Some(
        dungeon_event.InCircle(public_event.Circle(
          x: 9680.8,
          z: -6098.5,
          radius: 16.0,
        )),
      ),
    ]
    as "each arrival holds its row's area"

  // Each creature of a named goal counts what its row's weight at the same place says.
  let weighed =
    selected(
      goals(base(), fn(row) {
        case row.objective_id {
          4425 ->
            GoalRow(
              ..row,
              creature_ids: [68_000, 67_999],
              creature_weights: Some([3, 5]),
            )
          _ -> row
        }
      }),
    )
  let assert [record] = weighed.events
  assert list.contains(
    dungeon_event.goals(record),
    Named(PublicEventObjectiveId(4425), [
      Weighed(Creature2Id(68_000), 3),
      Weighed(Creature2Id(67_999), 5),
    ]),
  )
    as "the weights reach the record in the creatures' order"

  // Infestation has no finder map, and a dungeon may have no event yet.
  let infestation =
    selected(
      Rows(
        ..no_rows(),
        dungeons: [dungeon_row(1232, 49_654, 22_806, None)],
        entrances: [
          EntranceRow(22_988, 1232, 1, 16_585, Some(167)),
          EntranceRow(36_831, 1232, 2, 28_998, Some(166)),
        ],
      ),
    )
  assert infestation.events == []
  assert infestation.dungeons
    == [
      dungeon.Dungeon(
        world_id: 1232,
        entrances: [
          dungeon.Entrance(22_988, 16_585, Some(Faction2Id(167))),
          dungeon.Entrance(36_831, 28_998, Some(Faction2Id(166))),
        ],
        exit_creature_id: 22_806,
        start_location_id: 49_654,
        entry: dungeon.WalkedInto(None),
        fall_height: None,
        finder_map_id: None,
        landings: [],
      ),
    ]
    as "a dungeon with no event and no finder map loads"

  let untimed =
    selected(
      Rows(..base(), events: [
        EventRow(
          ..event_row(680, 3180, 4690),
          timer_objective_id: None,
          timer_within_ms: None,
        ),
      ]),
    )
  assert list.map(untimed.events, fn(record) { record.timer }) == [None]
    as "an event with no timed goal loads"

  // The generic boss door stands in both, each event with its own rule, and one pad creature
  // lands in each.
  let two =
    selected(
      Rows(
        ..no_rows(),
        dungeons: [
          dungeon_row(1271, 34_428, 41_148, None),
          dungeon_row(1263, 17_870, 40_772, None),
        ],
        entrances: [
          EntranceRow(52_411, 1271, 1, 32_913, None),
          EntranceRow(32_444, 1263, 1, 45_623, None),
        ],
        events: [event_row(166, 1271, 3204), event_row(148, 1263, 3203)],
        goals: [
          goal_row(479, 166, Some(1), 1),
          goal_row(322, 148, Some(1), 1),
        ],
        doors: [
          DoorRow(166, 44_332, 0, None),
          DoorRow(148, 44_332, 0, None),
        ],
        door_goals: [DoorGoalRow(148, 44_332, 0, 322)],
        pads: [
          PadRow(42_801, 1271, 22_069, None),
          PadRow(42_801, 1263, 18_120, None),
        ],
      ),
    )
  let key = owned_key.new_fixture_key()
  content_dungeon.put(key:, selected: two)
  let tables = store.with_content(tables: fixture_tables.shared(), key:)
  list.each([#(1271, 22_069), #(1263, 18_120)], fn(pad) {
    let #(world_id, location_id) = pad
    let assert Ok(landing) = start_place.place_of_row(tables:, location_id:)
      as int.to_string(location_id)
    assert dungeon.pad_place(
        tables:,
        world_id:,
        creature_id: Creature2Id(42_801),
        done: set.new(),
      )
      == Ok(landing)
      as "one pad creature lands in each dungeon's own place"
  })
  assert list.map(two.events, fn(record) { #(record.event_id, record.doors) })
    == [
      #(PublicEventId(166), [Door(Creature2Id(44_332), [])]),
      #(PublicEventId(148), [
        Door(Creature2Id(44_332), [PublicEventObjectiveId(322)]),
      ]),
    ]
    as "one door creature has a rule in each event"
}

/// The rows with each goal changed by `change`.
fn goals(rows: Rows, change: fn(dungeon_rows.GoalRow) -> dungeon_rows.GoalRow) {
  Rows(..rows, goals: list.map(rows.goals, change))
}

/// The rows with the goal of the objective changed by `change`.
fn goal(
  rows: Rows,
  objective_id: Int,
  change: fn(dungeon_rows.GoalRow) -> dungeon_rows.GoalRow,
) -> Rows {
  goals(rows, fn(row) {
    case row.objective_id == objective_id {
      True -> change(row)
      False -> row
    }
  })
}

/// The rows with Kel Voreth's dungeon and its event `event_id` beside Fragment Zero, with the
/// goal `objective_id` as its one step.
fn with_kel_voreth(rows: Rows, objective_id: option.Option(Int)) -> Rows {
  Rows(
    ..rows,
    dungeons: list.append(rows.dungeons, [
      dungeon_row(1336, 40_297, 40_771, None),
    ]),
    entrances: list.append(rows.entrances, [
      EntranceRow(33_528, 1336, 1, 24_997, None),
    ]),
    events: list.append(rows.events, [event_row(161, 1336, 3202)]),
    goals: list.append(rows.goals, case objective_id {
      Some(objective_id) -> [goal_row(objective_id, 161, Some(1), 1)]
      None -> []
    }),
  )
}

/// The group reaches the landings in the order of the goals' steps, whatever order the rows
/// come in.
pub fn a_dungeons_landings_are_its_goals_in_the_runs_order_test() -> Nil {
  use <- owned_test.run(20_000)
  let landed =
    base()
    |> goal(4397, fn(row) { GoalRow(..row, landing_location_id: Some(48_672)) })
    |> goal(4425, fn(row) { GoalRow(..row, landing_location_id: Some(48_716)) })
  let assert Ok(Selected(dungeons: [built], ..)) =
    dungeon_rows.select(
      rows: Rows(..landed, goals: list.reverse(landed.goals)),
      tables: fixture_tables.shared(),
    )
  assert built.landings
    == [
      dungeon.Landing(PublicEventObjectiveId(4397), 48_672),
      dungeon.Landing(PublicEventObjectiveId(4425), 48_716),
    ]
}

pub fn a_dungeon_row_the_client_or_the_rules_deny_is_refused_test() -> Nil {
  use <- owned_test.run(20_000)
  let tables = fixture_tables.shared()
  let assert Ok(_) = dungeon_rows.select(rows: base(), tables:)
    as "the rows the cases start from load"
  let elsewhere = "WorldLocation2 17697 is not in World 3180"
  let assert [dungeon] = base().dungeons
  let assert [event] = base().events
  let assert [pad] = base().pads
  let assert [door] = base().doors
  let ambush = fn(rows: Rows, position: Int, node: Int) {
    Rows(
      ..rows,
      ambushes: list.append(rows.ambushes, [
        AmbushRow(680, 68_886, position, node, [69_062], 90_000),
      ]),
    )
  }
  let pad_to = fn(row) { Rows(..base(), pads: [row]) }
  let assert [entrance, ..entrances] = base().entrances
  let entrance_to = fn(row) { Rows(..base(), entrances: [row, ..entrances]) }
  let part_to = fn(location_id) {
    Rows(
      ..base(),
      parts: list.map(base().parts, fn(row) {
        case row.location_id {
          Some(_) -> PartRow(..row, location_id: Some(location_id))
          None -> row
        }
      }),
    )
  }
  [
    #(
      "a goal's creature has no Creature2 row",
      goal(base(), 4425, fn(row) {
        GoalRow(..row, creature_ids: [67_999, 999_999])
      }),
      [#("dungeon_goal", "Creature2 999999 has no row")],
    ),
    #(
      "an exit has no Creature2 row",
      Rows(..base(), dungeons: [
        DungeonRow(..dungeon, exit_creature_id: 999_999),
      ]),
      [#("dungeon", "Creature2 999999 has no row")],
    ),
    #(
      "an entrance has no Creature2 row",
      entrance_to(EntranceRow(..entrance, creature_id: 999_999)),
      [#("dungeon_entrance", "Creature2 999999 has no row")],
    ),
    #(
      "a return place has no WorldLocation2 row",
      entrance_to(EntranceRow(..entrance, return_location_id: 999_999)),
      [#("dungeon_entrance", "WorldLocation2 999999 has no row")],
    ),
    #(
      "a pad has no Creature2 row",
      pad_to(PadRow(..pad, creature_id: 999_999)),
      [#("dungeon_pad", "Creature2 999999 has no row")],
    ),
    #(
      "a door has no Creature2 row",
      Rows(..base(), doors: [DoorRow(..door, creature_id: 999_999)]),
      [#("dungeon_door", "Creature2 999999 has no row")],
    ),
    #(
      "the unit whose use opens a door has no Creature2 row",
      Rows(..base(), doors: [DoorRow(..door, used_creature_id: Some(999_999))]),
      [#("dungeon_door", "Creature2 999999 has no row")],
    ),
    #(
      "a walker has no Creature2 row",
      Rows(..base(), walks: [
        WalkRow(680, 68_886, 4655, False),
        WalkRow(680, 999_999, 4655, False),
      ]),
      [#("dungeon_walk", "Creature2 999999 has no row")],
    ),
    #(
      "an ambusher has no Creature2 row",
      Rows(..base(), ambushes: [
        AmbushRow(680, 68_886, 1, 1, [999_999], 90_000),
      ]),
      [#("dungeon_walk_ambush", "Creature2 999999 has no row")],
    ),
    #(
      "a window's creature has no Creature2 row",
      Rows(..base(), windows: [WindowRow(680, 999_999, None, Some(4655))]),
      [#("dungeon_window", "Creature2 999999 has no row")],
    ),
    #("a goal whose row never completes", with_kel_voreth(base(), Some(1695)), [
      #("dungeon_goal", "PublicEventObjective 1695 never completes"),
    ]),
    #(
      "a timer's objective is a step too",
      Rows(
        ..base(),
        goals: list.append(base().goals, [goal_row(4690, 680, Some(6), 1)]),
      ),
      [#("dungeon_event", "its timer's objective is a goal too")],
    ),
    #(
      "a walk that opens with the goal that waits for it",
      Rows(..base(), walks: [WalkRow(680, 68_886, 4641, False)]),
      [
        #("dungeon_goal", "its walk does not set out before it is needed"),
        #("dungeon_goal", "its walk does not set out before it is needed"),
      ],
    ),
    #(
      "a pad's landing has no WorldLocation2 row",
      pad_to(PadRow(..pad, landing_location_id: 999_999)),
      [#("dungeon_pad", "WorldLocation2 999999 has no row")],
    ),
    #(
      "a goal's objective is another event's",
      goal(base(), 4584, fn(row) { GoalRow(..row, objective_id: 444) }),
      [
        #(
          "dungeon_goal",
          "PublicEventObjective 444 is no objective of PublicEvent 680",
        ),
      ],
    ),
    #(
      "a timer's objective is missing",
      Rows(..base(), events: [
        EventRow(..event, timer_objective_id: Some(999_999)),
      ]),
      [
        #(
          "dungeon_event",
          "PublicEventObjective 999999 is no objective of PublicEvent 680",
        ),
      ],
    ),
    #(
      "a finder map of another world",
      Rows(..base(), dungeons: [
        DungeonRow(..dungeon, finder_map_id: Some(11)),
      ]),
      [#("dungeon", "MatchingGameMap 11 is no row of World 3180")],
    ),
    #(
      "a start in another world",
      Rows(..base(), dungeons: [
        DungeonRow(..dungeon, start_location_id: 17_697),
      ]),
      [#("dungeon", elsewhere)],
    ),
    #(
      "a landing in another world",
      pad_to(PadRow(..pad, landing_location_id: 17_697)),
      [#("dungeon_pad", elsewhere)],
    ),
    #(
      "a goal's landing has no WorldLocation2 row",
      goal(base(), 4425, fn(row) {
        GoalRow(..row, landing_location_id: Some(999_999))
      }),
      [#("dungeon_goal", "WorldLocation2 999999 has no row")],
    ),
    #(
      "a goal's landing in another world",
      goal(base(), 4425, fn(row) {
        GoalRow(..row, landing_location_id: Some(17_697))
      }),
      [#("dungeon_goal", elsewhere)],
    ),
    #(
      "an arrival in another world",
      goal(base(), 4421, fn(row) { GoalRow(..row, location_id: Some(17_697)) }),
      [#("dungeon_goal", elsewhere)],
    ),
    #("a straight way in another world", part_to(17_697), [
      #("dungeon_walk_part", elsewhere),
    ]),
    #(
      "an event of another world",
      Rows(
        ..base(),
        events: list.append(base().events, [event_row(161, 3180, 3202)]),
        goals: list.append(base().goals, [goal_row(445, 161, Some(1), 1)]),
      ),
      [#("dungeon_event", "PublicEvent 161 is no event of World 3180")],
    ),
    #(
      "a missing event",
      Rows(
        ..base(),
        events: list.append(base().events, [event_row(999_999, 3180, 3202)]),
        goals: list.append(base().goals, [goal_row(445, 999_999, Some(1), 1)]),
      ),
      [
        #("dungeon_event", "PublicEvent 999999 is no event of World 3180"),
        #(
          "dungeon_goal",
          "PublicEventObjective 445 is no objective of PublicEvent 999999",
        ),
      ],
    ),
    #(
      "a pad waits for another dungeon's goal",
      Rows(..with_kel_voreth(base(), Some(445)), pads: [
        PadRow(..pad, after_goal_id: Some(445)),
      ]),
      [#("dungeon_pad", "it waits for a goal of another dungeon")],
    ),
    #("an event with no step", with_kel_voreth(base(), None), [
      #("dungeon_event", "the event has no step"),
    ]),
    #(
      "an area in a zone with no WorldZone row",
      goal(base(), 4397, fn(row) { GoalRow(..row, area_zone_id: Some(999_999)) }),
      [#("dungeon_goal", "WorldZone 999999 has no row")],
    ),
    #(
      "an arrival with no place",
      goal(base(), 4655, fn(row) { GoalRow(..row, kind: dungeon_rows.Arrival) }),
      [#("dungeon_goal", "an arrival with no place")],
    ),
    #(
      "a bonus waits for a later one",
      goal(base(), 4416, fn(row) { GoalRow(..row, opens_after_id: Some(4584)) }),
      [#("dungeon_goal", "it waits for a bonus goal that is judged after it")],
    ),
    #(
      "a mark at a pause the walk lacks",
      Rows(
        ..base(),
        parts: list.filter(base().parts, fn(row) { row.pause_ms == None }),
      ),
      [#("dungeon_goal", "the walk of Creature2 68886 has no pause")],
    ),
    #(
      "a faction has no entrance",
      Rows(
        ..base(),
        entrances: list.filter(base().entrances, fn(row) {
          row.creature_id != 69_012
        }),
      ),
      [#("dungeon", "faction 167 has no entrance")],
    ),
    #(
      "a door opens by goals and by a use",
      Rows(..base(), doors: [
        DoorRow(..door, used_creature_id: Some(68_886)),
      ]),
      [#("dungeon_door", "it opens by goals and by a use")],
    ),
    #(
      "a door with a prop beside one without",
      Rows(..base(), doors: [door, DoorRow(680, 65_769, 0, None)]),
      [
        #(
          "dungeon_door",
          "its creature has a rule with a prop beside one without",
        ),
      ],
    ),
    #("a creature lies in two ambushes", ambush(base(), 1, 2), [
      #("dungeon_walk_ambush", "Creature2 69062 lies in two ambushes"),
    ]),
    #(
      "an ambush on a part that is no spline",
      Rows(..base(), ambushes: [
        AmbushRow(680, 68_886, 2, 1, [69_062], 90_000),
      ]),
      [#("dungeon_walk_ambush", "its part is no spline")],
    ),
  ]
  |> list.each(fn(case_) {
    let #(reason, rows, expected) = case_
    let assert Error(refusals) = dungeon_rows.select(rows:, tables:) as reason
    assert list.map(refusals, fn(refused: refusal.Refusal) {
        let Refusal(table:, rule:, ..) = refused
        #(table, rule)
      })
      == expected
      as reason
  })

  let assert Error([refused]) =
    dungeon_rows.select(
      rows: Rows(..base(), doors: [DoorRow(..door, creature_id: 999_999)]),
      tables:,
    )
  assert refused.row == RowName("680/999999/16071773869041")
    as "a door is named by its whole key, since one creature is many doors"
}

/// WorldLocation2 48716 is in Fragment Zero's World 3180, and 17697 is not. Spell4 39596 is
/// "Lightning Strike".
pub fn a_challenge_row_the_rules_deny_is_refused_test() -> Nil {
  use <- owned_test.run(20_000)
  let tables = fixture_tables.shared()
  // Goal 4584 watches a spell after 4416, which opens at a place.
  let challenge =
    base()
    |> goal(4584, fn(row) {
      GoalRow(..row, kind: dungeon_rows.NoHitBySpells, spell_ids: [39_596])
    })
    |> goal(4416, fn(row) {
      GoalRow(
        ..row,
        opens_near_radius: Some(10.0),
        opens_near_location_id: Some(48_716),
      )
    })
  let assert Ok(_) = dungeon_rows.select(rows: challenge, tables:)
    as "the rows the cases start from load"
  let placed = fn(change) { goal(challenge, 4416, change) }
  let ground = fn(x, z) {
    placed(fn(row) {
      GoalRow(
        ..row,
        opens_near_location_id: None,
        opens_near_x: x,
        opens_near_z: z,
      )
    })
  }
  let assert Ok(_) =
    dungeon_rows.select(rows: ground(Some(1.0), Some(2.0)), tables:)
    as "a ground place is the other form"
  let form = "a place is one WorldLocation2 or one x and z, with its radius"
  [
    #("neither form", ground(None, None), form),
    #("half a ground place", ground(Some(1.0), None), form),
    #(
      "both forms",
      placed(fn(row) {
        GoalRow(..row, opens_near_x: Some(1.0), opens_near_z: Some(2.0))
      }),
      form,
    ),
    #(
      "a place with no radius",
      placed(fn(row) { GoalRow(..row, opens_near_radius: None) }),
      form,
    ),
    #(
      "a radius of 0",
      placed(fn(row) { GoalRow(..row, opens_near_radius: Some(0.0)) }),
      "a place's radius is above 0",
    ),
    #(
      "a place with no WorldLocation2 row",
      placed(fn(row) { GoalRow(..row, opens_near_location_id: Some(999_999)) }),
      "WorldLocation2 999999 has no row",
    ),
    #(
      "a place in another world",
      placed(fn(row) { GoalRow(..row, opens_near_location_id: Some(17_697)) }),
      "WorldLocation2 17697 is not in World 3180",
    ),
    #(
      "a second opening beside the place",
      placed(fn(row) { GoalRow(..row, opens_with_id: Some(4397)) }),
      "it has a second opening beside its place",
    ),
    #(
      "a place on a step's goal",
      goal(challenge, 4397, fn(row) {
        GoalRow(
          ..row,
          opens_near_radius: Some(10.0),
          opens_near_location_id: Some(48_716),
        )
      }),
      "it has a second opening beside its place",
    ),
    #(
      "a spell with no Spell4 row",
      goal(challenge, 4584, fn(row) {
        GoalRow(..row, spell_ids: [39_596, 999_999])
      }),
      "Spell4 999999 has no row",
    ),
  ]
  |> list.each(fn(case_) {
    let #(reason, rows, rule) = case_
    let assert Error(refusals) = dungeon_rows.select(rows:, tables:) as reason
    assert list.map(refusals, fn(refused: refusal.Refusal) {
        #(refused.table, refused.rule)
      })
      == [#("dungeon_goal", rule)]
      as reason
  })
}

pub fn a_walk_along_a_spline_the_client_lacks_is_refused_with_the_other_rows_test() -> Nil {
  use <- owned_test.run(20_000)
  let tables = character_tables.content_tables()
  let assert Ok(_) = dungeon_rows.select_with_splines(rows: base(), tables:)
    as "the rows the cases start from load"
  let assert [pad] = base().pads
  let assert Error(refusals) =
    dungeon_rows.select_with_splines(
      rows: Rows(
        ..base(),
        pads: [PadRow(..pad, creature_id: 999_999)],
        parts: list.append(base().parts, [
          PartRow(680, 68_886, 4, Some(999_999), None, None),
        ]),
        ambushes: [AmbushRow(680, 68_886, 1, 9, [69_062], 90_000)],
      ),
      tables:,
    )
  assert refusals
    == [
      Refusal(
        "dungeon_pad",
        RowName("3180/999999"),
        "Creature2 999999 has no row",
      ),
      Refusal(
        "dungeon_walk_part",
        RowName("680/68886/4"),
        "Spline2 999999 has no row",
      ),
      Refusal(
        "dungeon_walk_ambush",
        RowName("680/68886/1/9"),
        "Spline2 21838 has no node of eventId 9",
      ),
    ]
}

pub fn an_ambush_at_a_node_before_the_one_met_earlier_is_refused_test() -> Nil {
  use <- owned_test.run(20_000)
  let walk =
    Rows(
      ..base(),
      parts: [
        PartRow(680, 68_886, 1, Some(21_842), None, None),
        PartRow(680, 68_886, 2, None, None, Some(5000)),
      ],
      ambushes: [
        AmbushRow(680, 68_886, 1, 1, [69_062], 90_000),
        AmbushRow(680, 68_886, 1, 2, [69_063], 90_000),
      ],
    )
  let assert Ok(_) =
    dungeon_rows.select_with_splines(
      rows: walk,
      tables: character_tables.content_tables(),
    )
    as "eventId 1 stands before eventId 2 on the client's spline 21842"
  // The same spline with the eventIds of its nodes 704805 and 704808 changed over.
  let nodes =
    list.map(fixture_tables.committed_rows(spline2_node.schema), fn(row) {
      let swap = fn(event_id) {
        let assert Ok(row) =
          fixture_tables.with_cells(schema: spline2_node.schema, row:, with: [
            #("eventId", Integer(event_id)),
          ])
        row
      }
      case row {
        [Integer(704_805), ..] -> swap(2)
        [Integer(704_808), ..] -> swap(1)
        _ -> row
      }
    })
  let tables = {
    use folder <- planted_table.in_folder([
      fixture_tables.file(spline2.schema),
      planted_table.file(schema: spline2_node.schema, rows: nodes),
    ])
    let assert Ok(splines) =
      store.read_without_digest(folder:, entries: [
        spline2.entry(),
        spline2_node.entry(),
      ])
    store.merge(tables: fixture_tables.shared(), more: splines)
  }
  assert dungeon_rows.select_with_splines(rows: walk, tables:)
    == Error([
      Refusal(
        "dungeon_walk_ambush",
        RowName("680/68886/1/2"),
        "its node lies before that of an ambush met earlier",
      ),
    ])
}

/// The records with what has no order sorted: entrances, steps, bonus goals and a walk's parts
/// keep theirs.
fn normalised(records: Selected) -> Selected {
  Selected(
    dungeons: sorted(records.dungeons, fn(record) { record.world_id }),
    pads: sorted(records.pads, fn(pad) { pad.creature_id })
      |> sorted(fn(pad) { pad.world_id }),
    events: sorted(
      list.map(records.events, fn(record) {
        dungeon_event.DungeonEvent(
          ..record,
          held: sorted(record.held, fn(held) { held.value }),
          // A stable sort by the prop, then by the creature.
            doors: sorted(record.doors, fn(door) {
              option.unwrap(dungeon_event.prop_of(door), 0)
            })
            |> sorted(fn(door) { door.creature.value }),
          walks: sorted(record.walks, fn(walk) { walk.creature.value }),
          windows: sorted(record.windows, fn(window) { window.creature.value }),
          waits: sorted(record.waits, fn(wait) { wait.objective.value }),
        )
      }),
      fn(record) { record.event_id.value },
    ),
  )
}

fn sorted(items: List(item), key: fn(item) -> Int) -> List(item) {
  list.sort(items, fn(first, second) { int.compare(key(first), key(second)) })
}

pub fn the_stored_dungeons_are_the_records_the_rule_tests_walk_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let stored =
    content_support.dungeon_records(database:, tables: fixture_tables.shared())
    |> without_later_places(database:)
  let records = dungeon_content.records()
  // The first event with two of its steps in the other order.
  let swapped =
    Selected(
      ..records,
      events: list.map(records.events, fn(record) {
        case record.event_id, record.steps {
          PublicEventId(161), [first, second, ..rest] ->
            dungeon_event.DungeonEvent(..record, steps: [second, first, ..rest])
          _, _ -> record
        }
      }),
    )
  [
    #("the stored rows give the records", records, True),
    #("one changed step is found", swapped, False),
  ]
  |> list.each(fn(row) {
    let #(reason, expected, same) = row
    assert { normalised(stored) == normalised(expected) } == same as reason
  })
}

/// The stored records without the later places' dungeons, events and pads
/// (`content_support.later_places`).
fn without_later_places(
  stored: Selected,
  database database: String,
) -> Selected {
  let worlds = content_support.later_places(database:)
  let events =
    content_support.ids(
      database:,
      sql: "select event_id from dungeon_event where "
        <> content_support.in_later_places(database:),
    )
  Selected(
    dungeons: list.filter(stored.dungeons, fn(record) {
      !list.contains(worlds, record.world_id)
    }),
    events: list.filter(stored.events, fn(record) {
      !list.contains(events, record.event_id.value)
    }),
    pads: list.filter(stored.pads, fn(pad) {
      !list.contains(worlds, pad.world_id)
    }),
  )
}

pub fn only_the_places_after_the_six_are_emptied_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  // A seventh dungeon, of a world no client row has, with one spawn in it.
  content_support.change(
    database:,
    sql: "insert into dungeon (world_id, start_location_id, exit_creature_id, clicked, source) values (1, 1, 1, false, 'server_choice');
insert into spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id) values ('server_choice', 0, 1, 1, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0)",
  )
  let six = content_support.six_places()
  let dungeons =
    content_support.ids(database:, sql: "select world_id from dungeon")
  let spawn_worlds = fn() {
    list.map(content_support.stored_spawns(database:), fn(row) { row.world_id })
  }
  let before = spawn_worlds()
  // The six and the open World 3460 hold spawns to keep.
  assert list.all([1, 3460, ..six], list.contains(before, _))
  let later = content_support.later_places(database:)
  assert list.contains(later, 1) as "a dungeon beside the six is a later place"
  assert !list.any(six, list.contains(later, _))
    as "none of the six is a later place"
  content_support.empty_later_places(database:)
  assert spawn_worlds()
    == list.filter(before, fn(world_id) {
      list.contains(six, world_id) || !list.contains(dungeons, world_id)
    })
    as "the later places' spawns go, and the six and the open worlds keep theirs"
}

/// Rows the cases start from: a dungeon of a world no client row has, two events of it, a goal
/// of each, a bonus goal, a walk with one part and a door.
const scene =
  "
insert into dungeon (world_id, start_location_id, exit_creature_id, clicked, source) values (1, 1, 1, false, 'server_choice');
insert into dungeon_event (event_id, world_id, timer_objective_id, timer_within_ms, source) values (1, 1, 1, 1, 'server_choice'), (2, 1, 1, 1, 'server_choice');
insert into dungeon_goal (objective_id, event_id, step, position, kind, source) values (1, 1, 1, 1, 'counted', 'server_choice'), (2, 2, 1, 1, 'counted', 'server_choice'), (3, 1, null, 1, 'counted', 'server_choice');
insert into dungeon_walk (event_id, creature_id, opens_goal_id, with_group, source) values (1, 7, 1, false, 'server_choice');
insert into dungeon_walk_part (event_id, creature_id, position, spline_id, source) values (1, 7, 1, 5, 'server_choice');
insert into dungeon_door (event_id, creature_id, prop, source) values (1, 9, 0, 'server_choice');
"

/// An insert of one goal of event 1, its columns after `source` given as `columns` and `values`.
fn goal_insert(columns: String, values: String) -> String {
  "insert into dungeon_goal (objective_id, event_id, source, "
  <> columns
  <> ") values (10, 1, 'server_choice', "
  <> values
  <> ")"
}

/// An insert of one quest goal of quest 10125.
fn quest_goal_insert(values: String) -> String {
  "insert into dungeon_quest_goal (quest2_id, objective_id, event_id, opens_goal_id, source) values (10125, "
  <> values
  <> ", 'server_choice')"
}

pub fn a_quest_goal_row_the_tables_deny_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  // The load: QuestObjective 19343 is Outpost M-13's, which Quest2 10126 does not list, and
  // a player who arrives after the win is told of no goal beside the steps, such as 4416.
  assert dungeon_rows.select(
      rows: Rows(..base(), quest_goals: [
        QuestGoalRow(10_126, 19_343, 680, None),
        QuestGoalRow(10_126, 19_344, 680, Some(4416)),
        QuestGoalRow(10_126, 19_344, 680, Some(4425)),
      ]),
      tables: fixture_tables.shared(),
    )
    == Error([
      Refusal(
        "dungeon_quest_goal",
        RowName("10126/19343"),
        "Quest2 10126 does not list QuestObjective 19343",
      ),
      Refusal(
        "dungeon_quest_goal",
        RowName("10126/19344"),
        "PublicEventObjective 4416 is a goal of no step",
      ),
    ])
  // The database: 19343 is held (migration 0039), objective 1 is not, goal 2 is event 2's.
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(database:, sql: scene)
  [
    #(
      "an event that is not stored",
      quest_goal_insert("19343, 999, null"),
      "dungeon_quest_goal_event_is_stored",
    ),
    #(
      "another event's goal",
      quest_goal_insert("19343, 1, 2"),
      "dungeon_quest_goal_opens_with_a_goal_of_its_event",
    ),
    #(
      "an objective that is not held",
      quest_goal_insert("1, 1, null"),
      "dungeon_quest_goal_objective_is_held",
    ),
  ]
  |> list.each(fn(row) {
    let #(why, sql, constraint) = row
    assert string.contains(
      content_support.refused(database:, statement: sql),
      constraint,
    )
      as why
  })
  content_support.change(database:, sql: quest_goal_insert("19343, 1, 1"))
}

pub fn the_dungeon_tables_refuse_a_row_that_breaks_their_shape_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(database:, sql: scene)
  [
    #(
      "a named goal with no creature",
      goal_insert("step, position, kind", "1, 2, 'named'"),
      "dungeon_goal_only_a_goal_that_names_creatures_has_some",
    ),
    #(
      "creatures with no source",
      goal_insert("step, position, kind, creature_ids", "1, 2, 'named', '{5}'"),
      "dungeon_goal_creatures_have_their_source",
    ),
    #(
      "a creature id of 0",
      goal_insert(
        "step, position, kind, creature_ids, creature_source",
        "1, 2, 'named', '{0}', 'server_choice'",
      ),
      "dungeon_goal_creatures_are_positive",
    ),
    #(
      "weights of another length",
      goal_insert(
        "step, position, kind, creature_ids, creature_source, creature_weights, weight_source",
        "1, 2, 'named', '{5}', 'server_choice', '{1,2}', 'server_choice'",
      ),
      "dungeon_goal_each_creature_has_its_weight",
    ),
    #(
      "weights on a goal of uses",
      goal_insert(
        "step, position, kind, creature_ids, creature_source, creature_weights, weight_source",
        "1, 2, 'used_of', '{5}', 'server_choice', '{1}', 'server_choice'",
      ),
      "dungeon_goal_each_creature_has_its_weight",
    ),
    #(
      "a weight of 0",
      goal_insert(
        "step, position, kind, creature_ids, creature_source, creature_weights, weight_source",
        "1, 2, 'named', '{5}', 'server_choice', '{0}', 'server_choice'",
      ),
      "dungeon_goal_weights_are_positive",
    ),
    #(
      "an empty weight",
      goal_insert(
        "step, position, kind, creature_ids, creature_source, creature_weights, weight_source",
        "1, 2, 'named', '{5}', 'server_choice', '{null}', 'server_choice'",
      ),
      "dungeon_goal_weights_are_positive",
    ),
    #(
      "weights with no source",
      goal_insert(
        "step, position, kind, creature_ids, creature_source, creature_weights",
        "1, 2, 'named', '{5}', 'server_choice', '{1}'",
      ),
      "dungeon_goal_weights_have_their_source",
    ),
    #(
      "a landing with no source",
      goal_insert(
        "step, position, kind, landing_location_id",
        "1, 2, 'counted', 5",
      ),
      "dungeon_goal_landings_have_their_source",
    ),
    #(
      "a source with no landing",
      goal_insert(
        "step, position, kind, landing_source",
        "1, 2, 'counted', 'server_choice'",
      ),
      "dungeon_goal_landings_have_their_source",
    ),
    #(
      "a landing id of 0",
      goal_insert(
        "step, position, kind, landing_location_id, landing_source",
        "1, 2, 'counted', 0, 'server_choice'",
      ),
      "dungeon_goal_landing_id_is_positive",
    ),
    #(
      "a landing on a bonus goal",
      goal_insert(
        "position, kind, landing_location_id, landing_source",
        "2, 'counted', 5, 'server_choice'",
      ),
      "dungeon_goal_only_a_step_has_a_landing",
    ),
    #(
      "a step and an opener together",
      goal_insert("step, position, kind, opens_after_id", "1, 2, 'counted', 1"),
      "dungeon_goal_only_a_bonus_waits_for_one_goal",
    ),
    #(
      "two bonus goals at one position",
      goal_insert("position, kind", "1, 'counted'"),
      "dungeon_goal_position_is_one_of_its_step",
    ),
    #(
      "a goal that waits for another event's goal",
      goal_insert("position, kind, opens_after_id", "2, 'counted', 2"),
      "dungeon_goal_opens_after_a_goal_of_its_event",
    ),
    #(
      "a goal that opens with another event's goal",
      goal_insert("position, kind, opens_with_id", "2, 'counted', 2"),
      "dungeon_goal_opens_with_a_goal_of_its_event",
    ),
    #(
      "a timer with no time",
      "insert into dungeon_event (event_id, world_id, timer_objective_id, source) values (3, 1, 1, 'server_choice')",
      "dungeon_event_timer_is_whole",
    ),
    #(
      "a mark on a walker with no walk",
      goal_insert(
        "step, position, kind, walker_id, walk_mark",
        "1, 3, 'counted', 8, 'end'",
      ),
      "dungeon_goal_mark_is_on_a_walk_of_its_event",
    ),
    #(
      "a circle with no source",
      "insert into dungeon (world_id, start_location_id, exit_creature_id, clicked, circle_x, circle_z, circle_radius, source) values (2, 1, 1, false, 1, 1, 1, 'server_choice')",
      "dungeon_circle_is_whole_with_its_source",
    ),
    #(
      "medals that do not rise",
      "insert into dungeon_event (event_id, world_id, timer_objective_id, timer_within_ms, medal_bronze, medal_silver, medal_gold, medal_source, source) values (3, 1, 1, 1, 3, 2, 1, 'server_choice', 'server_choice')",
      "dungeon_event_medals_rise",
    ),
    #(
      "a door goal of another event",
      "insert into dungeon_door_goal (event_id, creature_id, prop, objective_id, source) values (1, 9, 0, 2, 'server_choice')",
      "dungeon_door_goal_is_a_goal_of_its_event",
    ),
    #(
      "a part that is two things",
      "insert into dungeon_walk_part (event_id, creature_id, position, spline_id, pause_ms, source) values (1, 7, 2, 1, 1, 'server_choice')",
      "dungeon_walk_part_is_one_thing",
    ),
    #(
      "an area that is a zone and a circle",
      goal_insert(
        "step, position, kind, area_zone_id, area_x, area_z, area_radius, area_source",
        "1, 2, 'arrived', 1, 1, 1, 1, 'server_choice'",
      ),
      "dungeon_goal_area_is_one_thing_with_its_source",
    ),
    #(
      "an area on a goal that is no arrival",
      goal_insert(
        "step, position, kind, area_zone_id, area_source",
        "1, 2, 'counted', 1, 'server_choice'",
      ),
      "dungeon_goal_only_an_arrival_has_an_area",
    ),
    #(
      "an unhit goal with no spell",
      goal_insert("position, kind, opens_after_id", "2, 'unhit', 3"),
      "dungeon_goal_only_an_unhit_goal_has_spells",
    ),
    #(
      "spells on a counted goal",
      goal_insert(
        "position, kind, spell_ids, spell_source",
        "2, 'counted', '{5}', 'server_choice'",
      ),
      "dungeon_goal_only_an_unhit_goal_has_spells",
    ),
    #(
      "an unhit goal with no opening",
      goal_insert(
        "position, kind, spell_ids, spell_source",
        "2, 'unhit', '{5}', 'server_choice'",
      ),
      "dungeon_goal_an_unhit_goal_has_one_opener",
    ),
    #(
      "an unhit goal with two openings",
      goal_insert(
        "position, kind, spell_ids, spell_source, opens_with_id, opens_after_id",
        "2, 'unhit', '{5}', 'server_choice', 3, 3",
      ),
      "dungeon_goal_an_unhit_goal_has_one_opener",
    ),
    #(
      "a spell id of 0",
      goal_insert(
        "position, kind, opens_after_id, spell_ids, spell_source",
        "2, 'unhit', 3, '{0}', 'server_choice'",
      ),
      "dungeon_goal_spells_are_positive",
    ),
    #(
      "spells with no source",
      goal_insert(
        "position, kind, opens_after_id, spell_ids",
        "2, 'unhit', 3, '{5}'",
      ),
      "dungeon_goal_spells_have_their_source",
    ),
    #(
      "a place with a radius alone",
      goal_insert(
        "position, kind, opens_near_radius, opens_near_source",
        "2, 'counted', 1, 'server_choice'",
      ),
      "dungeon_goal_a_place_is_whole",
    ),
    #(
      "a place with both forms",
      goal_insert(
        "position, kind, opens_near_radius, opens_near_location_id, opens_near_x, opens_near_z, opens_near_source",
        "2, 'counted', 1, 5, 1, 1, 'server_choice'",
      ),
      "dungeon_goal_a_place_is_whole",
    ),
    #(
      "a place with an x and no z",
      goal_insert(
        "position, kind, opens_near_radius, opens_near_x, opens_near_source",
        "2, 'counted', 1, 1, 'server_choice'",
      ),
      "dungeon_goal_a_place_is_whole",
    ),
    #(
      "a place of radius 0",
      goal_insert(
        "position, kind, opens_near_radius, opens_near_location_id, opens_near_source",
        "2, 'counted', 0, 5, 'server_choice'",
      ),
      "dungeon_goal_a_place_has_a_size",
    ),
    #(
      "a place with no source",
      goal_insert(
        "position, kind, opens_near_radius, opens_near_location_id",
        "2, 'counted', 1, 5",
      ),
      "dungeon_goal_places_have_their_source",
    ),
    #(
      "a place beside an opener",
      goal_insert(
        "position, kind, opens_after_id, opens_near_radius, opens_near_location_id, opens_near_source",
        "2, 'counted', 3, 1, 5, 'server_choice'",
      ),
      "dungeon_goal_only_a_bonus_waits_for_one_goal",
    ),
  ]
  |> list.each(fn(row) {
    let #(reason, statement, constraint) = row
    let refused = content_support.refused(database:, statement:)
    assert string.contains(refused, constraint) as { reason <> ": " <> refused }
  })
}
