//// A flight path creature's click on the whole server: the client's request (0x07EA of kind 47),
//// the save of the node, the 0x0186 that tells the client, and the 0x0188 of the next login, over
//// real sockets, a real database and the content load's spawn. The creature is Flight Master
//// Markus, Creature2 3107 of TaxiNode 5, the world database's spawn 10 in World 51, area 322
//// (`test/fixture/world_data_taxi`). Expected values come from these places.
//// - TaxiNode 5 is an Exile node (taxiNodeFactionEnum 1) that opens by level at autoUnlockLevel 3
////   (`0x1404ad9b0`), so a level 1 Exile has it not open: the client's choice of kind for the
////   creature is 47 (`0x140479560`), and 48 once the node is open.
//// - `opcode.0x186`: the one node the client adds to its unlocked set, told after the store has
////   saved it. `opcode.0x188`: the whole set the client holds after a login, written once at
////   entry when the character holds a node.
//// - A request of kind 48 for a node not open, and one of kind 47 for an open node, are not the
////   client's choice: the server writes nothing and stores nothing for them.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/game_client
import character/world_entry_support as entry_support
import genesis_prime/data/message/interaction_request.{InteractionRequest}
import genesis_prime/data/message/taxi_node_unlocked
import genesis_prime/data/message/taxi_nodes_unlocked.{TaxiNodesUnlocked}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{AccountId}
import gleam/list
import platform/store/account_store_support
import pog
import support/character_support
import support/character_tables
import support/driven_time
import support/game_wire_support.{in_select, read_settled, send_play}
import support/login_support
import support/path_unlock_support.{account_of}
import tools/owned_test

const folder = "test/fixture/world_data_taxi"

const markus = 3107

/// Markus's place, the world database's spawn 10: World 51, area 322.
const markus_place = #(4205.971, -1044.341, -4009.601)

const exile = 167

/// The kind of the click on a creature of a node that is not open, and on one that is.
const new_node_kind = 47

const open_node_kind = 48

/// A player standing three metres from Markus, in the map, with Markus's unit.
type Visitor {
  Visitor(
    game: game_client.Game,
    /// The frames of the entry and what settled after it.
    entry: List(Frame),
    have: BitArray,
    markus: Int,
  )
}

/// The player enters the map beside Markus, whether it is the first login or a later one.
fn enter(
  time time: driven_time.Time,
  game game: game_client.Game,
  character character: Int,
) -> Visitor {
  send_play(game:, character_id: character)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
    })
  let #(settled, have) = read_settled(time:, game:, have:)
  let frames = list.append(entry, settled)
  let assert [unit, ..] =
    list.filter_map(game_client.creatures_created_in(frames:), fn(creature) {
      case creature.creature_id == markus {
        True -> Ok(creature.unit_id)
        False -> Error(Nil)
      }
    })
    as "opcode.0x262: the entry creates Markus's unit for the player beside him"
  Visitor(game:, entry: frames, have:, markus: unit)
}

fn click(visitor visitor: Visitor, kind kind: Int) -> Nil {
  let assert Ok(body) =
    interaction_request.encode(InteractionRequest(
      unit_id: visitor.markus,
      kind:,
    ))
    as "the 0x07EA encodes"
  game_client.send_world(
    game: visitor.game,
    message_id: interaction_request.message_id,
    body:,
  )
}

/// The frames written after what the visitor sent so far, once the participants are quiet.
fn settled(
  time time: driven_time.Time,
  visitor visitor: Visitor,
) -> #(List(Frame), Visitor) {
  let #(frames, have) =
    read_settled(time:, game: visitor.game, have: visitor.have)
  #(frames, Visitor(..visitor, have:))
}

/// The nodes the 0x0186 frames among the frames name, in order.
fn unlocked_in(frames frames: List(Frame)) -> List(Int) {
  list.filter(frames, fn(frame) {
    frame.message_id == taxi_node_unlocked.message_id
  })
  |> list.map(fn(frame) {
    let assert Ok(unlocked) = taxi_node_unlocked.decode(frame.body)
      as "the 0x0186 decodes"
    unlocked.taxi_node_id
  })
}

// Whole server: the unlock is a click's order across the connection, the character and the store, its 0x0186 waits for the save, and the next login's 0x0188 reads the row back, over a real socket and a real database
pub fn taxi_unlock_whole_server_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    game_wire_support.world_on(
      folder:,
      tables: character_tables.shared(),
      time:,
      tutorial: False,
    )
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let port = login_support.ports(started).game_port
  // A level 1 Exile beside Markus.
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 1,
    )
  let assert Ok(_) =
    pog.query("update character set faction_id = $2 where character_id = $1")
    |> pog.parameter(pog.int(character))
    |> pog.parameter(pog.int(exile))
    |> pog.execute(pool)
    as "the character's faction was set"
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: 51,
    world_zone_id: 322,
    position: #(markus_place.0 +. 3.0, markus_place.1, markus_place.2),
  )
  let first = enter(time:, game:, character:)
  assert entry_support.taxi_node_lists(frames: first.entry)
    == [TaxiNodesUnlocked(taxi_node_ids: [])]
    as "opcode.0x188: a character holding no node is sent one list with count 0"
  // The client's choice for a node not open is kind 48's neighbour 47: kind 48 is refused.
  click(visitor: first, kind: open_node_kind)
  let #(refused, first) = settled(time:, visitor: first)
  assert unlocked_in(frames: refused) == []
    as "a kind 48 request for a node not open writes no 0x0186"
  assert account_store_support.taxi_nodes_of(pool:, character_id: character)
    == []
    as "and stores nothing"
  // Kind 47: the node is saved and the client is told once.
  click(visitor: first, kind: new_node_kind)
  let #(told, first) = settled(time:, visitor: first)
  assert unlocked_in(frames: told) == [5]
    as "opcode.0x186: one frame, of node 5"
  assert account_store_support.taxi_nodes_of(pool:, character_id: character)
    == [5]
    as "the row is in the database"
  // The same click again: the node is held, so nothing is written.
  click(visitor: first, kind: new_node_kind)
  let #(again_told, first) = settled(time:, visitor: first)
  assert unlocked_in(frames: again_told) == []
    as "a second kind 47 request for a held node writes no 0x0186"
  assert account_store_support.taxi_nodes_of(pool:, character_id: character)
    == [5]
    as "and no second row"
  game_client.close(game: first.game)
  login_support.await_no_game_connection(started)
  // The next login: the entry holds one 0x0188 with the node, and no 0x0186.
  let relog =
    in_select(
      started:,
      port:,
      account: AccountId(account_of(pool:, character:)),
    )
  let second = enter(time:, game: relog, character:)
  assert entry_support.taxi_node_lists(frames: second.entry)
    == [TaxiNodesUnlocked(taxi_node_ids: [5])]
    as "opcode.0x188: the next login's entry holds the saved set, once"
  assert unlocked_in(frames: second.entry) == []
    as "the entry tells the set in one 0x0188, not node by node"
  // The node is held now: the client's choice is kind 48, and kind 47 is refused.
  click(visitor: second, kind: new_node_kind)
  let #(stale, second) = settled(time:, visitor: second)
  assert unlocked_in(frames: stale) == []
    as "a kind 47 request after the relog writes nothing"
  click(visitor: second, kind: open_node_kind)
  let #(open, _) = settled(time:, visitor: second)
  assert unlocked_in(frames: open) == []
    as "a kind 48 request for a held node writes no 0x0186"
  assert account_store_support.taxi_nodes_of(pool:, character_id: character)
    == [5]
    as "and the set stays one node"
  game_client.close(game: second.game)
  login_support.stop(started)
}
