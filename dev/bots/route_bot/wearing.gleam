//// What a route bot wears: the best of the items it is given, put on as a player's client does.
////
//// ```
//// 0x111 / 0x148 ─▶ the items held
//// items added ─▶ sorted ─▶ waits (better) · stays (quest item) · deleted
//// next ─▶ 0x182 ─▶ 0x569 / 0x568 / 0x56A ─▶ answered ─▶ places to delete
//// ```
////
//// - An item is better when its Item2 power level is higher than that of the item worn in its
////   slot, an empty slot counting as 0. Gear is worn at the slots up to the weapon's (bag index
////   16): the slots of the bags come after it.
//// - The server's own equip check says what may be worn (`gear.wearable`).
//// - A move goes from the bags (location 1) to the worn slot (location 0), and the server
////   answers 0x569 (moved), 0x568 (swapped, the item taken off at the place the new one left)
////   or 0x56A with a GenericError code (`opcode.0x182`).
//// - The codes 63 (in combat), 57 (dead) and 2 (another move unanswered) leave the item to be
////   tried again; any other code gives it up.

import bots/bag_keeping
import bots/bot_frames
import bots/game_client
import bots/quest_walk/gear
import genesis_prime/character/item/equip_requirement.{type Wearer}
import genesis_prime/character/item/inventory
import genesis_prime/character/quest/quest_reward_kind
import genesis_prime/data/message/item_action_failed
import genesis_prime/data/message/item_moved
import genesis_prime/data/message/item_place.{type ItemPlace, ItemPlace}
import genesis_prime/data/message/item_removed
import genesis_prime/data/message/items_swapped
import genesis_prime/data/message/shared_item.{type SharedItem, SharedItem}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2_reward.{type Quest2Reward}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/item/bank_place
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None}
import gleam/order
import gleam/result
import gleam/set.{type Set}

/// The bag index of the weapon's slot, the last slot of gear.
const last_gear_slot = 16

/// Player_CannotWhileInCombat.
const in_combat_code = 63

/// Player_CantDoWhileDead.
const dead_code = 57

/// The items the bot holds, worn and in its bags, by their guid, and which of those in its
/// bags wait to be put on.
pub opaque type Wearing {
  Wearing(held: Dict(Int, SharedItem), waiting: Set(Int))
}

/// A move (0x182) of an item that waits in the bags to the slot it is worn at.
pub type Move {
  Move(item_guid: Int, item2_id: Int, from: ItemPlace, to: ItemPlace)
}

/// What the server answered a move with.
pub type Answer {
  Moved
  Swapped
  Refused(code: Int)
}

/// What became of the item of a move.
pub type Outcome {
  PutOn
  /// The item still waits: the server cannot take the move now.
  NotNow
  /// The server refused the item for good, with this code.
  GivenUp(code: Int)
}

/// The state after an answer, the places to delete and what became of the item.
pub type Answered {
  Answered(wearing: Wearing, delete: List(ItemPlace), outcome: Outcome)
}

/// A bot that has heard of no item.
pub fn new() -> Wearing {
  Wearing(held: dict.new(), waiting: set.new())
}

/// The state after the items the frames add (0x111) and remove (0x148).
pub fn heard(wearing: Wearing, frames frames: List(Frame)) -> Wearing {
  use wearing, frame <- list.fold(frames, wearing)
  case frame.message_id {
    0x0111 -> holding(wearing, game_client.items_in(frames: [frame]))
    0x0148 ->
      list.fold(
        bot_frames.decoded(
          [frame],
          item_removed.message_id,
          item_removed.decode,
        ),
        wearing,
        fn(wearing, removed) {
          Wearing(
            held: dict.delete(wearing.held, removed.item_guid),
            waiting: set.delete(wearing.waiting, removed.item_guid),
          )
        },
      )
    _ -> wearing
  }
}

/// The offered reward the bot takes: the one of the biggest gain over what it wears, a tie by
/// the higher quality and then the lower item id; with no gain, the first one.
pub fn choose(
  tables tables: table_store.Tables,
  wearing wearing: Wearing,
  wearer wearer: Option(Wearer),
  choices choices: List(Quest2Reward),
) -> Result(Quest2Reward, Nil) {
  list.filter_map(choices, fn(choice) {
    use item2_id <- result.try(
      quest_reward_kind.given_item(quest_reward_kind.of_row(choice)),
    )
    use #(ranked, gain) <- result.map(better(
      tables:,
      wearing:,
      wearer:,
      item2_id: item2_id.value,
    ))
    #(choice, gain, ranked.quality, item2_id.value)
  })
  |> list.sort(fn(a, b) {
    int.compare(b.1, a.1)
    |> order.break_tie(int.compare(b.2, a.2))
    |> order.break_tie(int.compare(a.3, b.3))
  })
  |> list.first
  |> result.map(fn(best) { best.0 })
  |> result.lazy_or(fn() { list.first(choices) })
}

/// The state after items were added to the bags, and the places to delete: each item added
/// that is neither better than what is worn, and so waits to be put on, nor one the quests
/// of `quests`, those the bot holds, keep (`bag_keeping.loose`).
pub fn sorted(
  tables tables: table_store.Tables,
  wearing wearing: Wearing,
  wearer wearer: Option(Wearer),
  quests quests: List(Int),
  added added: List(SharedItem),
) -> #(Wearing, List(ItemPlace)) {
  let wearing = holding(wearing, added)
  let loose = bag_keeping.loose(tables:, items: added, quests:)
  let waits =
    list.filter(added, fn(item) {
      list.contains(loose, bag_keeping.place_of(item))
      && result.is_ok(better(tables:, wearing:, wearer:, item2_id: item.item_id))
    })
  let waiting =
    list.fold(waits, wearing.waiting, fn(waiting, item) {
      set.insert(waiting, item.item_guid)
    })
  let kept = list.map(waits, bag_keeping.place_of)
  let delete = list.filter(loose, fn(place) { !list.contains(kept, place) })
  #(forgotten(Wearing(..wearing, waiting:), delete), delete)
}

/// The next move to send, the strongest of the items that wait; none while the bot's unit is
/// dead or in a fight.
pub fn next(
  tables tables: table_store.Tables,
  wearing wearing: Wearing,
  dead dead: Bool,
  in_combat in_combat: Bool,
) -> Option(Move) {
  use <- bool.guard(when: dead || in_combat, return: None)
  waiting_items(wearing)
  |> list.filter_map(fn(item) {
    use ranked <- result.try(in_gear(tables:, item2_id: item.item_id))
    use <- bool.guard(
      when: gain(tables:, wearing:, item: ranked) <= 0,
      return: Error(Nil),
    )
    Ok(#(item, ranked))
  })
  |> list.sort(fn(a, b) { gear.stronger(a.1, b.1) })
  |> list.first
  |> result.map(fn(best) {
    let #(item, ranked) = best
    Move(
      item_guid: item.item_guid,
      item2_id: item.item_id,
      from: bag_keeping.place_of(item),
      to: ItemPlace(
        location: bank_place.worn_location,
        bag_index: ranked.bag_index,
      ),
    )
  })
  |> option.from_result
}

/// The answer to the move among the frames: the one that names its item, and a refusal that
/// names no item (0), which the server writes when it finds none at the place.
pub fn answer_in(
  frames frames: List(Frame),
  move move: Move,
) -> Result(Answer, Nil) {
  let guid = move.item_guid
  let moved =
    bot_frames.decoded(frames, item_moved.message_id, item_moved.decode)
  use <- bool.guard(
    when: list.any(moved, fn(moved) { moved.item_guid == guid }),
    return: Ok(Moved),
  )
  let swapped =
    bot_frames.decoded(frames, items_swapped.message_id, items_swapped.decode)
  use <- bool.guard(
    when: list.any(swapped, fn(swapped) { swapped.first_guid == guid }),
    return: Ok(Swapped),
  )
  bot_frames.decoded(
    frames,
    item_action_failed.message_id,
    item_action_failed.decode,
  )
  |> list.find(fn(refused) { refused.unread_1 == guid || refused.unread_1 == 0 })
  |> result.map(fn(refused) { Refused(code: refused.code) })
}

/// What the answer to the move makes of the state. An item put on may leave others that wait
/// no better than what is now worn: they are deleted.
pub fn answered(
  tables tables: table_store.Tables,
  wearing wearing: Wearing,
  move move: Move,
  answer answer: Answer,
) -> Answered {
  case answer {
    Moved -> put_on(tables:, wearing:, move:, taken_off: [])
    Swapped -> put_on(tables:, wearing:, move:, taken_off: [move.from])
    Refused(code:) ->
      case
        code == in_combat_code
        || code == dead_code
        || code == inventory.player_busy
      {
        True -> Answered(wearing:, delete: [], outcome: NotNow)
        False ->
          Answered(
            wearing: forgotten(wearing, [move.from]),
            delete: [move.from],
            outcome: GivenUp(code:),
          )
      }
  }
}

/// The state once the bags are emptied for a hand-in, and the places to delete: every item
/// in the bags but those the quests of `quests`, those the bot holds, keep.
pub fn emptied(
  tables tables: table_store.Tables,
  wearing wearing: Wearing,
  quests quests: List(Int),
) -> #(Wearing, List(ItemPlace)) {
  let delete = bag_keeping.loose(tables:, items: by_bag_index(wearing), quests:)
  #(forgotten(wearing, delete), delete)
}

/// The state with the item of the move at its worn slot, the item worn there before gone.
fn put_on(
  tables tables: table_store.Tables,
  wearing wearing: Wearing,
  move move: Move,
  taken_off taken_off: List(ItemPlace),
) -> Answered {
  let wearing = forgotten(wearing, [move.to])
  let held = case dict.get(wearing.held, move.item_guid) {
    Ok(item) ->
      dict.insert(
        wearing.held,
        move.item_guid,
        SharedItem(
          ..item,
          location: move.to.location,
          bag_index: move.to.bag_index,
        ),
      )
    Error(Nil) -> wearing.held
  }
  let wearing =
    Wearing(held:, waiting: set.delete(wearing.waiting, move.item_guid))
  let no_better =
    waiting_items(wearing)
    |> list.filter(fn(item) {
      in_gear(tables:, item2_id: item.item_id)
      |> result.map(fn(ranked) { gain(tables:, wearing:, item: ranked) <= 0 })
      |> result.unwrap(True)
    })
    |> list.map(bag_keeping.place_of)
  Answered(
    wearing: forgotten(wearing, no_better),
    delete: list.append(taken_off, no_better),
    outcome: PutOn,
  )
}

/// The state with the items held as these say; only those worn and in the bags are kept.
fn holding(wearing: Wearing, items: List(SharedItem)) -> Wearing {
  let held =
    list.fold(items, wearing.held, fn(held, item) {
      case
        item.location == bank_place.worn_location
        || item.location == bank_place.inventory_location
      {
        True -> dict.insert(held, item.item_guid, item)
        False -> held
      }
    })
  Wearing(..wearing, held:)
}

/// The state without the items at these places.
fn forgotten(wearing: Wearing, places: List(ItemPlace)) -> Wearing {
  let gone =
    dict.filter(wearing.held, fn(_, item) {
      list.contains(places, bag_keeping.place_of(item))
    })
    |> dict.keys
  Wearing(
    held: dict.drop(wearing.held, gone),
    waiting: list.fold(gone, wearing.waiting, set.delete),
  )
}

/// The items that wait in the bags, by bag index.
fn waiting_items(wearing: Wearing) -> List(SharedItem) {
  by_bag_index(wearing)
  |> list.filter(fn(item) {
    item.location == bank_place.inventory_location
    && set.contains(wearing.waiting, item.item_guid)
  })
}

/// Every item held, by bag index.
fn by_bag_index(wearing: Wearing) -> List(SharedItem) {
  dict.values(wearing.held)
  |> list.sort(fn(a, b) { int.compare(a.bag_index, b.bag_index) })
}

/// The item at its slot of gear, none for an item worn in none.
fn in_gear(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
) -> Result(gear.Reward, Nil) {
  use ranked <- result.try(gear.ranked(tables:, item2_id:))
  case ranked.bag_index <= last_gear_slot {
    True -> Ok(ranked)
    False -> Error(Nil)
  }
}

/// The item's power level less that of the item worn in its slot.
fn gain(
  tables tables: table_store.Tables,
  wearing wearing: Wearing,
  item item: gear.Reward,
) -> Int {
  let worn =
    dict.values(wearing.held)
    |> list.find(fn(held) {
      held.location == bank_place.worn_location
      && held.bag_index == item.bag_index
    })
    |> result.try(fn(held) { gear.ranked(tables:, item2_id: held.item_id) })
    |> result.map(fn(worn) { worn.power_level })
    |> result.unwrap(0)
  item.power_level - worn
}

/// The item at its slot with its gain, when the wearer may wear it and it is better than what
/// is worn. An item whose rows the tables cannot give is named by the equip check (`gear.wearable`).
fn better(
  tables tables: table_store.Tables,
  wearing wearing: Wearing,
  wearer wearer: Option(Wearer),
  item2_id item2_id: Int,
) -> Result(#(gear.Reward, Int), Nil) {
  use wearer <- result.try(option.to_result(wearer, Nil))
  use <- bool.guard(
    when: !gear.wearable(tables:, item2_id:, wearer:),
    return: Error(Nil),
  )
  use ranked <- result.try(in_gear(tables:, item2_id:))
  case gain(tables:, wearing:, item: ranked) {
    gain if gain > 0 -> Ok(#(ranked, gain))
    _ -> Error(Nil)
  }
}
