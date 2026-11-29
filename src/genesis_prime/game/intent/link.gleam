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

import genesis_prime/client_connection.{type Undecoded}
import genesis_prime/connection/frame.{type FrameError}
import genesis_prime/game/dropped
import genesis_prime/message/create_character.{type CreateCharacter}
import genesis_prime/message/delete_character.{type DeleteCharacter}
import genesis_prime/message/game_hello_reply.{type GameHelloReply}
import genesis_prime/message/play_character.{type PlayCharacter}
import genesis_prime/message/rename_character.{type RenameCharacter}
import genesis_prime/message/world_message.{type WorldMessage}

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

/// The intent a body holds, read by the reader of the message its id names.
pub fn decode(
  message_id message_id: Int,
  body body: BitArray,
) -> Result(Intent, Refusal) {
  todo as "stub"
}

/// A sentence that says what the client sent that is refused, for the log.
pub fn describe(refusal refusal: Refusal) -> String {
  todo as "stub"
}
