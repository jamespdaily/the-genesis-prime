//// The ability points a level rise sends (`genesis_prime/character/character_rule`,
//// `genesis_prime/character/ability/ability_points`), on the game connection and the client's real rows:
//// the order of the frames of a rise of a Warrior to level 10. The rises' totals are rows of
//// `character_rows_c4_test`. Expected values come from these places.
//// - `XpPerLevel.abilityPointsPerLevel`: 1 for ID 10, so the Warrior's rise from 9 to 10 gives
////   its first point (`table_rows -- XpPerLevel`).
//// - `lua.Abilities.UpdateInterfaceMenuAlerts`, `0x1403d9a60`, `0x14045edd0`: the client's
////   fanfare timer starts when it applies the 0x0938 stat 10 and raises PlayerLevelChange,
////   which re-reads the points 2000 ms later, so 0x0169 follows that 0x0938.
//// - The abilities a rise grants (0x0111, 0x01A0) are the book's own frames
////   (`experience_book_test`).

import character/ability/ability_points_support as support
import gleam/list
import shared/spell/ability_book_support as book_support
import support/client_tables
import support/game_connection_support as connection_support
import tools/owned_test
import unitest

pub fn a_warrior_rising_to_10_gets_the_points_before_the_ability_the_level_grants_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let #(_, taken) =
    support.level_up_on(
      tables: client_tables.shared(),
      class_id: 1,
      from: 9,
      to: 10,
    )
  assert connection_support.written_ids(taken)
    == [0x01AC, 0x0938, 0x0169, 0x0111, 0x0111, 0x01A0, 0x093A]
    as "the points follow the level; the two abilities the level-10 rows grant and their book entry follow them"
  let frames = book_support.written(taken:)
  assert support.points_in(frames:) == [#(1, 1)]
    as "XpPerLevel.abilityPointsPerLevel: ID 10 gives the first point"
  assert list.map(book_support.added_in(frames:), fn(added) { added.base })
    == [23_169, 35_526]
    as "SpellLevel 938 (Spell4 38787, base 23169) and 943 (Spell4 54475, base 35526) are the Warrior's rows at level 10"
}
