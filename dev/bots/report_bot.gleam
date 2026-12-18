//// The report actions of a scripted client: each encodes its message with the codec, sends it as
//// a world message and reads what the server wrote up to its pong (`game_client.read_until_pong`),
//// which is all it wrote before it took the ping. The client expects no answer to a report, but a
//// report about a player that asks to ignore the player is followed by the friendship frames of the
//// ignore entry.

import bots/game_client.{type Game}
import genesis_prime/data/message/bug_report.{BugReport}
import genesis_prime/data/message/player_report.{type PlayerReport}
import genesis_prime/data/message/suggestion.{Suggestion}
import genesis_prime/platform/socket/frame.{type Frame}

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
fn asked(
  game game: Game,
  have have: BitArray,
  message_id message_id: Int,
  encoded encoded: Result(BitArray, error),
) -> #(List(Frame), BitArray) {
  game_client.send_encoded(game:, message_id:, encoded:)
  game_client.read_until_pong(game:, have:, number: 1)
}

/// Sends the player report (0x06C5) and reads what the server wrote up to its pong.
pub fn report_player(
  game game: Game,
  have have: BitArray,
  report report: PlayerReport,
) -> #(List(Frame), BitArray) {
  asked(
    game:,
    have:,
    message_id: player_report.message_id,
    encoded: player_report.encode(report),
  )
}
