//// The key binding actions of a scripted client: each encodes its message with the codec, sends
//// it as a world message, reads what the server wrote up to its pong
//// (`game_client.read_until_pong`), which is all it wrote before it took the ping, and gives the
//// key sets among it decoded as the client's reader reads them.

import bots/bot_frames
import bots/game_client.{type Game}
import genesis_prime/data/message/input_key_set.{type InputKeySet, InputKeySet}
import genesis_prime/data/message/input_key_set_request.{InputKeySetRequest}
import genesis_prime/data/message/input_key_set_select.{InputKeySetSelect}
import genesis_prime/data/message/key_binding.{type KeyBinding}
import genesis_prime/platform/socket/frame.{type Frame}

/// What the server wrote in answer to an action: every frame as it came, and the key sets (0x56F)
/// among them decoded in the order they came.
pub type Answer {
  Answer(frames: List(Frame), key_sets: List(InputKeySet))
}

/// Saves the bindings as the set `key_set_id` (0 for the account's, the character's own id for
/// the character's), as the client's key binding window sends them, and reads what the server
/// wrote up to its pong.
pub fn save(
  game game: Game,
  have have: BitArray,
  key_set_id key_set_id: Int,
  bindings bindings: List(KeyBinding),
) -> #(Answer, BitArray) {
  asked(
    game:,
    have:,
    message_id: input_key_set.message_id,
    encoded: input_key_set.encode(InputKeySet(bindings:, key_set_id:)),
  )
}

/// Asks for the set `key_set_id` and reads what the server wrote up to its pong.
pub fn request(
  game game: Game,
  have have: BitArray,
  key_set_id key_set_id: Int,
) -> #(Answer, BitArray) {
  asked(
    game:,
    have:,
    message_id: input_key_set_request.message_id,
    encoded: input_key_set_request.encode(InputKeySetRequest(key_set_id:)),
  )
}

/// Chooses the kind of set the client uses (3 account, 4 character) and reads what the server
/// wrote up to its pong.
pub fn select(
  game game: Game,
  have have: BitArray,
  kind kind: Int,
) -> #(Answer, BitArray) {
  asked(
    game:,
    have:,
    message_id: input_key_set_select.message_id,
    encoded: input_key_set_select.encode(InputKeySetSelect(kind:)),
  )
}

/// Sends the encoded message as a world message and reads what the server wrote up to its pong.
fn asked(
  game game: Game,
  have have: BitArray,
  message_id message_id: Int,
  encoded encoded: Result(BitArray, error),
) -> #(Answer, BitArray) {
  game_client.send_encoded(game:, message_id:, encoded:)
  let #(frames, have) = game_client.read_until_pong(game:, have:, number: 1)
  #(
    Answer(
      frames:,
      key_sets: bot_frames.decoded(
        frames,
        input_key_set.message_id,
        input_key_set.decode,
      ),
    ),
    have,
  )
}
