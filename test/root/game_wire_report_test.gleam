//// A bug report and a suggestion from a bot on the real tree, over real sockets: the cipher, the
//// 0x038C wrapper at kind 11, the connection, the character and the store. Expected values come
//// from these places.
//// - `opcode.0x830`, `opcode.0x833`: the client sends a bug report with a subcategory, a unit id,
////   a quest id and a text, and a suggestion with a text, and expects no answer to either.
//// - `priv/migrations/0094_support_report.sql`: the rows the table holds.
//// - The server's choices (`genesis_prime/character/support/report`): a number the client sent
////   as 0 is stored absent, and a text over 500 UTF-16 units is refused and stored as nothing.

import bots/game_client
import bots/report_bot
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import pog
import support/driven_time
import support/event_wait
import support/game_wire_support.{new_player_at_level, send_play}
import support/login_support
import support/support_report_store_support as db
import tools/owned_test

// Whole server: bug report: no layer below holds the sockets, the 0x038C wrapper and the connection that takes the message to the character, which asks the store whose row is the result
pub fn bug_report_whole_server_test() -> Nil {
  use <- owned_test.run(60_000)
  let started = login_support.start(time: driven_time.new())
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character_id) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Ab Cd",
      class_id: 4,
      level: 1,
    )
  send_play(game:, character_id:)
  let #(_burst, have) = game_client.read_entry_kept(game:, have: <<>>)
  // A text over 500 units is refused and a refused report is stored as nothing. It goes first,
  // and the character takes the messages in order, so the two rows that follow prove the refusal
  // wrote none.
  let #(frames, have) =
    report_bot.suggest(game:, have:, text: string.repeat("a", 501))
  assert frames == [] as "a refused suggestion is answered by nothing too"
  let #(frames, have) =
    report_bot.report_bug(
      game:,
      have:,
      subcategory_id: 7,
      unit_id: 0,
      quest_id: 88,
      description: "The door does not open",
    )
  assert frames == [] as "opcode.0x830: a bug report is answered by nothing"
  let #(frames, _have) = report_bot.suggest(game:, have:, text: "More benches")
  assert frames == [] as "opcode.0x833: a suggestion is answered by nothing"
  event_wait.until("the two reports are stored", fn() {
    list.length(db.rows(pool:)) == 2
  })
  let assert [bug, suggestion] = db.rows(pool:)
  assert bug.kind == "bug"
    && bug.character_id == Some(character_id)
    && bug.subcategory_id == Some(7)
    && bug.unit_id == None
    && bug.quest_id == Some(88)
    && bug.text == "The door does not open"
    as "opcode.0x830: the row holds the category and the numbers the client sent, 0 as absent"
  assert suggestion.kind == "suggestion"
    && suggestion.character_id == Some(character_id)
    && suggestion.subcategory_id == None
    && suggestion.text == "More benches"
    as "opcode.0x833: the row holds the text"
  game_client.close(game:)
  login_support.stop(started)
}
