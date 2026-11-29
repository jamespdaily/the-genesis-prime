//// What the client asked of the player's character in the world, read from its
//// bytes into typed values: chat and whispers, the fanfare of a level, the
//// ability builder's save, the talk to a unit, the quest messages, the turn-in,
//// the inventory messages and the vendor's trade. The character's rules take
//// these values and never the bytes.
////
//// ```
//// message id and body ─▶ decode ─▶ Intent
////                              └─▶ Refusal: a body the client's reader refuses,
////                                  or a message that is not the character's
//// ```

import genesis_prime/game/chat
import genesis_prime/game/intent/reader
import genesis_prime/game/interaction
import genesis_prime/game/inventory
import genesis_prime/game/quest
import genesis_prime/game/vendor_sale
import genesis_prime/message/action_set_save.{type ActionSetSave}
import genesis_prime/message/client_message
import genesis_prime/message/quest_turn_in.{type QuestTurnIn}
import genesis_prime/message/replay_level_up.{type ReplayLevelUp}
import genesis_prime/message/vendor_buyback.{type VendorBuyback}
import genesis_prime/message/vendor_purchase.{type VendorPurchase}
import gleam/result

/// A message the character takes, with what it says.
pub type Intent {
  /// 0x01C3 or 0x01D4.
  Chat(asked: chat.Asked)
  /// 0x07A5, the request for the fanfare of a level.
  LevelUpReplayed(asked: ReplayLevelUp)
  /// 0x00B1, the ability builder's save.
  ActionSetSaved(save: ActionSetSave)
  /// 0x07EA or 0x0356.
  Interaction(asked: interaction.Asked)
  /// One of the six quest messages.
  Quest(asked: quest.Asked)
  /// 0x035D.
  QuestTurnedIn(turn_in: QuestTurnIn)
  /// 0x0182, 0x017D or 0x0149.
  Inventory(asked: inventory.Asked)
  /// 0x00BE, the buy from the open vendor.
  Purchase(buy: VendorPurchase)
  /// 0x00BB, the buy back from the open vendor.
  BuyBack(back: VendorBuyback)
  /// 0x0166 or 0x0167, the sale to the open vendor.
  Sale(asked: vendor_sale.Asked)
}

/// The intent a body holds, read by the reader of the message its id names
/// (`client_message.decode`).
pub fn decode(
  message_id message_id: Int,
  body body: BitArray,
) -> Result(Intent, reader.Refusal) {
  use message <- result.try(reader.read_by(
    owner: reader.Character,
    message_id:,
    body:,
  ))
  intent_of(message:)
}

/// The intent of a message this owner's shared list names (`reader.owner_of`),
/// or the refusal for any other: a message the list gives this owner and this
/// case does not name is refused here, and the owners' tests read every one.
fn intent_of(
  message message: client_message.ClientMessage,
) -> Result(Intent, reader.Refusal) {
  case message {
    client_message.SendChatLine(message: line) ->
      Ok(Chat(chat.LineAsked(line:)))
    client_message.SendWhisper(message: whisper) ->
      Ok(Chat(chat.WhisperAsked(whisper:)))
    client_message.ReplayLevelUp(message: asked) -> Ok(LevelUpReplayed(asked:))
    client_message.ActionSetSave(message: save) -> Ok(ActionSetSaved(save:))
    client_message.InteractionRequest(message: request) ->
      Ok(Interaction(interaction.RequestAsked(request:)))
    client_message.DialogResponsesShown(message: shown) ->
      Ok(Interaction(interaction.ResponsesShownAsked(shown:)))
    client_message.QuestAccept(message: request) ->
      Ok(Quest(quest.AcceptAsked(request:)))
    client_message.QuestRetry(message: request) ->
      Ok(Quest(quest.RetryAsked(request:)))
    client_message.QuestAbandon(message: request) ->
      Ok(Quest(quest.AbandonAsked(request:)))
    client_message.QuestMention(message: request) ->
      Ok(Quest(quest.MentionAsked(request:)))
    client_message.QuestTrack(message: request) ->
      Ok(Quest(quest.TrackAsked(request:)))
    client_message.QuestIgnore(message: request) ->
      Ok(Quest(quest.IgnoreAsked(request:)))
    client_message.QuestTurnIn(message: turn_in) -> Ok(QuestTurnedIn(turn_in:))
    client_message.ItemMove(message: request) ->
      Ok(Inventory(inventory.MoveRequested(request:)))
    client_message.ItemSplit(message: request) ->
      Ok(Inventory(inventory.SplitRequested(request:)))
    client_message.ItemDelete(message: request) ->
      Ok(Inventory(inventory.DeleteRequested(request:)))
    client_message.VendorPurchase(message: buy) -> Ok(Purchase(buy:))
    client_message.VendorBuyback(message: back) -> Ok(BuyBack(back:))
    client_message.VendorSale(message: request) ->
      Ok(Sale(vendor_sale.StackAsked(request:)))
    client_message.VendorSellJunk(message: request) ->
      Ok(Sale(vendor_sale.JunkAsked(request:)))
    other ->
      Error(reader.NotTheOwners(
        owner: reader.Character,
        message_id: client_message.message_id(other),
      ))
  }
}
