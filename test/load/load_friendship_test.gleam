//// What the friendship load tool's row reader makes of the frames a connection is read: an add
//// that the server answered is read, one it never answered is lost (the connection ended with
//// the answers unread), and a refusal is not an answer. The Design of the add's gate has the
//// pool end a connection whose ask it dropped with 0x036A and the reason 8. The judged count
//// takes the answers of the connections that were not closed or disconnected, and row 4's ask
//// ends with a close the server makes instead of stopping the tool.

import bots/friend_bot
import bots/game_client
import bots/login_client
import bots/socket_read
import genesis_prime/data/message/disconnect_reason.{LostUserServer}
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import load/load_friendship.{
  type Burst, type Heard, type Read, Added, Burst, ChatAnswered, Closed,
  Disconnected, Ended, Other, Ponged, Refused, Removed, Retyped, TimedOut,
}
import support/frame_peer
import tools/owned_test

/// What a burst has read after `reads`, in order.
fn heard_after(reads reads: List(Read)) -> Heard {
  list.fold(reads, load_friendship.nothing_heard(), fn(heard, read) {
    load_friendship.take(heard:, read:)
  })
}

/// `count` answers, the first read at 1 ms and each next a millisecond after.
fn answers(count count: Int) -> List(Read) {
  int.range(from: count, to: 0, with: [], run: list.prepend)
  |> list.map(fn(at_ms) { Added(at_ms:) })
}

pub fn a_connection_that_ends_before_its_100th_answer_counts_each_unread_answer_as_lost_test() -> Nil {
  use <- owned_test.run(5000)
  let rows = [
    #("100 answers and no end", answers(count: 100), 100, 0, None),
    #(
      "60 answers, then the socket closes",
      list.append(answers(count: 60), [Ended(by: Closed(why: "closed"))]),
      60,
      40,
      Some(Closed(why: "closed")),
    ),
    #(
      "60 answers, then 0x036A with the reason 8",
      list.append(answers(count: 60), [
        Ended(by: Disconnected(reason: LostUserServer)),
      ]),
      60,
      40,
      Some(Disconnected(reason: LostUserServer)),
    ),
    #(
      "a refusal settles its ask without being an answer",
      [Refused(at_ms: 5, result: 21)],
      0,
      99,
      None,
    ),
    #(
      "a retype settles its ask without being an answer",
      [Retyped(at_ms: 5)],
      0,
      99,
      None,
    ),
    #(
      "a removal settles its ask without being an answer",
      [Removed(at_ms: 5)],
      0,
      99,
      None,
    ),
    #(
      "the pong, the chat line and other frames settle no ask",
      [Ponged(at_ms: 4), ChatAnswered(at_ms: 5), Other],
      0,
      100,
      None,
    ),
  ]
  list.each(rows, fn(row) {
    let #(what, reads, answered, lost, ended) = row
    let heard = heard_after(reads:)
    assert list.length(heard.answers) == answered as what
    assert load_friendship.lost(heard:, asked: 100) == lost as what
    assert heard.ended == ended as what
  })
  let refused = heard_after(reads: [Refused(at_ms: 5, result: 21)])
  assert refused.refused == [21] as "the refusal is kept with its result number"
  let retyped = heard_after(reads: [Retyped(at_ms: 5)])
  assert retyped.retyped == 1 as "the retype is counted"
  let removed = heard_after(reads: [Removed(at_ms: 5)])
  assert removed.removed == 1 as "the removal is counted"
}

/// A connection that sent 100 asks and read `reads`.
fn burst_of(reads reads: List(Read)) -> Burst {
  Burst(
    login_name: "load-1",
    heard: heard_after(reads:),
    asked: 100,
    write_ms: 0,
    ping_sent_ms: None,
    chat_sent_ms: None,
  )
}

pub fn the_judged_count_takes_the_answers_of_a_connection_unless_it_closed_or_was_disconnected_test() -> Nil {
  use <- owned_test.run(5000)
  let closed = Ended(by: Closed(why: "closed"))
  let disconnected = Ended(by: Disconnected(reason: LostUserServer))
  let timed_out = Ended(by: TimedOut(after_ms: 30_000))
  let rows = [
    #("100 answers and no end", answers(count: 100), 100),
    #(
      "60 answers, then the socket closes",
      list.append(answers(count: 60), [closed]),
      0,
    ),
    #(
      "60 answers, then 0x036A with the reason 8",
      list.append(answers(count: 60), [disconnected]),
      0,
    ),
    #(
      "a refusal is not an answer",
      [Refused(at_ms: 5, result: 21), Refused(at_ms: 6, result: 21)],
      0,
    ),
    #("a retype is not an answer", [Retyped(at_ms: 5)], 0),
    #(
      "100 answers, then a read that timed out (the ping or the chat line was late)",
      list.append(answers(count: 100), [timed_out]),
      100,
    ),
    #(
      "60 answers, then a read that timed out",
      list.append(answers(count: 60), [timed_out]),
      60,
    ),
  ]
  list.each(rows, fn(row) {
    let #(what, reads, counted) = row
    assert load_friendship.answered_on_open(bursts: [burst_of(reads:)])
      == counted
      as what
  })
  assert load_friendship.answered_on_open(bursts: [
      burst_of(reads: answers(count: 100)),
      burst_of(reads: list.append(answers(count: 60), [closed])),
      burst_of(reads: list.append(answers(count: 60), [timed_out])),
    ])
    == 160
    as "the closed connection's answers are dropped, the open one's and the timed out one's are summed"
}

pub fn a_connection_the_server_closes_while_row_four_waits_for_its_ask_ends_the_ask_with_the_close_test() -> Nil {
  use <- owned_test.run(5000)
  let #(listener, port) = frame_peer.listen()
  // A server that takes the connection and ends it at once: the process that took it ends,
  // and the socket it owns closes with it.
  let _acceptor =
    process.spawn(fn() {
      let _connection = frame_peer.accept(listener)
      Nil
    })
  let game =
    game_client.new(
      socket: login_client.connect(port),
      cipher: game_client.session_cipher(session_key: <<1:128>>),
      limit: socket_read.Open,
    )
  let #(heard, _have) =
    load_friendship.ask_once(
      game:,
      have: <<>>,
      asking: friend_bot.add_message(
        name: "Aaaaa Load",
        realm_name: "",
        friendship_type: 1,
        note: "",
      ),
    )
  let ended_by_a_close = case heard.ended {
    Some(Closed(_)) -> True
    _ -> False
  }
  assert ended_by_a_close as "the ask ends with the close the server made"
  assert load_friendship.settled(heard:) == 0 as "no answer was read"
  game_client.close(game:)
}
