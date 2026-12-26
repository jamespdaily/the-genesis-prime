//// A player report from a bot on the real tree, over real sockets: the cipher, the 0x038C wrapper
//// at kind 11, the connection, the character and the store. Expected values come from these
//// places.
//// - `opcode.0x6c5`: the client sends the reported character's identity, a reason, a source, a
////   text, a context and the ignore bit, and expects no answer; it adds no ignore entry itself, so
////   the entry the bit asks for is the server's part, told as an ignore added by identity is
////   (`opcode.0x3b5`: a 0x03B5 with the other character's id and the type 1, Ignore).
//// - `priv/migrations/0096_support_report_player.sql`: the rows the table holds.
//// - The server's choices (`genesis_prime/character/support/report`): a report of a character
////   that does not exist is refused and stored as nothing, and a context of 0 is stored absent.

import bots/friend_bot
import bots/game_client
import bots/report_bot
import genesis_prime/data/message/float32
import genesis_prime/data/message/player_report.{PlayerReport}
import gleam/list
import gleam/option.{None, Some}
import platform/store/account_store_support
import pog
import support/driven_time
import support/event_wait
import support/game_wire_support.{new_player_at_level, send_play}
import support/login_support
import support/support_report_store_support as db
import tools/owned_test

/// The ignore type of a friendship entry (`lua.FriendshipLib.CharacterFriendshipType`).
const ignore_type = 1

// Whole server: player report: no layer below holds the sockets, the 0x038C wrapper and the connection that takes the message to the character, which asks the store whose rows are the report and the ignore entry
pub fn player_report_whole_server_test() -> Nil {
  use <- owned_test.run(60_000)
  let started = login_support.start(time: driven_time.new())
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let realm_id = started.settings.game.settings().realm_id
  let #(game, mine) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Ab Cd",
      class_id: 4,
      level: 1,
    )
  let #(other_game, theirs) =
    new_player_at_level(
      started:,
      number: 2,
      character_name: "Ef Gh",
      class_id: 4,
      level: 1,
    )
  send_play(game:, character_id: mine)
  let #(_burst, have) = game_client.read_entry_kept(game:, have: <<>>)
  // A report of a character that does not exist is refused and stored as nothing. It goes first,
  // and the character takes the messages in order, so the row that follows proves the refusal
  // wrote none.
  let #(frames, have) =
    report_bot.report_player(
      game:,
      have:,
      report: PlayerReport(
        realm_id:,
        character_id: theirs + 1000,
        reason: 0,
        source: 0,
        text: "Nobody Here",
        context_id: 0,
        days_from_now: 0,
        ignore_permanently: 0,
      ),
    )
  assert frames == [] as "opcode.0x6c5: a refused report is answered by nothing"
  // The stock window's name box sends the identity zero and the typed name (`0x1407058b0`): a name
  // no character has is refused, and a name a character has is saved about that character.
  let #(frames, have) =
    report_bot.report_player(
      game:,
      have:,
      report: PlayerReport(
        realm_id: 0,
        character_id: 0,
        reason: 1,
        source: 0,
        text: "Nobody Here",
        context_id: 0,
        days_from_now: 0,
        ignore_permanently: 0,
      ),
    )
  assert frames == []
    as "opcode.0x6c5: a typed name no character has is refused"
  let #(frames, have) =
    report_bot.report_player(
      game:,
      have:,
      report: PlayerReport(
        realm_id: 0,
        character_id: 0,
        reason: 1,
        source: 0,
        text: "Ef Gh",
        context_id: 0,
        days_from_now: 0,
        ignore_permanently: 0,
      ),
    )
  assert frames == [] as "opcode.0x6c5: a report is answered by nothing"
  // A report of a unit with the ignore bit: the row is saved, and the client is told of the entry.
  let #(frames, _have) =
    report_bot.report_player(
      game:,
      have:,
      report: PlayerReport(
        realm_id:,
        character_id: theirs,
        reason: 1,
        source: 4,
        text: "",
        context_id: 77,
        days_from_now: float32.to_bits(-0.5),
        ignore_permanently: 1,
      ),
    )
  let told = friend_bot.answer_in(frames:)
  let assert [entry] = told.added
    as "opcode.0x6c5: the ignore bit is told as an added entry"
  assert entry.character_id == theirs && entry.friendship_type == ignore_type
    as "opcode.0x3b5: the entry ignores the reported character"
  event_wait.until("the report is stored", fn() {
    list.length(db.player_rows(pool:)) == 2
  })
  let assert [typed, row] = db.player_rows(pool:)
  assert typed.reported_character_id == Some(theirs)
    && typed.source == 0
    && typed.reason == 1
    && typed.unit_id == None
    && typed.text == "Ef Gh"
    as "opcode.0x6c5: the report by typed name holds the character the name finds, and the name as its text"
  assert row.character_id == Some(mine)
    && row.reported_character_id == Some(theirs)
    && row.reason == 1
    && row.source == 4
    && row.unit_id == Some(77)
    && row.days_from_now == -0.5
    && row.ignore_permanently
    && row.text == ""
    as "opcode.0x6c5: the row holds the reporter, the reported character and the values the client sent, the unit as the context"
  assert account_store_support.friendships_of(pool:, character_id: mine)
    |> list.map(fn(held) { #(held.other_character_id, held.friendship_type) })
    == [#(theirs, ignore_type)]
    as "the store holds the ignore entry of the reporter"
  game_client.close(game: other_game)
  game_client.close(game:)
  login_support.stop(started)
}
