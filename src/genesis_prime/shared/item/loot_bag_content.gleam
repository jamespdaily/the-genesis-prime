//// What a loot bag gives when it is opened: the items of the bag's retail record, each with a
//// weight, read from the content table `loot_bag_content` at start
//// (genesis_prime/root/content/loot_bag_content). The client's tables hold no contents of a
//// bag, so they are a retail record (Jabbithole's "Contains" blocks, chosen by
//// `tools/import_loot_bags`); each row's `source` says where a value came from.
////
//// ```
//// content.load: the query's rows ─▶ select(rows, tables) ─▶ BagContents | refusals (the load stops)
//// ```
////
//// - **A weight is a count of the page's recorded openings that gave the item.** The record's
////   chances add to 99 to 101 percent where the list is whole, and less where it is cut at 250
////   rows, so a bag's weights are used as they are and the roll is over their sum (a marked guess).
//// - **A row naming an Item2 the client's table lacks** stops the load, naming
////   `loot_bag_content`, the bag and the item.

import genesis_prime/data/content/refusal.{type Refusal, Refusal, RowName}
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/creature/creature_drop.{type Drop}
import gleam/dict.{type Dict}
import gleam/int
import gleam/list

/// The table's name in a refusal.
pub const table = "loot_bag_content"

/// One result row of the load's query: the bag's Item2, an item it gave and how many recorded
/// openings gave it.
pub type Row {
  Row(bag_item2_id: Int, item2_id: Int, drops: Int)
}

/// The contents of the bags that have a record.
pub opaque type BagContents {
  BagContents(by_bag: Dict(Int, List(Drop)))
}

/// No bag has a record.
pub fn none() -> BagContents {
  BagContents(by_bag: dict.new())
}

/// The items the bag `bag_item2_id` gives, with their weights, in item id order (the load query's order).
pub fn get(
  contents contents: BagContents,
  bag_item2_id bag_item2_id: Int,
) -> Result(List(Drop), Nil) {
  dict.get(contents.by_bag, bag_item2_id)
}

/// The Item2 ids of the bags that have a record, in no set order.
pub fn bags(contents contents: BagContents) -> List(Int) {
  dict.keys(contents.by_bag)
}

/// The contents of the rows over the client's tables, or every refusal: a row whose bag or whose
/// item the tables lack has no Item2 row. The rows are in bag then item order, as the load's
/// query gives them.
pub fn select(
  rows rows: List(Row),
  tables tables: table_store.Tables,
) -> Result(BagContents, List(Refusal)) {
  let refusals =
    list.flat_map(rows, fn(row) {
      list.filter_map([row.bag_item2_id, row.item2_id], fn(item2_id) {
        case item2.get(tables:, id: Item2Id(item2_id)) {
          Ok(_) -> Error(Nil)
          Error(Nil) ->
            Ok(Refusal(
              table:,
              row: RowName(
                int.to_string(row.bag_item2_id)
                <> "/"
                <> int.to_string(row.item2_id),
              ),
              rule: "Item2 "
                <> int.to_string(item2_id)
                <> " has no row in the client's table",
            ))
        }
      })
    })
  case refusals {
    [] -> {
      let by_bag =
        list.group(rows, fn(row) { row.bag_item2_id })
        |> dict.map_values(fn(_, rows) {
          list.map(list.reverse(rows), fn(row) {
            creature_drop.Drop(item2_id: row.item2_id, weight: row.drops)
          })
        })
      Ok(BagContents(by_bag:))
    }
    refusals -> Error(refusals)
  }
}
