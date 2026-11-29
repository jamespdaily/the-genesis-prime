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

import genesis_prime/client_connection.{type Undecoded, Undecoded}
import genesis_prime/connection/frame
import genesis_prime/game/chat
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

/// Why a body is not an intent of the character.
pub type Refusal {
  /// A body the client's own reader would refuse.
  NotDecoded(undecoded: Undecoded)
  /// A message the character does not take: another owner's, or none the client
  /// sends.
  NotTheCharacters(message_id: Int)
}

/// The intent a body holds, read by the reader of the message its id names
/// (`client_message.decode`).
pub fn decode(
  message_id message_id: Int,
  body body: BitArray,
) -> Result(Intent, Refusal) {
  case client_message.decode(message_id:, body:) {
    Error(client_message.UnknownMessage(message_id:)) ->
      Error(NotTheCharacters(message_id:))
    Error(client_message.Malformed(message_id:, error:)) ->
      Error(NotDecoded(Undecoded(message_id:, error:)))
    Ok(message) -> intent_of(message:)
  }
}

/// The intent of a message that decoded, or the refusal when the character does not
/// take it. The messages of the other owners are listed, so a message added to the
/// client's set is a compile error here until its owner is named.
fn intent_of(
  message message: client_message.ClientMessage,
) -> Result(Intent, Refusal) {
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
    client_message.Ping(..)
    | client_message.Pong(..)
    | client_message.CloseNotice(..)
    | client_message.LoginRequest(..)
    | client_message.GameHelloReply(..)
    | client_message.CharacterSelectStart(..)
    | client_message.RealmSelectStart(..)
    | client_message.ClientWrapper(..)
    | client_message.WorldMessage(..)
    | client_message.CreateCharacter(..)
    | client_message.CreateCharacterCarrier(..)
    | client_message.PlayCharacter(..)
    | client_message.DeleteCharacter(..)
    | client_message.RenameCharacter(..)
    | client_message.ChooseRealm(..)
    | client_message.ClientControlEchoed(..)
    | client_message.TerrainLoaded(..)
    | client_message.CampRequest(..)
    | client_message.CampFinished(..)
    | client_message.PlayerMovement(..)
    | client_message.WorldZoneChanged(..)
    | client_message.WorldEntryOptions(..)
    | client_message.MoveSpeedSetting(..)
    | client_message.ImpactSeverity(..)
    | client_message.FellBelowFloor(..)
    | client_message.CastAbility(..)
    | client_message.CastActivate(..)
    | client_message.ItemUse(..)
    | client_message.CastObjectiveAbility(..)
    | client_message.ClientActivateUnit(..)
    | client_message.AbilityHold(..)
    | client_message.Dash(..)
    | client_message.DashPress(..)
    | client_message.InnateIndexChosen(..)
    | client_message.CancelCast(..)
    | client_message.ClientSideInteractionResult(..)
    | client_message.ChooseResurrection(..)
    | client_message.WatchdogReport(..)
    | client_message.FrameTimeReport(..)
    | client_message.NetworkReport(..)
    | client_message.GraphicsReport(..)
    | client_message.StatisticEvent(..)
    | client_message.PreGameActivity(..)
    | client_message.ClientOption(..)
    | client_message.ScanbotRequest(..)
    | client_message.OwnAuctionsRequest(..)
    | client_message.OwnCommodityOrdersRequest(..)
    | client_message.CreddExchangeRequest(..)
    | client_message.TradeCancel(..)
    | client_message.InputKeySetRequest(..) ->
      Error(NotTheCharacters(message_id: client_message.message_id(message)))
  }
}

/// A sentence that says what the client sent that is refused, for the log.
pub fn describe(refusal refusal: Refusal) -> String {
  case refusal {
    NotDecoded(undecoded:) -> client_connection.describe_undecoded(undecoded:)
    NotTheCharacters(message_id:) ->
      frame.message_text(message_id:) <> " is not a message of the character"
  }
}
