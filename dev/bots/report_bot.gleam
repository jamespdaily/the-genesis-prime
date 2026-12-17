//// The report actions of a scripted client: each encodes its message with the codec, sends it as
//// a world message and reads what the server wrote up to its pong (`game_client.read_until_pong`),
//// which is all it wrote before it took the ping. The client expects no answer to either.

import bots/game_client.{type Game}
import genesis_prime/data/message/bug_report.{BugReport}
import genesis_prime/data/message/suggestion.{Suggestion}
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/string

/// Sends a bug report of the subcategory, with the unit and the quest (0 for none) and the
/// description, and reads what the server wrote up to its pong.
pub fn report_bug(
  game game: Game,
  have have: BitArray,
  subcategory_id subcategory_id: Int,
  unit_id unit_id: Int,
  quest_id quest_id: Int,
  description description: String,
) -> #(List(Frame), BitArray) {
  asked(
    game:,
    have:,
    message_id: bug_report.message_id,
    encoded: bug_report.encode(BugReport(
      subcategory_id:,
      unit_id:,
      quest_id:,
      description:,
    )),
  )
}

/// Sends a suggestion of this text, and reads what the server wrote up to its pong.
pub fn suggest(
  game game: Game,
  have have: BitArray,
  text text: String,
) -> #(List(Frame), BitArray) {
  asked(
    game:,
    have:,
    message_id: suggestion.message_id,
    encoded: suggestion.encode(Suggestion(text:)),
  )
}

/// Sends the encoded message as a world message and reads what the server wrote up to its pong.
/// An encode that fails is the bot's own fault, which stops it.
fn asked(
  game game: Game,
  have have: BitArray,
  message_id message_id: Int,
  encoded encoded: Result(BitArray, error),
) -> #(List(Frame), BitArray) {
  let body = case encoded {
    Ok(body) -> body
    Error(error) ->
      panic as { "a report message encodes: " <> string.inspect(error) }
  }
  game_client.send_world(game:, message_id:, body:)
  game_client.read_until_pong(game:, have:, number: 1)
}
