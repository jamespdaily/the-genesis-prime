//// The PvP rule of a zone (genesis_prime/shared/player/zone_pvp). Expected values come from
//// the client's WorldZone rows' `zonePvpRulesEnum` and `parentZoneId`, read as
//// `0x1403c9210` reads them: the first non-zero value from the zone up its parents.

import genesis_prime/shared/player/zone_pvp
import gleam/list
import support/character_tables
import tools/owned_test

pub fn a_zone_takes_the_first_rule_up_its_parents_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  list.each(
    [
      #(799, zone_pvp.Sanctuary, "its own 3"),
      #(1073, zone_pvp.Sanctuary, "parent 799's, its own being 0"),
      #(1069, zone_pvp.Sanctuary, "799's, two parents up"),
      #(23, zone_pvp.ExileStronghold, "its own 1, before 13's 5 two up"),
      #(38, zone_pvp.DominionStronghold, "its own 2, before 36's 6"),
      #(459, zone_pvp.ExilePvpStronghold, "13's 5"),
      #(1228, zone_pvp.DominionPvpStronghold, "36's 6"),
      #(140, zone_pvp.Pvp, "the one PvP zone"),
      #(137, zone_pvp.NoRule, "a zone with no rule and no parent"),
      #(1100, zone_pvp.NoRule, "no rule up to 137"),
      #(0, zone_pvp.NoRule, "no zone row"),
    ],
    fn(row) {
      let #(world_zone_id, expected, why) = row
      assert zone_pvp.rule(tables:, world_zone_id:) == expected as why
    },
  )
}
