//// The rule that decides a learn of a crafting recipe (`schematic_book.learn`). Expected values
//// come from these places.
//// - TradeskillSchematic2 row 374 is in the committed rows with tradeSkillId 17
////   (`table_rows -- TradeskillSchematic2 374`); ids 1914 and 3352 print no row of the client's
////   table, so the client's 0x1403b6760 does nothing for them (`opcode.0x85f`).
//// - The client's learned list appends with no check for a duplicate (0x140003460), so a recipe
////   the set holds is told nothing.
//// - The two floats stay 0.0 (open in the schema, `opcode.0x85f`).
//// - The recipes the client learns for itself (`0x1405e4cd0.auto_learn`, the walk at login; the
////   0x0860 reader `0x1405e52f0` does the same at a tier change): every TradeskillSchematic2 row
////   of a tradeskill the character has an entry of, with flags bit 0
////   (`TradeskillSchematic2.flags.0.counts`) and a tier at most the tier measured from the
////   experience, whether or not the entry is active. The committed rows: 270 is tradeskill 16 tier 1
////   flags 9, 2966 is tradeskill 16 tier 2 flags 1, 2955 and 277 have flags 0, and 374 is
////   tradeskill 17 tier 1 flags 1; TradeskillTier rows of tradeskill 16 start at 0, 450, 2160,
////   10800, 57600 and 109134 experience. The rows a test adds are copies of 2955 with the
//// tradeskill, tier and flags it names (`recipe_rows_support`).

import genesis_prime/character/tradeskill/discovery
import genesis_prime/character/tradeskill/schematic_book.{
  AlreadyKnown, Learned, NoRow,
}
import genesis_prime/character/tradeskill/tradeskill_book
import genesis_prime/data/message/schematic_learned.{SchematicLearned}
import genesis_prime/data/table/id.{TradeskillId, TradeskillSchematic2Id}
import genesis_prime/data/table/tradeskill
import genesis_prime/data/table/tradeskill_schematic2
import genesis_prime/data/table/tradeskill_tier
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set
import support/character_tables
import support/client_tables
import support/recipe_rows_support.{Recipe}
import support/tradeskill_learn_support as learning
import tools/owned_test
import unitest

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
          centre_x: 0,
          centre_y: 0,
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
          places: discovery.Places(character_id: 1, stored: dict.new()),
        )
        == expected
        as why
    },
  )
}

/// The four rows the tests of the recipes the client learns add, in this order: tradeskill 1 tier
/// 1 and tier 2, tradeskill 16 tier 3 and tier 4, each with flags 1.
fn four_flagged() -> List(recipe_rows_support.Recipe) {
  [
    Recipe(tradeskill: 1, tier: 1, flags: 1),
    Recipe(tradeskill: 1, tier: 2, flags: 1),
    Recipe(tradeskill: 16, tier: 3, flags: 1),
    Recipe(tradeskill: 16, tier: 4, flags: 1),
  ]
}

pub fn schematic_book_holds_the_recipes_the_client_learns_for_itself_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables, added <- recipe_rows_support.with_recipes(
    recipes: four_flagged(),
    changes: [],
  )
  let assert [one_tier_1, one_tier_2, sixteen_tier_3, sixteen_tier_4] = added
  // Tradeskill 1 is measured at tier 1 and tradeskill 16 at tier 2; tradeskill 17 has no entry.
  let held =
    schematic_book.learned_by_the_client(
      tables:,
      measured: dict.from_list([#(1, 1), #(16, 2)]),
    )
  list.each(
    [
      #(
        270,
        True,
        "tradeskill 16 tier 1 with flags 9 (bit 0) is held at tier 2",
      ),
      #(
        2966,
        True,
        "tradeskill 16 tier 2 with flags 1 is held at tier 2, its own tier",
      ),
      #(
        one_tier_1,
        True,
        "tradeskill 1 tier 1 with flags 1 is held at tier 1: each tradeskill is read at its own tier",
      ),
      #(
        one_tier_2,
        False,
        "tradeskill 1 tier 2 is above the tier 1 measured for tradeskill 1, though tradeskill 16 is at 2",
      ),
      #(
        sixteen_tier_3,
        False,
        "tradeskill 16 tier 3 is above the tier 2 measured",
      ),
      #(
        sixteen_tier_4,
        False,
        "tradeskill 16 tier 4 is above the tier 2 measured",
      ),
      #(
        2955,
        False,
        "tier 1 with flags 0 has no bit 0: the client does not learn it",
      ),
      #(
        277,
        False,
        "tier 2 with flags 0 has no bit 0: the client does not learn it",
      ),
      #(374, False, "tradeskill 17 has no entry: the client walks no row of it"),
    ],
    fn(row) {
      let #(id, is_held, why) = row
      assert set.contains(held, id) == is_held as why
    },
  )
  // Whatever the table holds, a held row has bit 0, an entry for its tradeskill and a tier at most
  // that entry's.
  list.each(set.to_list(held), fn(id) {
    let assert Ok(row) =
      tradeskill_schematic2.get(tables:, id: TradeskillSchematic2Id(id))
      as "a held id has a row"
    assert int.bitwise_and(row.flags, 1) == 1 as "a held row has flags bit 0"
    assert row.tier
      <= {
        dict.get(dict.from_list([#(1, 1), #(16, 2)]), row.trade_skill_id)
        |> result.unwrap(-1)
      }
      as "a held row's tier is at most its tradeskill's measured tier"
  })
}

pub fn a_dropped_entry_keeps_the_recipes_its_experience_measures_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables, added <- recipe_rows_support.with_recipes(
    recipes: four_flagged(),
    changes: [],
  )
  let assert [_, _, sixteen_tier_3, sixteen_tier_4] = added
  // 2160 experience is the third row of tradeskill 16's tiers, so tier 3 whether or not the entry
  // is active: the client's walk ignores the active word (`0x1405e4cd0.auto_learn`).
  let held =
    tradeskill_book.auto_recipes(
      book: [learning.held_inactive(16, 2160)],
      tables:,
    )
  assert set.contains(held, 270) as "a dropped entry keeps its tier 1 recipe"
  assert set.contains(held, 2966) as "a dropped entry keeps its tier 2 recipe"
  assert set.contains(held, sixteen_tier_3)
    as "a dropped entry keeps the recipe of the tier its experience measures"
  assert !set.contains(held, sixteen_tier_4)
    as "a dropped entry holds no recipe above the tier its experience measures"
  assert !set.contains(held, 2955) as "a recipe with flags 0 is not held"
}

pub fn every_auto_learn_recipe_row_names_a_tradeskill_row_and_a_tier_row_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let highest =
    list.fold(tradeskill_tier.all(tables), dict.new(), fn(highest, row) {
      dict.upsert(highest, row.trade_skill_id, fn(held) {
        case held {
          Some(tier) -> int.max(tier, row.tier)
          None -> row.tier
        }
      })
    })
  let flagged =
    list.filter(tradeskill_schematic2.all(tables), fn(row) {
      int.bitwise_and(row.flags, 1) == 1
    })
  assert flagged != []
    as "the client's table holds recipes it learns for itself"
  list.each(flagged, fn(row) {
    let id = int.to_string(row.id)
    assert result.is_ok(tradeskill.get(
      tables:,
      id: TradeskillId(row.trade_skill_id),
    ))
      as { "recipe " <> id <> " names a tradeskill the Tradeskill table holds" }
    let assert Ok(top) = dict.get(highest, row.trade_skill_id)
      as { "recipe " <> id <> " names a tradeskill with a TradeskillTier row" }
    assert row.tier <= top
      as { "recipe " <> id <> " is of a tier its tradeskill's tier rows reach" }
  })
  // A character at the top tier of every tradeskill holds every one of them.
  let held = schematic_book.learned_by_the_client(tables:, measured: highest)
  assert held == set.from_list(list.map(flagged, fn(row) { row.id }))
    as "at each tradeskill's highest tier the client learns every row with flags bit 0"
}
