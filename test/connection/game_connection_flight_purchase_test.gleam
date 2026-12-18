//// The game connection's rule (`genesis_prime/connection/connection`) on the flight purchase
//// request (0x00FF). Expected values come from these places.
//// - `opcode.0xff`, `0x140089490`: the body is a count of 32 bits, then that many TaxiRoute ids
////   of 32 bits each; a body that ends inside the count or inside an id is one the client's
////   reader refuses, and a refused frame ends the connection with the place saved first when a
////   player is in the world (`state.end_with`).
//// - `connection.gleam` header: an id with no row at the stage is logged unhandled and the
////   connection goes on, so a whole body of 0xff is taken only when the connection has a row.

import genesis_prime/connection/connection as game_connection
import genesis_prime/platform/step/step
import gleam/list
import gleam/option.{None}
import support/connection_rule_support as rule_support
import support/game_connection_support as support
import support/message_support
import tools/owned_test

const message_id = 0x00FF

pub fn flight_purchase_truncated_body_ends_connection_test() -> Nil {
  use <- owned_test.run(60_000)
  assert list.contains(game_connection.taken_message_ids(), message_id)
    as "0x00FF has a row: the connection takes the frame"
  // A request of two routes: the count of 2, then the ids 7 and 9.
  let whole = message_support.packed([#(32, 2), #(32, 7), #(32, 9)])
  let short = [
    #("an empty body", <<>>),
    #("one byte", <<1>>),
    #("the count cut after three bytes", <<2, 0, 0>>),
    #("the count and half of the first id", <<2, 0, 0, 0, 7, 0>>),
    #("the count of 2 and one id", message_support.packed([#(32, 2), #(32, 7)])),
    ..support.short_bodies(whole:)
  ]
  support.assert_short_bodies_end_the_connection(
    name: "0x00FF",
    bodies: short,
    frame: fn(body) { support.keyed_world_message(message_id:, body:) },
  )
  // The control: the same frame whole is taken, and nothing is asked, written or ended.
  let #(_, taken) =
    support.read(
      state: support.in_world(),
      bytes: support.keyed_world_message(message_id:, body: whole),
    )
  // Routes 7 and 9 do not join, so the character rule refuses the request with a warning that names
  // no message; only a line naming a message is the connection's unhandled-frame line.
  assert list.filter(rule_support.unhandled_ids(taken), option.is_some) == []
    as "the whole body is a message the connection takes"
  assert rule_support.asked(taken) == None
    && rule_support.writes(taken) == []
    && !rule_support.stops(taken)
    as "the whole body is accepted: the refusal above is the length, not the frame"
  assert rule_support.logs_of(step: taken, level: step.LogError) == []
    as "and no error is logged"
}
