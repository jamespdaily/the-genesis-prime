//// A flight purchase on the real tree and the scripted client (`game_client`): the request 0xff
//// is decoded by the connection, checked and charged by the character, and the new credits come
//// back in 0x0919. Expected values come from these places.
//// - `opcode.0xff`, `0x140089490`: a count, then TaxiRoute ids of 32 bits each.
//// - `0x1404ae170` (TaxiRoutePrice) with GameFormula 952: the fare is the whole number of
////   `contentTier * 132.75 * contentTier` of the route's destination node; route 1 goes from node
////   1 to node 2, whose tier is 1, so it costs 132 (the table's price column says 50).
//// - `opcode.0x919`: the client's credits are set by a 0x0919 with the new total.
//// - The server's choices, marked as guesses in the rule: a request that is refused, or that the
////   player cannot pay, answers nothing and charges nothing.

import bots/game_client
import genesis_prime/data/message/currency_changed
import gleam/dynamic/decode
import gleam/list
import pog
import support/driven_time
import support/game_connection_support as connection_support
import support/game_wire_support
import support/login_support
import support/message_support
import tools/owned_test

/// The credits the player holds before it buys.
const credits_before = 1000

/// The fare of route 1, node 1 to node 2 (tier 1).
const fare = 132

/// The body of a request for these routes as the client writes it.
fn request_body(routes routes: List(Int)) -> BitArray {
  message_support.packed([
    #(32, list.length(routes)),
    ..list.map(routes, fn(route) { #(32, route) })
  ])
}

// Whole server: a flight purchase is a new message decoded by the connection, checked and charged by the character against the held nodes and the credits the real store saves, and the total written back, over a real socket and a real database
pub fn flight_purchase_whole_server_charge_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = login_support.start(time:)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Fly Qu",
      class_id: 4,
      level: 10,
    )
  // The player holds the nodes 1 to 3 (none is open by itself) and 1000 credits.
  list.each([1, 2, 3], fn(node) {
    let assert Ok(_) =
      pog.query(
        "insert into character_taxi_node (character_id, taxi_node_id) values ($1, $2)",
      )
      |> pog.parameter(pog.int(character))
      |> pog.parameter(pog.int(node))
      |> pog.execute(pool)
      as "the player holds the node"
  })
  let assert Ok(_) =
    pog.query(
      "insert into character_currency (character_id, currency_type_id, amount) values ($1, 1, $2)",
    )
    |> pog.parameter(pog.int(character))
    |> pog.parameter(pog.int(credits_before))
    |> pog.execute(pool)
    as "the player holds credits"
  game_wire_support.send_play(game:, character_id: character)
  let #(_entry, have) = game_client.read_entry_kept(game:, have: <<>>)
  // Three requests in order: a route TaxiRoute does not hold, route 3 (node 2 to node 3, tier 5,
  // 3318 credits, more than the player holds) and route 1 (132 credits).
  game_client.send_worlds(game:, messages: [
    #(0xFF, request_body(routes: [9999])),
    #(0xFF, request_body(routes: [3])),
    #(0xFF, request_body(routes: [1])),
  ])
  let #(frames, _have) =
    game_wire_support.await_settled(
      time:,
      game:,
      have:,
      what: "the 0x0919 of the one request the player can pay",
      found: fn(frames) {
        connection_support.decoded(
          frames,
          currency_changed.message_id,
          currency_changed.decode,
        )
        != []
      },
    )
  let totals =
    list.map(
      connection_support.decoded(
        frames,
        currency_changed.message_id,
        currency_changed.decode,
      ),
      fn(sent) { sent.total },
    )
  assert totals == [credits_before - fare]
    as "opcode.0x919: the fare of route 1 is charged once, and the two requests before it charge nothing"
  let assert Ok(pog.Returned(rows: [saved], ..)) =
    pog.query(
      "select amount from character_currency where character_id = $1 and currency_type_id = 1",
    )
    |> pog.parameter(pog.int(character))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(pool)
    as "the credits were read"
  assert saved == credits_before - fare
    as "the database holds the credits after the fare"
  game_client.close(game:)
  login_support.stop(started)
}
