//// The public event records the server's content gives (migration 0116), held to the client's
//// rows and run from start to win.

import data/world/terrain_support
import genesis_prime/data/content/refusal.{Refusal, RowId}
import genesis_prime/data/table/id.{PublicEventId, WorldId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/public_event as event_table
import genesis_prime/data/table/public_event_objective
import genesis_prime/data/table/world
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/event_medal
import genesis_prime/data/world/public_event.{
  type Record, type UnitRecord, Area, Brought, Clock, Record, Stored,
  StoredElseBrought, UnitRecord, Zone,
}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place
import genesis_prime/data/world/terrain
import genesis_prime/map/public_event.{
  type Effect, type Input, type Key, type State, Began, Due, Killed, Loaded,
  Moved, SpawnUnit, Tell, UnitSlain, UseStored,
} as events
import genesis_prime/platform/address/spawn_source.{Summoned}
import genesis_prime/root/content/public_event as content_public_event
import genesis_prime/root/content/spawn as content_spawn
import genesis_prime/root/content/terrain as content_terrain
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/player/top_zone
import genesis_prime/shared/public_event/news.{Ended}
import genesis_prime/shared/public_event/records
import genesis_prime/shared/unit/faction_level
import genesis_prime/shared/unit/player_faction.{Exile}
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set
import gleam/string
import map/map_support
import shared/creature/spawn_support
import support/client_tables
import support/content_support
import support/database_support
import support/event_record_support as record_of
import support/fixture_tables
import support/place_support
import support/planted_table
import support/public_event_support as news_of
import support/whole_data
import support/world_content_support
import tools/owned_test
import unitest

/// The records a migrated database gives.
fn migrated_records(tables: table_store.Tables) -> List(Record) {
  let database = database_support.new_database(on: database_support.shared())
  let db = content_support.connect(database:)
  let assert Ok(runs) = content_public_event.runs(db:) as "the runs query ran"
  let assert Ok(goals) = content_public_event.goals(db:)
    as "the goals query ran"
  let assert Ok(units) = content_public_event.units(db:)
    as "the units query ran"
  let assert Ok(records) = records.select(runs:, goals:, units:, tables:)
    as "every migrated record agrees with the client's rows"
  records
}

/// The rules the records' refusals name.
fn refused(tables: table_store.Tables, record: Record) -> List(String) {
  public_event.refusals(tables:, records: [record])
  |> list.map(fn(refusal) {
    let Refusal(table:, row:, rule:) = refusal
    assert table == public_event.run_table
    assert row == RowId(record.event_id.value)
    rule
  })
}

/// Each event's reward type as its retail record gives it ("Reward type" of
/// `public-events.jsonl`, by the numbers of `0x140687d40`: 1 individual, 2 speed, 3
/// completion, 0 none), and, for the six events no retail page gives, 0 as the server's choice.
const reward_types = [
  "43|2|retail_record",
  "100|3|retail_record",
  "142|0|retail_record",
  "147|1|retail_record",
  "154|0|retail_record",
  "163|0|retail_record",
  "238|1|retail_record",
  "252|0|retail_record",
  "254|1|retail_record",
  "255|1|retail_record",
  "256|1|retail_record",
  "262|2|retail_record",
  "263|2|retail_record",
  "264|2|retail_record",
  "265|2|retail_record",
  "266|2|retail_record",
  "267|2|retail_record",
  "268|2|retail_record",
  "401|0|server_choice",
  "437|0|retail_record",
  "484|0|retail_record",
  "520|0|retail_record",
  "532|2|retail_record",
  "534|2|retail_record",
  "535|2|retail_record",
  "537|2|retail_record",
  "538|2|retail_record",
  "539|2|retail_record",
  "540|2|retail_record",
  "542|2|retail_record",
  "546|2|retail_record",
  "547|2|retail_record",
  "548|2|retail_record",
  "549|2|retail_record",
  "551|2|retail_record",
  "553|2|retail_record",
  "569|2|retail_record",
  "588|1|retail_record",
  "701|0|retail_record",
  "864|0|server_choice",
  "865|0|server_choice",
  "866|0|server_choice",
  "867|0|server_choice",
  "868|0|server_choice",
]

pub fn every_running_event_has_a_reward_type_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  assert content_support.psql(
      database:,
      sql: "select public_event_id, reward_type, reward_source from public_event_run order by public_event_id",
    )
    == string.join(reward_types, "\n")
  // The load hands each record its type.
  let records = migrated_records(fixture_tables.shared())
  assert list.map(records, fn(record) {
      int.to_string(record.event_id.value)
      <> "|"
      <> int.to_string(event_medal.kind_number(record.reward))
    })
    == list.map(reward_types, fn(row) {
      let assert [id, kind, _] = string.split(row, "|")
      id <> "|" <> kind
    })
}

pub fn every_event_record_agrees_with_the_client_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let records = migrated_records(tables)
  // The 44 events the server runs, by their PublicEvent ids.
  assert list.map(records, fn(record) { record.event_id.value })
    == [
      43, 100, 142, 147, 154, 163, 238, 252, 254, 255, 256, 262, 263, 264, 265,
      266, 267, 268, 401, 437, 484, 520, 532, 534, 535, 537, 538, 539, 540, 542,
      546, 547, 548, 549, 551, 553, 569, 588, 701, 864, 865, 866, 867, 868,
    ]
  assert public_event.refusals(tables:, records:) == []
  // A broken record of each kind is refused, on the fixture's rows of event 262 and of
  // event 864.
  let cave =
    record_of.record(
      event_id: 262,
      start: Area(record_of.here()),
      goals: [record_of.goal(1020, step: 1)],
      units: record_of.brought(1020, creature: 12_740, from: 1, count: 6),
    )
  assert refused(tables, cave) == []
  assert refused(tables, Record(..cave, event_id: PublicEventId(99_999)))
    == ["the client's tables hold no such event"]
  assert refused(
      tables,
      Record(..cave, start: Zone(world_zone_id: 4063, zones: set.new())),
    )
    == ["its zone is not the event's WorldZone"]
  assert refused(
      tables,
      Record(
        ..cave,
        units: list.append(
          cave.units,
          record_of.brought(1020, creature: 999_999, from: 7, count: 1),
        ),
      ),
    )
    == ["unit 7 is a creature with no Creature2 row"]
  // A unit outside the circle of an area, and of a clock's event: nobody there takes part.
  let far =
    list.map(cave.units, fn(unit) {
      case unit.number {
        1 -> UnitRecord(..unit, x: 100.5)
        _ -> unit
      }
    })
  assert refused(tables, Record(..cave, units: far))
    == ["unit 1 stands outside its circle"]
  assert refused(
      tables,
      Record(
        ..cave,
        start: Clock(record_of.here(), first_after_ms: 1, every_ms: 1),
        units: far,
      ),
    )
    == ["unit 1 stands outside its circle"]
  // A goal of another event, and the units asked for with it.
  assert refused(
      tables,
      Record(..cave, goals: [record_of.goal(1665, step: 1)], units: []),
    )
    == ["objective 1665 is not the event's"]
  assert refused(tables, Record(..cave, units: []))
    == ["objective 1020 has no unit that counts for it"]
  // A kill of a group whose unit is no member of it.
  let sarod =
    record_of.record(
      event_id: 864,
      start: Area(record_of.here()),
      goals: [record_of.goal(5087, step: 1)],
      units: record_of.brought(5087, creature: 72_240, from: 1, count: 1),
    )
  assert refused(tables, sarod) == []
  assert refused(
      tables,
      Record(
        ..sarod,
        units: record_of.brought(5087, creature: 10_788, from: 1, count: 1),
      ),
    )
    == [
      "objective 5087 has no unit that counts for it",
      "unit 1 does not count for the goal it is asked for with",
    ]
  // More units than the goal's count.
  assert refused(
      tables,
      Record(
        ..sarod,
        units: record_of.brought(5087, creature: 72_240, from: 1, count: 2),
      ),
    )
    == ["objective 5087 needs 1 and 2 units count for it"]
  // A goal of a team no player takes part for, of a type that is not run, and a timed win
  // with no time.
  use changed <- fixture_tables.changed(
    table: "PublicEventObjective",
    id: 1020,
    with: [#("publicEventTeamId", planted_table.Integer(7))],
  )
  assert refused(changed, cave)
    == ["objective 1020 is of a team no player takes part for"]
  use changed <- fixture_tables.changed(
    table: "PublicEventObjective",
    id: 1020,
    with: [
      #("publicEventObjectiveTypeEnum", planted_table.Integer(5)),
    ],
  )
  assert refused(changed, cave)
    == [
      "objective 1020 is of a type that is not run",
      "unit 1 does not count for the goal it is asked for with",
      "unit 2 does not count for the goal it is asked for with",
      "unit 3 does not count for the goal it is asked for with",
      "unit 4 does not count for the goal it is asked for with",
      "unit 5 does not count for the goal it is asked for with",
      "unit 6 does not count for the goal it is asked for with",
    ]
  use changed <- fixture_tables.changed(
    table: "PublicEventObjective",
    id: 949,
    with: [#("failureTimeMs", planted_table.Integer(0))],
  )
  assert refused(
      changed,
      record_of.record(
        event_id: 238,
        start: Area(record_of.here()),
        goals: [record_of.goal(949, step: 1)],
        units: [],
      ),
    )
    == ["objective 949 is a timed win with no time"]
}

pub fn every_event_creature_starts_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.world_content()])
  let tables = client_tables.shared()
  let content = world_content_support.world_content()
  let checks = content_spawn.summon_checks(key: content.key)
  let records = content_public_event.records(key: content.key)
  assert list.length(records) == 44
  let wrong =
    list.flat_map(records, fn(record) {
      let event = record_of.event_in(tables, record.event_id)
      let world_id = world_of(tables, record)
      let stored =
        content_spawn.world(key: content.key, world_id:).by_id |> dict.values
      list.filter_map(record.units, fn(unit) {
        let place =
          place_support.at(
            world_id:,
            world_zone_id: event.world_zone_id,
            x: unit.x,
            y: unit.y,
            z: unit.z,
          )
        let starts =
          spawn.summoned(
            checks:,
            summoned: Summoned(
              id: SpawnId(1),
              creature_id: unit.creature_id,
              level: unit.level,
              place:,
            ),
          )
          |> result.is_ok
        let is_stored =
          list.any(stored, fn(row) {
            row.creature_id == unit.creature_id
            && public_event.stands_at(unit:, place: row.place)
          })
        case unit.origin, starts, is_stored {
          Brought, True, _ -> Error(Nil)
          Stored, _, True -> Error(Nil)
          StoredElseBrought, True, True -> Error(Nil)
          _, _, _ ->
            Ok(#(
              record.event_id.value,
              unit.number,
              unit.creature_id.value,
              starts,
              is_stored,
            ))
        }
      })
    })
  assert wrong == []
}

/// The World a record's event is of, from its PublicEvent row.
fn world_of(tables: table_store.Tables, record: Record) -> Int {
  let assert Ok(row) = event_table.get(tables:, id: record.event_id)
    as "the client's tables hold the event"
  row.world_id
}

/// Where the one player of a record's run stands: at its circle's centre, or in its zone.
fn stands(record: Record) -> start_place.Place {
  case record.start {
    Area(circle:) | Clock(circle:, ..) ->
      place_support.at(
        world_id: 22,
        world_zone_id: 1,
        x: circle.x,
        y: 0.0,
        z: circle.z,
      )
    Zone(world_zone_id:, ..) ->
      place_support.at(world_id: 22, world_zone_id:, x: 0.0, y: 0.0, z: 0.0)
  }
}

/// How a run of the record ends when one player kills all it brings and waits out its timed
/// goals: whether it was won, or `Error` for a run that does not end.
fn plays(tables: table_store.Tables, record: Record) -> Result(Bool, Nil) {
  let event = record_of.event_in(tables, record.event_id)
  let state = record_of.map_storing(tables:, event:, record:)
  let place = stands(record)
  let #(state, started) = events.step(state:, input: Began, now_ms: 0)
  let #(state, arrived) =
    events.step(
      state:,
      input: Loaded(map_support.address(1), place, Exile, news_of.who(1)),
      now_ms: 0,
    )
  let #(state, struck, now_ms) = case record.start {
    Clock(first_after_ms:, ..) -> {
      let #(state, struck) =
        events.step(
          state:,
          input: Due([#(map_support.address(1), place)]),
          now_ms: first_after_ms,
        )
      #(state, struck, first_after_ms)
    }
    Area(..) | Zone(..) -> #(state, [], 0)
  }
  play(state, record, list.flatten([started, arrived, struck]), [], now_ms, 600)
}

/// Feed the run until it ends: each unit asked for is killed, in turn; with none left, the
/// next deadline passes, and a run with no deadline is fed a kill of the world's creatures.
fn play(
  state: State,
  record: Record,
  effects: List(Effect),
  waiting: List(Input),
  now_ms: Int,
  left: Int,
) -> Result(Bool, Nil) {
  let ended =
    list.find_map(effects, fn(effect) {
      case effect {
        Tell(news: Ended(end:), ..) -> Ok(end.won)
        _ -> Error(Nil)
      }
    })
  let waiting = list.append(waiting, list.flat_map(effects, kills(record, _)))
  case ended, waiting, left {
    Ok(won), _, _ -> Ok(won)
    Error(Nil), _, 0 -> Error(Nil)
    Error(Nil), [input, ..rest], _ -> {
      let #(state, effects) = events.step(state:, input:, now_ms:)
      play(state, record, effects, rest, now_ms, left - 1)
    }
    Error(Nil), [], _ -> {
      let #(input, now_ms) = case events.next_deadline(state) {
        Some(at_ms) -> #(
          Due([#(map_support.address(1), stands(record))]),
          at_ms,
        )
        // Event 401's goal counts the zombies of the world.
        None -> #(
          Killed(
            by: [map_support.address(1)],
            owed: [map_support.address(1)],
            unit: news_of.zombie(),
            key: None,
          ),
          now_ms,
        )
      }
      let #(state, effects) = events.step(state:, input:, now_ms:)
      play(state, record, effects, [], now_ms, left - 1)
    }
  }
}

/// What a player and the unit's creature do with a unit the run asks for: the player
/// walks to the unit's place and strikes it from there.
fn kills(record: Record, effect: Effect) -> List(Input) {
  let walks = fn(key: Key) {
    let assert Ok(unit) =
      list.find(record.units, fn(unit) { unit.number == key.unit })
      as "the run asks for a unit of its record"
    Moved(map_support.address(1), beside(record, unit))
  }
  let struck = fn(key: Key) {
    Killed(
      by: [map_support.address(1)],
      owed: [map_support.address(1)],
      unit: news_of.zombie(),
      key: Some(key),
    )
  }
  case effect {
    SpawnUnit(key:, ..) -> [walks(key), UnitSlain(key)]
    UseStored(key:) -> [walks(key), UnitSlain(key), struck(key)]
    _ -> []
  }
}

/// The unit's own place, in the record's zone for an event a zone starts.
fn beside(record: Record, unit: UnitRecord) -> start_place.Place {
  let world_zone_id = case record.start {
    Zone(world_zone_id:, ..) -> world_zone_id
    Area(..) | Clock(..) -> 1
  }
  place_support.at(
    world_id: 22,
    world_zone_id:,
    x: unit.x,
    y: unit.y,
    z: unit.z,
  )
}

pub fn every_recorded_event_can_be_won_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let records = migrated_records(tables)
  assert list.length(records) == 44
  let lost =
    list.filter_map(records, fn(record) {
      case plays(tables, record) {
        Ok(True) -> Error(Nil)
        outcome -> Ok(#(record.event_id.value, outcome))
      }
    })
  assert lost == []
}

/// The levels the retail record saw, as `#(event, creature, lowest, highest)`: the tab
/// "NPCs involved" of the event's page of the retail record (jabbithole public-events).
const retail_levels = [
  #(43, 19_287, 15, 15),
  #(142, 31_895, 5, 5),
  #(142, 31_864, 5, 5),
  #(142, 31_792, 6, 6),
  #(147, 9633, 7, 10),
  #(147, 23_588, 9, 10),
  #(147, 23_589, 7, 10),
  #(147, 9634, 7, 10),
  #(147, 15_756, 6, 10),
  #(154, 12_526, 6, 6),
  #(163, 25_992, 6, 6),
  #(238, 33_162, 10, 12),
  #(252, 27_575, 6, 6),
  #(254, 36_770, 44, 46),
  #(255, 36_893, 44, 44),
  #(256, 36_923, 45, 45),
  #(262, 12_740, 8, 8),
  #(262, 12_742, 8, 8),
  #(262, 12_743, 8, 8),
  #(262, 12_739, 8, 8),
  #(263, 20_978, 9, 10),
  #(264, 21_003, 12, 12),
  #(265, 19_349, 14, 14),
  #(266, 17_900, 16, 17),
  #(266, 17_907, 16, 17),
  #(266, 19_328, 16, 16),
  #(267, 14_581, 18, 19),
  #(267, 16_824, 18, 19),
  #(267, 14_583, 18, 19),
  #(267, 14_582, 18, 19),
  #(267, 16_666, 18, 19),
  #(267, 16_665, 18, 19),
  #(268, 17_088, 20, 21),
  #(268, 17_086, 20, 21),
  #(268, 17_087, 20, 21),
  #(268, 17_089, 20, 21),
  #(437, 37_108, 13, 13),
  #(520, 26_325, 12, 14),
  #(532, 56_383, 26, 27),
  #(532, 56_381, 26, 27),
  #(534, 56_807, 47, 49),
  #(534, 56_806, 47, 49),
  #(535, 56_963, 50, 50),
  // Its Creature2 row holds level 20 alone.
  #(537, 56_425, 19, 19),
  #(538, 56_299, 15, 15),
  #(539, 56_385, 36, 36),
  #(539, 56_384, 31, 32),
  // A creature the world stores: it stands at its row's lowest level.
  #(540, 56_386, 40, 40),
  #(542, 56_376, 46, 46),
  #(546, 56_358, 10, 11),
  #(546, 32_665, 9, 12),
  #(546, 32_688, 9, 12),
  #(546, 32_698, 9, 12),
  #(547, 56_378, 24, 26),
  #(548, 56_325, 8, 8),
  #(549, 56_328, 9, 10),
  #(549, 56_326, 9, 10),
  #(551, 56_359, 28, 29),
  #(553, 56_312, 22, 22),
  #(569, 58_421, 12, 13),
  #(588, 36_135, 50, 50),
  #(701, 68_251, 50, 50),
  #(701, 68_254, 50, 50),
]

/// The level of a creature the retail record lists no level for, where this project
/// states one: event 484's is the middle of the creatures standing round its place
/// (34 to 38).
const stated_levels = [#(484, 36)]

/// How far a creature's level may lie from the one stated for its event.
const stated_level_reach = 2

/// The units `every_event_unit_can_be_met_and_fought_test` refuses whose values stand
/// all the same, each as `#(event, creature, reason)`.
///
/// A creature of a hidden cave stands on its cave's floor, where a walk from the arrival
/// place reaches it (`test/fixture/cave_floors.tsv`), so it may be far from the few rows of
/// its zone.
const standing_disagreements = [
  // Unit 6: the floor at its place is 20.6 below the cave's exit marker.
  #(262, 12_742, "no location row of its zone is near"),
  // Unit 6: the floor at its place is 19.5 below the cave's exit marker.
  #(264, 21_003, "no location row of its zone is near"),
  // The client files the place, WorldLocation2 29373, under WorldZone 1054, though the
  // event's zone 1983 names that row as its exit (WorldZone.worldLocation2IdExit).
  #(265, 19_349, "no location row of its zone is near"),
  // Unit 6: the floor at its place is 20.4 above the cave's exit marker.
  #(267, 16_665, "no location row of its zone is near"),
  // Units 1, 2 and 6: at retail sightings, 71 to 80 from the cave's exit marker.
  #(268, 17_088, "no location row of its zone is near"),
  #(268, 17_086, "no location row of its zone is near"),
  #(268, 17_089, "no location row of its zone is near"),
  // Its Creature2 row holds level 20 alone.
  #(537, 56_425, "level 20, the retail record saw 19 to 19"),
  // A creature the world stores: it stands at its row's lowest level.
  #(540, 56_386, "level 39, the retail record saw 40 to 40"),
  // Unit 6: at a retail sighting, 45 from the cave's exit marker.
  #(551, 56_359, "no location row of its zone is near"),
]

pub fn every_event_unit_can_be_met_and_fought_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let records = migrated_records(tables)
  let checks = spawn_support.summon_checks_over(tables:)
  let levels = faction_level.build(tables:)
  let places = world_location2.all(tables)
  let refused =
    list.flat_map(records, fn(record) {
      let event = record_of.event_in(tables, record.event_id)
      let zones =
        set.from_list(top_zone.zones_under(
          tables:,
          world_zone_id: event.world_zone_id,
        ))
      list.flat_map(record.units, fn(unit) {
        list.flatten([
          fought(checks, levels, event, unit),
          met(record, unit, zones, places),
        ])
        |> list.map(fn(reason) {
          #(record.event_id.value, unit.creature_id.value, reason)
        })
      })
      |> list.append(misplaced(record, event, zones, places))
    })
    |> list.unique
  assert refused == standing_disagreements
}

/// Why a player cannot fight the unit's creature as the server makes it: it does not
/// start, neither player faction may attack it, or its level is not the one its event
/// gives.
fn fought(
  checks: spawn.SummonChecks,
  levels: faction_level.Levels,
  event: public_event.Event,
  unit: UnitRecord,
) -> List(String) {
  let made =
    spawn.summoned(
      checks:,
      summoned: Summoned(
        id: SpawnId(1),
        creature_id: unit.creature_id,
        level: unit.level,
        place: place_support.at(
          world_id: 22,
          world_zone_id: 1,
          x: unit.x,
          y: unit.y,
          z: unit.z,
        ),
      ),
    )
  case made {
    Error(refusal) -> [spawn.describe_refusal(refusal:)]
    Ok(creature) -> {
      let attacked = case
        faction_level.attackable_by_either(levels:, unit: creature.faction_id)
      {
        True -> []
        False -> ["neither player faction may attack it"]
      }
      list.append(attacked, level_refused(event, unit, creature.level))
    }
  }
}

/// The retail record's range for the creature in the event; where it lists none, at or
/// above the event's least player level and near the level this project states for it.
fn level_refused(
  event: public_event.Event,
  unit: UnitRecord,
  level: Int,
) -> List(String) {
  let seen =
    list.find(retail_levels, fn(row) {
      row.0 == event.id.value && row.1 == unit.creature_id.value
    })
  case seen {
    Ok(#(_, _, lowest, highest)) ->
      case level >= lowest && level <= highest {
        True -> []
        False -> [
          "level "
          <> int.to_string(level)
          <> ", the retail record saw "
          <> int.to_string(lowest)
          <> " to "
          <> int.to_string(highest),
        ]
      }
    Error(Nil) -> {
      let stated =
        list.key_find(stated_levels, event.id.value) |> result.unwrap(level)
      case
        level >= event.min_level
        && int.absolute_value(level - stated) <= stated_level_reach
      {
        True -> []
        False -> [
          "level " <> int.to_string(level) <> " is not the event's",
        ]
      }
    }
  }
}

/// Why a player of the run cannot reach the unit: an area's or a clock's unit lies
/// outside its circle, or a zone's stands near no location row of its zone. A stored unit
/// of a zone stands at its stored spawn's own place, which
/// `every_event_creature_starts_test` holds it to.
fn met(
  record: Record,
  unit: UnitRecord,
  zones: set.Set(Int),
  places: List(world_location2.WorldLocation2),
) -> List(String) {
  case record.start {
    Area(circle:) | Clock(circle:, ..) -> {
      let east = unit.x -. circle.x
      let north = unit.z -. circle.z
      case east *. east +. north *. north <=. circle.radius *. circle.radius {
        True -> []
        False -> ["outside its circle"]
      }
    }
    Zone(..) -> {
      let near =
        list.any(places, fn(row) {
          let east = unit.x -. row.position0
          let north = unit.z -. row.position2
          set.contains(zones, row.world_zone_id)
          && east *. east +. north *. north <=. 1600.0
          && float.absolute_value(unit.y -. row.position1) <=. 15.0
        })
      case unit.origin == Stored || near {
        True -> []
        False -> ["no location row of its zone is near"]
      }
    }
  }
}

/// Why an area's or a clock's place is not its event's, where the event names a zone and
/// the client's location row at the place names one.
fn misplaced(
  record: Record,
  event: public_event.Event,
  zones: set.Set(Int),
  places: List(world_location2.WorldLocation2),
) -> List(#(Int, Int, String)) {
  case record.start {
    Zone(..) -> []
    Area(circle:) | Clock(circle:, ..) -> {
      let at =
        list.filter(places, fn(row) {
          float.absolute_value(row.position0 -. circle.x) <. 0.01
          && float.absolute_value(row.position2 -. circle.z) <. 0.01
          && row.world_zone_id != 0
        })
      case
        event.world_zone_id == 0
        || at == []
        || list.any(at, fn(row) { set.contains(zones, row.world_zone_id) })
      {
        True -> []
        False -> [
          #(record.event_id.value, 0, "its place is not in its event's zone"),
        ]
      }
    }
  }
}

/// The events with a brought creature that the sweep cannot place on its ground, each as
/// `#(event, reason)`. Event 520's creatures stand in a cave, under the terrain's height.
/// A world whose ground file is not published is listed as "there is no ground file".
const off_their_ground = [#(520, "more than 6 off the ground")]

pub fn every_brought_creature_stands_on_its_ground_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [
    whole_data.world_content(),
    whole_data.real_ground(),
  ])
  let tables = client_tables.shared()
  let content = world_content_support.world_content()
  let records =
    list.filter(content_public_event.records(key: content.key), fn(record) {
      case record.start {
        Area(..) | Clock(..) -> True
        Zone(..) -> False
      }
    })
  // Every file of a world's ground, not only the squares the load's spawns stand in.
  let read = content_terrain.folder_reader(terrain_support.real_folder())
  let grounds =
    list.map(records, world_of(tables, _))
    |> list.unique
    |> list.map(fn(world_id) {
      let assert Ok(row) = world.get(tables:, id: WorldId(world_id))
        as "the event's World is a row"
      #(world_id, read(content_terrain.asset(world: row), []))
    })
    |> dict.from_list
  let off =
    list.flat_map(records, fn(record) {
      let ground = dict.get(grounds, world_of(tables, record))
      list.filter(record.units, fn(unit) { unit.origin != Stored })
      |> list.filter_map(fn(unit) {
        let height = case ground {
          Ok(Ok(ground)) ->
            terrain.height_at(ground:, x: unit.x, z: unit.z)
            |> result.replace_error(Nil)
          Ok(Error(_)) | Error(Nil) -> Error(Nil)
        }
        case height {
          Ok(height) ->
            case float.absolute_value(unit.y -. height) <=. 6.0 {
              True -> Error(Nil)
              False ->
                Ok(#(record.event_id.value, "more than 6 off the ground"))
            }
          Error(Nil) -> Ok(#(record.event_id.value, "there is no ground file"))
        }
      })
    })
    |> list.unique
  assert off == off_their_ground
}

pub fn every_goal_type_is_handled_or_a_named_gap_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let held =
    public_event_objective.all(client_tables.shared())
    |> list.map(fn(row) { row.public_event_objective_type_enum })
    |> list.unique
    |> list.sort(int.compare)
  let handled = events.handled_types()
  let unrun = list.map(events.unrun_types(), fn(kind) { kind.0 })
  assert list.filter(held, fn(number) {
      !list.contains(handled, number) && !list.contains(unrun, number)
    })
    == []
    as "every type the client's rows hold is run or named as a gap"
  assert list.filter(handled, list.contains(unrun, _)) == []
    as "no type is both"
}
