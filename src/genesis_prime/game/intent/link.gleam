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

import genesis_prime/client_connection
import genesis_prime/connection/frame.{type FrameError}
import genesis_prime/game/dropped
import genesis_prime/game/intent/reader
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
  /// The shared reader's refusal: a body the client's own reader would refuse,
  /// or a message that is not the link's.
  Unread(refusal: reader.Refusal)
  /// A 0x025C that holds no whole frame.
  CarrierHoldsNoFrame(error: FrameError)
  /// A 0x025C that holds another message than 0x025B.
  CarrierHolds(message_id: Int)
}

/// The intent a body holds, read by the reader of the message its id names
/// (`client_message.decode`). A 0x025C is read to the 0x025B inside it.
pub fn decode(
  message_id message_id: Int,
  body body: BitArray,
) -> Result(Intent, Refusal) {
  use message <- result.try(
    reader.read_by(owner: reader.Link, message_id:, body:)
    |> result.map_error(Unread),
  )
  intent_of(message:)
}

/// The intent of a message this owner's shared list names (`reader.owner_of`),
/// or the refusal for any other: a message the list gives this owner and this
/// case does not name is refused here, and the owners' tests read every one.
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
    other ->
      Error(
        Unread(reader.NotTheOwners(
          owner: reader.Link,
          message_id: client_message.message_id(other),
        )),
      )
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
  |> result.map_error(fn(undecoded) { Unread(reader.NotDecoded(undecoded:)) })
  |> result.map(fn(request) { CharacterCreateAsked(request:) })
}

/// A sentence that says what the client sent that is refused, for the log.
pub fn describe(refusal refusal: Refusal) -> String {
  case refusal {
    Unread(refusal:) -> reader.describe(refusal:)
    CarrierHoldsNoFrame(error:) ->
      "0x025C holds no whole frame: " <> frame.describe(error)
    CarrierHolds(message_id:) ->
      "0x025C holds " <> frame.message_text(message_id:) <> ", not 0x025B"
  }
}
