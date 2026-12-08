//// What the friendship load tool's row reader makes of the frames a connection is read: an add
//// that the server answered is read, one it never answered is lost (the connection ended with
//// the answers unread), and a refusal is not an answer. The Design of the add's gate has the
//// pool end a connection whose ask it dropped with 0x036A and the reason 8.

import genesis_prime/data/message/disconnect_reason.{LostUserServer}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import load/load_friendship.{
  type Heard, type Read, Added, ChatAnswered, Closed, Disconnected, Ended, Other,
  Ponged, Refused, Retyped,
}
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
}
