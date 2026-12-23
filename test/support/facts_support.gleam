//// What the tests of the character's rules share to give them the facts of the unit: an
//// alive player at the place the connection tests' character is saved at.

import genesis_prime/shared/unit/unit_facts.{
  type Facts, type OwnControl, OwnControl,
}
import genesis_prime/unit/sight/shown.{type Picture}
import gleam/dict
import support/game_connection_support
import unit/life/player_life_support

/// The unit id of the player in the facts these tests build.
pub const own_unit_id = 4001

/// The facts of the units of `picture` at monotonic time `now_ms`, with an alive player at
/// the connection tests' entry place.
pub fn at(picture picture: Picture, now_ms now_ms: Int) -> Facts {
  shown.facts(
    picture:,
    addresses: dict.new(),
    life: player_life_support.alive(),
    control: free(),
    place: game_connection_support.entry_place(),
    own_unit_id:,
    now_ms:,
  )
}

/// What controls a player the client moves itself and no crowd control state holds.
pub fn free() -> OwnControl {
  OwnControl(client_moves: True, held_states: [])
}

/// The facts of a picture with no unit in it.
pub fn none() -> Facts {
  at(picture: dict.new(), now_ms: 0)
}
