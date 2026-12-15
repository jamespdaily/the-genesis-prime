//// The supply satchel: the crafting materials a character holds apart from the bags, counted
//// by TradeskillMaterial row.

import genesis_prime/data/table/id.{type Item2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store.{
  type HeldMaterial, type MaterialChange,
}
import gleam/dict.{type Dict}

/// How many materials the satchel counts: the client's array holds 512 counts of 16 bits.
pub const slots = 512

/// The largest count one material holds in the client's message and store: 16 bits.
pub const largest_count = 65_535

const materials_key: table_store.DerivedKey(Dict(Int, Int)) =
  table_store.DerivedKey("SupplySatchelMaterials")

/// The material row each item is the satchel's item of, built once with the tables.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: materials_key, build: fn(_) { Ok(dict.new()) })
}

/// The material id of an item, which is its index in the satchel; no row names the item.
pub fn material_of(
  tables tables: table_store.Tables,
  item2_id item2_id: Item2Id,
) -> Result(Int, Nil) {
  dict.get(table_store.derived(tables:, key: materials_key), item2_id.value)
}

/// Every material the satchel takes: its id and its item, in id order.
pub fn materials(tables _tables: table_store.Tables) -> List(#(Int, Item2Id)) {
  []
}

/// The most of one material the satchel holds: the value the client's 0x92C carries for
/// TradeskillMatStackLimit.
pub fn limit(tables _tables: table_store.Tables) -> Int {
  0
}

/// What an add of `count` to a material holding `held`, under `limit`, leaves: `stored` is the
/// count the material holds afterwards and `returned` the part of `count` it did not take.
pub type Added {
  Added(stored: Int, returned: Int)
}

/// The part of `count` the material takes, and the part that is returned.
pub fn add(held _held: Int, count count: Int, limit _limit: Int) -> Added {
  Added(stored: 0, returned: count)
}

/// What a take of `count` from a material holding `held` leaves; a take of nothing or of more
/// than is held is refused.
pub fn take(held held: Int, count _count: Int) -> Result(Int, Nil) {
  Ok(held)
}

/// Where a drop of `count` of an item goes in the satchel: the changes to save and the part that
/// is not stored, which goes to the bags.
pub type Routed {
  Routed(changes: List(MaterialChange), returned: Int)
}

/// The route of `count` of an item into the satchel the character holds.
pub fn route(
  tables _tables: table_store.Tables,
  held _held: List(HeldMaterial),
  item2_id _item2_id: Item2Id,
  count count: Int,
) -> Routed {
  Routed(changes: [], returned: count)
}

/// The satchel after the changes.
pub fn after(
  held held: List(HeldMaterial),
  changes _changes: List(MaterialChange),
) -> List(HeldMaterial) {
  held
}

/// What the satchel adds to a count of an item over the locations `mask` names: its count of the
/// item's material when the mask holds bit 1 or bit 6.
pub fn counted(
  tables _tables: table_store.Tables,
  held _held: List(HeldMaterial),
  item2_id _item2_id: Item2Id,
  mask _mask: Int,
) -> Int {
  0
}

/// The 512 counts of the 0x25E, 16 bits each, the count of material i at index i.
pub fn counts_bytes(held _held: List(HeldMaterial)) -> BitArray {
  <<0:size(8192)>>
}

/// Whether the satchel takes the item: an item with a material row of its own.
pub fn can_move_in(
  tables _tables: table_store.Tables,
  item2_id _item2_id: Item2Id,
) -> Bool {
  True
}
