//// What the bot keeps in its bags, and what a refusal of the server's says. The bags have few
//// slots (`inventory.usable_inventory_size`) and a hand-in that gives an item is refused once
//// they are full, so the bot deletes what it is given, quest items apart, and on a route the
//// items better than what it wears (`route_bot/wearing`).
////
//// ```
//// loot vacuum or hand-in ─▶ items added ─▶ not kept to be worn ─▶ a 0x149 for each
//// accept or hand-in ─▶ 0x106 ─▶ code ─▶ words and set-aside kind
//// ```
////
//// - 0x106 is the server's generic error (opcode.0x106); its code 27 is Item_InventoryFull.

import bots/aside_kind
import bots/bot_frames
import genesis_prime/character/item/inventory
import genesis_prime/character/quest/collect_source
import genesis_prime/data/message/generic_error
import genesis_prime/data/message/item_place.{type ItemPlace, ItemPlace}
import genesis_prime/data/message/shared_item.{type SharedItem}
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/item/bank_place
import gleam/int
import gleam/list
import gleam/result

/// The places of the items the bot deletes: each one in the bags that is not of the client's
/// quest items (Item2Family 24), which an open quest may count.
pub fn deleted(
  tables tables: table_store.Tables,
  items items: List(SharedItem),
) -> List(ItemPlace) {
  items
  |> list.filter(fn(item) {
    item.location == bank_place.inventory_location
    && !collect_source.of_quest_family(tables:, item: Item2Id(item.item_id))
  })
  |> list.map(place_of)
}

/// Where the item is held.
pub fn place_of(item: SharedItem) -> ItemPlace {
  ItemPlace(location: item.location, bag_index: item.bag_index)
}

/// The code of the first generic error among the frames, if one is there.
pub fn refusal_in(frames frames: List(Frame)) -> Result(Int, Nil) {
  bot_frames.decoded(frames, generic_error.message_id, generic_error.decode)
  |> list.first
  |> result.map(fn(error) { error.code })
}

/// The words of a step the server refused with this code.
pub fn words(code code: Int) -> String {
  "refused with code "
  <> int.to_string(code)
  <> case code == inventory.inventory_full {
    True -> ": the bags are full"
    False -> ""
  }
}

/// The kind a quest is set aside under when the server refuses a step of it with this code.
pub fn kind(code code: Int) -> aside_kind.Kind {
  case code == inventory.inventory_full {
    True -> aside_kind.BagsFull
    False -> aside_kind.StuckAfterTheLanding
  }
}
