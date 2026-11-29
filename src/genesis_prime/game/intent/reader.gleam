//// The one reader of a client message's bytes for the intent modules of the
//// link, the unit and the character (`genesis_prime/game/intent/link`, `unit`,
//// `character`), and the one list of who owns each message: the message its id
//// names, read by that message's own reader (`client_message.decode`), is given
//// to an owner only if the list names it. Each module maps the messages it owns
//// to its intents.

import genesis_prime/client_connection.{type Undecoded, Undecoded}
import genesis_prime/connection/frame
import genesis_prime/message/client_message.{type ClientMessage}

/// Who takes a message of the client.
pub type Owner {
  /// The link's own: the hello's reply, character select, the request to play,
  /// the carrier of the world's messages and the reports taken and dropped.
  Link
  /// The player's unit: what moves, camps, casts, dashes and chooses.
  Unit
  /// The player's character: chat, quests, items and the vendor.
  Character
  /// Read by the connection's wire before any intent: no intent module takes it.
  Wire
}

/// Why a body is not a message its owner takes.
pub type Refusal {
  /// A body the client's own reader would refuse.
  NotDecoded(undecoded: Undecoded)
  /// A message the owner does not take: another owner's, or none the client
  /// sends.
  NotTheOwners(owner: Owner, message_id: Int)
}

/// The owner of a message. Every message of the client is listed, so a message
/// added to the client's set is a compile error here until its owner is named.
pub fn owner_of(message message: ClientMessage) -> Owner {
  case message {
    client_message.GameHelloReply(..)
    | client_message.WorldMessage(..)
    | client_message.CharacterSelectStart(..)
    | client_message.CreateCharacterCarrier(..)
    | client_message.DeleteCharacter(..)
    | client_message.RenameCharacter(..)
    | client_message.PlayCharacter(..)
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
    | client_message.InputKeySetRequest(..) -> Link
    client_message.PlayerMovement(..)
    | client_message.WorldZoneChanged(..)
    | client_message.WorldEntryOptions(..)
    | client_message.MoveSpeedSetting(..)
    | client_message.TerrainLoaded(..)
    | client_message.ImpactSeverity(..)
    | client_message.FellBelowFloor(..)
    | client_message.ClientControlEchoed(..)
    | client_message.CampRequest(..)
    | client_message.CampFinished(..)
    | client_message.CastAbility(..)
    | client_message.AbilityHold(..)
    | client_message.CancelCast(..)
    | client_message.ClientSideInteractionResult(..)
    | client_message.CastActivate(..)
    | client_message.CastObjectiveAbility(..)
    | client_message.ClientActivateUnit(..)
    | client_message.ItemUse(..)
    | client_message.ChooseResurrection(..)
    | client_message.InnateIndexChosen(..)
    | client_message.Dash(..)
    | client_message.DashPress(..) -> Unit
    client_message.SendChatLine(..)
    | client_message.SendWhisper(..)
    | client_message.ReplayLevelUp(..)
    | client_message.ActionSetSave(..)
    | client_message.InteractionRequest(..)
    | client_message.DialogResponsesShown(..)
    | client_message.QuestAccept(..)
    | client_message.QuestRetry(..)
    | client_message.QuestAbandon(..)
    | client_message.QuestMention(..)
    | client_message.QuestTrack(..)
    | client_message.QuestIgnore(..)
    | client_message.QuestTurnIn(..)
    | client_message.ItemMove(..)
    | client_message.ItemSplit(..)
    | client_message.ItemDelete(..)
    | client_message.VendorPurchase(..)
    | client_message.VendorBuyback(..)
    | client_message.VendorSale(..)
    | client_message.VendorSellJunk(..) -> Character
    client_message.Ping(..)
    | client_message.Pong(..)
    | client_message.CloseNotice(..)
    | client_message.LoginRequest(..)
    | client_message.RealmSelectStart(..)
    | client_message.ClientWrapper(..)
    | client_message.CreateCharacter(..)
    | client_message.ChooseRealm(..) -> Wire
  }
}

/// The message the body holds when this owner takes it: read by the reader of
/// the message its id names, refused as the owner's own when the client's reader
/// refuses the body, and as not the owner's when the id is none the client sends
/// or the list names another owner.
pub fn read_by(
  owner owner: Owner,
  message_id message_id: Int,
  body body: BitArray,
) -> Result(ClientMessage, Refusal) {
  case client_message.decode(message_id:, body:) {
    Error(client_message.UnknownMessage(message_id:)) ->
      Error(NotTheOwners(owner:, message_id:))
    Error(client_message.Malformed(message_id:, error:)) ->
      Error(NotDecoded(Undecoded(message_id:, error:)))
    Ok(message) ->
      case owner_of(message:) == owner {
        True -> Ok(message)
        False -> Error(NotTheOwners(owner:, message_id:))
      }
  }
}

/// A sentence that says what the client sent that is refused, for the log.
pub fn describe(refusal refusal: Refusal) -> String {
  case refusal {
    NotDecoded(undecoded:) -> client_connection.describe_undecoded(undecoded:)
    NotTheOwners(owner:, message_id:) ->
      frame.message_text(message_id:)
      <> " is not a message of the "
      <> case owner {
        Link -> "link"
        Unit -> "unit"
        Character -> "character"
        Wire -> "wire"
      }
  }
}
