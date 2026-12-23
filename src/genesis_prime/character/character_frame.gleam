//// The frames the character's rule writes: the experience gained (0x1ac), the client's leave
//// of the world (0x594), a refusal's error code (0x106), and the vendor dialog: the dialog
//// of a unit opened (0x357), the vendor's stock or its refusal (0x90b) and the buyback list
//// (0xbc), built from the character's vendor facts (genesis_prime/character/vendor/vendor,
//// genesis_prime/character/vendor/vendor_sale).

import genesis_prime/character/vendor/vendor.{type Vendor}
import genesis_prime/character/vendor/vendor_sale
import genesis_prime/data/message/bind_point.{BindPoint}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/buyback_list.{BuybackList}
import genesis_prime/data/message/experience_gained.{ExperienceGained}
import genesis_prime/data/message/float32
import genesis_prime/data/message/generic_error.{GenericError}
import genesis_prime/data/message/leave_world.{LeaveWorld}
import genesis_prime/data/message/owned_title_entry.{type OwnedTitleEntry}
import genesis_prime/data/message/owned_title_update.{
  type OwnedTitleUpdate, OwnedTitleUpdate,
}
import genesis_prime/data/message/owned_titles.{OwnedTitles}
import genesis_prime/data/message/path_experience.{PathExperience}
import genesis_prime/data/message/supply_satchel_update.{SupplySatchelUpdate}
import genesis_prime/data/message/unit_dialog_open.{UnitDialogOpen}
import genesis_prime/data/message/vendor_item.{VendorItem}
import genesis_prime/data/message/vendor_items.{type VendorItems, VendorItems}
import genesis_prime/data/message/vendor_price_slot.{VendorPriceSlot}
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store
import genesis_prime/shared/item/buyback
import gleam/list

/// 0x357, which opens the dialog of a unit (`opcode.0x357`): the unit's id and the
/// bit the client's reader needs after it, clear.
pub fn dialog_open_frame(unit_id unit_id: Int) -> Frame {
  let body =
    bit_stream.must(
      UnitDialogOpen(unit_id:, unread_2: 0),
      unit_dialog_open.encode,
    )
  Frame(message_id: unit_dialog_open.message_id, body:)
}

/// 0x90b that opens a vendor's window with its stock (`opcode.0x90b`): one item for each
/// row in position order, named by its position, with price slots of kind 0 so the client
/// computes each price from its own tables, and no tabs, which the client shows as General.
pub fn vendor_items_frame(
  unit_id unit_id: Int,
  vendor vendor: Vendor,
) -> Frame {
  let items =
    list.map(vendor.items, fn(stocked) {
      let Item2Id(entry_id) = stocked.item_id
      VendorItem(
        unique_id: stocked.position,
        kind: 0,
        entry_id:,
        currency_type_id: 0,
        stock_count: 0,
        prerequisite_id: 0,
        amount: 0,
        tab_id: 0,
        flags: 0,
        field_10: 0,
        field_11: 0,
        price_slot_1: VendorPriceSlot(kind: 0, amount: 0, currency_id: 0),
        price_slot_2: VendorPriceSlot(kind: 0, amount: 0, currency_id: 0),
      )
    })
  vendor_items_message(VendorItems(
    unit_id:,
    tabs: [],
    items:,
    buy_multiplier: float32.to_bits(vendor.buy_multiplier),
    sell_multiplier: float32.to_bits(vendor.sell_multiplier),
    open: 1,
    full_list: 1,
    refuse: 0,
  ))
}

/// 0x90b that refuses a vendor request: the client ends the interaction and returns
/// before it stores the two multipliers (`opcode.0x90b`), so any value is read by no
/// one; 1.0 is the neutral one. There is no stock.
pub fn vendor_refused_frame(unit_id unit_id: Int) -> Frame {
  vendor_items_message(VendorItems(
    unit_id:,
    tabs: [],
    items: [],
    buy_multiplier: float32.to_bits(1.0),
    sell_multiplier: float32.to_bits(1.0),
    open: 1,
    full_list: 0,
    refuse: 1,
  ))
}

fn vendor_items_message(message: VendorItems) -> Frame {
  let body = bit_stream.must(message, vendor_items.encode)
  Frame(message_id: vendor_items.message_id, body:)
}

/// 0xbc with the player's whole buyback list, oldest first, which the client's vendor window
/// reads after the stock and which replaces the list the client holds (`opcode.0xbc`).
pub fn buyback_list_frame(
  tables tables: table_store.Tables,
  entries entries: List(buyback.BuybackEntry),
) -> Frame {
  let body =
    bit_stream.must(
      BuybackList(
        entries: list.map(entries, fn(entry) {
          vendor_sale.buyback_entry_message(tables:, entry:)
        }),
      ),
      buyback_list.encode,
    )
  Frame(message_id: buyback_list.message_id, body:)
}

/// 0x1ac of the source `kind` (2 a kill, 3 a quest): the client adds `gain` to its
/// experience, which is the base experience and the `rest` part in all, takes `rest` from the
/// rest pool it keeps, and reads nothing of the third value (the Signature part, 0 until
/// signature bonuses are served); it names the unit that gave it (`opcode.0x1ac`,
/// `opcode.0x1ac.fields`, `opcode.0x1ac.kinds`).
pub fn experience_gained_frame(
  gain gain: Int,
  rest rest: Int,
  kind kind: Int,
  unit_id unit_id: Int,
) -> Frame {
  let body =
    bit_stream.must(
      ExperienceGained(
        experience: gain,
        rest_experience_used: rest,
        bonus_experience: 0,
        source_kind: kind,
        source_unit_id: unit_id,
      ),
      experience_gained.encode,
    )
  Frame(message_id: experience_gained.message_id, body:)
}

/// 0x1aa with the new `total` of the character's current path: the client replaces the total it
/// keeps, raises its path experience update by the difference and works the level out from
/// `PathLevel`, so no level is sent (`opcode.0x1aa`, handler `0x14056e610`).
pub fn path_experience_frame(total total: Int) -> Frame {
  let body = bit_stream.must(PathExperience(total:), path_experience.encode)
  Frame(message_id: path_experience.message_id, body:)
}

/// 0x18A for a title the character was just granted: the client adds the entry for the title and
/// shows its alert, the text for a title not owned before when the already-owned bit is 0
/// (`opcode.0x18a`, handler `0x1403ca390`), and the title is not revoked.
pub fn owned_title_frame(title_id title_id: Int) -> Frame {
  owned_title_update_frame(update: OwnedTitleUpdate(
    title_id:,
    already_owned: 0,
    revoked: 0,
  ))
}

/// 0x18A for a title the character owns and was just stripped of: with the revoked bit set the
/// client marks the entry it holds revoked, and only an entry it holds, and shows its text for a
/// lost title (`opcode.0x18a`, handler `0x1403ca390`). Open: that branch never reads the
/// already-owned bit, so any value reads the same; 1 is the server's guess.
pub fn revoked_title_frame(title_id title_id: Int) -> Frame {
  owned_title_update_frame(update: OwnedTitleUpdate(
    title_id:,
    already_owned: 1,
    revoked: 1,
  ))
}

fn owned_title_update_frame(update update: OwnedTitleUpdate) -> Frame {
  let body = bit_stream.must(update, owned_title_update.encode)
  Frame(message_id: owned_title_update.message_id, body:)
}

/// 0x18B with the character's owned titles: the client frees every entry it holds and writes
/// `entries` (`opcode.0x18b`, handler `0x140615f20`).
pub fn owned_titles_frame(entries entries: List(OwnedTitleEntry)) -> Frame {
  let body = bit_stream.must(OwnedTitles(entries:), owned_titles.encode)
  Frame(message_id: owned_titles.message_id, body:)
}

/// 0x0594 with the bit set and reason 0: the client leaves the world and
/// starts character select on the same connection (opcode.0x594).
pub fn leave_world_frame() -> Frame {
  let body =
    bit_stream.must(LeaveWorld(returning: 1, reason: 0), leave_world.encode)
  Frame(message_id: leave_world.message_id, body:)
}

/// 0x016D with the bind point the character now holds: the client keeps it for the Stuck window
/// and the recall button, and shows no text (`opcode.0x16d`).
pub fn bind_point_frame(bind_point_id bind_point_id: Int) -> Frame {
  let body = bit_stream.must(BindPoint(bind_point_id:), bind_point.encode)
  Frame(message_id: bind_point.message_id, body:)
}

/// 0x106 with the client's code for why an action is refused (`opcode.0x106`).
pub fn generic_error_frame(code code: Int) -> Frame {
  let body = bit_stream.must(GenericError(code:), generic_error.encode)
  Frame(message_id: generic_error.message_id, body:)
}

/// 0x0199 with the count a material of the supply satchel holds now: the client stores the
/// count and shows a loot toast for a rise of it (`opcode.0x199`, handler `0x1403c0d70`).
pub fn supply_satchel_update_frame(
  material_id material_id: Int,
  stack_count stack_count: Int,
) -> Frame {
  let body =
    bit_stream.must(
      SupplySatchelUpdate(material_id:, stack_count:),
      supply_satchel_update.encode,
    )
  Frame(message_id: supply_satchel_update.message_id, body:)
}

/// One 0x0199 for each material whose count the changes alter, none for an unchanged count.
pub fn supply_satchel_frames(
  changes changes: List(store.MaterialChange),
) -> List(Frame) {
  list.filter_map(changes, fn(change) {
    case change.after == change.held {
      True -> Error(Nil)
      False ->
        Ok(supply_satchel_update_frame(
          material_id: change.material_id,
          stack_count: change.after,
        ))
    }
  })
}
