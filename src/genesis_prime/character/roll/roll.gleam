//// The random roll a player asks for with the slash commands random and roll: a stub that
//// compiles and decides nothing.

import genesis_prime/data/message/random_roll_request.{type RandomRollRequest}
import genesis_prime/platform/socket/frame.{type Frame, Frame}

/// The most the high bound may be.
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

pub fn range(request request: RandomRollRequest) -> Result(Range, Refusal) {
  Ok(Range(min: request.min, max: request.max))
}

pub fn result(range _range: Range, word _word: Int) -> Int {
  0
}

pub fn describe(refusal _refusal: Refusal) -> String {
  ""
}

pub fn frame(
  realm _realm: Int,
  character_id _character_id: Int,
  range _range: Range,
  result _result: Int,
) -> Frame {
  Frame(message_id: 0, body: <<>>)
}
