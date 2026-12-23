//// The trades service as it runs (`server.trades`), watched and told by two game connections
//// (`support/trade_table_support`). What the rules decide is `character/trade/trade_test`'s;
//// these tests claim what only the processes decide: the end of a watched connection reaches
//// the service's rule, and the end of the service reaches each connection's.
//// - `P2PTrading.P2PTradeResultCode`: 1 PlayerLogOut, 3 PlayerAcceptedInvite, 13 DbFailed; and
////   the end flag (`opcode.0x196`). [client]

import genesis_prime/data/message/trade_invited
import genesis_prime/data/message/trade_result
import genesis_prime/platform/step/step
import genesis_prime/root/server
import gleam/erlang/process
import gleam/list
import support/trade_table_support.{type Table} as table
import tools/owned_test

/// The result code and end flag of each 0x196 the connection was written.
fn results(seated: Table, number: Int) -> List(#(Int, Int)) {
  table.frames(
    seated,
    number:,
    id: trade_result.message_id,
    decode: trade_result.decode,
  )
  |> list.map(fn(sent) { #(sent.result, sent.ended) })
}

/// Player 1's invite to player 2, shown to player 2.
fn invited() -> Table {
  table.seated()
  |> table.send(number: 1, message_id: 0x0192, body: <<
    table.unit_id(2):32-little,
  >>)
  |> table.until(what: "the invite to player 2", done: fn(seated) {
    table.frames(
      seated,
      number: 2,
      id: trade_invited.message_id,
      decode: trade_invited.decode,
    )
    != []
  })
}

pub fn a_connection_that_crashes_ends_the_trade_for_the_partner_test() -> Nil {
  use <- owned_test.run(30_000)
  let seated =
    invited()
    |> table.crash(number: 1)
    |> table.until(what: "the end of the trade for player 2", done: fn(seated) {
      results(seated, 2) != []
    })
  assert results(seated, 2) == [#(1, 1)]
}

pub fn a_restart_of_the_service_ends_every_trade_on_both_sides_test() -> Nil {
  use <- owned_test.run(30_000)
  let seated =
    invited()
    |> table.send(number: 2, message_id: 0x018C, body: <<>>)
    |> table.until(what: "both sides told of the accept", done: fn(seated) {
      results(seated, 1) == [#(3, 0)] && results(seated, 2) == [#(3, 0)]
    })
  let assert Ok(service) = server.locate(table.settings(seated))(step.Trades)
    as "the trades service is running"

  process.kill(service)

  let seated =
    table.until(
      seated,
      what: "both sides to see the service end",
      done: fn(seated) {
        list.length(results(seated, 1)) == 2
        && list.length(results(seated, 2)) == 2
      },
    )
  assert results(seated, 1) == [#(3, 0), #(13, 1)]
  assert results(seated, 2) == [#(3, 0), #(13, 1)]
}
