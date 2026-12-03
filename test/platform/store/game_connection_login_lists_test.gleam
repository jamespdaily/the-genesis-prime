//// Which entries of the game connection send the login lists, 0x03BE and 0x03A6, run as the pure
//// rule it is (`genesis_prime/connection/connection`). Expected values come from these places.
//// - `opcode.0x3be`, `opcode.0x3a6`: the client keeps the friendship lists in its game object, and
////   a character switch (a new 0xAD from character select) makes a new game object, so each play
////   sends both again, once, for the new object to be loaded; a second copy in the same object
////   adds the same entries again.
//// - `0x1403b6de0`: the Holocrypt's join is a 0xAD in the world on the same game object, so
////   it sends neither (`game_connection_character_state_test`, the same rule as 0x25E).

import genesis_prime/data/message/friendship_list
import genesis_prime/data/message/friendship_status
import genesis_prime/data/table/id.{ClassId}
import genesis_prime/platform/store/store
import gleam/list
import support/game_connection_support
import tools/owned_test

fn counts(ids ids: List(Int)) -> #(Int, Int) {
  #(
    list.count(ids, fn(id) { id == friendship_list.message_id }),
    list.count(ids, fn(id) { id == friendship_status.message_id }),
  )
}

pub fn a_play_through_a_character_switch_resends_the_lists_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(first, first_taken) = game_connection_support.entered()
  let first_ids = game_connection_support.written_ids(first_taken)
  assert counts(ids: first_ids) == #(1, 1)
    as "the first play sends each list once"
  let medic =
    store.Character(
      ..game_connection_support.world_character(),
      class_id: ClassId(4),
    )
  let #(_, second_taken) =
    game_connection_support.entered_from(
      in_character_select: game_connection_support.camp_from(first),
      character: medic,
    )
  let second_ids = game_connection_support.written_ids(second_taken)
  assert counts(ids: second_ids) == #(1, 1)
    as "a character switch is a new game object in the client, which is sent each list once for itself"
  assert counts(ids: list.append(first_ids, second_ids)) == #(2, 2)
    as "two plays write each twice, one per game object"
  let #(_, rejoined) = game_connection_support.at_the_holocrypt()
  assert counts(ids: game_connection_support.written_ids(rejoined)) == #(0, 0)
    as "the Holocrypt's join keeps the game object and its lists: none is sent"
}
