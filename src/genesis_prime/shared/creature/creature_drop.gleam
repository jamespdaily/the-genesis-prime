//// The drop lists of creatures: what a creature's death can drop, as items with a weight
//// each, read from the content tables `creature_drop_list` and `creature_drop` at start
//// (genesis_prime/root/content/creature_drop). The client's tables hold no loot table, so
//// the lists are a retail record (Jabbithole's drop counts of each creature's page, chosen
//// by `tools/import_retail_drops`); each row's `source` says where a value came from.
////
//// ```
//// content.load: the query's rows ─▶ select(rows, tables) ─▶ DropLists | refusals (the load stops)
//// ```
////
//// - **A weight is a count of the page's recorded kills that dropped the item,** not a
////   chance per kill: the record gives no chance per kill, so a list is used only as weights
////   between its items. The total is the sum of the weights; `observed_kills` stays as the
////   record's figure.
//// - **What happens at each failure point:**
////
//// | Point | What happens |
//// |---|---|
//// | a list names a Creature2 the client's table lacks | the load stops, naming `creature_drop_list` and the list |
//// | a row names an Item2 the client's table lacks | the load stops, naming `creature_drop` and the list and item |
//// | a list has no row | the load stops, naming `creature_drop_list` and the list |

import genesis_prime/data/content/refusal.{type Refusal, Refusal, RowId, RowName}
import genesis_prime/data/gap
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id, Item2Id}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, Some}
import gleam/result

/// The table's name in a refusal.
pub const table = "creature_drop_list"

/// One result row of the load's query.
pub type Row {
  Row(
    creature_id: Int,
    list_id: Int,
    kills: Int,
    rank_guess: Bool,
    item2_id: Option(Int),
    drops: Option(Int),
  )
}

/// One item of a list and its weight.
pub type Drop {
  Drop(item2_id: Int, weight: Int)
}

/// What a creature drops. `rank_guess` is true when the list is a guess: the page it was
/// read from is of another rank than the creature's.
pub type DropList {
  DropList(
    creature_id: Int,
    observed_kills: Int,
    drops: List(Drop),
    total_weight: Int,
    rank_guess: Bool,
  )
}

/// The drop lists by creature.
pub opaque type DropLists {
  DropLists(by_creature: Dict(Int, DropList))
}

/// No creature has a list.
pub fn none() -> DropLists {
  DropLists(by_creature: dict.new())
}

/// The list of a creature.
pub fn get(
  lists lists: DropLists,
  creature_id creature_id: Int,
) -> Result(DropList, Nil) {
  dict.get(lists.by_creature, creature_id)
}

/// The bytes of entropy one pick takes.
pub const pick_bytes = 4

/// The item of the list that the first four bytes of `entropy` pick, each item by its share of
/// the list's total weight.
pub fn pick(list list: DropList, entropy _entropy: BitArray) -> Int {
  case list.drops {
    [first, ..] -> first.item2_id
    [] -> panic as "a list holds at least one drop"
  }
}

/// The creatures that have a list, in no set order.
pub fn creatures(lists lists: DropLists) -> List(Int) {
  dict.keys(lists.by_creature)
}

/// The lists of the rows over the client's tables, or every refusal: a list whose
/// Creature2 row the tables lack, a row whose Item2 row they lack and a list with no row.
/// The rows are in creature then item order, as the load's query gives them.
pub fn select(
  rows rows: List(Row),
  tables tables: table_store.Tables,
) -> Result(DropLists, List(Refusal)) {
  let #(lists, refusals) =
    list.chunk(rows, fn(row) { row.list_id })
    |> list.map(fn(chunk) { list_of(chunk:, tables:) })
    |> result.partition
  case list.flatten(list.reverse(refusals)) {
    [] -> Ok(DropLists(by_creature: dict.from_list(lists)))
    refusals -> Error(refusals)
  }
}

/// One list from the rows of one `list_id`.
fn list_of(
  chunk chunk: List(Row),
  tables tables: table_store.Tables,
) -> Result(#(Int, DropList), List(Refusal)) {
  case chunk {
    [] -> Error([])
    [first, ..] -> list_of_rows(first:, chunk:, tables:)
  }
}

fn list_of_rows(
  first first: Row,
  chunk chunk: List(Row),
  tables tables: table_store.Tables,
) -> Result(#(Int, DropList), List(Refusal)) {
  let creature_refusals = case
    creature2.get(tables:, id: Creature2Id(first.creature_id))
  {
    Ok(_) -> []
    Error(Nil) -> [
      Refusal(
        table:,
        row: RowId(first.list_id),
        rule: "Creature2 "
          <> int.to_string(first.creature_id)
          <> " has no row in the client's table",
      ),
    ]
  }
  let items = list.filter_map(chunk, fn(row) { item_of(row:) })
  let item_refusals =
    list.filter_map(items, fn(item) {
      case item2.get(tables:, id: Item2Id(item.1.item2_id)) {
        Ok(_) -> Error(Nil)
        Error(Nil) ->
          Ok(Refusal(
            table: "creature_drop",
            row: RowName(
              int.to_string(first.list_id)
              <> "/"
              <> int.to_string(item.1.item2_id),
            ),
            rule: "Item2 "
              <> int.to_string(item.1.item2_id)
              <> " has no row in the client's table",
          ))
      }
    })
  let empty_refusals = case items {
    [] -> [
      Refusal(table:, row: RowId(first.list_id), rule: "the list has no row"),
    ]
    [_, ..] -> []
  }
  case list.flatten([creature_refusals, item_refusals, empty_refusals]) {
    [] -> {
      let drops = list.map(items, fn(item) { item.1 })
      Ok(#(
        first.creature_id,
        DropList(
          creature_id: first.creature_id,
          observed_kills: first.kills,
          drops:,
          total_weight: list.fold(drops, 0, fn(sum, drop) { sum + drop.weight }),
          rank_guess: first.rank_guess,
        ),
      ))
    }
    refusals -> Error(refusals)
  }
}

/// The item a result row holds, none for the row of a list with no item.
fn item_of(row row: Row) -> Result(#(Int, Drop), Nil) {
  case row.item2_id, row.drops {
    Some(item2_id), Some(weight) -> Ok(#(row.list_id, Drop(item2_id:, weight:)))
    _, _ -> Error(Nil)
  }
}

/// What the drop lists leave undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Loot drops",
      missing: "a kill drops no cash: the retail record of drops holds none",
    ),
    gap.Entry(
      area: "Loot drops",
      missing: "the record gives no count of items for a kill and no rule for a boss, so items per kill and boss drops are a server choice and the lists are used only as weights between items",
    ),
    gap.Entry(
      area: "Loot drops",
      missing: "the record gives no stack count for an item, so stack counts are a server choice",
    ),
    gap.Entry(
      area: "Loot drops",
      missing: "a creature the record's pages give no list drops nothing: creatures with no list are counted apart by the import, class by class",
    ),
    gap.Entry(area: "Loot drops", missing: "quest items are not part of a list"),
    gap.Entry(
      area: "Loot drops",
      missing: "groups and tagging: no drop is shared with a group and no creature is tagged to its first attacker",
    ),
    gap.Entry(
      area: "Loot drops",
      missing: "loot rolls: no roll among players for an item",
    ),
    gap.Entry(
      area: "Loot drops",
      missing: "the loot window, the pickup and the vacuum: a drop is not shown to the client in a window and is not picked up by a player's own action",
    ),
    gap.Entry(
      area: "Loot drops",
      missing: "the join of a creature to a page (its name, its zone, its rank and the fallback for a rank that differs) is the server's choice: no client table links a creature to a page",
    ),
  ]
}
