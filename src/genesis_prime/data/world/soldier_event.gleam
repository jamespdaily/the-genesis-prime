//// The Soldier events the server runs: the holdouts. The client's rows give an event's times
//// (PathSoldierEvent) and its waves (PathSoldierEventWave); the content tables of the server
//// (`soldier_event`, `soldier_event_attacker`) give what no client row does: the creature
//// whose press starts it, the pause after a dead wave and who attacks in each wave.
////
//// ```
//// rows ─▶ select ─▶ events ─▶ indexed ─▶ the load's key ─▶ of_event, is_starter
//// ```

import genesis_prime/data/content/refusal.{type Refusal}
import genesis_prime/data/table/id.{type Creature2Id, type PathSoldierEventId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place.{type Place}

/// The content table of the events.
pub const content_table = "soldier_event"

/// The content table of the attackers.
pub const attacker_table = "soldier_event_attacker"

/// One creature a wave brings, at its level and place.
pub type Attacker {
  Attacker(creature_id: Creature2Id, level: Int, place: Place, boss: Bool)
}

/// One wave: the `waveIndex` of the client's rows of the event, and who it brings.
pub type Wave {
  Wave(index: Int, attackers: List(Attacker))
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
  )
}

/// A row of `soldier_event`.
pub type EventRow {
  EventRow(event_id: Int, starter_creature_id: Int, pause_ms: Int)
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

/// The events of a load.
pub opaque type Events {
  Events(events: List(Event))
}

/// The events of the rows, or each row that does not hold to the client's rows.
pub fn select(
  events _events: List(EventRow),
  attackers _attackers: List(AttackerRow),
  tables _tables: table_store.Tables,
) -> Result(List(Event), List(Refusal)) {
  Ok([])
}

/// The events kept for reading.
pub fn indexed(events events: List(Event)) -> Events {
  Events(events:)
}

/// The event with the id, of the load the tables are read with.
pub fn of_event(
  tables _tables: table_store.Tables,
  event_id _event_id: PathSoldierEventId,
) -> Result(Event, Nil) {
  Error(Nil)
}

/// Whether the creature's press starts an event.
pub fn is_starter(
  tables _tables: table_store.Tables,
  creature_id _creature_id: Creature2Id,
) -> Bool {
  False
}
