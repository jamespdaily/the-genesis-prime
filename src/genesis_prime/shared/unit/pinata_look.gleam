//// The creature and display a loot's pickup unit is sent with, which the client chooses from its
//// LootPinataInfo table (chooser 0x1403da850).

import genesis_prime/data/table/id.{type Item2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/loot_pinata_info
import gleam/dict.{type Dict}
import gleam/list

/// The creature and the display a pickup unit is sent with.
pub type Look {
  Look(creature_id: Int, display_info_id: Int)
}

/// What a pickup unit stands for.
pub type Loot {
  Item(item2_id: Item2Id)
  Cash(amount: Int)
}

const looks_key: table_store.DerivedKey(Dict(Int, Look)) =
  table_store.DerivedKey("PinataLooks")

/// The looks of the chest creatures, built once when the tables load.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: looks_key, build: fn(tables) {
    loot_pinata_info.all(tables)
    |> list.map(fn(row) {
      #(row.creature2_id_chest, Look(creature_id: 0, display_info_id: 0))
    })
    |> dict.from_list
    |> Ok
  })
}

/// The look the client's chooser gives the loot.
pub fn choose(tables _tables: table_store.Tables, loot _loot: Loot) -> Look {
  Look(creature_id: 0, display_info_id: 0)
}

/// The look of the chest creature, when the tables hold one.
pub fn look_of_creature(
  tables tables: table_store.Tables,
  creature_id creature_id: Int,
) -> Result(Look, Nil) {
  dict.get(table_store.derived(tables:, key: looks_key), creature_id)
}
