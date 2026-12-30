//// A flight bought on the whole server with the scripted client (`game_client`): the click on
//// Flight Master Markus (Creature2 3107 of TaxiNode 5, the world database's spawn 10 in World 51,
//// `test/fixture/world_data_taxi`), the request 0xff, the fare and the arrival. Expected values
//// come from these places.
//// - `opcode.0xff`, `0x140089490`: a count, then TaxiRoute ids of 32 bits each. The client sends
////   it only from the window its click opened (`0x1404acfa0`).
//// - `opcode.0x7ea`, `0x140479560.taxi_kinds`: kind 48 is the click on a node that is open; the
////   Exile node 5 opens at level 3, and node 6 is open to all.
//// - `0x1404ae170` (TaxiRoutePrice) with GameFormula 952: route 7 goes from node 5 to node 6,
////   whose tier is 1, so it costs 132 (the table's price column says 531).
//// - Node 6's place is WorldLocation2 4545, in World 51.
//// - `opcode.0x919` sets the client's credits, `opcode.0x237` closes the window of the unit it
////   names, and the entry's 0x25E holds the credits, the first of its 15 amounts.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/game_client
import genesis_prime/data/message/currency_changed
import genesis_prime/data/message/interaction_ended.{InteractionEnded}
import genesis_prime/data/message/interaction_request.{InteractionRequest}
import genesis_prime/data/message/player_character_state
import genesis_prime/data/message/random_roll_request.{RandomRollRequest}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{AccountId}
import gleam/list
import pog
import support/character_support
import support/character_tables
import support/driven_time
import support/game_connection_support as connection_support
import support/game_wire_support.{
  await_settled, is_near, players_placed, read_settled, send_play,
}
import support/login_support
import support/message_support
import support/path_unlock_support.{account_of}
import tools/owned_test

/// Markus's place, the world database's spawn 10: World 51, area 322.
const markus_place = #(4205.971, -1044.341, -4009.601)

/// WorldLocation2 4545, the place of node 6.
const destination = #(3896.33056640625, -770.0117797851562, -2391.846435546875)

const markus = 3107

const exile = 167

/// The click's kind on a node that is open.
const open_node_kind = 48

/// The credits the player holds before it buys.
const credits_before = 1000

/// The fare of route 7, node 5 to node 6 (tier 1).
const fare = 132

/// The body of a request for these routes as the client writes it.
fn request_body(routes routes: List(Int)) -> BitArray {
  message_support.packed([
    #(32, list.length(routes)),
    ..list.map(routes, fn(route) { #(32, route) })
  ])
}

/// The frames of the entry and what settled after it, and the bytes read beyond them.
fn enter(
  time time: driven_time.Time,
  game game: game_client.Game,
  character character: Int,
) -> #(List(Frame), BitArray) {
  send_play(game:, character_id: character)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
    })
  let #(settled, have) = read_settled(time:, game:, have:)
  #(list.append(entry, settled), have)
}

/// The totals the 0x919s among the frames set.
fn totals(frames frames: List(Frame)) -> List(Int) {
  connection_support.decoded(
    frames,
    currency_changed.message_id,
    currency_changed.decode,
  )
  |> list.map(fn(sent) { sent.total })
}

/// The credits slot of the entry's 0x25E.
fn credits_in_entry(frames frames: List(Frame)) -> Int {
  let assert [state] =
    connection_support.decoded(
      frames,
      player_character_state.message_id,
      player_character_state.decode,
    )
    as "the entry sends one 0x25E"
  let assert <<credits:unsigned-little-size(64), _:bytes>> = state.currencies
  credits
}

// Whole server: a flight purchase is the click's window, a forwarded intent with the unit's facts, a fare the real store saves and a move through the map, over a real socket and a real database
pub fn a_player_buys_a_flight_at_a_taxi_and_arrives_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    game_wire_support.world_on(
      folder: "test/fixture/world_data_taxi",
      tables: character_tables.shared(),
      time:,
      tutorial: False,
    )
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let port = login_support.ports(started).game_port
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Fly Qu",
      class_id: 4,
      level: 10,
    )
  let assert Ok(_) =
    pog.query("update character set faction_id = $2 where character_id = $1")
    |> pog.parameter(pog.int(character))
    |> pog.parameter(pog.int(exile))
    |> pog.execute(pool)
    as "the character's faction was set"
  let assert Ok(_) =
    pog.query(
      "insert into character_currency (character_id, currency_type_id, amount) values ($1, 1, $2)",
    )
    |> pog.parameter(pog.int(character))
    |> pog.parameter(pog.int(credits_before))
    |> pog.execute(pool)
    as "the player holds credits"
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: 51,
    world_zone_id: 322,
    position: #(markus_place.0 +. 3.0, markus_place.1, markus_place.2),
  )
  let #(entry, have) = enter(time:, game:, character:)
  let assert [taxi, ..] =
    list.filter_map(
      game_client.creatures_created_in(frames: entry),
      fn(creature) {
        case creature.creature_id == markus {
          True -> Ok(creature.unit_id)
          False -> Error(Nil)
        }
      },
    )
    as "opcode.0x262: the entry creates Markus's unit for the player beside him"
  // A request with no window is refused. The link takes the client's next frame only once that
  // intent is settled, so the answer to a later request shows it was.
  let assert Ok(roll) =
    random_roll_request.encode(RandomRollRequest(
      realm: 0,
      character_id: 0,
      min: 1,
      max: 100,
      result: 0,
    ))
    as "the 0x071B encodes"
  game_client.send_worlds(game:, messages: [
    #(0xFF, request_body(routes: [7])),
    #(random_roll_request.message_id, roll),
  ])
  let #(refused, have) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the answer to the request sent after the refused purchase",
      found: fn(frames) {
        list.any(frames, fn(frame) { frame.message_id == 0x071C })
      },
    )
  assert totals(frames: refused) == []
    as "a purchase with no window charges nothing"
  // The click, a route the table does not hold, then the flight.
  let assert Ok(click) =
    interaction_request.encode(InteractionRequest(
      unit_id: taxi,
      kind: open_node_kind,
    ))
    as "the 0x07EA encodes"
  game_client.send_worlds(game:, messages: [
    #(interaction_request.message_id, click),
    #(0xFF, request_body(routes: [9999])),
    #(0xFF, request_body(routes: [7])),
  ])
  let #(arrived, _) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the entry at node 6's place",
      found: fn(frames) { players_placed(frames:) != [] },
    )
  assert totals(frames: arrived) == [credits_before - fare]
    as "opcode.0x919: the fare of route 7 is charged once"
  assert connection_support.decoded(
      arrived,
      interaction_ended.message_id,
      interaction_ended.decode,
    )
    == [InteractionEnded(unit_id: taxi)]
    as "opcode.0x237: the window on Markus is closed"
  let assert [placed] = players_placed(frames: arrived)
    as "the join writes the player's own 0x0262 once"
  assert is_near(left: placed, right: destination)
    as "the player is placed at WorldLocation2 4545, node 6's place"
  game_client.close(game:)
  login_support.await_no_game_connection(started)
  let relog =
    game_wire_support.in_select(
      started:,
      port:,
      account: AccountId(account_of(pool:, character:)),
    )
  let #(second, _) = enter(time:, game: relog, character:)
  assert credits_in_entry(frames: second) == credits_before - fare
    as "the next login holds the credits after the fare"
  game_client.close(game: relog)
  login_support.stop(started)
}
