//// The duels of one map, as a pure rule.

import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message.{type DuelNews}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import gleam/option.{type Option, None}

/// What the rule reads of one player in the map.
pub type Duellist {
  Duellist(
    address: UnitAddress,
    unit_id: Int,
    faction_id: Int,
    place: Place,
    alive: Bool,
    /// Its client has sent its first 0xF2, so it has a unit of its own.
    loaded: Bool,
    /// The zone it is in allows no duel.
    sanctuary: Bool,
  )
}

/// What happens to the duels.
pub type Input {
  /// `challenger` asks `target`, `None` when its target is no player of the map.
  Asked(
    challenger: Duellist,
    target: Option(Duellist),
    in_combat: Bool,
    target_in_combat: Bool,
  )
  /// The player of `from` declines the challenge of the unit `challenger_unit_id`.
  Declined(from: UnitAddress, challenger_unit_id: Int)
  Moved(player: Duellist)
  Died(player: UnitAddress)
  Left(player: UnitAddress)
  /// The time of the earliest deadline has come.
  Due
}

/// What the map does.
pub type Effect {
  Tell(to: UnitAddress, news: DuelNews)
  /// Told to both and to every other player that sees both.
  Announce(first: UnitAddress, second: UnitAddress, news: DuelNews)
  /// An answer that fits no challenge made to `from`.
  NoChallenge(from: UnitAddress)
}

pub opaque type Duels {
  Duels
}

/// No duel.
pub fn new() -> Duels {
  Duels
}

pub fn step(
  duels duels: Duels,
  input _input: Input,
  now_ms _now_ms: Int,
) -> #(Duels, List(Effect)) {
  #(duels, [])
}

/// The time the earliest challenge ends.
pub fn next_deadline(duels _duels: Duels) -> Option(Int) {
  None
}
