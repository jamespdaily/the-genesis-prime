//// The typed asks of the character from a body, for the tests that drive a
//// character's rule directly: the body is read by the intent module
//// (`genesis_prime/character/intent/character`) as the connection reads it, and the
//// helper gives the rule's own ask. A body the client's reader refuses is a
//// failed test here, since the rules no longer see bytes.

import genesis_prime/character/chat/chat
import genesis_prime/character/intent/character
import genesis_prime/character/interaction
import genesis_prime/character/item/inventory
import genesis_prime/character/quest/quest
import genesis_prime/character/vendor/vendor_sale
import genesis_prime/connection/intent
import genesis_prime/data/message/action_set_save.{type ActionSetSave}
import genesis_prime/data/message/quest_abandon
import genesis_prime/data/message/quest_ignore
import genesis_prime/data/message/quest_mention
import genesis_prime/data/message/quest_turn_in.{type QuestTurnIn} as quest_turn_in_message
import genesis_prime/data/message/vendor_buyback.{type VendorBuyback}
import genesis_prime/data/message/vendor_purchase.{type VendorPurchase} as vendor_purchase_message
import genesis_prime/data/message/vendor_sale as vendor_sale_message
import genesis_prime/data/message/vendor_sell_junk

fn decoded(
  message_id message_id: Int,
  body body: BitArray,
) -> character.Intent {
  let assert Ok(intent) = intent.for_character(message_id:, body:)
    as "the body is one the client's reader accepts"
  intent
}

/// The chat message of this id with this body.
pub fn chat(message_id message_id: Int, body body: BitArray) -> chat.Asked {
  let assert character.Chat(asked:) = decoded(message_id:, body:)
    as "a chat message is a chat intent"
  asked
}

/// The interaction message of this id with this body.
pub fn interaction(
  message_id message_id: Int,
  body body: BitArray,
) -> interaction.Asked {
  let assert character.Interaction(asked:) = decoded(message_id:, body:)
    as "an interaction message is an interaction intent"
  asked
}

/// The quest message of this id with this body.
pub fn quest(message_id message_id: Int, body body: BitArray) -> quest.Asked {
  let assert character.Quest(asked:) = decoded(message_id:, body:)
    as "a quest message is a quest intent"
  asked
}

/// The inventory message of this id with this body.
pub fn inventory(
  message_id message_id: Int,
  body body: BitArray,
) -> inventory.Asked {
  let assert character.Inventory(asked:) = decoded(message_id:, body:)
    as "an inventory message is an inventory intent"
  asked
}

/// The sale of a stack the body holds (0x0166).
pub fn stack_sale(body body: BitArray) -> vendor_sale.Asked {
  let assert character.Sale(asked:) =
    decoded(message_id: vendor_sale_message.message_id, body:)
    as "a sale is a sale intent"
  asked
}

/// The sale of junk the body holds (0x0167).
pub fn junk_sale(body body: BitArray) -> vendor_sale.Asked {
  let assert character.Sale(asked:) =
    decoded(message_id: vendor_sell_junk.message_id, body:)
    as "a sale is a sale intent"
  asked
}

/// The ability builder's save the body of a 0x00B1 holds.
pub fn action_set_save(body body: BitArray) -> ActionSetSave {
  let assert character.ActionSetSaved(save:) =
    decoded(message_id: action_set_save.message_id, body:)
    as "a save is an action set intent"
  save
}

/// The turn-in the body of a 0x035D holds.
pub fn turn_in(body body: BitArray) -> QuestTurnIn {
  let assert character.QuestTurnedIn(turn_in:) =
    decoded(message_id: quest_turn_in_message.message_id, body:)
    as "a turn-in is a turn-in intent"
  turn_in
}

/// The buy the body of a 0x00BE holds.
pub fn purchase(body body: BitArray) -> VendorPurchase {
  let assert character.Purchase(buy:) =
    decoded(message_id: vendor_purchase_message.message_id, body:)
    as "a buy is a purchase intent"
  buy
}

/// The buy back the body of a 0x00BB holds.
pub fn buy_back(body body: BitArray) -> VendorBuyback {
  let assert character.BuyBack(back:) =
    decoded(message_id: vendor_buyback.message_id, body:)
    as "a buy back is a buy back intent"
  back
}

/// The abandon of quest `quest_id`, as the client's 0x035A.
pub fn quest_abandon_of(quest_id quest_id: Int) -> character.Intent {
  let assert Ok(body) =
    quest_abandon.encode(quest_abandon.QuestAbandon(quest_id:))
    as "a quest id of 15 bits fits"
  decoded(message_id: quest_abandon.message_id, body:)
}

/// The ignore (`ignored` 1) or the withdrawal of the ignore (0) of quest `quest_id`, as the
/// client's 0x035E.
pub fn quest_ignore_of(
  quest_id quest_id: Int,
  ignored ignored: Int,
) -> character.Intent {
  let assert Ok(body) =
    quest_ignore.encode(quest_ignore.QuestIgnore(quest_id:, ignored:))
    as "a quest id of 15 bits and one bit fit"
  decoded(message_id: quest_ignore.message_id, body:)
}

/// The mention of quest `quest_id`, as the client's 0x0360 with the mention bit set.
pub fn quest_mention_of(quest_id quest_id: Int) -> character.Intent {
  let assert Ok(body) =
    quest_mention.encode(quest_mention.QuestMention(quest_id:, mentioned: 1))
    as "a quest id of 15 bits fits"
  decoded(message_id: quest_mention.message_id, body:)
}

/// The turn-in of quest `quest_id` with no reward choice, as the client's 0x035D.
pub fn turn_in_of(quest_id quest_id: Int) -> character.Intent {
  let assert Ok(body) =
    quest_turn_in_message.encode(quest_turn_in_message.QuestTurnIn(
      quest_id:,
      reward_id: 0,
      by_communicator: 0,
    ))
    as "a quest and a reward fit the message"
  decoded(message_id: 0x035D, body:)
}
