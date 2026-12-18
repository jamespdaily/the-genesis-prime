//// A rapid transport on the whole server: a player of level 40 presses a node of the taxi map,
//// waits out the cast, pays the fare and arrives at the node. Expected values come from these
//// places.
//// - `opcode.0x141`, writer 0x14007ab80: the client sends the node's id and its own cast id, and
////   waits for the server's 0x07FD under that id.
//// - Spell4 82922 (GameFormula 1307's dataint0): castTime 5000 ms. Nothing is charged and nothing
////   moves before the cast has run, and its end is the go (a marked server guess for the
////   charge's time: the client checks the credits at the press alone, `0x1403b1f40` case 0x8b with
////   `0x1404adf20`, and nothing re-checks them at the go).
//// - TaxiNode 195: type 2, `autoUnlockLevel` 39, faction 0, content tier 7, WorldLocation2 27040
////   (World 1061, WorldZone 1843, at 1650.125, -952.2043, 3746.749). A player of level 40 who
////   holds no node has it open (`0x1404ada70`: the rule asks the level and ignores the held set).
//// - The fare (`0x1404af1e0`): the tier times GameFormula 1310's 40.0 times GameFormula 952's
////   132.75, and for another world than the player's the tier times 1310's 2500.0 more, cut to
////   a whole number: 7 times 40 times 132.75 is 37170 and 7 times 2500 is 17500, so 54670.
//// - `opcode.0x919`: the client's credits are set by a 0x0919 with the new total.
//// - The move is the map's leave and join of any move to a place (`character_rule`
////   `map_change_taken`), so the client is sent the entry burst again, and the 0x0262 of its
////   own unit places it.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/game_client
import genesis_prime/data/message/currency_changed
import genesis_prime/data/message/rapid_transport_request.{RapidTransportRequest}
import genesis_prime/data/message/spell_cast_confirmed
import gleam/dynamic/decode
import gleam/list
import pog
import support/driven_time
import support/game_connection_support as connection_support
import support/game_wire_support.{
  await_settled, is_near, players_placed, read_settled,
}
import support/login_support
import tools/owned_test

/// TaxiNode 195, a type 2 node that opens at level 39.
const node_id = 195

/// The client's id of its transport cast.
const transport_cast_id = 3

/// Spell4 82922's castTime.
const cast_ms = 5000

/// The credits the player holds before the fare.
const credits_before = 100_000

/// The fare to node 195 from World 51: 7 times 40 times 132.75, and 7 times 2500 for the other
/// world.
const fare = 54_670

/// WorldLocation2 27040, the node's place in World 1061.
const node_place = #(1650.125, -952.204345703125, 3746.7490234375)

// Whole server: the client's 0x0141 press of a node is answered by one 0x07FD, the cast's end is charged by the character against the credits the real store saves and moves the player to the node's place through the map, over a real socket and a real database
pub fn rapid_transport_whole_server_cast_and_arrive_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = login_support.start(time:)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 40,
    )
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
  // The client's press of the node.
  let assert Ok(press) =
    rapid_transport_request.encode(RapidTransportRequest(
      taxi_node_id: node_id,
      client_cast_id: transport_cast_id,
    ))
    as "the 0x0141 encodes"
  game_client.send_world(
    game:,
    message_id: rapid_transport_request.message_id,
    body: press,
  )
  let #(started_cast, have) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the transport cast's 0x07FD",
      found: fn(frames) {
        list.any(frames, fn(frame) { frame.message_id == 0x07FD })
      },
    )
  let assert [confirmed] =
    bot_frames.decoded(started_cast, 0x07FD, spell_cast_confirmed.decode)
    as "opcode.0x141: one 0x07FD answers the press"
  assert confirmed.client_cast_id == transport_cast_id
    as "opcode.0x141: it answers under the client's own cast id"
  assert players_placed(frames: started_cast) == []
    as "the press moves nobody: the move is the end of the cast"
  // One millisecond short of the cast's 5000 ms nothing is charged and nothing has moved.
  driven_time.advance(time:, ms: cast_ms - 1)
  let #(early, have) = read_settled(time:, game:, have:)
  assert players_placed(frames: early) == []
    as "Spell4 82922's castTime is 5000: nothing moves before it has run"
  assert connection_support.decoded(
      early,
      currency_changed.message_id,
      currency_changed.decode,
    )
    == []
    as "and nothing is charged before the cast's go"
  // At the end of the cast the fare is charged and the player leaves the map and joins at the
  // node.
  driven_time.advance(time:, ms: 1)
  let #(moved, _) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the entry at the node's place",
      found: fn(frames) { players_placed(frames:) != [] },
    )
  let assert [changed] =
    connection_support.decoded(
      moved,
      currency_changed.message_id,
      currency_changed.decode,
    )
    as "opcode.0x919: the charge writes the new total, once"
  assert changed.total == credits_before - fare
    as "the total written is the credits left after the fare of 54670"
  let assert [placed] = players_placed(frames: moved)
    as "the join writes the player's own 0x0262 once"
  assert is_near(left: placed, right: node_place)
    as "the player is placed at WorldLocation2 27040, the node's place"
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
