//// `/who` on the real tree, over real sockets, between bots that are in the world. Expected
//// values come from these places.
//// - `opcode.0x959`: the client's request holds its terms and group values; with none it is a
////   bare /who.
//// - `opcode.0x95a`: the answer holds one entry for each player listed and a result.
//// - Guesses (`shared/chat/who`): a player term lists the names that contain it, and the
////   results OK and Partial are 0 and 1.
//// - The tree's contract (`genesis_prime/root/server`): the who table lives under the who
////   supervisor, which ends alone, past its restart limit, without ending any connection.

import bots/game_client
import bots/group_bot
import genesis_prime/data/message/create_result
import genesis_prime/data/message/who_request.{WhoRequest}
import genesis_prime/data/message/who_response.{type WhoResponse}
import genesis_prime/data/message/who_term.{type WhoTerm}
import genesis_prime/data/message/who_term_player
import genesis_prime/platform/who_table
import gleam/erlang/process
import gleam/list
import root/ask_support
import support/connection_rule_support as support
import support/driven_time
import support/event_wait
import support/game_connection_support
import support/game_wire_support.{
  create_request, created_result, in_select, new_player, plays, start,
}
import support/login_support
import support/mailbox_support
import support/who_support
import tools/dashboard/dashboard_coverage_support
import tools/owned_test

/// The body of the client's /who with these terms and no 'or'.
fn who_body(terms: List(WhoTerm)) -> BitArray {
  let assert Ok(body) = who_request.encode(WhoRequest(terms:, group_values: []))
    as "the request encodes"
  body
}

/// The client's /who with these terms, and the server's answer to it.
fn who(
  game game: game_client.Game,
  have have: BitArray,
  terms terms: List(WhoTerm),
) -> #(WhoResponse, BitArray) {
  game_client.send_world(
    game:,
    message_id: who_request.message_id,
    body: who_body(terms),
  )
  group_bot.await(
    game:,
    have:,
    message_id: who_response.message_id,
    decode: who_response.decode,
  )
}

fn player_named(text: String) -> WhoTerm {
  who_term.Player(who_term_player.WhoTermPlayer(text:))
}

fn names(answer: WhoResponse) -> List(String) {
  list.map(answer.entries, fn(entry) { entry.name })
}

/// Waits until the who table holds `count` rows: the index writes a row after the player's
/// entry or camp, on its own.
fn rows_held(started started: login_support.Started, count count: Int) -> Nil {
  event_wait.until("the who table to hold the players' rows", fn() {
    case who_support.rows(started.settings.who.table) {
      Ok(rows) -> list.length(rows) == count
      Error(who_table.TableGone) -> False
    }
  })
}

/// A player of its own account, its character in the world.
fn player_in_world(
  started started: login_support.Started,
  number number: Int,
  name name: String,
) -> #(game_client.Game, BitArray) {
  let #(game, character_id) =
    new_player(started:, number:, character_name: name)
  #(game, plays(game:, character_id:))
}

// Whole server: the client's /who is a flow of its own, from the bytes of the request through the connection, the index that wrote each row on the entry and the camp, and the table, to the bytes of the answer
pub fn a_player_finds_another_with_who_and_a_camp_removes_them_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let #(started, port, account) = start(time:)
  let found = in_select(started:, port:, account:)
  game_client.send_create(game: found, body: create_request("Zed Qu"))
  let created = created_result(found)
  assert created.result == create_result.CreateOk
  let found_have = plays(game: found, character_id: created.character_id)
  let #(asker, have) = player_in_world(started:, number: 2, name: "Ab Cd")
  rows_held(started:, count: 2)
  let #(answer, have) = who(game: asker, have:, terms: [player_named("zed")])
  assert names(answer) == ["Zed Qu"]
  assert answer.result == 0

  // The camp takes the player off the list.
  game_client.send_world(game: found, message_id: 0x00BF, body: <<1>>)
  let #(_, found_have) =
    game_client.read_message(game: found, have: found_have, message_id: 0x0092)
  game_client.send_world(game: found, message_id: 0x00C0, body: <<>>)
  let #(_, _) =
    game_client.read_message(game: found, have: found_have, message_id: 0x0594)
  rows_held(started:, count: 1)
  let #(answer, have) = who(game: asker, have:, terms: [player_named("zed")])
  assert names(answer) == []
  assert answer.result == 0

  // A second login puts the player on it again.
  game_client.close(game: found)
  let again = in_select(started:, port:, account:)
  let _have = plays(game: again, character_id: created.character_id)
  rows_held(started:, count: 2)
  let #(answer, _) = who(game: asker, have:, terms: [player_named("zed")])
  assert names(answer) == ["Zed Qu"]
}

// Whole server: the who list's supervisor and the game's connections are siblings of one tree, and only the tree shows that the end of the first, over its limit, ends none of the others and blocks no later login
pub fn a_crash_of_who_index_keeps_every_connection_in_the_world_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let #(started, _, _) = start(time:)
  let #(first, first_have) = player_in_world(started:, number: 2, name: "Ab Cd")
  let #(second, second_have) =
    player_in_world(started:, number: 3, name: "Zed Qu")
  rows_held(started:, count: 2)
  let index = started.settings.who.index
  let old = dashboard_coverage_support.holder(index)
  process.kill(old)
  let _new = ask_support.await_new_pid(name: index, not: old)
  let #(answer, first_have) = who(game: first, have: first_have, terms: [])
  assert list.length(answer.entries) == 2 as "the table kept the rows"
  // Five restarts in a minute are allowed, and the sixth end of the index ends the who
  // supervisor.
  list.each([2, 3, 4, 5], fn(_) {
    let old = dashboard_coverage_support.holder(index)
    process.kill(old)
    let _new = ask_support.await_new_pid(name: index, not: old)
    Nil
  })
  process.kill(dashboard_coverage_support.holder(index))
  event_wait.until("the who supervisor to end with its table", fn() {
    process.named(started.settings.who.table) == Error(Nil)
  })
  let #(third, third_have) = player_in_world(started:, number: 4, name: "Ef Gh")
  list.each(
    [#(first, first_have), #(second, second_have), #(third, third_have)],
    fn(player) {
      let #(game, have) = player
      let #(answer, _) = who(game:, have:, terms: [])
      assert answer.entries == []
      assert answer.result == 1 as "Partial: there is no table"
    },
  )
}

// Whole server: the claim is that the connection reads the real table with the who processes held, which only the running tree with its own processes shows
pub fn a_who_asks_no_who_process_test() -> Nil {
  use <- owned_test.run(60_000)
  // Before the player is in the world the request is not handled.
  let #(_, unhandled) =
    game_connection_support.read(
      state: game_connection_support.in_select(),
      bytes: game_connection_support.world_message(
        message_id: who_request.message_id,
        body: who_body([]),
      ),
    )
  assert list.length(support.unhandled_ids(unhandled)) == 1
  let time = driven_time.new()
  let #(started, _, _) = start(time:)
  let #(game, have) = player_in_world(started:, number: 2, name: "Ab Cd")
  rows_held(started:, count: 1)
  let index = dashboard_coverage_support.holder(started.settings.who.index)
  let table = dashboard_coverage_support.holder(started.settings.who.table)
  assert ask_support.suspend_process(index)
  assert ask_support.suspend_process(table)
  let #(answer, _) = who(game:, have:, terms: [])
  assert list.length(answer.entries) == 1
  // A suspended process takes nothing, so a message sent to it would stay here.
  event_wait.until("nothing to wait for the index or the table", fn() {
    mailbox_support.queued(index) == 0 && mailbox_support.queued(table) == 0
  })
  assert ask_support.resume_process(table)
  assert ask_support.resume_process(index)
}
