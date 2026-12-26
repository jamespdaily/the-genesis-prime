//// What a boss strikes with and casts, as the content load reads it (the boss_ability table,
//// genesis_prime/root/content/boss_ability).

/// The table's name in a refusal.
pub const table = "boss_ability"

/// Whether a row is an auto-attack, struck in turn, or a special, cast on a timetable.
pub type Slot {
  Auto
  Special
}

/// One row of the boss_ability table as the load reads it.
pub type Row {
  Row(
    creature_id: Int,
    spell4_id: Int,
    slot: Slot,
    order_index: Int,
    first_ms: Int,
    every_ms: Int,
    health_above: Int,
    health_at_most: Int,
  )
}
