//// What a player's worn items give, as a value both the character and the unit hold
//// (the Design of #1483, 4.3): the character works it out from the held items
//// (genesis_prime/shared/item/gear `of_items`) and the unit holds the copy it reads. Types only:
//// the rules that make and read it are genesis_prime/shared/item/gear's.

import genesis_prime/data/message/item_visual.{type ItemVisual}
import genesis_prime/data/table/id.{type Item2Id}
import genesis_prime/shared/item/item_property.{
  type ItemProperties, type ItemPropertyError,
}
import genesis_prime/shared/item/worn_visual.{type WornVisualError}
import gleam/option.{type Option}

/// What the worn items give: their summed properties, the item visuals of those that
/// are drawn, in slot order, the item held in the primary weapon slot, if any, each
/// worn item whose properties the reader refuses, with the reason, each worn item
/// whose visual the tables cannot give, with the reason, and the equip spells of the worn
/// items (`equip_spell`) in worn order, each with its item, once.
pub type Gear {
  Gear(
    properties: ItemProperties,
    visuals: List(ItemVisual),
    weapon: Option(Item2Id),
    unread: List(#(Item2Id, ItemPropertyError)),
    undrawn: List(#(Item2Id, WornVisualError)),
    equip_spells: List(EquipSpell),
  )
}

/// A worn item's equip spell and the item that gives it, whose level the standing cast of the
/// spell tells (`connection/casting.standing_changed`).
pub type EquipSpell {
  EquipSpell(spell4_id: Int, item2_id: Item2Id)
}
