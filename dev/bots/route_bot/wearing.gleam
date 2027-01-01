//// What a route bot wears: the best of the items it is given, put on as a player's client does.

import genesis_prime/character/item/equip_requirement.{type Wearer}
import genesis_prime/data/message/item_place.{type ItemPlace}
import genesis_prime/data/message/shared_item.{type SharedItem}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2_reward.{type Quest2Reward}
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list
import gleam/option.{type Option, None}

/// The items the bot holds and those that wait in its bags to be put on.
pub opaque type Wearing {
  Wearing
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
  NotNow
  GivenUp(code: Int)
}

/// The state after an answer, the places to delete and what became of the item.
pub type Answered {
  Answered(wearing: Wearing, delete: List(ItemPlace), outcome: Outcome)
}

/// A bot that has heard of no item.
pub fn new() -> Wearing {
  Wearing
}

/// The state after the frames.
pub fn heard(wearing: Wearing, frames _frames: List(Frame)) -> Wearing {
  wearing
}

/// The offered reward the bot takes.
pub fn choose(
  tables _tables: table_store.Tables,
  wearing _wearing: Wearing,
  wearer _wearer: Option(Wearer),
  choices choices: List(Quest2Reward),
) -> Result(Quest2Reward, Nil) {
  list.first(choices)
}

/// The state after items were added to the bags, and the places to delete.
pub fn sorted(
  tables _tables: table_store.Tables,
  wearing wearing: Wearing,
  wearer _wearer: Option(Wearer),
  added _added: List(SharedItem),
) -> #(Wearing, List(ItemPlace)) {
  #(wearing, [])
}

/// The next move to send.
pub fn next(
  tables _tables: table_store.Tables,
  wearing _wearing: Wearing,
  dead _dead: Bool,
  in_combat _in_combat: Bool,
) -> Option(Move) {
  None
}

/// The answer to the move among the frames.
pub fn answer_in(
  frames _frames: List(Frame),
  move _move: Move,
) -> Result(Answer, Nil) {
  Error(Nil)
}

/// What the answer to the move makes of the state.
pub fn answered(
  tables _tables: table_store.Tables,
  wearing wearing: Wearing,
  move _move: Move,
  answer _answer: Answer,
) -> Answered {
  Answered(wearing:, delete: [], outcome: NotNow)
}
