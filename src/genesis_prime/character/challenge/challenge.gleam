//// The Challenge log: the challenges of a zone, and the one the player has started.
//// (Stub: the rule comes in the next commits.)

import genesis_prime/data/gap
import genesis_prime/data/table/challenge.{type Challenge}
import genesis_prime/data/table/loader/store as table_store

/// Why a row is outside the first scope.
pub type Reason {
  /// The row's challengeTypeEnum is not 0 (Combat).
  OfType(challenge_type: Int)
  /// A Combat row whose challengeFlags are not 0.
  OfFlags
  /// A Combat row with flags 0 that holds a tier that counts 0.
  ZeroTier
}

/// Whether the server plays a row.
pub type Scope {
  First
  Outside(reason: Reason)
}

/// The scope of a row of the Challenge table.
pub fn scope(
  tables _tables: table_store.Tables,
  row _row: Challenge,
) -> Scope {
  Outside(reason: OfFlags)
}

/// The rows in the first scope whose worldZoneId is the zone or one of its parents.
pub fn listed_in(
  tables _tables: table_store.Tables,
  world_zone_id _world_zone_id: Int,
) -> List(Challenge) {
  []
}

/// The columns of a Challenge row that must name a row.
pub fn requirements() -> List(table_store.Requirement) {
  []
}

/// What the server does not do of the Challenge log.
pub fn gaps() -> List(gap.Entry) {
  []
}
