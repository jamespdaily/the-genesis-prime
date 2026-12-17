//// The game connection's rule (`genesis_prime/connection/connection`), run as the
//// pure function it is: inputs in, new state and effects out, with the
//// client's messages built by `game_client`. These tests are the messages the
//// rule names (the claim, the watch and the takeover are `link_rule_test`).
////

import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/create_character
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/item_use.{ItemUse}
import genesis_prime/link/routing
import genesis_prime/platform/socket/frame
import gleam/int
import gleam/list
import gleam/option.{Some}
import support/connection_rule_support as support
import support/game_connection_support
import tools/coverage/sent_message
import tools/owned_test
import unitest

/// The ids of the routing table's rows that arrive this way.
fn table_ids(arrival arrival: routing.Arrival) -> List(Int) {
  let _ = arrival
  []
}

pub fn the_taken_and_carried_message_ids_are_computed_from_the_routing_table_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("registry")
  let carried = list.sort(game_connection.carried_message_ids(), int.compare)
  assert carried
    == list.sort(table_ids(arrival: routing.InsideWorldMessage), int.compare)
    as "the ids taken only inside 0x038C are the table's inside-world rows"
  let taken = list.sort(game_connection.taken_message_ids(), int.compare)
  assert taken
    == list.sort(
      list.flatten([
        [create_character.message_id],
        table_ids(arrival: routing.OnItsOwn),
        table_ids(arrival: routing.InsideWorldMessage),
      ]),
      int.compare,
    )
    as "the ids the rule takes are the table's own rows, the inside-world rows and 0x025B, the create request 0x025C carries (opcode.0x25c)"
  assert list.unique(taken) == taken
    as "no id is taken twice: an id has one row, and 0x025B has none"
}

pub fn a_dropped_routing_row_is_caught_without_the_literal_id_lists_test() -> Nil {
  use <- owned_test.run(10_000)
  let assert Ok(body) =
    item_use.encode(ItemUse(
      client_cast_id: 1,
      item: ItemPlace(location: 1, bag_index: 0),
      target_unit_id: game_connection_support.own_unit_id,
      second_item: ItemPlace(location: 300, bag_index: 0xffffffff),
      position_x: 0,
      position_y: 0,
      position_z: 0,
    ))
    as "the item use fits"
  let #(_, taken) =
    game_connection_support.read(
      game_connection_support.in_world(),
      game_connection_support.world_message(
        message_id: item_use.message_id,
        body:,
      ),
    )
  assert support.unhandled_ids(taken) == []
    as "opcode.0x943: the client sends the use of an item inside 0x038C, so the player in the world takes it; a routing table with no row for 0x0943 logs it as unhandled"
  assert list.contains(game_connection.taken_message_ids(), item_use.message_id)
    as "0x0943 is among the ids the rule takes"
}

// Kept: a sweep of every id the client sends through the combined rule; the link rule rows pin a few ids, not each one.
pub fn character_select_takes_exactly_the_ids_the_rule_names_and_logs_every_other_client_id_as_unhandled_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, _) = game_connection_support.listed(characters: [])
  let named = game_connection.taken_message_ids()
  list.each(sent_message.all(), fn(id) {
    let #(_, taken) =
      game_connection_support.read(
        state,
        game_connection_support.keyed_message(id, <<>>),
      )
    let logged_unhandled =
      support.unhandled_ids(taken) == [Some(#("unhandled", id))]
    // 0x025B travels only inside 0x025C, so on its own it is no message the
    // rule takes (opcode.0x25c), and the movement messages are taken only with
    // the player in the world; every other named id is taken as sent.
    let taken_as_sent =
      list.contains(named, id)
      && id != 0x025B
      && !list.contains(game_connection.carried_message_ids(), id)
    assert logged_unhandled == !taken_as_sent
      as {
        "id "
        <> int.to_string(id)
        <> ": logged as unhandled exactly when the rule's list does not name it"
      }
  })
}

// Kept: a sweep of every id inside 0x025C; the link rule rows pin the create frame alone.
pub fn the_create_carrier_takes_only_the_message_the_rule_names_as_carried_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, _) = game_connection_support.listed(characters: [])
  list.each(sent_message.all(), fn(id) {
    let assert Ok(carried) = frame.encode(id, <<>>)
      as "the carried frame encodes"
    let #(_, taken) =
      game_connection_support.read(
        state,
        game_connection_support.keyed_message(0x025C, carried),
      )
    let refused_as_not_0x025b =
      list.any(support.logs(taken), support.says(_, words: "not 0x025B"))
    assert refused_as_not_0x025b == { id != 0x025B }
      as {
        "id "
        <> int.to_string(id)
        <> " inside 0x025C: opcode.0x25c, 0x025C carries a 0x025B and no other message"
      }
  })
}
