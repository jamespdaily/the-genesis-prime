//// The built dungeons' records as the rule tests walk them, and the pads, for a test whose
//// tables come from no content load: the dungeon tables hold the same
//// (`the_stored_dungeons_are_the_records_the_rule_tests_walk_test`).

import genesis_prime/data/table/id.{
  Creature2Id, Faction2Id, PublicEventId, PublicEventObjectiveId, Quest2Id,
  Spell4Id, WorldLocation2Id,
}
import genesis_prime/data/table/loader/store
import genesis_prime/data/world/dungeon
import genesis_prime/data/world/dungeon_event.{
  AfterGoal, AfterGoals, AfterUse, Alone, Ambush, Arrived, AtEnd, AtGround,
  AtLocation, AtOpening, AtPause, AtPlace, AtWin, Bonus, Counted, Door,
  DungeonEvent, InCircle, InZone, Medals, Named, Pause, PropDoor, QuestGoal,
  Spline, Straight, TimerBonus, Unhit, Used, UsedOf, Wait, Walk, Walked, Weighed,
  Window, WithEvent, WithGoal, WithTheGroup,
}
import genesis_prime/data/world/dungeon_rows.{type Selected, Selected}
import genesis_prime/data/world/public_event
import genesis_prime/data/world/soldier_event
import genesis_prime/data/world/start_place
import genesis_prime/root/content/dungeon as content_dungeon
import genesis_prime/root/content/soldier_event as content_soldier_event
import genesis_prime/shared/flight/flight_book
import genesis_prime/shared/player/zone_exit
import gleam/dict
import gleam/option.{None, Some}
import support/database_support
import support/owned_key

/// The records, in the order the rule tests walk them.
pub fn records() -> Selected {
  Selected(dungeons:, pads:, events: [
    kel_voreth,
    stormtalons_lair,
    swordmaiden,
    skullcano,
    infestation,
    fragment_zero,
  ])
}

/// Puts the records' dungeons and events under the key, once, as the content load puts the
/// rows', with no zone exit and no Soldier event.
pub fn put(key key: store.Key) -> Nil {
  content_dungeon.put(key:, selected: records())
  zone_exit.put(key:, exits: zone_exit.none())
  content_soldier_event.put(key:, events: soldier_event.indexed(events: []))
}

/// Puts a flight book under the key, once, in which no route has a path: a test that buys a flight
/// puts its own.
pub fn put_no_flight_paths(key key: store.Key) -> Nil {
  flight_book.put(
    key:,
    book: flight_book.FlightBook(paths: dict.new(), left_out: []),
  )
}

/// `tables` naming a key that holds the built dungeons and their events and a flight book with no
/// path, as a load's tables name its own. The terms are put once for the run.
pub fn named(tables tables: store.Tables) -> store.Tables {
  let key =
    database_support.once("built_dungeons_key", fn() {
      let key = owned_key.new_shared_key()
      put(key:)
      put_no_flight_paths(key:)
      key
    })
  store.with_content(tables:, key:)
}

const dungeons: List(dungeon.Dungeon) = [
  dungeon.Dungeon(
    world_id: 1336,
    entrances: [dungeon.Entrance(33_528, 24_997, faction: None)],
    exit_creature_id: 40_771,
    start_location_id: 40_297,
    entry: dungeon.WalkedInto(None),
    fall_height: None,
    finder_map_id: Some(11),
    landings: [],
  ),
  dungeon.Dungeon(
    world_id: 382,
    entrances: [dungeon.Entrance(23_700, 12_676, faction: None)],
    exit_creature_id: 40_770,
    start_location_id: 17_697,
    entry: dungeon.WalkedInto(
      Some(public_event.Circle(x: 5592.87, z: -1783.6, radius: 2.5)),
    ),
    fall_height: None,
    finder_map_id: Some(10),
    landings: [],
  ),
  dungeon.Dungeon(
    world_id: 1271,
    entrances: [dungeon.Entrance(52_411, 32_913, faction: None)],
    exit_creature_id: 41_148,
    // A guess: the row before the three wing entrances 34429 to 34431, on the ground.
    start_location_id: 34_428,
    entry: dungeon.WalkedInto(
      Some(public_event.Circle(x: 549.6, z: -3801.0, radius: 4.0)),
    ),
    fall_height: Some(-900.0),
    finder_map_id: Some(12),
    landings: [],
  ),
  dungeon.Dungeon(
    world_id: 1263,
    entrances: [dungeon.Entrance(32_444, 45_623, faction: None)],
    exit_creature_id: 40_772,
    start_location_id: 17_870,
    entry: dungeon.Clicked(reach: 9.0),
    fall_height: None,
    finder_map_id: Some(8),
    landings: [],
  ),
  dungeon.Dungeon(
    world_id: 1232,
    entrances: [
      dungeon.Entrance(
        22_988,
        16_585,
        faction: Some(Faction2Id(start_place.exile)),
      ),
      dungeon.Entrance(
        36_831,
        28_998,
        faction: Some(Faction2Id(start_place.dominion)),
      ),
    ],
    exit_creature_id: 22_806,
    start_location_id: 49_654,
    entry: dungeon.Clicked(reach: 9.0),
    fall_height: None,
    finder_map_id: None,
    landings: [],
  ),
  dungeon.Dungeon(
    world_id: 3180,
    entrances: [
      dungeon.Entrance(
        68_961,
        49_362,
        faction: Some(Faction2Id(start_place.dominion)),
      ),
      dungeon.Entrance(
        69_029,
        49_361,
        faction: Some(Faction2Id(start_place.dominion)),
      ),
      dungeon.Entrance(
        69_012,
        49_337,
        faction: Some(Faction2Id(start_place.exile)),
      ),
      dungeon.Entrance(
        69_030,
        49_363,
        faction: Some(Faction2Id(start_place.exile)),
      ),
    ],
    exit_creature_id: 69_013,
    start_location_id: 48_725,
    entry: dungeon.Clicked(reach: 9.0),
    fall_height: None,
    finder_map_id: None,
    landings: [],
  ),
]

const pads = [
  dungeon.Pad(1271, 42_801, 22_069, after: None),
  dungeon.Pad(1271, 42_803, 22_069, after: None),
  dungeon.Pad(1271, 42_804, 22_069, after: None),
  dungeon.Pad(1263, 25_368, 18_120, after: Some(PublicEventObjectiveId(323))),
]

const incubation_airlock =
  Some(InCircle(public_event.Circle(x: 9680.8, z: -6098.5, radius: 16.0)))

const biomatics_airlock =
  Some(InCircle(public_event.Circle(x: 10_117.7, z: -6117.8, radius: 16.0)))

const life_overseers_creche = Some(InZone(4623))

const infestation_first_hall =
  Some(InCircle(public_event.Circle(x: 0.03, z: 71.0, radius: 50.0)))

const kel_voreth =
  DungeonEvent(
    event_id: PublicEventId(161),
    steps: [
      [
        Named(
          PublicEventObjectiveId(445),
          creatures: [
            Weighed(Creature2Id(51_068), 1),
            Weighed(Creature2Id(51_069), 1),
            Weighed(Creature2Id(50_991), 1),
            Weighed(Creature2Id(50_992), 1),
          ],
        ),
      ],
      [Counted(PublicEventObjectiveId(444))],
      [Counted(PublicEventObjectiveId(446))],
      [
        Named(
          PublicEventObjectiveId(449),
          creatures: [
            Weighed(Creature2Id(32_531), 1),
            Weighed(Creature2Id(32_533), 1),
          ],
        ),
      ],
    ],
    bonus: [
      Bonus(
        Counted(PublicEventObjectiveId(453)),
        AfterGoal(PublicEventObjectiveId(444)),
      ),
      Bonus(
        Counted(PublicEventObjectiveId(450)),
        AfterGoal(PublicEventObjectiveId(444)),
      ),
      Bonus(
        Used(PublicEventObjectiveId(451)),
        AfterGoal(PublicEventObjectiveId(446)),
      ),
      Bonus(
        Used(PublicEventObjectiveId(456)),
        AfterGoal(PublicEventObjectiveId(444)),
      ),
      Bonus(
        Used(PublicEventObjectiveId(461)),
        AfterGoal(PublicEventObjectiveId(446)),
      ),
      Bonus(
        Counted(PublicEventObjectiveId(846)),
        AtPlace(AtGround(457.15, 815.21), radius: 20.0),
      ),
      Bonus(
        Unhit(
          PublicEventObjectiveId(976),
          spells: [Spell4Id(39_342)],
          boss: PublicEventObjectiveId(446),
        ),
        AfterGoal(PublicEventObjectiveId(446)),
      ),
    ],
    timer: Some(TimerBonus(PublicEventObjectiveId(3202), within_ms: 2_400_000)),
    medals: Some(Medals(bronze: 3500, silver: 6000, gold: 6800)),
    held: [],
    doors: [
      Door(Creature2Id(32_778), opened_by: [PublicEventObjectiveId(445)]),
      Door(Creature2Id(32_779), opened_by: [PublicEventObjectiveId(444)]),
      Door(Creature2Id(54_221), opened_by: [PublicEventObjectiveId(446)]),
      Door(Creature2Id(34_155), opened_by: []),
    ],
    walks: [],
    windows: [],
    waits: [],
    quest_goals: [],
  )

const stormtalons_lair =
  DungeonEvent(
    event_id: PublicEventId(145),
    steps: [
      [Counted(PublicEventObjectiveId(312))],
      [Counted(PublicEventObjectiveId(313))],
      [
        Named(
          PublicEventObjectiveId(314),
          creatures: [Weighed(Creature2Id(17_163), 1)],
        ),
      ],
    ],
    bonus: [
      Bonus(Counted(PublicEventObjectiveId(556)), WithEvent),
      Bonus(Used(PublicEventObjectiveId(464)), WithEvent),
      Bonus(Used(PublicEventObjectiveId(554)), WithEvent),
      Bonus(Used(PublicEventObjectiveId(555)), WithEvent),
      Bonus(Counted(PublicEventObjectiveId(557)), WithEvent),
      Bonus(Counted(PublicEventObjectiveId(843)), WithEvent),
      Bonus(
        Unhit(
          PublicEventObjectiveId(2382),
          spells: [Spell4Id(39_596)],
          boss: PublicEventObjectiveId(314),
        ),
        WithGoal(PublicEventObjectiveId(314)),
      ),
    ],
    timer: Some(TimerBonus(PublicEventObjectiveId(3201), within_ms: 2_400_000)),
    medals: Some(Medals(bronze: 3125, silver: 5625, gold: 6425)),
    held: [],
    doors: [
      Door(Creature2Id(35_180), opened_by: [PublicEventObjectiveId(312)]),
      Door(Creature2Id(40_735), opened_by: []),
      Door(Creature2Id(36_078), opened_by: [PublicEventObjectiveId(313)]),
      Door(Creature2Id(36_079), opened_by: []),
    ],
    walks: [],
    windows: [],
    waits: [],
    quest_goals: [],
  )

const swordmaiden =
  DungeonEvent(
    event_id: PublicEventId(166),
    steps: [
      [Counted(PublicEventObjectiveId(479))],
      [
        Counted(PublicEventObjectiveId(480)),
        Counted(PublicEventObjectiveId(483)),
        Counted(PublicEventObjectiveId(486)),
      ],
      [Counted(PublicEventObjectiveId(492))],
    ],
    bonus: [
      Bonus(Counted(PublicEventObjectiveId(493)), WithEvent),
      Bonus(Counted(PublicEventObjectiveId(494)), WithEvent),
      Bonus(Counted(PublicEventObjectiveId(500)), WithEvent),
      Bonus(Counted(PublicEventObjectiveId(1366)), WithEvent),
      Bonus(Counted(PublicEventObjectiveId(495)), WithEvent),
      Bonus(
        Named(
          PublicEventObjectiveId(501),
          creatures: [
            Weighed(Creature2Id(28_665), 1),
            Weighed(Creature2Id(28_780), 1),
            Weighed(Creature2Id(28_795), 1),
          ],
        ),
        WithEvent,
      ),
      Bonus(
        Named(
          PublicEventObjectiveId(502),
          creatures: [
            Weighed(Creature2Id(28_878), 1),
            Weighed(Creature2Id(28_929), 1),
            Weighed(Creature2Id(41_203), 1),
          ],
        ),
        WithEvent,
      ),
      Bonus(
        Named(
          PublicEventObjectiveId(503),
          creatures: [
            Weighed(Creature2Id(29_248), 1),
            Weighed(Creature2Id(29_251), 1),
          ],
        ),
        WithEvent,
      ),
      Bonus(
        Named(
          PublicEventObjectiveId(630),
          creatures: [Weighed(Creature2Id(28_801), 1)],
        ),
        WithEvent,
      ),
      Bonus(
        Named(
          PublicEventObjectiveId(641),
          creatures: [Weighed(Creature2Id(30_208), 1)],
        ),
        WithEvent,
      ),
      Bonus(Used(PublicEventObjectiveId(496)), WithEvent),
      Bonus(Used(PublicEventObjectiveId(499)), WithEvent),
      Bonus(
        Named(
          PublicEventObjectiveId(504),
          creatures: [Weighed(Creature2Id(29_254), 1)],
        ),
        WithEvent,
      ),
      Bonus(Counted(PublicEventObjectiveId(505)), WithEvent),
      Bonus(
        Named(
          PublicEventObjectiveId(629),
          creatures: [Weighed(Creature2Id(28_774), 1)],
        ),
        WithEvent,
      ),
      Bonus(
        Named(
          PublicEventObjectiveId(639),
          creatures: [Weighed(Creature2Id(29_198), 1)],
        ),
        WithEvent,
      ),
      Bonus(
        Counted(PublicEventObjectiveId(1504)),
        AtPlace(AtLocation(WorldLocation2Id(32_477)), radius: 125.0),
      ),
      Bonus(
        Unhit(
          PublicEventObjectiveId(2385),
          spells: [Spell4Id(43_316)],
          boss: PublicEventObjectiveId(480),
        ),
        WithGoal(PublicEventObjectiveId(480)),
      ),
    ],
    timer: Some(TimerBonus(PublicEventObjectiveId(3204), within_ms: 3_600_000)),
    medals: Some(Medals(bronze: 6800, silver: 9000, gold: 9600)),
    held: [],
    doors: [
      // A guess that this is the temple's door: its name, "Sanctum Door", and the map's one
      // boss door.
      Door(
        Creature2Id(29_894),
        opened_by: [
          PublicEventObjectiveId(480),
          PublicEventObjectiveId(483),
          PublicEventObjectiveId(486),
        ],
      ),
      // A guess that these are the vine doors: the name "Torine Route Door" and their model.
      Door(Creature2Id(39_856), opened_by: []),
      // A guess that these are the boss walls: the name "Generic Boss Door" and their model.
      Door(Creature2Id(44_332), opened_by: []),
    ],
    walks: [],
    windows: [],
    waits: [],
    quest_goals: [
      QuestGoal(
        Quest2Id(9742),
        objective_index: 0,
        amount: 1,
        moment: AtOpening(PublicEventObjectiveId(492)),
      ),
      QuestGoal(
        Quest2Id(9743),
        objective_index: 0,
        amount: 1,
        moment: AtOpening(PublicEventObjectiveId(492)),
      ),
    ],
  )

const skullcano =
  DungeonEvent(
    event_id: PublicEventId(148),
    steps: [
      [Counted(PublicEventObjectiveId(322))],
      [Counted(PublicEventObjectiveId(323))],
      [
        Named(
          PublicEventObjectiveId(324),
          creatures: [
            Weighed(Creature2Id(24_489), 1),
            Weighed(Creature2Id(24_895), 1),
          ],
        ),
      ],
    ],
    bonus: [
      Bonus(Counted(PublicEventObjectiveId(321)), WithEvent),
      Bonus(Counted(PublicEventObjectiveId(440)), WithEvent),
      Bonus(Counted(PublicEventObjectiveId(334)), WithEvent),
      Bonus(Used(PublicEventObjectiveId(333)), WithEvent),
      Bonus(Used(PublicEventObjectiveId(335)), WithEvent),
      Bonus(
        Counted(PublicEventObjectiveId(338)),
        AfterGoal(PublicEventObjectiveId(322)),
      ),
      Bonus(Used(PublicEventObjectiveId(365)), WithEvent),
      Bonus(
        Named(
          PublicEventObjectiveId(841),
          creatures: [
            Weighed(Creature2Id(24_489), 1),
            Weighed(Creature2Id(24_895), 1),
          ],
        ),
        AfterGoal(PublicEventObjectiveId(323)),
      ),
      Bonus(
        Unhit(
          PublicEventObjectiveId(942),
          spells: [Spell4Id(36_437)],
          boss: PublicEventObjectiveId(322),
        ),
        WithGoal(PublicEventObjectiveId(322)),
      ),
    ],
    timer: Some(TimerBonus(PublicEventObjectiveId(3203), within_ms: 2_700_000)),
    medals: Some(Medals(bronze: 4000, silver: 6500, gold: 7100)),
    held: [],
    doors: [
      Door(Creature2Id(32_942), opened_by: [PublicEventObjectiveId(322)]),
      // The wall by Octog, a guess that it stands open.
      Door(Creature2Id(44_332), opened_by: []),
      Door(Creature2Id(32_943), opened_by: [PublicEventObjectiveId(323)]),
    ],
    walks: [],
    windows: [],
    waits: [],
    quest_goals: [],
  )

const infestation =
  DungeonEvent(
    event_id: PublicEventId(95),
    steps: [
      [
        Arrived(
          PublicEventObjectiveId(1005),
          place: None,
          further: infestation_first_hall,
        ),
      ],
      [Used(PublicEventObjectiveId(228))],
      [Used(PublicEventObjectiveId(1007))],
      [
        Arrived(
          PublicEventObjectiveId(1438),
          place: Some(WorldLocation2Id(32_902)),
          further: None,
        ),
      ],
      [Used(PublicEventObjectiveId(230))],
      [
        Named(
          PublicEventObjectiveId(229),
          creatures: [Weighed(Creature2Id(22_669), 1)],
        ),
        Named(
          PublicEventObjectiveId(1500),
          creatures: [Weighed(Creature2Id(26_833), 1)],
        ),
      ],
    ],
    bonus: [],
    timer: Some(TimerBonus(PublicEventObjectiveId(4703), within_ms: 1_080_000)),
    medals: None,
    held: [
      PublicEventObjectiveId(1007),
      PublicEventObjectiveId(229),
      PublicEventObjectiveId(1500),
    ],
    doors: [
      PropDoor(
        Creature2Id(22_494),
        prop: 1_070_889,
        opens: AfterGoals([PublicEventObjectiveId(228)]),
      ),
      PropDoor(
        Creature2Id(22_494),
        prop: 2_209_465,
        opens: AfterGoals([PublicEventObjectiveId(1007)]),
      ),
      PropDoor(
        Creature2Id(22_494),
        prop: 1_070_904,
        opens: AfterUse(used: Creature2Id(22_662)),
      ),
    ],
    walks: [],
    windows: [],
    waits: [],
    quest_goals: [
      QuestGoal(Quest2Id(10_127), objective_index: 0, amount: 1, moment: AtWin),
    ],
  )

const fragment_zero =
  DungeonEvent(
    event_id: PublicEventId(680),
    steps: [
      [Arrived(PublicEventObjectiveId(4397), place: None, further: None)],
      [Arrived(PublicEventObjectiveId(4422), place: None, further: None)],
      [
        Named(
          PublicEventObjectiveId(4425),
          creatures: [
            Weighed(Creature2Id(67_999), 1),
            Weighed(Creature2Id(68_000), 1),
          ],
        ),
      ],
      [
        Arrived(
          PublicEventObjectiveId(4426),
          place: None,
          further: incubation_airlock,
        ),
      ],
      [
        Arrived(
          PublicEventObjectiveId(4421),
          place: Some(WorldLocation2Id(48_716)),
          further: None,
        ),
      ],
      [
        Counted(PublicEventObjectiveId(4423)),
        Counted(PublicEventObjectiveId(4449)),
        Counted(PublicEventObjectiveId(4450)),
        Used(PublicEventObjectiveId(4424)),
      ],
      [
        Arrived(
          PublicEventObjectiveId(4427),
          place: None,
          further: incubation_airlock,
        ),
      ],
      [
        Arrived(
          PublicEventObjectiveId(4429),
          place: None,
          further: biomatics_airlock,
        ),
      ],
      [
        Arrived(
          PublicEventObjectiveId(4420),
          place: Some(WorldLocation2Id(48_726)),
          further: None,
        ),
      ],
      [
        Counted(PublicEventObjectiveId(4417)),
        Used(PublicEventObjectiveId(4432)),
      ],
      [Arrived(PublicEventObjectiveId(4418), place: None, further: None)],
      [
        Arrived(
          PublicEventObjectiveId(4430),
          place: None,
          further: life_overseers_creche,
        ),
      ],
      [
        Arrived(
          PublicEventObjectiveId(4443),
          place: None,
          further: life_overseers_creche,
        ),
      ],
      [Counted(PublicEventObjectiveId(4444))],
      [Used(PublicEventObjectiveId(4445))],
      [
        Walked(
          PublicEventObjectiveId(4655),
          creature: Creature2Id(68_886),
          mark: AtPause,
        ),
      ],
      [Arrived(PublicEventObjectiveId(4446), place: None, further: None)],
      [Used(PublicEventObjectiveId(4641))],
      [
        Walked(
          PublicEventObjectiveId(4447),
          creature: Creature2Id(68_860),
          mark: AtEnd,
        ),
      ],
      [Used(PublicEventObjectiveId(4642))],
    ],
    bonus: [
      Bonus(Counted(PublicEventObjectiveId(4416)), WithEvent),
      Bonus(
        Counted(PublicEventObjectiveId(4584)),
        AfterGoal(PublicEventObjectiveId(4416)),
      ),
      Bonus(
        Counted(PublicEventObjectiveId(4585)),
        AfterGoal(PublicEventObjectiveId(4584)),
      ),
      Bonus(
        Counted(PublicEventObjectiveId(4586)),
        AfterGoal(PublicEventObjectiveId(4585)),
      ),
      Bonus(
        UsedOf(
          PublicEventObjectiveId(4448),
          creatures: [Creature2Id(67_967), Creature2Id(67_968)],
          spent: False,
        ),
        AfterGoal(PublicEventObjectiveId(4421)),
      ),
      Bonus(
        Used(PublicEventObjectiveId(4454)),
        AfterGoal(PublicEventObjectiveId(4421)),
      ),
      Bonus(
        Used(PublicEventObjectiveId(4455)),
        AfterGoal(PublicEventObjectiveId(4421)),
      ),
      Bonus(
        Named(
          PublicEventObjectiveId(4632),
          creatures: [
            Weighed(Creature2Id(68_811), 1),
            Weighed(Creature2Id(68_812), 1),
          ],
        ),
        AfterGoal(PublicEventObjectiveId(4421)),
      ),
      Bonus(
        UsedOf(
          PublicEventObjectiveId(4431),
          creatures: [Creature2Id(67_965)],
          spent: True,
        ),
        WithGoal(PublicEventObjectiveId(4429)),
      ),
      Bonus(
        Used(PublicEventObjectiveId(4635)),
        WithGoal(PublicEventObjectiveId(4420)),
      ),
    ],
    timer: Some(TimerBonus(PublicEventObjectiveId(4690), within_ms: 1_800_000)),
    medals: None,
    held: [PublicEventObjectiveId(4425)],
    doors: [
      PropDoor(
        Creature2Id(65_769),
        prop: 16_071_773_869_041,
        opens: AfterGoals([PublicEventObjectiveId(4425)]),
      ),
      PropDoor(
        Creature2Id(65_769),
        prop: 16_316_587_004_913,
        opens: AfterGoals([PublicEventObjectiveId(4426)]),
      ),
      PropDoor(
        Creature2Id(65_769),
        prop: 52_694_960_002_010,
        opens: AfterGoals([PublicEventObjectiveId(4427)]),
      ),
      PropDoor(
        Creature2Id(65_769),
        prop: 52_798_039_217_114,
        opens: AfterGoals([PublicEventObjectiveId(4429)]),
      ),
      PropDoor(
        Creature2Id(65_769),
        prop: 46_372_768_142_324,
        opens: AfterGoals([PublicEventObjectiveId(4418)]),
      ),
      PropDoor(
        Creature2Id(65_769),
        prop: 46_269_688_927_220,
        opens: AfterGoals([PublicEventObjectiveId(4430)]),
      ),
    ],
    walks: [
      // Captain Hugo goes from his cell to his room's door, stops, and runs to the airlock.
      Walk(
        creature: Creature2Id(68_886),
        opens: PublicEventObjectiveId(4655),
        company: Alone,
        parts: [
          Spline(21_838, ambushes: []),
          Pause(5000),
          Spline(21_841, ambushes: []),
          Straight(WorldLocation2Id(48_672)),
          Straight(WorldLocation2Id(48_529)),
          Straight(WorldLocation2Id(49_299)),
        ],
      ),
      // His way back to the ship, with the group and through three ambushes.
      Walk(
        creature: Creature2Id(68_860),
        opens: PublicEventObjectiveId(4447),
        company: WithTheGroup,
        parts: [
          Spline(
            21_842,
            ambushes: [
              Ambush(1, [Creature2Id(69_062)], at_most_ms: 90_000),
              Ambush(2, [Creature2Id(69_063)], at_most_ms: 90_000),
              Ambush(
                3,
                [Creature2Id(69_064), Creature2Id(69_065)],
                at_most_ms: 90_000,
              ),
            ],
          ),
          Spline(21_920, ambushes: []),
        ],
      ),
      // The friendly Skeech.
      Walk(
        creature: Creature2Id(67_991),
        opens: PublicEventObjectiveId(4422),
        company: Alone,
        parts: [Spline(21_412, ambushes: [])],
      ),
    ],
    windows: [
      Window(
        Creature2Id(67_961),
        from: None,
        until: Some(PublicEventObjectiveId(4655)),
      ),
      Window(
        Creature2Id(68_886),
        from: Some(PublicEventObjectiveId(4655)),
        until: Some(PublicEventObjectiveId(4447)),
      ),
      Window(
        Creature2Id(68_860),
        from: Some(PublicEventObjectiveId(4447)),
        until: Some(PublicEventObjectiveId(4642)),
      ),
      Window(
        Creature2Id(68_854),
        from: Some(PublicEventObjectiveId(4642)),
        until: None,
      ),
    ],
    waits: [
      Wait(
        PublicEventObjectiveId(4641),
        creature: Creature2Id(68_886),
        mark: AtEnd,
      ),
    ],
    quest_goals: [
      QuestGoal(Quest2Id(10_126), objective_index: 0, amount: 1, moment: AtWin),
    ],
  )
