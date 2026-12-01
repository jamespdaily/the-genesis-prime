//// What the unit reports of itself for a save (the Design of #1483, 4.4): the place it stands at
//// and the health a save keeps, with the unit's own count of its reports. Types only; the
//// messages that carry it are genesis_prime/character/message (`Reported`, `Camped`,
//// `MapEnded`), and the character keeps the newest one it took
//// (genesis_prime/character/character `State.report`).

import genesis_prime/data/world/start_place.{type Place}
import gleam/option.{type Option}

/// The place the unit stands at (which holds its facing), the health the save keeps
/// (`player_life.saved_health`; none for a full one), and the unit's count of its reports, which
/// only goes up: a report that is not above the newest the character took is a resend.
pub type Report {
  Report(revision: Int, place: Place, health: Option(Int))
}
