//// What the unit's rule reads of the game's content and settings: the tables and the two
//// content loads the unit's leaf rules (genesis_prime/game/connection `resource`, `look`,
//// `movement`, `properties`, `life_effect`, `absorption`, `healing`, `landing`, `copy`,
//// `projector`) read beside the unit's own state. The host makes it from the connection's
//// settings (genesis_prime/game/connection/unit_host `rules`); nothing here changes in a stay.

import genesis_prime/game/projector
import genesis_prime/game/zone_welcome.{type ZoneWelcomes}
import genesis_prime/table/loader/store as table_store

/// The settings the unit reads.
pub type UnitRules {
  UnitRules(
    /// The client's game tables: a race's hit radius, the gear's bases, the level's properties.
    tables: table_store.Tables,
    /// The Tutorial row each WorldZone shows when the player lands in it or walks into it
    /// (genesis_prime/game/zone_welcome).
    zone_welcomes: ZoneWelcomes,
    /// Where each of the training simulation's projectors puts a player
    /// (genesis_prime/game/projector).
    projector_landings: projector.Landings,
  )
}
