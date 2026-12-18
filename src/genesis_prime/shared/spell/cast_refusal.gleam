//// The 0x07FC that refuses a cast the client numbered, written by the cast rule for a press it
//// refuses and by the character for a rapid transport it cannot pay at the last go.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/spell_cast_refused.{SpellCastRefused}
import genesis_prime/platform/socket/frame.{type Frame, Frame}

/// The 0x07FC that refuses the cast the client numbered `client_cast_id` of the spell with
/// `result`.
pub fn frame(
  client_cast_id client_cast_id: Int,
  spell4_id spell4_id: Int,
  result result: cast_result.CastResult,
) -> Frame {
  let body =
    bit_stream.must(
      SpellCastRefused(client_cast_id:, spell4_id:, result:),
      spell_cast_refused.encode,
    )
  Frame(message_id: spell_cast_refused.message_id, body:)
}
