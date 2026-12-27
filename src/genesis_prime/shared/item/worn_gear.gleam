//// What a player's worn items give, as a value both the character and the unit hold: the
//// character works it out from the held items (genesis_prime/shared/item/gear `of_items`) and
//// the unit holds the copy it reads. Types only: the rules that make and read it are
//// genesis_prime/shared/item/gear's.

import genesis_prime/data/message/item_visual.{type ItemVisual}
import genesis_prime/data/table/id.{type Item2Id, type UnitProperty2Id}
import genesis_prime/shared/item/item_property.{
  type ItemProperties, type ItemPropertyError,
}
import genesis_prime/shared/item/worn_visual.{type WornVisualError}
import gleam/option.{type Option}

/// What the worn items give: their summed properties, the item visuals of those that
/// are drawn, in slot order, the item held in the primary weapon slot, if any, each
/// worn item whose properties the reader refuses, with the reason, each worn item
/// whose visual the tables cannot give, with the reason, the equip spells of the worn
/// items (`equip_spell`) in worn order, each with its item, once, then what their runes
/// give (`rune_effects`): the equip spells of the spell runes, each with its rune, every
/// reached set bonus's spell, once, and every reached set bonus's property change.
pub type Gear {
  Gear(
    properties: ItemProperties,
    visuals: List(ItemVisual),
    weapon: Option(Item2Id),
    unread: List(#(Item2Id, ItemPropertyError)),
    undrawn: List(#(Item2Id, WornVisualError)),
    equip_spells: List(EquipSpell),
    rune_spells: List(EquipSpell),
    set_spells: List(SetSpell),
    set_changes: List(PropertyChange),
  )
}

/// A reached set bonus's spell and the level its set's runes give it.
pub type SetSpell {
  SetSpell(spell4_id: Int, level: Int)
}

/// A reached set bonus's change of a property: `offset` is added to what the gear
/// otherwise gives, then the sum is multiplied by `factor`, 1.0 for an offset row.
pub type PropertyChange {
  PropertyChange(property: UnitProperty2Id, offset: Float, factor: Float)
}

/// The equip spell of a worn item or of a rune in it, and the item or rune it is from, whose
/// level the standing cast of the spell tells (`unit/spell/casting.standing_changed`).
pub type EquipSpell {
  EquipSpell(spell4_id: Int, item2_id: Item2Id)
}
