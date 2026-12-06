//// The creature-set table's row rule (`genesis_prime/shared/creature/creature_set`): a row
//// is taken only when the client could test the set value it gives. Expected values come
//// from these places.
//// - The client's TargetGroup type 9 compares each non-zero data word with the unit's
////   value from its 0x262 (`TargetGroup.type.9`, `0x1403b4a20`), so a set value no type 9
////   word holds is one no group can ever test.
//// - The value is 18 bits in the 0x262 (`opcode.0x262.unit_fields`), so 262144 does not
////   fit; 0 is the value of a unit with no set, which no group holds.
//// - The fixture holds Creature2 23302 (QuestObjective 7898's Toxic Fraz Ripper) and
////   51126, and TargetGroup 2351 (type 9, the words 22680 and 22681, which objective
////   7898 names); it holds no Creature2 5006 (the objective_spawn_test header). The
////   largest word of the client's type 9 rows is 68917, so 99999 fits 18 bits and no
////   group holds it.

import genesis_prime/data/content/refusal.{Refusal, RowId}
import genesis_prime/shared/creature/creature_set.{Row}
import gleam/dict
import gleam/list
import gleam/string
import support/fixture_tables
import tools/owned_test

const creature = 23_302

const set = 22_680

pub fn a_set_row_is_taken_only_when_the_client_could_test_its_set_value_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let selected = fn(rows) { creature_set.select(rows:, tables:) }
  let refused = fn(rows, id) {
    let assert Error([Refusal(table: "creature_set", row: RowId(row), rule:)]) =
      selected(rows)
      as "one refusal"
    assert row == id as "the refusal names the row's creature"
    rule
  }

  let assert Ok(sets) = selected([Row(creature_id: creature, set_id: set)])
    as "a creature of the client's Creature2 with a set a type 9 word holds is taken"
  assert creature_set.value_of(sets:, creature2_id: creature) == set
    as "the creature carries the set its row gives"
  assert creature_set.value_of(sets:, creature2_id: 51_126) == 0
    as "a creature with no row carries 0, which no type 9 group holds"
  assert dict.size(sets.by_creature) == 1 as "only the row's creature has a set"
  assert creature_set.value_of(
      sets: creature_set.none(),
      creature2_id: creature,
    )
    == 0
    as "no rows, no set"

  assert string.contains(
    refused([Row(creature_id: 5006, set_id: set)], 5006),
    "Creature2",
  )
    as "Creature2 holds no row 5006, and the refusal names the table"
  assert string.contains(
    refused([Row(creature_id: creature, set_id: 0)], creature),
    "no set",
  )
    as "set 0 is the value of a unit with no set"
  assert string.contains(
    refused([Row(creature_id: creature, set_id: 262_144)], creature),
    "18 bits",
  )
    as "262144 does not fit the 0x262's 18-bit value"
  assert string.contains(
    refused([Row(creature_id: creature, set_id: 262_143)], creature),
    "262143",
  )
    as "262143 fits 18 bits but no type 9 word holds it"
  assert string.contains(
    refused([Row(creature_id: creature, set_id: 99_999)], creature),
    "99999",
  )
    as "a set no type 9 word holds is one no group can test"

  let assert Error(twice) =
    selected([
      Row(creature_id: creature, set_id: set),
      Row(creature_id: creature, set_id: 22_681),
    ])
    as "a creature named in two rows"
  assert list.map(twice, fn(refusal) { refusal.row })
    == [RowId(creature), RowId(creature)]
    as "each of the two rows is refused, since neither is the one the table means"
  assert list.all(twice, fn(refusal) {
    string.contains(refusal.rule, "more than one")
  })
    as "the refusal says the creature is named twice"

  let taken =
    creature_set.taken_of(
      rows: [
        Row(creature_id: creature, set_id: set),
        Row(creature_id: 5006, set_id: set),
        Row(creature_id: 51_126, set_id: 262_144),
      ],
      tables:,
    )
  assert creature_set.value_of(sets: taken, creature2_id: creature) == set
    as "taken_of keeps the row the load takes"
  assert dict.size(taken.by_creature) == 1
    as "taken_of leaves out the rows the load refuses"
}
