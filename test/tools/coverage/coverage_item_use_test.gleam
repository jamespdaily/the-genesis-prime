//// The item-use line of the coverage measure (`tools/coverage/item_use`), on the
//// client's real tables. Skipped where `GENESIS_NO_CLIENT=1`. Expected values come from
//// these places.
//// - Item2 rows with an ItemSpecial whose spell4IdOnActivate is not 0: 4,725 of the client's
////   72,106 (`table_rows -- ItemSpecial`, counted over Item2.itemSpecialId00).
//// - The items whose spell holds only Spell4Effects rows of type 38 (GiveSchematic, dataBits00 a
////   TradeskillSchematic2 id): 994 Item2 rows, 285 whose every schematic has a TradeskillSchematic2
////   row (the client's reader of 0x085F then adds the recipe) and 709 with a schematic that
////   has none (it ignores the message); counted over `table_rows -- Spell4Effects` joined with
////   `-- TradeskillSchematic2`, `-- ItemSpecial` and `-- Item2`.
//// - The items whose spell holds an Activate (7) or QuestAdvanceObjective (42) row, read from
////   Spell4Effects.effectType alone, are a floor for the played count: the server plays each
////   such item (by the shortcut plan or the activate cast). The test checks the floor, not
////   each item.

import genesis_prime/data/table/id
import genesis_prime/data/table/item2
import genesis_prime/data/table/item_special
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_effects
import genesis_prime/data/table/tradeskill_schematic2
import genesis_prime/unit/spell/shortcut_spell
import gleam/dict
import gleam/int
import gleam/list
import gleam/order
import gleam/result
import gleam/set
import gleam/string
import support/client_tables
import tools/coverage/item_use
import tools/owned_test
import unitest

pub fn every_item_row_with_a_spell_is_counted_once_and_no_fewer_are_played_than_hold_an_activate_row_test() -> Nil {
  use <- owned_test.run(300_000)
  use <- unitest.tag("coverage")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let report = item_use.measure(tables:)
  assert report.items_with_a_spell == 4725
    as "the client's Item2 rows that cast a spell"
  assert list.all(report.refused, fn(entry) { entry.0 != "" && entry.1 > 0 })
    as "each refusal has a reason and a row"
  let activating =
    spell4_effects.all(tables)
    |> list.filter(fn(row) { list.contains([7, 42], row.effect_type) })
    |> list.map(fn(row) { row.spell_id })
    |> set.from_list
  let activate_items =
    list.count(item2.all(tables), fn(row) {
      case
        item_special.get(tables:, id: id.ItemSpecialId(row.item_special_id00))
      {
        Ok(special) ->
          special.spell4_id_on_activate != 0
          && set.contains(activating, special.spell4_id_on_activate)
          && spell4.get(tables:, id: id.Spell4Id(special.spell4_id_on_activate))
          != Error(Nil)
        Error(Nil) -> False
      }
    })
  assert activate_items > 0
    as "the client holds items whose spell has an Activate or QuestAdvance row"
  assert report.played >= activate_items
    as "the played count is at least the items whose spell holds an Activate or QuestAdvance row"
}

pub fn item_use_coverage_plays_the_type_38_items_and_names_the_rest_test() -> Nil {
  use <- owned_test.run(300_000)
  use <- unitest.tag("coverage")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let report = item_use.measure(tables:)
  // The spells whose every Spell4Effects row is of type 38, with the schematic ids they name.
  let by_spell =
    list.group(spell4_effects.all(tables), fn(row) { row.spell_id })
  let recipe_spells =
    dict.filter(by_spell, fn(_, rows) {
      list.all(rows, fn(row) { row.effect_type == 38 })
    })
  let resolves = fn(spell4_id) {
    let assert Ok(rows) = dict.get(recipe_spells, spell4_id)
    list.all(rows, fn(row) {
      result.is_ok(tradeskill_schematic2.get(
        tables:,
        id: id.TradeskillSchematic2Id(row.data_bits00),
      ))
    })
  }
  let recipe_items =
    list.filter_map(item2.all(tables), fn(row) {
      case
        item_special.get(tables:, id: id.ItemSpecialId(row.item_special_id00))
      {
        Ok(special) ->
          case dict.has_key(recipe_spells, special.spell4_id_on_activate) {
            True -> Ok(special.spell4_id_on_activate)
            False -> Error(Nil)
          }
        Error(Nil) -> Error(Nil)
      }
    })
  let resolving = list.count(recipe_items, resolves)
  let ignored = list.length(recipe_items) - resolving
  assert resolving == 285 && ignored == 709
    as "the client's items that teach a recipe: 285 name schematics that have a row, 709 do not"
  let refused_for_it =
    list.filter(report.refused, fn(entry) {
      string.contains(entry.0, "type 38")
    })
  assert list.fold(refused_for_it, 0, fn(sum, entry) { sum + entry.1 })
    == ignored
    as "the 709 items whose schematic has no row stay refused, each by a reason on the type 38 row"
  assert list.all(refused_for_it, fn(entry) {
    string.contains(entry.0, "TradeskillSchematic2")
  })
    as "the reason says why: the schematic has no TradeskillSchematic2 row, so the client ignores the message"
  let shortcuts = shortcut_spell.shortcuts(tables:)
  let resolving_spells = recipe_items |> list.filter(resolves) |> list.unique
  assert list.all(resolving_spells, fn(spell4_id) {
    let assert Ok(rows) = dict.get(recipe_spells, spell4_id)
    let schematics =
      rows
      |> list.sort(fn(a, b) {
        int.compare(a.order_index, b.order_index)
        |> order.break_tie(int.compare(a.id, b.id))
      })
      |> list.map(fn(row) { row.data_bits00 })
    case shortcut_spell.item_spell_of(shortcuts:, spell4_id:) {
      shortcut_spell.PlayedOnUser(teaches:, ..) -> teaches == schematics
      shortcut_spell.NotBuilt(..) | shortcut_spell.OnAUnit -> False
    }
  })
    as "each spell of the 285 items whose recipes all have a row is cast on the user and teaches the schematics its type 38 rows name, in orderIndex order"
}
