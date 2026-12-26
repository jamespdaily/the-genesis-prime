//// The public event records the server's content gives (migration 0116), held to the client's
//// rows and run from start to win.

import genesis_prime/data/content/refusal.{Refusal, RowId}
import genesis_prime/data/table/id.{
  Creature2Id, Faction2Id, PublicEventId, UnitRaceId,
}
import genesis_prime/data/table/public_event as event_table
import genesis_prime/data/table/public_event_objective
import genesis_prime/data/world/public_event.{
  type Event, type Record, Area, Brought, Clock, Record, Stored,
  StoredElseBrought, UnitRecord, Zone,
}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place
import genesis_prime/data/world/target_group
import genesis_prime/map/public_event.{
  type Effect, type Input, type Key, type State, Began, Due, Killed, Loaded,
  SpawnUnit, Tell, UnitSlain, UseStored,
} as events
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/address/spawn_source.{Summoned}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/root/content/public_event as content_public_event
import genesis_prime/root/content/spawn as content_spawn
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/public_event/news.{Ended}
import genesis_prime/shared/public_event/records
import genesis_prime/shared/unit/player_faction.{Exile}
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set
import support/client_tables
import support/content_support
import support/database_support
import support/event_record_support as record_of
import support/fixture_tables
import support/place_support
import support/planted_table
import support/whole_data
import support/world_content_support
import tools/owned_test
import unitest

/// The records a migrated database gives.
fn migrated_records(tables) -> List(Record) {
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

fn event_of(tables, record: Record) -> Event {
  let assert [event] = public_event.of_ids(tables:, ids: [record.event_id])
    as "the client's tables hold the event"
  event
}

/// The rules the records' refusals name.
fn refused(tables, record: Record) -> List(String) {
  public_event.refusals(tables:, records: [record])
  |> list.map(fn(refusal) {
    let Refusal(table:, row:, rule:) = refusal
    assert table == public_event.run_table
    assert row == RowId(record.event_id.value)
    rule
  })
}

pub fn every_event_record_agrees_with_the_client_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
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
  let rows = fixture_tables.shared()
  let cave =
    record_of.record(
      event_id: 262,
      start: Area(record_of.here()),
      goals: [record_of.goal(1020, step: 1)],
      units: record_of.brought(1020, creature: 34_966, from: 1, count: 6),
    )
  assert refused(rows, cave) == []
  assert refused(rows, Record(..cave, event_id: PublicEventId(99_999)))
    == ["the client's tables hold no such event"]
  assert refused(
      rows,
      Record(..cave, start: Zone(world_zone_id: 4063, zones: set.new())),
    )
    == ["its zone is not the event's WorldZone"]
  assert refused(
      rows,
      Record(
        ..cave,
        units: list.append(
          cave.units,
          record_of.brought(1020, creature: 999_999, from: 7, count: 1),
        ),
      ),
    )
    == ["unit 7 is a creature with no Creature2 row"]
  assert refused(
      rows,
      Record(
        ..cave,
        units: list.map(cave.units, fn(unit) {
          case unit.number {
            1 -> UnitRecord(..unit, faction_id: Some(Faction2Id(16_000)))
            _ -> unit
          }
        }),
      ),
    )
    == ["unit 1 takes a faction with no Faction2 row"]
  // A goal of another event, and the units asked for with it.
  assert refused(
      rows,
      Record(..cave, goals: [record_of.goal(1665, step: 1)], units: []),
    )
    == ["objective 1665 is not the event's"]
  assert refused(rows, Record(..cave, units: []))
    == ["objective 1020 has no unit that counts for it"]
  // A kill of a group whose unit is no member of it.
  let sarod =
    record_of.record(
      event_id: 864,
      start: Area(record_of.here()),
      goals: [record_of.goal(5087, step: 1)],
      units: record_of.brought(5087, creature: 72_240, from: 1, count: 1),
    )
  assert refused(rows, sarod) == []
  assert refused(
      rows,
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
      rows,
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
      let event = event_of(tables, record)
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
              level: None,
              faction_id: unit.faction_id,
              place:,
            ),
          )
          |> result.is_ok
        let is_stored =
          list.any(stored, fn(row) {
            row.creature_id == unit.creature_id
            && float.absolute_value(start_place.x(row.place) -. unit.x) <. 0.1
            && float.absolute_value(start_place.z(row.place) -. unit.z) <. 0.1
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
fn world_of(tables, record: Record) -> Int {
  let assert Ok(row) = event_table.get(tables:, id: record.event_id)
    as "the client's tables hold the event"
  row.world_id
}

fn player() -> UnitAddress {
  unit_address.issue(
    map: MapId(world_id: 22, instance: 0),
    incarnation: 1,
    number: 1,
    rank: 1,
  )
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
fn plays(tables, record: Record) -> Result(Bool, Nil) {
  let state =
    events.new(
      tables:,
      events: [event_of(tables, record)],
      records: [record],
      stored: [],
      found: set.from_list(
        list.map(record.units, fn(unit) { #(record.event_id, unit.number) }),
      ),
    )
  let place = stands(record)
  let #(state, started) = events.step(state:, input: Began, now_ms: 0)
  let #(state, arrived) =
    events.step(state:, input: Loaded(player(), place, Exile), now_ms: 0)
  let #(state, struck, now_ms) = case record.start {
    Clock(first_after_ms:, ..) -> {
      let #(state, struck) =
        events.step(
          state:,
          input: Due([#(player(), place)]),
          now_ms: first_after_ms,
        )
      #(state, struck, first_after_ms)
    }
    Area(..) | Zone(..) -> #(state, [], 0)
  }
  play(state, record, list.flatten([started, arrived, struck]), [], now_ms, 200)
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
  let waiting = list.append(waiting, list.flat_map(effects, kills))
  case ended, waiting, left {
    Ok(won), _, _ -> Ok(won)
    Error(Nil), _, 0 -> Error(Nil)
    Error(Nil), [input, ..rest], _ -> {
      let #(state, effects) = events.step(state:, input:, now_ms:)
      play(state, record, effects, rest, now_ms, left - 1)
    }
    Error(Nil), [], _ -> {
      let #(input, now_ms) = case events.next_deadline(state) {
        Some(at_ms) -> #(Due([#(player(), stands(record))]), at_ms)
        // Event 401's goal counts the zombies of the world.
        None -> #(Killed(by: player(), unit: zombie(), key: None), now_ms)
      }
      let #(state, effects) = events.step(state:, input:, now_ms:)
      play(state, record, effects, [], now_ms, left - 1)
    }
  }
}

/// What a player and the unit's creature do with a unit the run asks for.
fn kills(effect: Effect) -> List(Input) {
  let struck = fn(key: Key) {
    Killed(by: player(), unit: zombie(), key: Some(key))
  }
  case effect {
    SpawnUnit(key:, ..) -> [UnitSlain(key)]
    UseStored(key:) -> [UnitSlain(key), struck(key)]
    _ -> []
  }
}

/// A zombie of faction 874, which event 401's TargetGroup holds.
fn zombie() -> target_group.Unit {
  target_group.Unit(
    creature_id: Creature2Id(24_039),
    faction_id: Faction2Id(874),
    unit_race_id: UnitRaceId(0),
    set_id: 0,
  )
}

pub fn every_recorded_event_can_be_won_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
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

pub fn every_goal_type_is_handled_or_a_named_gap_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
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
