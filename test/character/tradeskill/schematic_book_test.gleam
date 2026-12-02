//// The rule that decides a learn of a crafting recipe (`schematic_book.learn`). Expected values
//// come from these places.
//// - TradeskillSchematic2 row 374 is in the committed rows with tradeSkillId 17
////   (`table_rows -- TradeskillSchematic2 374`); ids 1914 and 3352 print no row of the client's
////   table, so the client's 0x1403b6760 does nothing for them (`opcode.0x85f`).
//// - The client's learned list appends with no check for a duplicate (0x140003460), so a recipe
////   the set holds is told nothing.
//// - The two floats stay 0.0 (open in the schema, `opcode.0x85f`).

import genesis_prime/character/tradeskill/schematic_book.{
  AlreadyKnown, Learned, NoRow,
}
import genesis_prime/data/message/schematic_learned.{SchematicLearned}
import gleam/list
import gleam/set
import support/character_tables
import tools/owned_test

pub fn learn_answers_learned_already_known_or_no_row_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  list.each(
    [
      #(
        [],
        374,
        Learned(SchematicLearned(
          tradeskill_id: 17,
          tradeskill_schematic2_id: 374,
          field_3: 0,
          field_4: 0,
        )),
        "a recipe with a row that the set does not hold is learned, told with its row's tradeskill",
      ),
      #([374], 374, AlreadyKnown, "a recipe the set holds is told nothing"),
      #(
        [374, 1914],
        374,
        AlreadyKnown,
        "the other ids of the set do not matter",
      ),
      #([], 1914, NoRow, "no row: the client ignores the message"),
      #([], 3352, NoRow, "no row, a second id"),
      #([1914], 1914, NoRow, "a held id whose row is gone is no row, not known"),
    ],
    fn(row) {
      let #(known, schematic, expected, why) = row
      assert schematic_book.learn(
          known: set.from_list(known),
          tables:,
          schematic:,
        )
        == expected
        as why
    },
  )
}
