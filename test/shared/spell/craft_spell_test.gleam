//// Which recipes the client crafts by casting and 0x852 alone (`craft_spell.is_plain`). Expected
//// values come from `0x1405a1970` (CraftItem): the client takes that path when the recipe's
//// TradeskillSchematic2 flags hold bit 8 or its tradeskill is 22 (Runecrafting). The rows (the
//// fixture): 3516 (tradeskill 22, flags 1), 272 (a grid base of tradeskill 16, flags 0) and 1243
//// (tradeskill 16, flags 8).

import genesis_prime/data/table/id.{TradeskillSchematic2Id}
import genesis_prime/data/table/tradeskill_schematic2
import genesis_prime/shared/spell/craft_spell
import gleam/list
import support/character_tables
import tools/owned_test

pub fn a_rune_recipe_is_plain_by_its_tradeskill_and_a_grid_recipe_is_not_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(
    [
      #(3516, True, "a rune recipe without bit 8 is plain"),
      #(272, False, "a grid recipe of another tradeskill is not"),
      #(1243, True, "a recipe with bit 8 stays plain"),
    ],
    fn(row) {
      let #(schematic_id, plain, why) = row
      let assert Ok(schematic) =
        tradeskill_schematic2.get(
          tables: character_tables.shared(),
          id: TradeskillSchematic2Id(schematic_id),
        )
        as "the fixture holds the recipe"
      assert craft_spell.is_plain(schematic:) == plain as why
    },
  )
}
