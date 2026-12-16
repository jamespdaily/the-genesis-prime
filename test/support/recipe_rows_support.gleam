//// TradeskillSchematic2 rows a test adds to the fixture's tables, to give a rule the tradeskill, tier
//// and flags it reads. The rule reads only those three columns (`schematic_book`), so each row is a
//// copy of the committed row 2955 (tradeskill 16, tier 1, flags 0) with the three changed.

import genesis_prime/data/table/loader/store as table_store
import gleam/int
import gleam/list
import support/fixture_tables
import support/planted_table.{Integer}

/// A recipe row to add: its tradeskill, its tier and its flags.
pub type Recipe {
  Recipe(tradeskill: Int, tier: Int, flags: Int)
}

/// Runs the body on the fixture's tables with one row added for each recipe, and the ids the rows
/// took, in the order of the recipes. The ids follow the table's highest committed id.
pub fn with_recipes(
  recipes recipes: List(Recipe),
  changes changes: List(#(String, Int, List(#(String, planted_table.Cell)))),
  body body: fn(table_store.Tables, List(Int)) -> a,
) -> a {
  let assert Ok(first) = fixture_tables.next_id(table: "TradeskillSchematic2")
    as "the fixture holds the TradeskillSchematic2 table"
  let ids = list.index_map(recipes, fn(_, index) { first + index })
  let changed = case
    fixture_tables.change_all(rows: fixture_tables.rows(), edits: changes)
  {
    Ok(rows) -> rows
    Error(refusal) -> panic as fixture_tables.describe(refusal)
  }
  let rows =
    list.fold(list.zip(ids, recipes), changed, fn(rows, pair) {
      let #(id, recipe) = pair
      case
        fixture_tables.add(
          rows:,
          table: "TradeskillSchematic2",
          copy_of: 2955,
          id:,
          with: [
            #("tradeSkillId", Integer(recipe.tradeskill)),
            #("tier", Integer(recipe.tier)),
            #("flags", Integer(recipe.flags)),
          ],
        )
      {
        Ok(rows) -> rows
        Error(refusal) ->
          panic as {
            "row "
            <> int.to_string(id)
            <> " is not added: "
            <> fixture_tables.describe(refusal)
          }
      }
    })
  fixture_tables.on_rows(rows:, reaching: [], body: fn(tables) {
    body(tables, ids)
  })
}
