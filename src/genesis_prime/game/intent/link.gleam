//// What the client asked of the connection itself, read from its bytes into
//// typed values: the link's messages (the hello's reply, 0x038C, character
//// select, the request to play, and the reports and requests taken and
//// dropped). The connection's rule takes these values and never the bytes.
////
//// ```
//// message id and body ─▶ decode ─▶ Intent
////                              └─▶ Refusal: a body the client's reader refuses,
////                                  a 0x025C that holds no 0x025B, or a message
////                                  that is not the link's
//// ```

import genesis_prime/client_connection.{type Undecoded, Undecoded}
import genesis_prime/connection/frame.{type FrameError}
import genesis_prime/game/dropped
import genesis_prime/message/client_message
import genesis_prime/message/create_character.{type CreateCharacter}
import genesis_prime/message/create_character_carrier.{
  type CreateCharacterCarrier,
}
import genesis_prime/message/delete_character.{type DeleteCharacter}
import genesis_prime/message/game_hello_reply.{type GameHelloReply}
import genesis_prime/message/play_character.{type PlayCharacter}
import genesis_prime/message/rename_character.{type RenameCharacter}
import genesis_prime/message/world_message.{type WorldMessage}
import gleam/bool
import gleam/result

/// A message the link takes, with what it says.
pub type Intent {
  /// 0x058F, the reply to the hello.
  HelloReplied(reply: GameHelloReply)
  /// 0x038C, which carries the frame of every message in the world.
  WorldCarried(carried: WorldMessage)
  /// 0x07E0, the start of character select.
  CharacterListAsked
  /// 0x025C, which carries a 0x025B.
  CharacterCreateAsked(request: CreateCharacter)
  /// 0x0352.
  CharacterDeleteAsked(request: DeleteCharacter)
  /// 0x0786.
  CharacterRenameAsked(request: RenameCharacter)
  /// 0x07DD, the request to play a character.
  PlayAsked(request: PlayCharacter)
  /// A report or request that is taken and dropped.
  Dropped(report: dropped.Report)
}

/// Why a body is not an intent of the link.
pub type Refusal {
  /// A body the client's own reader would refuse.
  NotDecoded(undecoded: Undecoded)
  /// A 0x025C that holds no whole frame.
  CarrierHoldsNoFrame(error: FrameError)
  /// A 0x025C that holds another message than 0x025B.
  CarrierHolds(message_id: Int)
  /// A message the link does not take: another owner's, or none the client
  /// sends.
  NotTheLinks(message_id: Int)
}

/// The intent a body holds, read by the reader of the message its id names
/// (`client_message.decode`). A 0x025C is read to the 0x025B inside it.
pub fn decode(
  message_id message_id: Int,
  body body: BitArray,
) -> Result(Intent, Refusal) {
  case client_message.decode(message_id:, body:) {
    Error(client_message.UnknownMessage(message_id:)) ->
      Error(NotTheLinks(message_id:))
    Error(client_message.Malformed(message_id:, error:)) ->
      Error(NotDecoded(Undecoded(message_id:, error:)))
    Ok(message) -> intent_of(message:)
  }
}

/// The intent of a message that decoded, or the refusal when the link does not
/// take it. The messages of the other owners are listed, so a message added to
/// the client's set is a compile error here until its owner is named.
fn intent_of(
  message message: client_message.ClientMessage,
) -> Result(Intent, Refusal) {
  case message {
    client_message.GameHelloReply(message: reply) -> Ok(HelloReplied(reply:))
    client_message.WorldMessage(message: carried) -> Ok(WorldCarried(carried:))
    client_message.CharacterSelectStart(..) -> Ok(CharacterListAsked)
    client_message.CreateCharacterCarrier(message: carrier) ->
      create_asked(carrier:)
    client_message.DeleteCharacter(message: request) ->
      Ok(CharacterDeleteAsked(request:))
    client_message.RenameCharacter(message: request) ->
      Ok(CharacterRenameAsked(request:))
    client_message.PlayCharacter(message: request) -> Ok(PlayAsked(request:))
    client_message.WatchdogReport(message: report) ->
      Ok(Dropped(dropped.Watchdog(report:)))
    client_message.FrameTimeReport(message: report) ->
      Ok(Dropped(dropped.FrameTime(report:)))
    client_message.NetworkReport(message: report) ->
      Ok(Dropped(dropped.Network(report:)))
    client_message.GraphicsReport(message: report) ->
      Ok(Dropped(dropped.Graphics(report:)))
    client_message.StatisticEvent(message: event) ->
      Ok(Dropped(dropped.Statistic(event:)))
    client_message.PreGameActivity(message: activity) ->
      Ok(Dropped(dropped.PreGame(activity:)))
    client_message.ClientOption(message: option) ->
      Ok(Dropped(dropped.Setting(option:)))
    client_message.ScanbotRequest(message: request) ->
      Ok(Dropped(dropped.Scanbot(request:)))
    client_message.OwnAuctionsRequest(message: request) ->
      Ok(Dropped(dropped.OwnAuctions(request:)))
    client_message.OwnCommodityOrdersRequest(message: request) ->
      Ok(Dropped(dropped.OwnCommodityOrders(request:)))
    client_message.CreddExchangeRequest(message: request) ->
      Ok(Dropped(dropped.CreddExchange(request:)))
    client_message.TradeCancel(message: cancel) ->
      Ok(Dropped(dropped.Trade(cancel:)))
    client_message.InputKeySetRequest(message: request) ->
      Ok(Dropped(dropped.InputKeySet(request:)))
    client_message.Ping(..)
    | client_message.Pong(..)
    | client_message.CloseNotice(..)
    | client_message.LoginRequest(..)
    | client_message.RealmSelectStart(..)
    | client_message.ClientWrapper(..)
    | client_message.CreateCharacter(..)
    | client_message.ChooseRealm(..)
    | client_message.QuestAccept(..)
    | client_message.QuestTurnIn(..)
    | client_message.QuestRetry(..)
    | client_message.QuestAbandon(..)
    | client_message.QuestMention(..)
    | client_message.QuestIgnore(..)
    | client_message.QuestTrack(..)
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
    | client_message.SendChatLine(..)
    | client_message.SendWhisper(..)
    | client_message.CastAbility(..)
    | client_message.CastActivate(..)
    | client_message.ItemUse(..)
    | client_message.CastObjectiveAbility(..)
    | client_message.ClientActivateUnit(..)
    | client_message.AbilityHold(..)
    | client_message.ItemMove(..)
    | client_message.ItemSplit(..)
    | client_message.ItemDelete(..)
    | client_message.ActionSetSave(..)
    | client_message.Dash(..)
    | client_message.DashPress(..)
    | client_message.InnateIndexChosen(..)
    | client_message.ReplayLevelUp(..)
    | client_message.CancelCast(..)
    | client_message.ClientSideInteractionResult(..)
    | client_message.ChooseResurrection(..)
    | client_message.InteractionRequest(..)
    | client_message.DialogResponsesShown(..)
    | client_message.VendorPurchase(..)
    | client_message.VendorSale(..)
    | client_message.VendorBuyback(..)
    | client_message.VendorSellJunk(..) ->
      Error(NotTheLinks(message_id: client_message.message_id(message)))
  }
}

/// A 0x025C: the whole frame it carries must be a 0x025B, which is read.
fn create_asked(
  carrier carrier: CreateCharacterCarrier,
) -> Result(Intent, Refusal) {
  use whole <- result.try(
    frame.parse(carrier.inner_frame)
    |> result.map_error(CarrierHoldsNoFrame),
  )
  use <- bool.guard(
    whole.message_id != create_character.message_id,
    Error(CarrierHolds(message_id: whole.message_id)),
  )
  create_character.decode(whole.body)
  |> client_connection.decoded(message_id: create_character.message_id)
  |> result.map_error(NotDecoded)
  |> result.map(fn(request) { CharacterCreateAsked(request:) })
}

/// A sentence that says what the client sent that is refused, for the log.
pub fn describe(refusal refusal: Refusal) -> String {
  case refusal {
    NotDecoded(undecoded:) -> client_connection.describe_undecoded(undecoded:)
    CarrierHoldsNoFrame(error:) ->
      "0x025C holds no whole frame: " <> frame.describe(error)
    CarrierHolds(message_id:) ->
      "0x025C holds " <> frame.message_text(message_id:) <> ", not 0x025B"
    NotTheLinks(message_id:) ->
      frame.message_text(message_id:) <> " is not a message of the link"
  }
}
