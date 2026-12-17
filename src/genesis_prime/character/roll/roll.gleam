//// The random roll a player asks for with the slash commands random and roll: the request's
//// range as the client allows it, the number drawn in it and the result message.
////
//// ```
//// 0x071B request ──► range (the client's own gate) ──► Draw one word ──► result
////                                                                          │
//// 0x071C result  ◄── the session's realm and character, the range, the number
//// ```
////
//// - `opcode.0x71b`, `0x14063f320`: the client sends a request only when the low bound is at most
////   the high bound (unsigned) and the high bound is below 0xf4241, so a request outside that is
////   one the client would not send, and the rule refuses it.
//// - `opcode.0x71c`, `0x14040aa40`: the result names the roller's realm and character, the
////   bounds and the number, and the client prints the roller's own name when the identity is the
////   player's. It does not check the number against the bounds.
//// - Guess (bezgelor draws the number on the server, both ends included): the server draws the
////   number, from a word of the connection's own random stream, so a replay of a seed rolls the
////   same numbers. The answer names the session's own realm and character whatever identity the
////   request holds, since the client sends zeros there.
//// - Gap: the result is written to the roller only. The client also prints the roll of a member
////   of the player's current group under the member's name (`0x14040aa40`), and the members of
////   the roller's group are not told, since groups are not built.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/random_roll_request.{type RandomRollRequest}
import genesis_prime/data/message/random_roll_result.{RandomRollResult}
import genesis_prime/platform/random
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import gleam/int

/// The most the high bound may be (`opcode.0x71b`: the client sends a high bound below 0xf4241).
pub const largest_max = 1_000_000

/// The bounds of a roll, both ends included.
pub type Range {
  Range(min: Int, max: Int)
}

/// Why the client would not have sent a request.
pub type Refusal {
  MinAboveMax(min: Int, max: Int)
  MaxOverLimit(max: Int)
}

/// The range of a request the client could have sent. The client compares the bounds as
/// unsigned numbers, which the codec's unsigned fields already are.
pub fn range(request request: RandomRollRequest) -> Result(Range, Refusal) {
  case request.min > request.max, request.max > largest_max {
    True, _ -> Error(MinAboveMax(min: request.min, max: request.max))
    False, True -> Error(MaxOverLimit(max: request.max))
    False, False -> Ok(Range(min: request.min, max: request.max))
  }
}

/// The number a 32-bit word gives in the range: the word's place among the 2^32 words, spread
/// over the range's `max - min + 1` numbers, so 0 gives the minimum and the highest word the
/// maximum.
pub fn result(range range: Range, word word: Int) -> Int {
  range.min + random.scaled(word:, count: range.max - range.min + 1)
}

/// The line that logs a refused request.
pub fn describe(refusal refusal: Refusal) -> String {
  case refusal {
    MinAboveMax(min:, max:) ->
      "a random roll of a low bound "
      <> int.to_string(min)
      <> " above its high bound "
      <> int.to_string(max)
      <> " is refused: the client does not send it"
    MaxOverLimit(max:) ->
      "a random roll of a high bound "
      <> int.to_string(max)
      <> " over "
      <> int.to_string(largest_max)
      <> " is refused: the client does not send it"
  }
}

/// The result message for the roller.
pub fn frame(
  realm realm: Int,
  character_id character_id: Int,
  range range: Range,
  result result: Int,
) -> Frame {
  Frame(
    message_id: random_roll_result.message_id,
    body: bit_stream.must(
      RandomRollResult(
        realm:,
        character_id:,
        min: range.min,
        max: range.max,
        result:,
      ),
      random_roll_result.encode,
    ),
  )
}
