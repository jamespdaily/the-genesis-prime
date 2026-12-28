//// The PvP rule of a zone, as the client reads it for the zone its player is in
//// (`0x1403c9210`): the first non-zero `WorldZone.zonePvpRulesEnum` from the zone up its
//// parents.
////
//// ```
//// zone id ─▶ the zone, then its parents (top_zone.chain) ─▶ first non-zero value ─▶ ZonePvp
////                                                           none, or no zone row ─▶ NoRule
//// ```
////
//// - **The flag:** with no zone rule the client reads a player whose PvP flag is forced as
////   in a PvP zone (`0x1403c9210`), which is a rule of the player and not of the zone.

import genesis_prime/data/table/id.{WorldZoneId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/world_zone
import genesis_prime/shared/player/top_zone
import gleam/list
import gleam/result

/// A value of `WorldZone.zonePvpRulesEnum`, in the order the client's interface lists them
/// (`0x1403c9210`): 3 and 4 are read as numbers in the client's code, the rest follow the
/// list.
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

/// The rule of the zone `world_zone_id`.
pub fn rule(
  tables tables: table_store.Tables,
  world_zone_id world_zone_id: Int,
) -> ZonePvp {
  top_zone.chain(tables:, world_zone_id:)
  |> list.find_map(fn(id) {
    use row <- result.try(world_zone.get(tables:, id: WorldZoneId(id)))
    case row.zone_pvp_rules_enum {
      0 -> Error(Nil)
      value -> Ok(of_value(value))
    }
  })
  |> result.unwrap(NoRule)
}

fn of_value(value: Int) -> ZonePvp {
  case value {
    1 -> ExileStronghold
    2 -> DominionStronghold
    3 -> Sanctuary
    4 -> Pvp
    5 -> ExilePvpStronghold
    6 -> DominionPvpStronghold
    other -> Other(other)
  }
}
