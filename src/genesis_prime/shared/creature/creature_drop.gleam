//// The drop lists of creatures. Stub.

import genesis_prime/data/content/refusal.{type Refusal}
import genesis_prime/data/gap
import genesis_prime/data/table/loader/store as table_store
import gleam/dict.{type Dict}
import gleam/option.{type Option}

/// The table's name in a refusal.
pub const table = "creature_drop_list"

/// One result row of the load's query.
pub type Row {
  Row(
    creature_id: Int,
    list_id: Int,
    kills: Int,
    item2_id: Option(Int),
    drops: Option(Int),
  )
}

/// One item of a list and its weight.
pub type Drop {
  Drop(item2_id: Int, weight: Int)
}

/// What a creature drops.
pub type DropList {
  DropList(
    creature_id: Int,
    observed_kills: Int,
    drops: List(Drop),
    total_weight: Int,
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

/// The creatures that have a list, in order.
pub fn creatures(lists lists: DropLists) -> List(Int) {
  dict.keys(lists.by_creature)
}

/// The lists of the rows over the client's tables, or every refusal.
pub fn select(
  rows _rows: List(Row),
  tables _tables: table_store.Tables,
) -> Result(DropLists, List(Refusal)) {
  Ok(none())
}

/// What the lists leave undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  []
}
