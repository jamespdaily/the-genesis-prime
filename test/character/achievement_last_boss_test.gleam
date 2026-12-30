//// The achievement the last boss of a start zone earns where its row names no creature
//// (`achievement_earn`). Expected values come from these places.
//// - `gleam run -m tools/table_rows -- Achievement <id>`: 1296 and 1730 are type 12 of value 1
////   with objectId 0; `prerequisiteId` 19 (an Exile check) for 1296 and 18 (a Dominion check)
////   for 1730. Their gates are Prerequisite 12979 and 10053, on the zones' exit objects.
//// - That the kill of the Dominion Ultrabot 12526 earns 1296 and the kill of the Megatech Warbot
////   31792 earns 1730 is the server's marked guess, after the achievements' texts (218834,
////   249236).

import genesis_prime/character/achievement_earn
import gleam/list
import support/achievement_support
import support/fixture_tables
import tools/owned_test

/// Creature2 12516, a creature that is neither boss.
const another_creature = 12_516

pub fn the_last_boss_of_a_start_zone_earns_its_achievement_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let exile = achievement_support.exile(level: 10)
  let dominion = achievement_support.dominion(level: 10)
  list.each([#(12_526, 1296, exile), #(31_792, 1730, dominion)], fn(row) {
    let #(boss, achievement_id, asker) = row
    let kill = achievement_earn.Creature(boss)
    let earn = fn(held, subjects) {
      achievement_support.earn_by(tables:, held:, subjects:, asker:).changes
    }
    let completed = achievement_support.completed(id: achievement_id, word_a: 1)
    assert achievement_earn.names(tables:, subject: kill)
      as "so the kill of the boss is owed to the achievements"
    assert earn([], [kill]) == [completed]
      as "one kill of the boss completes the achievement"
    assert earn([], [kill, kill]) == [completed]
      as "two kills in one batch earn it once"
    assert earn([completed], [kill]) == [] as "a later kill earns nothing"
    assert earn([], [achievement_earn.Creature(another_creature)]) == []
      as "another creature earns neither"
  })
  list.each([#(12_526, dominion), #(31_792, exile)], fn(row) {
    let #(boss, asker) = row
    assert achievement_support.earn_by(
        tables:,
        held: [],
        subjects: [achievement_earn.Creature(boss)],
        asker:,
      ).changes
      == []
      as "the other faction does not earn it"
  })
}
