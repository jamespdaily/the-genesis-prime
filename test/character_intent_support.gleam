//// The typed asks of the character from a body, for the tests that drive a
//// character's rule directly: the body is read by the intent module
//// (`genesis_prime/game/intent/character`) as the connection reads it, and the
//// helper gives the rule's own ask. A body the client's reader refuses is a
//// failed test here, since the rules no longer see bytes.

import genesis_prime/game/chat
import genesis_prime/game/intent/character
import genesis_prime/game/interaction
import genesis_prime/game/inventory
import genesis_prime/game/quest
import genesis_prime/game/vendor_sale
import genesis_prime/message/action_set_save.{type ActionSetSave}
import genesis_prime/message/dialog_responses_shown
import genesis_prime/message/interaction_request
import genesis_prime/message/item_delete
import genesis_prime/message/item_move
import genesis_prime/message/item_split
import genesis_prime/message/quest_abandon
import genesis_prime/message/quest_accept
import genesis_prime/message/quest_ignore
import genesis_prime/message/quest_mention
import genesis_prime/message/quest_retry
import genesis_prime/message/quest_track
import genesis_prime/message/quest_turn_in.{type QuestTurnIn} as quest_turn_in_message
import genesis_prime/message/replay_level_up.{type ReplayLevelUp}
import genesis_prime/message/send_chat_line
import genesis_prime/message/send_whisper
import genesis_prime/message/vendor_buyback.{type VendorBuyback}
import genesis_prime/message/vendor_purchase.{type VendorPurchase} as vendor_purchase_message
import genesis_prime/message/vendor_sale as vendor_sale_message
import genesis_prime/message/vendor_sell_junk

fn decoded(
  message_id message_id: Int,
  body body: BitArray,
) -> character.Intent {
  let assert Ok(intent) = character.decode(message_id:, body:)
    as "the body is one the client's reader accepts"
  intent
}

/// The chat message the body holds.
pub fn chat(message message: chat.Message, body body: BitArray) -> chat.Asked {
  let message_id = case message {
    chat.LineSent -> send_chat_line.message_id
    chat.WhisperSent -> send_whisper.message_id
  }
  let assert character.Chat(asked:) = decoded(message_id:, body:)
    as "a chat message is a chat intent"
  asked
}

/// The interaction message the body holds.
pub fn interaction(
  message message: interaction.Message,
  body body: BitArray,
) -> interaction.Asked {
  let message_id = case message {
    interaction.Requested -> interaction_request.message_id
    interaction.ResponsesShown -> dialog_responses_shown.message_id
  }
  let assert character.Interaction(asked:) = decoded(message_id:, body:)
    as "an interaction message is an interaction intent"
  asked
}

/// The quest message the body holds.
pub fn quest(
  message message: quest.Message,
  body body: BitArray,
) -> quest.Asked {
  let message_id = case message {
    quest.Accept -> quest_accept.message_id
    quest.Retry -> quest_retry.message_id
    quest.Abandon -> quest_abandon.message_id
    quest.Mention -> quest_mention.message_id
    quest.Track -> quest_track.message_id
    quest.Ignore -> quest_ignore.message_id
  }
  let assert character.Quest(asked:) = decoded(message_id:, body:)
    as "a quest message is a quest intent"
  asked
}

/// The inventory message the body holds.
pub fn inventory(
  message message: inventory.Message,
  body body: BitArray,
) -> inventory.Asked {
  let message_id = case message {
    inventory.MoveAsked -> item_move.message_id
    inventory.SplitAsked -> item_split.message_id
    inventory.DeleteAsked -> item_delete.message_id
  }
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

/// The level the body of a 0x07A5 asks the fanfare of.
pub fn level_up(body body: BitArray) -> ReplayLevelUp {
  let assert character.LevelUpReplayed(asked:) =
    decoded(message_id: replay_level_up.message_id, body:)
    as "a fanfare request is a level up intent"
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
