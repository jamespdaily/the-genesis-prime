//// What the client asked of the connection itself, read from its bytes into
//// typed values: the link's messages (the hello's reply, 0x038C, character
//// select, the request to play, and the reports and requests taken and
//// dropped). The connection's rule takes these values and never the bytes.
////
//// The values are made by `genesis_prime/connection/intent`, which reads a message's
//// bytes and holds the one list of who takes each message.

import genesis_prime/data/message/create_character.{type CreateCharacter}
import genesis_prime/data/message/create_character_carrier.{
  type CreateCharacterCarrier,
}
import genesis_prime/data/message/delete_character.{type DeleteCharacter}
import genesis_prime/data/message/game_hello_reply.{type GameHelloReply}
import genesis_prime/data/message/play_character.{type PlayCharacter}
import genesis_prime/data/message/rename_character.{type RenameCharacter}
import genesis_prime/data/message/world_message.{type WorldMessage}
import genesis_prime/link/dropped
import genesis_prime/link/intent/reader
import genesis_prime/platform/socket/client_refusal
import genesis_prime/platform/socket/frame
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

/// A 0x025C: the whole frame it carries must be a 0x025B, which is read.
pub fn create_asked(
  carrier carrier: CreateCharacterCarrier,
) -> Result(Intent, reader.Refusal) {
  use whole <- result.try(
    frame.parse(carrier.inner_frame)
    |> result.map_error(reader.CarrierHoldsNoFrame),
  )
  use <- bool.guard(
    whole.message_id != create_character.message_id,
    Error(reader.CarrierHolds(message_id: whole.message_id)),
  )
  create_character.decode(whole.body)
  |> client_refusal.decoded(message_id: create_character.message_id)
  |> result.map_error(fn(undecoded) { reader.NotDecoded(undecoded:) })
  |> result.map(fn(request) { CharacterCreateAsked(request:) })
}
