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

/// The first loot id of a kill's drop: above every ghost's
/// id (`ghost_unit_id` stays below `2 * unit_id_limit`) and below the ids the client makes for
/// its own units (0xC0000000, `0x14047f0c0`), so a loot id is neither a unit of the map nor a
/// ghost nor a unit the client made.
pub const loot_id_first = 2_097_152

/// The loot id of the `counter`th drop of a character's holder.
pub fn loot_id(counter counter: Int) -> Int {
  loot_id_first + counter
}
