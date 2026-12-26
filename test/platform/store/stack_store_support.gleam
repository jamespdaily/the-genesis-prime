//// What the store tests share of a crafted item.

import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/shared/tradeskill/circuit.{Crafted}

/// The values of an item `maker` crafted, every one of them unlike its default. The store
/// reads no item table, so the core is any item's number.
pub fn crafted(maker maker: Int) -> circuit.Crafted {
  Crafted(
    core_item2_id: Item2Id(84_107),
    property_ids: [32, 5, 0, 0, 0],
    charges: [1, -4, 0, 0, 0],
    charge_step: 32,
    split: 255,
    crafter_character_id: maker,
  )
}
