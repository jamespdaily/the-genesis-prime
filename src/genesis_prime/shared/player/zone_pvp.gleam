//// The PvP rule of a zone: what the client reads from the zone the player is in
//// (`0x1403c9210`).

import genesis_prime/data/table/loader/store as table_store

/// A value of `WorldZone.zonePvpRulesEnum` (`0x1403c9210`).
pub type ZonePvp {
  NoRule
  ExileStronghold
  DominionStronghold
  Sanctuary
  Pvp
  ExilePvpStronghold
  DominionPvpStronghold
  /// A value the client's interface does not list.
  Other(Int)
}

/// The rule of the zone.
pub fn rule(
  tables _tables: table_store.Tables,
  world_zone_id _world_zone_id: Int,
) -> ZonePvp {
  NoRule
}
