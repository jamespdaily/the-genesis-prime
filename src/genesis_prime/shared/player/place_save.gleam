//// How often the player's place is saved while the player is in the world, and how long a
//// save that repeats the last one is left unasked.

/// How long after the player enters the world, and after each save, the
/// place is saved again: 60 seconds, a server choice. A connection whose own
/// save fails, or that crashes, loses at most this much movement.
pub const save_period_ms = 60_000

/// How long after the last acknowledged write a periodic place save that repeats it is not
/// asked of the store: 5 minutes, a guess of this server's; no client table or record gives it.
pub const repeat_age_ms = 300_000
