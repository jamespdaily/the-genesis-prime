//// The rule of the client's salvage request for an item (0x015E), for the items it opens as a
//// loot bag: which request the server answers and which item it gives.

import genesis_prime/data/message/item_place.{type ItemPlace}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/salvage
import genesis_prime/data/table/salvage_exception
import genesis_prime/platform/store/store.{type HeldItem}
import genesis_prime/shared/creature/creature_drop.{type Drop}
import genesis_prime/shared/item/loot_bag_content.{type BagContents}
import gleam/dict.{type Dict}
import gleam/list
import gleam/set.{type Set}

/// What the rule makes of a request.
pub type Decision {
  /// The request is one the client's own sender never sends.
  NotSent
  /// The request changes nothing.
  NoEffect(why: String)
  /// The request is refused with the item error `code`, the item kept.
  Refused(item: HeldItem, code: Int)
  /// The item is a bag with a record: it gives one of `drops`.
  Opens(bag: HeldItem, drops: List(Drop))
}

/// What the Salvage and SalvageException tables say of an item.
pub type Index {
  Index(exceptions: Dict(Int, Int), salvage_types: Set(Int))
}

const index_key: table_store.DerivedKey(Index) =
  table_store.DerivedKey("LootBagIndex")

/// The SalvageException flags of each Item2 and the Item2 types that have a Salvage row, built
/// once at the tables' load.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: index_key, build: fn(tables) {
    Ok(Index(
      exceptions: salvage_exception.all(tables)
        |> list.map(fn(row) { #(row.item2_id, row.flags) })
        |> dict.from_list,
      salvage_types: salvage.all(tables)
        |> list.map(fn(row) { row.item2_type_id })
        |> set.from_list,
    ))
  })
}

/// What the request for the item at `place` with `item_guid` is.
pub fn decide(
  tables _tables: table_store.Tables,
  items _items: List(HeldItem),
  contents _contents: BagContents,
  level _level: Int,
  place _place: ItemPlace,
  item_guid _item_guid: Int,
) -> Decision {
  NoEffect(why: "not built")
}
