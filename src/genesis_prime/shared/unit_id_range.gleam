//// The unit ids of a map: how many a map gives and the id of a player's ghost.

/// The most unit ids a map gives: 2^20 (the cast id of a unit is built from its
/// id, in 2^20 values below the client's 32 bits, `0x140561c30`). Ids 1 up to
/// but not including this one are given.
pub const unit_id_limit = 1_048_576

/// The unit id of the ghost of the player whose unit is `unit_id`: `unit_id_limit`
/// plus the player's id, so it is never an id a map gives (all are below the
/// limit), each player has one, and no map is asked for it. The server's choice:
/// the client takes any 32-bit id for a ghost's 0x262
/// (`0x140096970`), and a ghost never casts, so its id need not fit the cast id's
/// 2^20 (`0x140561c30`).
pub fn ghost_unit_id(unit_id unit_id: Int) -> Int {
  unit_id_limit + unit_id
}
