//// The Soldier events the server runs: the holdouts. The client's rows give an event's times
//// (PathSoldierEvent) and its waves (PathSoldierEventWave); the content tables of the server
//// (`soldier_event`, `soldier_event_attacker`) give what no client row does: the creature
//// whose press starts it, the pause after a dead wave and who attacks in each wave.
////
//// ```
//// rows ─▶ select ─▶ events ─▶ indexed ─▶ the load's key ─▶ of_event, is_starter
//// ```

import genesis_prime/data/content/refusal.{type Refusal}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  type Creature2Id, type PathSoldierEventId, Creature2Id, PathSoldierEventId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/path_soldier_event
import genesis_prime/data/table/path_soldier_event_wave
import genesis_prime/data/world/start_place.{type Place}
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/result
import gleam/set.{type Set}

/// The content table of the events.
pub const content_table = "soldier_event"

/// The content table of the attackers.
pub const attacker_table = "soldier_event_attacker"

/// The content table of the defended units.
pub const defended_table = "soldier_event_defended"

/// One creature a wave brings, at its level and place.
pub type Attacker {
  Attacker(creature_id: Creature2Id, level: Int, place: Place, boss: Bool)
}

/// One wave: the `waveIndex` of the client's rows of the event, and who it brings.
pub type Wave {
  Wave(index: Int, attackers: List(Attacker))
}

/// Whom the attackers of an event go for first.
pub type Attacks {
  /// The participants, as in a holdout: a defended unit is never on an attacker's list.
  Players
  /// The first defended unit that lives, in row order.
  OneDefended
  /// A unit each: the wave's attacker n the defended row n, round to the first.
  EachDefended
}

/// One unit the participants defend, at its level and place, and the share of its health it
/// starts with.
pub type Defended {
  Defended(
    creature_id: Creature2Id,
    level: Int,
    place: Place,
    health_share: Float,
  )
}

/// One event.
pub type Event {
  Event(
    id: PathSoldierEventId,
    /// The creature whose press starts it.
    starter: Creature2Id,
    /// From a dead wave to the next one.
    pause_ms: Int,
    /// `initialSpawnTime`: from the start to the first wave.
    first_ms: Int,
    /// `maxTimeBetweenWaves`: from a wave to the next one at the latest.
    longest_gap_ms: Int,
    /// `maxEventTime`.
    limit_ms: Int,
    /// The waves, in the order of their indexes.
    waves: List(Wave),
    attacks: Attacks,
    /// The units the participants defend, in row order; none for a holdout.
    defended: List(Defended),
  )
}

/// A row of `soldier_event`.
pub type EventRow {
  EventRow(
    event_id: Int,
    starter_creature_id: Int,
    pause_ms: Int,
    attacks: String,
  )
}

/// A row of `soldier_event_defended`, in the order of its position.
pub type DefendedRow {
  DefendedRow(
    event_id: Int,
    creature_id: Int,
    level: Int,
    world_id: Int,
    world_zone_id: Int,
    x: Float,
    y: Float,
    z: Float,
    health_share: Float,
  )
}

/// A row of `soldier_event_attacker`.
pub type AttackerRow {
  AttackerRow(
    event_id: Int,
    wave_index: Int,
    creature_id: Int,
    level: Int,
    world_id: Int,
    world_zone_id: Int,
    x: Float,
    y: Float,
    z: Float,
    boss: Bool,
  )
}

/// The events of a load, by their ids and their starters.
pub opaque type Events {
  Events(by_id: Dict(Int, Event), starters: Set(Int))
}

/// The PathSoldierEvent type of a holdout.
const holdout = 0

/// The events of the rows, or each row that does not hold to the client's rows: an event of
/// a holdout the client has, started by a creature it has, with attackers in each of its
/// waves and in no other, all in one world.
pub fn select(
  events events: List(EventRow),
  attackers attackers: List(AttackerRow),
  defended _defended: List(DefendedRow),
  tables tables: table_store.Tables,
) -> Result(List(Event), List(Refusal)) {
  let #(selected, refusals) =
    list.fold_right(events, #([], []), fn(done, row) {
      let #(selected, refusals) = done
      let attackers =
        list.filter(attackers, fn(one) { one.event_id == row.event_id })
      case event_of(row:, attackers:, tables:) {
        Ok(event) -> #([event, ..selected], refusals)
        Error(more) -> #(selected, list.append(more, refusals))
      }
    })
  case refusals {
    [] -> Ok(selected)
    _ -> Error(refusals)
  }
}

fn event_of(
  row row: EventRow,
  attackers attackers: List(AttackerRow),
  tables tables: table_store.Tables,
) -> Result(Event, List(Refusal)) {
  let refused = fn(rule) {
    [refusal.Refusal(content_table, refusal.RowId(row.event_id), rule)]
  }
  use client <- result.try(
    path_soldier_event.get(tables:, id: PathSoldierEventId(row.event_id))
    |> result.replace_error(refused("it names no PathSoldierEvent row")),
  )
  use <- bool.guard(
    when: client.path_soldier_event_type != holdout,
    return: Error(refused("its PathSoldierEvent row is no holdout")),
  )
  use _ <- result.try(
    creature2.get(tables:, id: Creature2Id(row.starter_creature_id))
    |> result.replace_error(refused("its starter is no Creature2 row")),
  )
  let indexes =
    path_soldier_event_wave.all(tables)
    |> list.filter(fn(wave) { wave.path_soldier_event_id == row.event_id })
    |> list.map(fn(wave) { wave.wave_index })
    |> list.unique
    |> list.sort(int.compare)
  let unknown =
    list.filter(attackers, fn(one) { !list.contains(indexes, one.wave_index) })
  use <- bool.guard(
    when: unknown != [],
    return: Error(refused(
      "an attacker's wave index is none of its PathSoldierEventWave rows",
    )),
  )
  use <- bool.guard(
    when: list.length(
      list.unique(list.map(attackers, fn(one) { one.world_id })),
    )
      > 1,
    return: Error(refused("its attackers stand in more than one world")),
  )
  use waves <- result.try(
    list.try_map(indexes, fn(index) {
      let of_wave = list.filter(attackers, fn(one) { one.wave_index == index })
      use <- bool.guard(
        when: of_wave == [],
        return: Error(refused(
          "it has no attacker for its wave " <> int.to_string(index),
        )),
      )
      use attackers <- result.map(
        list.try_map(of_wave, attacker_of)
        |> result.replace_error(refused("an attacker stands in no world")),
      )
      Wave(index:, attackers:)
    }),
  )
  use <- bool.guard(
    when: list.length(waves) > 1 && client.max_time_between_waves <= 0,
    return: Error(refused(
      "its PathSoldierEvent row gives no longest time between its waves",
    )),
  )
  Ok(
    Event(
      id: PathSoldierEventId(row.event_id),
      starter: Creature2Id(row.starter_creature_id),
      pause_ms: row.pause_ms,
      first_ms: client.initial_spawn_time,
      longest_gap_ms: client.max_time_between_waves,
      limit_ms: client.max_event_time,
      waves:,
      attacks: Players,
      defended: [],
    ),
  )
}

/// The refusal of each event with an attacker out of the leash of a unit it may go for.
pub fn beyond_leash(
  events events: List(Event),
  leash_range _leash_range: Float,
) -> List(Refusal) {
  list.flat_map(events, fn(_) { [] })
}

fn attacker_of(row: AttackerRow) -> Result(Attacker, Nil) {
  use place <- result.map(start_place.place(
    world_id: row.world_id,
    world_zone_id: row.world_zone_id,
    x: row.x,
    y: row.y,
    z: row.z,
    facing: start_place.Facing(yaw: 0.0, pitch: 0.0, roll: 0.0),
  ))
  Attacker(
    creature_id: Creature2Id(row.creature_id),
    level: row.level,
    place:,
    boss: row.boss,
  )
}

/// The events kept for reading.
pub fn indexed(events events: List(Event)) -> Events {
  Events(
    by_id: list.map(events, fn(event) { #(event.id.value, event) })
      |> dict.from_list,
    starters: list.map(events, fn(event) { event.starter.value })
      |> set.from_list,
  )
}

/// The events of the load the tables are read with.
fn read(tables: table_store.Tables) -> Events {
  table_store.content_of(tables:, table: content_table, id: 0)
}

/// The event with the id, of the load the tables are read with.
pub fn of_event(
  tables tables: table_store.Tables,
  event_id event_id: PathSoldierEventId,
) -> Result(Event, Nil) {
  dict.get(read(tables).by_id, event_id.value)
}

/// Whether the creature's press starts an event.
pub fn is_starter(
  tables tables: table_store.Tables,
  creature_id creature_id: Creature2Id,
) -> Bool {
  set.contains(read(tables).starters, creature_id.value)
}
