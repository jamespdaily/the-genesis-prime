//// The look record: what the running maps hold of their players and spawns, as a value, its
//// one framed line and the way back. Nothing here reads the clock or the disk.

import genesis_prime/platform/address/map_id.{type MapId}
import gleam/option.{type Option}

/// The look's version: a record of another version is no look.
pub const version = 1

/// One look: the maps listed by the registry and how each answered.
pub type Look {
  Look(
    seq: Int,
    generation: Int,
    began_ms: Int,
    ended_ms: Int,
    took_ms: Int,
    maps: Option(List(MapEntry)),
    totals: Totals,
  )
}

/// One running map and what it said to the look.
pub type MapEntry {
  MapEntry(map: MapId, outcome: Outcome)
}

/// How a map took the look.
pub type Outcome {
  Answered(incarnation: Int, players: List(Player), spawns: List(Spawn))
  NotAnswering
  EndedBeforeAnswer
}

/// One player in an answered map.
pub type Player {
  Player(number: Int, rank: Int, zone: Int, x: Float, y: Float, z: Float)
}

/// One spawn of an answered map that is not dormant.
pub type Spawn {
  Spawn(id: Int, zone: Int, x: Float, y: Float, z: Float, state: SpawnState)
}

/// What a spawn's creature is doing.
pub type SpawnState {
  Live
  Retiring
  Respawning
  Releasing
  WaitingForRestart
  Failed
}

/// What the answered maps hold, and how many maps took each outcome.
pub type Totals {
  Totals(
    players: Int,
    spawns: Int,
    answered: Int,
    not_answering: Int,
    ended: Int,
  )
}

/// The look of one collection.
pub fn assemble(
  seq _seq: Int,
  generation _generation: Int,
  began_ms _began_ms: Int,
  ended_ms _ended_ms: Int,
  listing _listing: Result(List(MapEntry), Nil),
) -> Look {
  panic as "look.assemble is not built yet"
}

/// The record that holds the look: one framed line.
pub fn encode(_look: Look) -> String {
  panic as "look.encode is not built yet"
}

/// The look a file's whole text holds, or none.
pub fn decode(_text: String) -> Result(Look, Nil) {
  panic as "look.decode is not built yet"
}
