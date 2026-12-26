//// What a save of the player's place is for, so its answer knows what comes next. Types only:
//// the character's `Save` message names it, and the unit's rule for a finished camp builds it.

import genesis_prime/data/message/disconnect_reason.{type DisconnectReason}
import genesis_prime/data/world/start_place.{type Place}
import gleam/option.{type Option}

/// What a save of the player's place is for, so its answer knows what comes next.
pub type AfterSave {
  /// The save the timer asked for: the player goes on playing.
  Playing
  /// The connection ends once the save is answered, whatever the answer: `notice` is written
  /// first when there is one, then the connection stops.
  Leaving(notice: Option(DisconnectReason))
  /// The player camps: once the save is answered or given up (`save_retry`), the map's run is
  /// asked to take the player out.
  Camped
  /// The player's map crashed: once the save is answered, whatever the answer, the player joins
  /// the place and health given (the report the unit's `MapLost` carried) again, in a new map.
  Rejoining(place: Place, health: Option(Int))
}
