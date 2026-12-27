//// What a quest owes the player when it is accepted: the items its Quest2 row pushes
//// (`pushed_itemId0` to `05` with `pushed_itemCount0` to `05`). The character's rule gives
//// them as items at no cost (`vendor_purchase.pushed`).
////
//// ```
//// the accept ─▶ owed = pushed count - held ─▶ Item ─▶ room? ─▶ the log takes the quest, the store the item
////                                                     └─ no room ─▶ Item_InventoryFull, the quest not taken
////                                          ├ Nothing ─▶ the log takes the quest
////                                          └ NoItem  ─▶ the log takes the quest, one log line
//// ```
////
//// - **The client says nothing of when.** Its accept check (`CanAcceptQuest` `0x140552550`)
////   reads no push column and no bag room. The items come at the accept, as bezgelor gives them.
//// - **Only what is short is given** (this server's choice): the count less what
////   `quest.held_count` finds, so an accept after an abandon or a lost save makes no second
////   copy. An item in the bank is not counted there, so it is given again. A retry of a botched
////   quest is an accept too.
//// - **A count of 0 means 1**: bezgelor's reading, a marked guess.
//// - **Bags with no room refuse the accept** (this server's choice).
//// - **The tutorial's grant** (`tutorial.grant`) takes a quest without this rule: none of its
////   chain's quests pushes an item.

import genesis_prime/character/quest/quest
import genesis_prime/data/gap
import genesis_prime/data/table/id.{type Item2Id, Item2Id}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2.{type Quest2}
import genesis_prime/platform/store/store.{type HeldItem, type HeldMaterial}
import genesis_prime/shared/item/item_property
import gleam/int
import gleam/list

/// What a quest's accept owes the player.
pub type Owed {
  /// Nothing: the quest pushes no item, or the player holds what it pushes.
  Nothing
  /// `count` of the item `item2_id`.
  Item(item2_id: Item2Id, count: Int)
  /// The quest pushes an item the tables give the server no way to make: no Item2 row, or a
  /// deprecated one.
  NoItem(item2_id: Item2Id)
}

/// What accepting the quest owes a player who holds `items` and `materials`: the item of the
/// first push slot that names one.
pub fn owed(
  quest row: Quest2,
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  materials materials: List(HeldMaterial),
) -> Owed {
  case list.find(slots(row:), fn(slot) { slot.0 != 0 }) {
    Error(Nil) -> Nothing
    Ok(#(id, count)) -> {
      let item2_id = Item2Id(id)
      case
        item2.get(tables:, id: item2_id),
        item_property.is_deprecated(tables:, item: item2_id)
      {
        Ok(_), False -> {
          let short =
            int.max(count, 1)
            - quest.held_count(tables:, items:, materials:, item2_id:)
          case short > 0 {
            True -> Item(item2_id:, count: short)
            False -> Nothing
          }
        }
        _, _ -> NoItem(item2_id:)
      }
    }
  }
}

/// The row's six push slots, each as its Item2 (0 for none) and count.
fn slots(row row: Quest2) -> List(#(Int, Int)) {
  [
    #(row.pushed_item_id0, row.pushed_item_count0),
    #(row.pushed_item_id01, row.pushed_item_count01),
    #(row.pushed_item_id02, row.pushed_item_count02),
    #(row.pushed_item_id03, row.pushed_item_count03),
    #(row.pushed_item_id04, row.pushed_item_count04),
    #(row.pushed_item_id05, row.pushed_item_count05),
  ]
}

/// What the server does not do with a quest's pushed items.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Quest pushed items",
      missing: "the second item of the 3 quests that push two: only the first push slot's item is given, and no creature that is offered today gives one of the three",
    ),
    gap.Entry(
      area: "Quest pushed items",
      missing: "the 9 pushed item ids with no Item2 row and the 3 with a deprecated one (7134, 12292, 13323): the quest is accepted with one log line and nothing is given",
    ),
    gap.Entry(
      area: "Quest pushed items",
      missing: "taking pushed and collected items back at turn-in and abandon: they stay in the bags, as the client's rows say nothing about taking them. So the parts left from quest 9035 make 9044, 9048 or 9049 ready to turn in at its accept",
    ),
    gap.Entry(
      area: "Quest pushed items",
      missing: "the salvage of Item2 47806, quest 9490's Corrupted Primal Pattern: only a retail record links it to the item the quest collects and none says how many one salvage gives, so it is refused",
    ),
    gap.Entry(
      area: "Quest pushed items",
      missing: "whether a scripted objective (type 5) needs its quest's pushed item: its row does not say",
    ),
  ]
}
