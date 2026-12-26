//// The arithmetic of a circuit craft, the craft that makes a weapon or armor with a power
//// core, and what a crafted item keeps of it.

import genesis_prime/data/table/id.{type Item2Id}
import genesis_prime/data/table/loader/store as table_store

/// What a crafted item keeps beside its other words. `property_ids` and `charges` hold one
/// value for each of the five ItemStat entries: the UnitProperty2 id the player chose, 0 on an
/// entry that is no crafting socket, and the clicks of the socket's charge. `charge_step` is
/// what one click of charge was worth when the item was made, `split` the Assault and Support
/// byte, and `crafter_character_id` the maker.
pub type Crafted {
  Crafted(
    core_item2_id: Item2Id,
    property_ids: List(Int),
    charges: List(Int),
    charge_step: Int,
    split: Int,
    crafter_character_id: Int,
  )
}

pub fn multiplier(
  tables _tables: table_store.Tables,
  charge _charge: Int,
  charge_step _charge_step: Int,
  limit _limit: Int,
) -> Float {
  0.0
}

pub fn multipliers(
  tables _tables: table_store.Tables,
  crafted _crafted: Crafted,
) -> List(Float) {
  []
}

pub fn property_word(
  property_ids _property_ids: List(Int),
  split _split: Int,
) -> Int {
  0
}
