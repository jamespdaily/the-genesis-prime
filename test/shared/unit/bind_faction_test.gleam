//// Which player faction may set a bind point (`genesis_prime/shared/unit/bind_faction`). Expected
//// values come from the client's offer rule for a Transmat Terminal's click
//// (`0x14045b830`, `interaction.kind_4.offer`): BindPoint.bindPointFactionEnum 0 is
//// offered to any player, 1 only to Exile (Faction2 167), 2 only to Dominion
//// (Faction2 166) and any other value to no one. The client's BindPoint table has 62 rows:
//// 12 of enum 0, 26 of enum 1 and 24 of enum 2, held whole by the fixture.

import genesis_prime/data/table/bind_point.{BindPoint}
import genesis_prime/shared/unit/bind_faction
import gleam/list
import support/fixture_tables
import tools/owned_test

const exile = 167

const dominion = 166

/// A Faction2 id that is neither player faction: a player under it (a changed current faction)
/// is still a player.
const another_faction = 1

pub fn the_bind_faction_rule_follows_the_enum_test() -> Nil {
  use <- owned_test.run(10_000)
  let row = fn(enum) {
    BindPoint(id: 1, bind_point_faction_enum: enum, localized_text_id: 0)
  }
  let factions = [exile, dominion, another_faction]
  assert list.map(factions, bind_faction.fits(row(0), _)) == [True, True, True]
    as "enum 0 fits any player (`interaction.kind_4.offer`: 0 passes any player), whatever its faction"
  assert list.map(factions, bind_faction.fits(row(1), _))
    == [True, False, False]
    as "enum 1 fits only Exile (167)"
  assert list.map(factions, bind_faction.fits(row(2), _))
    == [False, True, False]
    as "enum 2 fits only Dominion (166)"
  assert list.map(factions, bind_faction.fits(row(3), _))
    == [False, False, False]
    as "an enum the client's rule does not name fits no one"
  let rows = bind_point.all(fixture_tables.shared())
  assert list.length(rows) == 62
    as "the fixture holds the client's 62 BindPoint rows"
  let fitting = fn(faction) {
    list.count(rows, fn(row) { bind_faction.fits(row:, faction_id: faction) })
  }
  assert #(fitting(exile), fitting(dominion)) == #(12 + 26, 12 + 24)
    as "over all 62 rows, Exile fits 38 (enums 0 and 1) and Dominion 36 (enums 0 and 2)"
}
