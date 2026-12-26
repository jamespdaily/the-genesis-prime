//// Whether a creature is its first hitter's (`genesis_prime/shared/creature/first_hit`), by the
//// client's `IsFirstHitTagged` (`0x14045bd30`): flags bit 0x400, or a creature2DifficultyId
//// above GameFormula 957's first number (6) and below 25, or CreationTypeEnum 5 (a row with
//// difficulty 0 counts as 25). A creature whose flags have bit 0x40000000 is open to all,
//// since the client ignores its tag (`0x1406612c0`): a decision Jim has not yet confirmed.

import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/shared/creature/first_hit.{
  type FirstHit, FirstHit, OpenToAll,
}
import gleam/int
import gleam/list
import support/client_tables
import support/fixture_tables
import support/whole_data
import tools/owned_test
import unitest

pub fn a_creature_is_first_hit_or_open_by_the_clients_own_rule_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let rows: List(#(Int, FirstHit, String)) = [
    #(73_464, OpenToAll, "the Virtual Battle Beast: difficulty 1, type 0"),
    #(32_531, FirstHit, "Trogun: difficulty 12"),
    #(50_991, FirstHit, "difficulty 9"),
    #(72_240, OpenToAll, "difficulty 12, with the ignored tag's bit 0x40000000"),
    #(50_430, OpenToAll, "difficulty 0, type 0, no flag"),
    #(71_928, FirstHit, "flag 0x400, difficulty 0"),
    #(18_563, FirstHit, "type 5, difficulty 3"),
  ]
  list.each(rows, fn(row) {
    let #(creature_id, rule, reason) = row
    assert first_hit.rule_of(tables:, creature_id: Creature2Id(creature_id))
      == rule
      as { int.to_string(creature_id) <> ": " <> reason }
  })
}

pub fn every_creature_row_is_first_hit_or_open_as_its_three_columns_say_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.shared()
  let rows = creature2.all(tables)
  let first =
    list.filter(rows, fn(row) {
      first_hit.rule_of(tables:, creature_id: Creature2Id(row.id)) == FirstHit
    })
  // Each first-hit row counted once: the flag first, then the difficulty, then the type.
  let by_flag = fn(row: creature2.Creature2) {
    int.bitwise_and(row.flags, 0x400) != 0
  }
  let by_difficulty = fn(row: creature2.Creature2) {
    row.creature2_difficulty_id > 6 && row.creature2_difficulty_id < 25
  }
  let flagged = list.count(first, by_flag)
  let ranked =
    list.count(first, fn(row) { !by_flag(row) && by_difficulty(row) })
  let typed =
    list.count(first, fn(row) {
      !by_flag(row) && !by_difficulty(row) && row.creation_type_enum == 5
    })
  // The client's rule gives 23, 4,705 and 329 (5,057 of 56,369 rows); the ignored tag
  // opens 485 of the difficulty rows and 9 of the type rows (494).
  assert #(list.length(rows), flagged, ranked, typed, list.length(first))
    == #(56_369, 23, 4220, 320, 4563)
  assert list.all(first, fn(row) { int.bitwise_and(row.flags, 0x40000000) == 0 })
    as "no row the ignored tag marks is first-hit"
}
