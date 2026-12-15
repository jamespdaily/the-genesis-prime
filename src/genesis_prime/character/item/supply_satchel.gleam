//// The supply satchel: the crafting materials a character holds apart from the bags, counted
//// by TradeskillMaterial row.

import genesis_prime/data/table/id.{type Item2Id, Item2Id}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/tradeskill_material
import genesis_prime/platform/store/store.{
  type HeldMaterial, type MaterialChange, HeldMaterial, MaterialChange,
}
import genesis_prime/shared/item/reward_property
import gleam/bit_array
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/result

/// How many materials the satchel counts: the client's array holds 512 counts of 16 bits.
pub const slots = 512

/// The largest count one material holds in the client's message and store: 16 bits.
pub const largest_count = 65_535

const materials_key: table_store.DerivedKey(Dict(Int, Int)) =
  table_store.DerivedKey("SupplySatchelMaterials")

/// The material row each item is the satchel's item of, built once with the tables.
///
/// The client's loader `0x1404422f0` walks the TradeskillMaterial rows: for a row whose ID is
/// below 0x200 it looks the item up by the word at offset 4 (`item2IdStatRevolution`) in the Item2
/// map and, when it finds one, writes the row's ID to the item's word `+0x1c8`. The column at
/// offset 8 (`item2Id`) is never read. A word that is no Item2 id links nothing, and a later row
/// that names the same item replaces the earlier one, as the later write does.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: materials_key, build: fn(tables) {
    Ok(
      list.fold(tradeskill_material.all(tables), dict.new(), fn(found, row) {
        let material_id = { tradeskill_material.id(row) }.value
        let linked = tradeskill_material.item2_id_stat_revolution(row)
        case
          material_id < slots && result.is_ok(item2.get(tables:, id: linked))
        {
          True -> dict.insert(found, linked.value, material_id)
          False -> found
        }
      }),
    )
  })
}

/// The material id of an item, which is its index in the satchel; no row names the item.
pub fn material_of(
  tables tables: table_store.Tables,
  item2_id item2_id: Item2Id,
) -> Result(Int, Nil) {
  dict.get(table_store.derived(tables:, key: materials_key), item2_id.value)
}

/// The item of a material id, which is the item the satchel gives back for it; no item names the
/// id when the result is an error. (A scan with no sort: a move out asks for one id.)
pub fn item_of(
  tables tables: table_store.Tables,
  material_id material_id: Int,
) -> Result(Item2Id, Nil) {
  table_store.derived(tables:, key: materials_key)
  |> dict.to_list
  |> list.find(fn(entry) { entry.1 == material_id })
  |> result.map(fn(entry) { Item2Id(entry.0) })
}

/// Every material the satchel takes: its id and its item, in id order.
pub fn materials(tables tables: table_store.Tables) -> List(#(Int, Item2Id)) {
  table_store.derived(tables:, key: materials_key)
  |> dict.to_list
  |> list.map(fn(entry) { #(entry.1, Item2Id(entry.0)) })
  |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
}

/// The most of one material the satchel holds: the value the client's 0x92C carries for
/// TradeskillMatStackLimit (`0x14065d2f0` reads it from the player's map).
pub fn limit(tables tables: table_store.Tables) -> Int {
  reward_property.tradeskill_material_stack_limit(
    tables:,
    system: reward_property.hybrid_system,
    tier: reward_property.signature_tier,
  )
}

/// What an add of `count` to a material holding `held`, under `limit`, leaves: `stored` is the
/// count the material holds afterwards and `returned` the part of `count` it did not take.
pub type Added {
  Added(stored: Int, returned: Int)
}

/// The part of `count` the material takes, and the part that is returned. The material never
/// holds more than `limit` or more than 16 bits; a count already above either takes nothing and
/// is left as it is.
pub fn add(held held: Int, count count: Int, limit limit: Int) -> Added {
  let room = int.max(0, int.min(limit, largest_count) - held)
  let taken = int.min(count, room)
  Added(stored: held + taken, returned: count - taken)
}

/// What a take of `count` from a material holding `held` leaves; a take of nothing or of more
/// than is held is refused (`0x14041a050`, `0x140419fb0`: the client sends a move out only of a
/// count it holds).
pub fn take(held held: Int, count count: Int) -> Result(Int, Nil) {
  use <- bool.guard(when: count < 1 || count > held, return: Error(Nil))
  Ok(held - count)
}

/// Where a drop of `count` of an item goes in the satchel: the changes to save and the part that
/// is not stored, which goes to the bags.
pub type Routed {
  Routed(changes: List(MaterialChange), returned: Int)
}

/// The count of a material the character holds, 0 for no row.
pub fn held_of(
  held held: List(HeldMaterial),
  material_id material_id: Int,
) -> Int {
  case list.find(held, fn(material) { material.material_id == material_id }) {
    Ok(material) -> material.count
    Error(Nil) -> 0
  }
}

/// The route of `count` of an item into the satchel the character holds: the satchel takes first,
/// up to its limit, and what it does not take is `returned`. An item with no material, or a
/// material with no room, changes nothing.
pub fn route(
  tables tables: table_store.Tables,
  held held: List(HeldMaterial),
  item2_id item2_id: Item2Id,
  count count: Int,
) -> Routed {
  case material_of(tables:, item2_id:) {
    Error(Nil) -> Routed(changes: [], returned: count)
    Ok(material_id) -> {
      let before = held_of(held:, material_id:)
      let added = add(held: before, count:, limit: limit(tables:))
      let changes = case added.stored == before {
        True -> []
        False -> [
          MaterialChange(material_id:, held: before, after: added.stored),
        ]
      }
      Routed(changes:, returned: added.returned)
    }
  }
}

/// The satchel after the changes, in material order.
pub fn after(
  held held: List(HeldMaterial),
  changes changes: List(MaterialChange),
) -> List(HeldMaterial) {
  list.fold(changes, held, fn(rows, change) {
    let others =
      list.filter(rows, fn(material) {
        material.material_id != change.material_id
      })
    [
      HeldMaterial(material_id: change.material_id, count: change.after),
      ..others
    ]
  })
  |> list.sort(fn(a, b) { int.compare(a.material_id, b.material_id) })
}

/// What the satchel adds to a count of an item over the locations `mask` names: its count of the
/// item's material when the mask holds bit 1 or bit 6 (`0x1403ac840`: `mask & 0x42`).
pub fn counted(
  tables tables: table_store.Tables,
  held held: List(HeldMaterial),
  item2_id item2_id: Item2Id,
  mask mask: Int,
) -> Int {
  use <- bool.guard(when: int.bitwise_and(mask, 0x42) == 0, return: 0)
  case material_of(tables:, item2_id:) {
    Ok(material_id) -> held_of(held:, material_id:)
    Error(Nil) -> 0
  }
}

/// The 512 counts of the 0x25E, 16 bits each, the count of material i at index i
/// (`opcode.0x25e`, reader `0x14008cee0`); an id at or above 512 has no place and is left out.
pub fn counts_bytes(held held: List(HeldMaterial)) -> BitArray {
  let counts =
    list.fold(held, dict.new(), fn(found, material) {
      dict.insert(found, material.material_id, material.count)
    })
  int.range(from: 0, to: slots, with: [], run: fn(counted, index) {
    let count = result.unwrap(dict.get(counts, index), 0)
    [<<int.clamp(count, 0, largest_count):16-little>>, ..counted]
  })
  |> list.reverse
  |> bit_array.concat
}

/// Whether the satchel takes the item: an item with a material row of its own (`0x140419e70`
/// checks that the item's word `+0x1c8` is not 0).
pub fn can_move_in(
  tables tables: table_store.Tables,
  item2_id item2_id: Item2Id,
) -> Bool {
  result.is_ok(material_of(tables:, item2_id:))
}
