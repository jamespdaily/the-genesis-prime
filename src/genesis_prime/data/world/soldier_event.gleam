//// The Soldier events the server runs: the holdouts and the defences. The client's rows give
//// an event's times (PathSoldierEvent) and its waves (PathSoldierEventWave); the content
//// tables of the server (`soldier_event`, `soldier_event_attacker`, `soldier_event_defended`)
//// give what no client row does: the creature whose press starts it, the pause after a dead
//// wave, who attacks in each wave, whom they go for and which units are defended.
////
//// ```
//// rows ─▶ select ─▶ events ─▶ indexed ─▶ the load's key ─▶ of_event, is_starter,
////                                                          talk_starter, started_by_talk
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
import gleam/float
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

/// The PathSoldierEvent type of a defence.
const defence = 1

/// The events of the rows, or each row that does not hold to the client's rows: an event of
/// a holdout or a defence the client has, started by a creature it has, with attackers in
/// each of its waves and in no other, and for a defence alone one or more defended units,
/// all in one world. The units of an event come in the order of `defended`.
pub fn select(
  events events: List(EventRow),
  attackers attackers: List(AttackerRow),
  defended defended: List(DefendedRow),
  tables tables: table_store.Tables,
) -> Result(List(Event), List(Refusal)) {
  let #(selected, refusals) =
    list.fold_right(events, #([], []), fn(done, row) {
      let #(selected, refusals) = done
      let attackers =
        list.filter(attackers, fn(one) { one.event_id == row.event_id })
      let defended =
        list.filter(defended, fn(one) { one.event_id == row.event_id })
      case event_of(row:, attackers:, defended:, tables:) {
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
  defended defended: List(DefendedRow),
  tables tables: table_store.Tables,
) -> Result(Event, List(Refusal)) {
  let refused = fn(rule) {
    [refusal.Refusal(content_table, refusal.RowId(row.event_id), rule)]
  }
  use client <- result.try(
    path_soldier_event.get(tables:, id: PathSoldierEventId(row.event_id))
    |> result.replace_error(refused("it names no PathSoldierEvent row")),
  )
  let kind = client.path_soldier_event_type
  use <- bool.guard(
    when: kind != holdout && kind != defence,
    return: Error(refused(
      "its PathSoldierEvent row is neither a holdout nor a defence",
    )),
  )
  use attacks <- result.try(
    attacks_of(row.attacks)
    |> result.replace_error(refused("it names no way to attack")),
  )
  use <- bool.guard(
    when: kind == holdout && { attacks != Players || defended != [] },
    return: Error(refused(
      "it is a holdout, which has no unit to defend and no attacker that goes for one",
    )),
  )
  use <- bool.guard(
    when: kind == defence && defended == [],
    return: Error(refused("it is a defence with no unit to defend")),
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
  let worlds =
    list.append(
      list.map(attackers, fn(one) { one.world_id }),
      list.map(defended, fn(one) { one.world_id }),
    )
  use <- bool.guard(
    when: list.length(list.unique(worlds)) > 1,
    return: Error(refused(
      "its attackers and defended units stand in more than one world",
    )),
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
  use defended <- result.try(
    list.try_map(defended, defended_of)
    |> result.replace_error(refused("a defended unit stands in no world")),
  )
  Ok(Event(
    id: PathSoldierEventId(row.event_id),
    starter: Creature2Id(row.starter_creature_id),
    pause_ms: row.pause_ms,
    first_ms: client.initial_spawn_time,
    longest_gap_ms: client.max_time_between_waves,
    limit_ms: client.max_event_time,
    waves:,
    attacks:,
    defended:,
  ))
}

/// The way to attack a row of `soldier_event` names.
fn attacks_of(name: String) -> Result(Attacks, Nil) {
  case name {
    "players" -> Ok(Players)
    "one_defended" -> Ok(OneDefended)
    "each_defended" -> Ok(EachDefended)
    _ -> Error(Nil)
  }
}

/// The refusal of each event with an attacker that goes for defended units and stands farther
/// than its leash from one of them: it could not fight that unit.
pub fn beyond_leash(
  events events: List(Event),
  leash_range leash_range: Float,
) -> List(Refusal) {
  use event <- list.filter_map(events)
  let far = fn(attacker: Attacker) {
    list.any(event.defended, fn(unit) {
      start_place.squared_distance(first: attacker.place, second: unit.place)
      >. leash_range *. leash_range
    })
  }
  case
    event.attacks,
    list.any(event.waves, fn(wave) { list.any(wave.attackers, far) })
  {
    EachDefended, True | OneDefended, True ->
      Ok(refusal.Refusal(
        content_table,
        refusal.RowId(event.id.value),
        "an attacker stands beyond its leash of "
          <> float.to_string(leash_range)
          <> " m from a unit it goes for",
      ))
    EachDefended, False | OneDefended, False | Players, _ -> Error(Nil)
  }
}

fn attacker_of(row: AttackerRow) -> Result(Attacker, Nil) {
  use place <- result.map(place_of(
    row.world_id,
    row.world_zone_id,
    row.x,
    row.y,
    row.z,
  ))
  Attacker(
    creature_id: Creature2Id(row.creature_id),
    level: row.level,
    place:,
    boss: row.boss,
  )
}

fn defended_of(row: DefendedRow) -> Result(Defended, Nil) {
  use place <- result.map(place_of(
    row.world_id,
    row.world_zone_id,
    row.x,
    row.y,
    row.z,
  ))
  Defended(
    creature_id: Creature2Id(row.creature_id),
    level: row.level,
    place:,
    health_share: row.health_share,
  )
}

/// A stored place, which faces north.
fn place_of(
  world_id: Int,
  world_zone_id: Int,
  x: Float,
  y: Float,
  z: Float,
) -> Result(Place, Nil) {
  start_place.place(
    world_id:,
    world_zone_id:,
    x:,
    y:,
    z:,
    facing: start_place.Facing(yaw: 0.0, pitch: 0.0, roll: 0.0),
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

/// The starter of the event, when a talk with it starts the event: its Creature2 row names
/// no activate spell, so that no use of it could. That a talk starts such an event is a
/// guess of this server.
pub fn talk_starter(
  tables tables: table_store.Tables,
  event_id event_id: PathSoldierEventId,
) -> Result(Creature2Id, Nil) {
  use event <- result.try(of_event(tables:, event_id:))
  // A starter has its row: the load refuses an event without one.
  use row <- result.try(creature2.get(tables:, id: event.starter))
  case
    row.spell4_id_activate00,
    row.spell4_id_activate01,
    row.spell4_id_activate02,
    row.spell4_id_activate03
  {
    0, 0, 0, 0 -> Ok(event.starter)
    _, _, _, _ -> Error(Nil)
  }
}

/// The events a talk with the creature starts.
pub fn started_by_talk(
  tables tables: table_store.Tables,
  creature_id creature_id: Creature2Id,
) -> List(PathSoldierEventId) {
  use <- bool.guard(when: !is_starter(tables:, creature_id:), return: [])
  use event <- list.filter_map(dict.values(read(tables).by_id))
  case talk_starter(tables:, event_id: event.id) == Ok(creature_id) {
    True -> Ok(event.id)
    False -> Error(Nil)
  }
}
