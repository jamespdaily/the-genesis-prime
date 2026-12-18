//// The taxi nodes a character holds, as a play sends them to the client. Expected values come from
//// these places.
//// - `0x14008eaa0` (the reader of 0x0188): the message holds a 32-bit count and that many 32-bit
////   TaxiNode ids, and the client replaces its unlocked set with them. The client drops a node of
////   faction 1 or 2 while it does not know the player's faction, so the list is written after the
////   player's unit is in the world, which is where the play's effects end.
//// - `0x1403edfba` (the client's handler of 0x0186): the one message that adds a node, for a click.
////   The play therefore uses the whole-set message, once, and never one message a node.
//// - Marked choice of the server: where the list stands among the frames of the entry changes
////   nothing the player sees; it follows the generic unlock list.

import character/world_entry_support as support
import genesis_prime/character/world_entry
import genesis_prime/data/message/taxi_nodes_unlocked.{TaxiNodesUnlocked}
import gleam/list
import support/character_tables
import tools/owned_test

const message_0x0186 = 0x0186

pub fn taxi_unlock_writes_the_saved_set_as_one_list_at_entry_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(effects, played) =
    support.entry_with_taxi_nodes(
      tables: character_tables.shared(),
      character: support.character(class: 4, faction: 166, level: 3),
      taxi_nodes: [1, 106],
    )
  let frames = support.frames_of(effects:)
  assert support.taxi_node_lists(frames:)
    == [TaxiNodesUnlocked(taxi_node_ids: [1, 106])]
    as "a play sends one 0x188 with the two saved nodes in id order"
  assert !list.contains(
    list.map(frames, fn(frame) { frame.message_id }),
    message_0x0186,
  )
    as "a play sends no 0x186: the list is the one message that fills the client's set"
  assert played.taxi_nodes == [1, 106]
    as "the character holds the saved nodes, which a click is judged against"
  assert world_entry.warnings_of(effects:) == [] as "and logs nothing"
  let #(none, _) =
    support.entry_with_taxi_nodes(
      tables: character_tables.shared(),
      character: support.character(class: 4, faction: 166, level: 3),
      taxi_nodes: [],
    )
  assert support.taxi_node_lists(frames: support.frames_of(effects: none))
    == [TaxiNodesUnlocked(taxi_node_ids: [])]
    as "a character with no node is sent one 0x188 with count 0: the client keeps its set for the whole run, so the last character's nodes would stay"
}
