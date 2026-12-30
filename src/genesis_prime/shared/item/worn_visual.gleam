//// How a worn item is drawn on its wearer: the model slot and the display the
//// client sets for it. The client draws a unit's armor and weapon only from the
//// item visuals of its 0x262, never from the items it holds, so the server
//// sends one per worn item (`opcode.0x262.worn_visuals`). The character list
//// carries the same visuals and a slot mask over them, since the select screen
//// draws an armour or weapon slot only where its mask bit is set
//// (`opcode.0x117.costume_slots`).
////
//// ```
//// Item2 row ─▶ type ─▶ ItemSlot id ───────────────────────────────▶ slot
////    │                                                                │
////    ├─ flags 0x4000 ─▶ no visual                                     ├─▶ WornVisual
////    ├─ itemDisplayId ≠ 0 ───────────────────────────────────────▶ display
////    └─ itemSourceId, type, power level ─▶ ItemDisplaySourceEntry ─▶ display
//// ```
////
//// - **The slot** is the ItemSlot id of the item's Item2Type (the create screen's
////   own rule, `LuaSetItemsByCreationId` 0x14004adb0).
//// - **The display** is the item's own itemDisplayId when it is not 0; else the
////   itemDisplayId of the first ItemDisplaySourceEntry row of the item's
////   itemSourceId and item2TypeId whose itemMinLevel to itemMaxLevel holds its
////   power level (FindItemDisplaySourceEntry 0x140444130). An item with no
////   source has no display, which is the same as no visual: a shield's.
//// - **An item whose flags hold 0x4000** is never dressed (0x140444130).
//// - **The colours.** A visual with a dye takes the dye. One with none takes the colour set
////   sent with it, and the display's own colours for the set 0 (0x140458db0, 0x1401e4bad), so
////   an item's itemColorSetId is sent with it. A set with no ItemColorSet row is sent as 0, and
////   the load names the items (`unknown_color_sets`).
//// - **What the loadout refuses:** the client also leaves an item undressed
////   when its type, category and family flags lack 0x400 or its equipped slot
////   flags are 0 (`opcode.0x262.worn_visuals`). The loadout refuses such an item
////   at load: item_property gives it no equipped slot flags (a Novice item has
////   none of its own), so
////   `armor_of` and `weapon_of` fail with `NoEquippedSlot` or `NoWeapon` before
////   a visual is asked for. An item with flags 0x4000 is refused there as well
////   (item_property), so the 0x4000 rule here is the client's, kept for an item
////   outside a Novice set.

import genesis_prime/data/message/item_visual.{type ItemVisual, ItemVisual}
import genesis_prime/data/table/dye_color_ramp
import genesis_prime/data/table/id.{
  type Item2Id, type ItemDisplayId, type ItemSlotId, DyeColorRampId, Item2Id,
  Item2TypeId, ItemColorSetId, ItemDisplayId, ItemSlotId,
}
import genesis_prime/data/table/item2
import genesis_prime/data/table/item2_type
import genesis_prime/data/table/item_color_set
import genesis_prime/data/table/item_display
import genesis_prime/data/table/item_display_source_entry
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store.{type HeldCostume}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// The model slot an item is drawn in, the display it is drawn with, the ItemColorSet id of its
/// colours (0 for the display's own) and its packed dye (0 for none).
pub type WornVisual {
  WornVisual(slot: ItemSlotId, display: ItemDisplayId, color_set: Int, dye: Int)
}

/// Why an item's visual cannot be given.
pub type WornVisualError {
  /// A table the rule reads has no row with this id.
  NoRow(table: String, id: Int)
  /// No ItemDisplaySourceEntry row of the item's source and type holds its
  /// power level.
  NoDisplaySource(
    item2_id: Int,
    item_source_id: Int,
    item2_type_id: Int,
    power_level: Int,
  )
}

/// A sentence that says why, for the load's message.
pub fn describe(error error: WornVisualError) -> String {
  case error {
    NoRow(table:, id:) ->
      "the table " <> table <> " has no row " <> int.to_string(id)
    NoDisplaySource(item2_id:, item_source_id:, item2_type_id:, power_level:) ->
      "the table ItemDisplaySourceEntry has no row of item source "
      <> int.to_string(item_source_id)
      <> " and item type "
      <> int.to_string(item2_type_id)
      <> " for power level "
      <> int.to_string(power_level)
      <> ", which dresses the item "
      <> int.to_string(item2_id)
  }
}

/// The sentence for a worn item, or a piece of the costume worn, that is not drawn, for the log.
pub fn describe_undrawn(
  item2_id item2_id: Item2Id,
  error error: WornVisualError,
) -> String {
  "the look of the item "
  <> int.to_string(item2_id.value)
  <> " is not drawn: "
  <> describe(error:)
}

/// Item2.flags 0x4000: an item the client never dresses (0x140444130).
const undressed_flag = 0x4000

/// The visual of a worn item, or `None` for an item that is not drawn: one
/// whose flags hold 0x4000, or one with no display.
pub fn of_item(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
) -> Result(Option(WornVisual), WornVisualError) {
  use item <- result.try(
    item2.get(tables:, id: Item2Id(item2_id))
    |> result.replace_error(NoRow(table: "Item2", id: item2_id)),
  )
  use type_row <- result.try(
    item2_type.get(tables:, id: Item2TypeId(item.item2_type_id))
    |> result.replace_error(NoRow(table: "Item2Type", id: item.item2_type_id)),
  )
  use display <- result.try(
    case int.bitwise_and(item.flags, undressed_flag) != 0 {
      True -> Ok(None)
      False -> display_of(tables:, item:)
    },
  )
  case display {
    Some(display) -> {
      use _ <- result.try(
        item_display.get(tables:, id: display)
        |> result.replace_error(NoRow(table: "ItemDisplay", id: display.value)),
      )
      Ok(
        Some(WornVisual(
          slot: ItemSlotId(type_row.item_slot_id),
          display:,
          color_set: color_set_of(tables:, item:),
          dye: 0,
        )),
      )
    }
    None -> Ok(None)
  }
}

/// The ItemColorSet id the item's row names, 0 for none and for one with no row.
fn color_set_of(
  tables tables: table_store.Tables,
  item item: item2.Item2,
) -> Int {
  case item_color_set.get(tables:, id: item2.item_color_set_id(item)) {
    Ok(_) -> item.item_color_set_id
    Error(Nil) -> 0
  }
}

/// The display of an item that may be dressed: its own, else its source's.
fn display_of(
  tables tables: table_store.Tables,
  item item: item2.Item2,
) -> Result(Option(ItemDisplayId), WornVisualError) {
  case item.item_display_id, item.item_source_id {
    0, 0 -> Ok(None)
    0, source ->
      case
        list.find(item_display_source_entry.all(tables), fn(entry) {
          entry.item_source_id == source
          && entry.item2_type_id == item.item2_type_id
          && entry.item_min_level <= item.power_level
          && item.power_level <= entry.item_max_level
        })
      {
        Ok(entry) ->
          Ok(case entry.item_display_id {
            0 -> None
            display -> Some(ItemDisplayId(display))
          })
        Error(Nil) ->
          Error(NoDisplaySource(
            item2_id: item.id,
            item_source_id: source,
            item2_type_id: item.item2_type_id,
            power_level: item.power_level,
          ))
      }
    display, _ -> Ok(Some(ItemDisplayId(display)))
  }
}

/// A drawn visual and the item that gave it.
pub type Drawn {
  Drawn(item2_id: Item2Id, visual: WornVisual)
}

/// What a list of worn items is drawn as: the visual of each that is drawn, in
/// slot order (items of one slot in the order given), and each item whose
/// visual the tables cannot give, with the reason. An item with no display, and
/// one the client never dresses, is in neither.
pub type Worn {
  Worn(drawn: List(Drawn), undrawn: List(#(Item2Id, WornVisualError)))
}

/// The ItemSlot ids of a costume's seven pieces, in their order (`opcode.0xd8`): chest, legs,
/// head, shoulder, feet, hands and weapon. A piece's place is its bit in the costume's mask of
/// shown slots and in the character list's slot mask.
pub const costume_slots = [1, 2, 3, 4, 5, 6, weapon_slot]

/// The ItemSlot id of a weapon.
pub const weapon_slot = 20

/// The value a list of the seven pieces holds at a place, 0 for none.
pub fn at_place(values values: List(Int), place place: Int) -> Int {
  list.drop(values, place) |> list.first |> result.unwrap(0)
}

/// The worn items drawn under the costume worn, `None` for none: a hidden slot draws nothing,
/// a shown slot draws the costume's piece in place of the worn item, and the worn item where the
/// costume holds no piece, each with the costume's dye for the slot (`0x14073faf0`). A piece
/// whose visual cannot be given leaves the worn item and is named with the undrawn.
pub fn dressed(
  tables tables: table_store.Tables,
  worn worn: Worn,
  costume costume: Option(HeldCostume),
) -> Worn {
  case costume {
    None -> worn
    Some(costume) -> {
      let laid =
        list.zip(costume_slots, costume.pieces)
        |> list.index_fold(worn, fn(laid, entry, bit) {
          let #(slot, piece) = entry
          let shown =
            int.bitwise_and(costume.shown_slots, int.bitwise_shift_left(1, bit))
            != 0
          let laid = case shown, piece {
            False, _ -> Worn(..laid, drawn: but_the_slot(laid.drawn, slot))
            True, 0 -> laid
            True, _ -> with_piece(tables:, worn: laid, slot:, piece:)
          }
          let dye = at_place(values: costume.dyes, place: bit)
          Worn(..laid, drawn: dyed(drawn: laid.drawn, slot:, dye:))
        })
      Worn(..laid, drawn: in_slot_order(laid.drawn))
    }
  }
}

/// The worn items with the costume's piece in the place of what `slot` draws.
fn with_piece(
  tables tables: table_store.Tables,
  worn worn: Worn,
  slot slot: Int,
  piece piece: Int,
) -> Worn {
  let item2_id = Item2Id(piece)
  case of_item(tables:, item2_id: piece) {
    Ok(Some(visual)) -> {
      let visual = WornVisual(..visual, slot: ItemSlotId(slot))
      Worn(..worn, drawn: [
        Drawn(item2_id:, visual:),
        ..but_the_slot(worn.drawn, slot)
      ])
    }
    Ok(None) -> worn
    Error(error) ->
      Worn(..worn, undrawn: list.append(worn.undrawn, [#(item2_id, error)]))
  }
}

/// What is drawn, with the dye on what `slot` draws.
fn dyed(drawn drawn: List(Drawn), slot slot: Int, dye dye: Int) -> List(Drawn) {
  list.map(drawn, fn(one) {
    case one.visual.slot.value == slot {
      True -> Drawn(..one, visual: WornVisual(..one.visual, dye:))
      False -> one
    }
  })
}

/// The bits of one channel's rampIndex in a packed dye, channel 0 lowest (`0x14073f5c0`).
pub const dye_channel_bits = 10

/// The top bit of a packed dye: without it the client reads the colour set's colours instead
/// (`0x140458db0`).
const packed_dye_bit = 0x8000_0000

/// The dye value of the channels' rampIndexes, channel 0 first, with the top bit set.
pub fn packed_dye(ramp_indexes ramp_indexes: List(Int)) -> Int {
  list.index_fold(ramp_indexes, packed_dye_bit, fn(dye, ramp_index, channel) {
    dye + int.bitwise_shift_left(ramp_index, channel * dye_channel_bits)
  })
}

/// The rampIndex a packed dye holds in a channel, 0 for an undyed one.
pub fn dye_channel(dye dye: Int, channel channel: Int) -> Int {
  int.bitwise_and(
    int.bitwise_shift_right(dye, channel * dye_channel_bits),
    0x3ff,
  )
}

/// What is drawn with each undyed channel of a dye taken from the item's colour set, as the
/// client fills it in the world (`0x140458db0`). For the character list, whose reader stores a
/// visual's dye as it comes (`0x1400201f0`). A visual with no dye keeps none: there the client
/// reads the set itself.
pub fn channels_filled(
  tables tables: table_store.Tables,
  drawn drawn: List(Drawn),
) -> List(Drawn) {
  list.map(drawn, fn(one) {
    let WornVisual(color_set:, dye:, ..) = one.visual
    case dye, item_color_set.get(tables:, id: ItemColorSetId(color_set)) {
      0, _ | _, Error(Nil) -> one
      _, Ok(set) -> {
        let filled =
          [
            set.dye_color_ramp_id00,
            set.dye_color_ramp_id01,
            set.dye_color_ramp_id02,
          ]
          |> list.index_fold(dye, fn(filled, ramp_id, channel) {
            let ramp = dye_color_ramp.get(tables:, id: DyeColorRampId(ramp_id))
            case dye_channel(dye:, channel:), ramp {
              0, Ok(ramp) ->
                filled
                + int.bitwise_shift_left(
                  ramp.ramp_index,
                  channel * dye_channel_bits,
                )
              _, _ -> filled
            }
          })
        Drawn(..one, visual: WornVisual(..one.visual, dye: filled))
      }
    }
  })
}

fn but_the_slot(drawn: List(Drawn), slot: Int) -> List(Drawn) {
  list.filter(drawn, fn(one) { one.visual.slot.value != slot })
}

fn in_slot_order(drawn: List(Drawn)) -> List(Drawn) {
  list.sort(drawn, fn(first, second) {
    int.compare(first.visual.slot.value, second.visual.slot.value)
  })
}

/// The visuals of worn items, in slot order. One rule for the world, which
/// sends them in 0x262 (`shared/item/gear`), and the character list.
pub fn of_items(
  tables tables: table_store.Tables,
  item2_ids item2_ids: List(Item2Id),
) -> Worn {
  let seen =
    list.map(item2_ids, fn(item2_id) {
      #(item2_id, of_item(tables:, item2_id: item2_id.value))
    })
  let drawn =
    list.filter_map(seen, fn(pair) {
      case pair.1 {
        Ok(Some(visual)) -> Ok(Drawn(item2_id: pair.0, visual:))
        Ok(None) | Error(_) -> Error(Nil)
      }
    })
    |> in_slot_order
  let undrawn =
    list.filter_map(seen, fn(pair) {
      case pair.1 {
        Error(error) -> Ok(#(pair.0, error))
        Ok(_) -> Error(Nil)
      }
    })
  Worn(drawn:, undrawn:)
}

/// The slot mask, item ids and dyes of the character list's entry
/// (`CharacterListEntry.costume_slot_mask`, `costume_item_ids`, `costume_dyes`).
/// The ids and dyes are empty when the mask is 0 and seven long otherwise, the
/// slots the client reads.
pub type SlotMask {
  SlotMask(mask: Int, item2_ids: List(Item2Id), dyes: List(Int))
}

/// The mask bit the select screen reads for an armour or weapon slot: slots 1 to
/// 6 are bits 0 to 5 and slot 20 is bit 6; any other slot is drawn from the list
/// alone (`LuaApplyCharacterToActor` 0x140027380).
fn mask_bit(slot slot: Int) -> Result(Int, Nil) {
  costume_slots
  |> list.index_map(fn(costume_slot, bit) { #(costume_slot, bit) })
  |> list.key_find(slot)
}

/// The slot mask of drawn visuals: a bit for each armour or weapon slot with a
/// visual, and the id of the item that gave it in the bit's place, 0 elsewhere, with the
/// visual's dye beside each. The client draws these slots from the item the bit names, which for
/// an item with no display of its own (`itemDisplayId` 0) falls back to the list's visual
/// (`opcode.0x117.costume_slots`).
pub fn slot_mask(drawn drawn: List(Drawn)) -> SlotMask {
  let bits =
    list.filter_map(drawn, fn(item) {
      case mask_bit(slot: item.visual.slot.value) {
        Ok(bit) -> Ok(#(bit, item))
        Error(Nil) -> Error(Nil)
      }
    })
  case bits {
    [] -> SlotMask(mask: 0, item2_ids: [], dyes: [])
    _ -> {
      let in_place =
        list.map([0, 1, 2, 3, 4, 5, 6], fn(bit) {
          list.key_find(list.reverse(bits), bit)
        })
      SlotMask(
        mask: list.fold(bits, 0, fn(mask, pair) {
          int.bitwise_or(mask, int.bitwise_shift_left(1, pair.0))
        }),
        item2_ids: list.map(in_place, fn(held) {
          case held {
            Ok(item) -> item.item2_id
            Error(Nil) -> Item2Id(0)
          }
        }),
        dyes: list.map(in_place, fn(held) {
          case held {
            Ok(item) -> item.visual.dye
            Error(Nil) -> 0
          }
        }),
      )
    }
  }
}

/// The item visual of a worn item as 0x262 carries it (`opcode.0x262.worn_visuals`).
pub fn item_visual(worn worn: WornVisual) -> ItemVisual {
  ItemVisual(
    slot: worn.slot.value,
    display_id: worn.display.value,
    item_color_set_id: worn.color_set,
    dye: worn.dye,
  )
}

/// The items whose Item2 row names a colour set the ItemColorSet table has no row for, in id
/// order.
pub fn unknown_color_sets(tables tables: table_store.Tables) -> List(Item2Id) {
  item2.all(tables)
  |> list.filter(fn(item) {
    item.item_color_set_id != 0 && color_set_of(tables:, item:) == 0
  })
  |> list.map(fn(item) { Item2Id(item.id) })
}
