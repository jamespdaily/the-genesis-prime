//// What the bot keeps in its bags, and what a refusal of the server's says. The bags have few
//// slots (`inventory.usable_inventory_size`) and a hand-in that gives an item is refused once
//// they are full, so the bot deletes what it is given, apart from quest items and what a quest
//// it holds gives or collects, and on a route the items better than what it wears
//// (`route_bot/wearing`).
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
import genesis_prime/character/quest/pushed_item
import genesis_prime/data/kind/objective_kind
import genesis_prime/data/message/generic_error
import genesis_prime/data/message/item_place.{type ItemPlace, ItemPlace}
import genesis_prime/data/message/shared_item.{type SharedItem}
import genesis_prime/data/table/id.{Item2Id, Quest2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/item/bank_place
import genesis_prime/shared/item/salvage_yield
import genesis_prime/shared/quest/quest_row
import gleam/int
import gleam/io
import gleam/list
import gleam/result
import gleam/string

/// The places of the loose items, which no quest keeps: each one in the bags that is not of the
/// client's quest items (Item2Family 24), which an open quest may count, and that no quest of
/// `quests`, those the bot holds, has a use for (`used_by`), itself or through what it is
/// salvaged into (`salvage_yield.quest_yield`: a dye crate's collection).
pub fn loose(
  tables tables: table_store.Tables,
  items items: List(SharedItem),
  quests quests: List(Int),
) -> List(ItemPlace) {
  let used = used_by(tables:, quests:)
  items
  |> list.filter(fn(item) {
    let salvaged =
      result.unwrap(salvage_yield.quest_yield(item.item_id), or: [])
    item.location == bank_place.inventory_location
    && !collect_source.of_quest_family(tables:, item: Item2Id(item.item_id))
    && !list.any([item.item_id, ..salvaged], list.contains(used, _))
  })
  |> list.map(place_of)
}

/// The items these quests give at their accept (`pushed_item.owed` to a player who holds none)
/// and those their objectives collect. A quest whose rows the tables cannot give names none,
/// and is named.
fn used_by(
  tables tables: table_store.Tables,
  quests quests: List(Int),
) -> List(Int) {
  use quest_id <- list.flat_map(quests)
  let read = {
    use quest <- result.try(quest_row.quest_of(tables:, id: quest_id))
    use row <- result.map(
      quest2.get(tables:, id: Quest2Id(quest_id))
      |> result.replace_error(quest_row.NoQuestRow),
    )
    #(quest, row)
  }
  case read {
    Ok(#(quest, row)) -> {
      let collected =
        list.filter_map(quest.objectives, fn(objective) {
          objective_kind.collected_item(objective.kind)
          |> result.map(fn(item) { item.value })
        })
      case pushed_item.owed(quest: row, tables:, items: [], materials: []) {
        pushed_item.Item(item2_id:, ..) -> [item2_id.value, ..collected]
        pushed_item.Nothing | pushed_item.NoItem(..) -> collected
      }
    }
    Error(error) -> {
      io.println_error(
        "quest "
        <> int.to_string(quest_id)
        <> ": no item is kept for it, its rows are not read: "
        <> string.inspect(error),
      )
      []
    }
  }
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
