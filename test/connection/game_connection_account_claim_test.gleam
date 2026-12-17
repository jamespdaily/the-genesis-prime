//// The game connection's rule (`genesis_prime/connection/connection`), run as the
//// pure function it is: inputs in, new state and effects out, with the
//// client's messages built by `game_client`. These tests are the messages the
//// rule names (the claim, the watch and the takeover are `link_rule_test`).
////

import genesis_prime/connection/connection as game_connection
import genesis_prime/platform/socket/frame
import gleam/int
import gleam/list
import gleam/option.{Some}
import support/connection_rule_support as support
import support/game_connection_support
import tools/coverage/sent_message
import tools/owned_test
import unitest

// Kept: the list feeds the coverage measure and the wire replay (`taken_message_ids`), and no rule test holds it.
pub fn the_game_rule_names_the_client_messages_it_takes_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("registry")
  let named = list.sort(game_connection.taken_message_ids(), int.compare)
  assert named
    == [
      0x0097, 0x0098, 0x009A, 0x009D, 0x00B1, 0x00B3, 0x00BB, 0x00BE, 0x00BF,
      0x00C0, 0x00C5, 0x00D5, 0x00DE, 0x00E3, 0x00F2, 0x00FB, 0x00FC, 0x011E,
      0x0122, 0x012A, 0x012B, 0x0149, 0x014F, 0x015A, 0x015C, 0x015E, 0x0166,
      0x0167, 0x0168, 0x016F, 0x0177, 0x017D, 0x017E, 0x0180, 0x0182, 0x0184,
      0x0185, 0x018F, 0x01AD, 0x01C3, 0x01D4, 0x023C, 0x023D, 0x023E, 0x023F,
      0x0240, 0x0241, 0x0248, 0x0249, 0x025B, 0x025C, 0x0269, 0x0352, 0x0356,
      0x035A, 0x035B, 0x035D, 0x035E, 0x0360, 0x0364, 0x0365, 0x038C, 0x03B3,
      0x03B4, 0x03BC, 0x03BD, 0x03C1, 0x03C2, 0x03C7, 0x03EC, 0x03ED, 0x0400,
      0x0416, 0x041A, 0x0422, 0x0428, 0x042B, 0x0446, 0x0453, 0x04DB, 0x0570,
      0x058F, 0x0597, 0x0635, 0x0637, 0x063A, 0x063B, 0x06B2, 0x06BD, 0x0786,
      0x078E, 0x078F, 0x07A5, 0x07CC, 0x07DD, 0x07E0, 0x07EA, 0x0801, 0x0802,
      0x0805, 0x0831, 0x0852, 0x0857, 0x0943,
    ]
    as "the ids the rule's doc comment lists, with the dropped reports and requests of genesis_prime/link/dropped (0x023C, 0x0240, 0x023F, 0x023E, 0x023D, 0x012B, 0x0180, 0x03ED, 0x03EC, 0x0269, 0x018F and 0x0570 inside the world carrier, and 0x0241 on its own): 0x058F, 0x07E0, 0x07DD, 0x025C with the 0x025B it carries, 0x0352, 0x0786, the world carrier 0x038C (the direct ids of sent_message, fact 0x140332920, and 0x038C, fact 0x1403f4900), and the movement, camp and chat messages of the player in the world, 0x0635 (opcode.0x635, the client's echo of an in-world move), 0x0637, 0x063A, 0x00D5, 0x0248, 0x0249, 0x063B, 0x00F2, 0x00FB, 0x00FC, 0x00BF, 0x00C0, 0x01C3 and 0x01D4, the cast messages 0x009A, 0x0097, 0x0098, 0x009D, 0x04DB, 0x00E3, 0x0801, 0x0802 and 0x0805 (opcode.0x9a, opcode.0x97, opcode.0x98, opcode.0x9d, opcode.0x4db, opcode.0xe3, opcode.0x801, opcode.0x802, opcode.0x805), the press of a recall button of the Stuck window, 0x0831 (opcode.0x831), the press of Craft at a station, 0x0852 (opcode.0x852), the use of a unit with no activate spell, the use of an item, 0x0943 (opcode.0x943), 0x00B3 (opcode.0xb3), the choice of the player's target, 0x0185 (opcode.0x185), the choice of how to come back, 0x015A (opcode.0x15a), the dash, 0x015C (opcode.0x15c), the choice of an innate, 0x016F (opcode.0x16f), the ability builder's save, 0x00B1 (opcode.0xb1), the unlock of a path in the path window, 0x06BD (opcode.0x6bd), the change of the active path in the path window, 0x06B2 (opcode.0x6b2), the request for a level's fanfare, 0x07A5 (opcode.0x7a5), the choice of the shown title, 0x078E (opcode.0x78e), the claim of the daily login rewards, 0x078F (opcode.0x78f), the request for the reward rotation of a content type, 0x07CC (opcode.0x7cc), the choice about a challenge, 0x00C5 (opcode.0xc5), the interaction messages 0x07EA and 0x0356 (opcode.0x7ea, opcode.0x356), the move of a held item, 0x0182 (opcode.0x182), the move of crafting material into the supply satchel, 0x012A (opcode.0x12a), and out of it, 0x0184 (opcode.0x184), the split of a stack, 0x017D (opcode.0x17d), the sprint key, 0x017E (opcode.0x17e), the weapons toggle, 0x0177 (opcode.0x177), the destroy of a held item, 0x0149 (opcode.0x149), the salvage or opening of a held item, 0x015E (opcode.0x15e), the buy from a vendor and the buy back of a sold item, 0x00BE and 0x00BB (opcode.0xbe, opcode.0xbb), the sale to a vendor and the sale of junk, 0x0166 and 0x0167 (opcode.0x166, opcode.0x167), the learn of a tradeskill from a trainer's window, 0x0857 (opcode.0x857), the accept and retry of a quest, 0x035B and 0x0365 (opcode.0x35b, opcode.0x365), the turn-in of a quest, 0x035D (opcode.0x35d), the request for a character's name, faction, class, path, level and online state, 0x0597 (opcode.0x597), the add of an ignored or rival character by name, 0x03B4 (opcode.0x3b4), and its removal by identity, 0x03C1 (opcode.0x3c1), and by name, 0x03C2 (opcode.0x3c2), the answer to an invite, 0x03BC (opcode.0x3bc), the invites seen, 0x03BD (opcode.0x3bd), the set of a note, 0x03C7 (opcode.0x3c7), and the add by identity, 0x03B3 (opcode.0x3b3), and the group requests: the invite 0x0416, the ask to join 0x0422, the answer to an invite 0x041A, the leave 0x042B, the kick 0x0428, the promotion 0x0446 and the answer to a request 0x0453 (opcode.0x416, opcode.0x422, opcode.0x41a, opcode.0x42b, opcode.0x428, opcode.0x446, opcode.0x453), and the plain mail requests: the send 0x0168, the open 0x0122 and the delete 0x011E (opcode.0x168, opcode.0x122, opcode.0x11e)"
  assert list.sort(game_connection.carried_message_ids(), int.compare)
    == [
      0x0097, 0x0098, 0x009A, 0x009D, 0x00B1, 0x00B3, 0x00BB, 0x00BE, 0x00BF,
      0x00C0, 0x00C5, 0x00D5, 0x00DE, 0x00E3, 0x00F2, 0x00FB, 0x00FC, 0x011E,
      0x0122, 0x012A, 0x012B, 0x0149, 0x014F, 0x015A, 0x015C, 0x015E, 0x0166,
      0x0167, 0x0168, 0x016F, 0x0177, 0x017D, 0x017E, 0x0180, 0x0182, 0x0184,
      0x0185, 0x018F, 0x01AD, 0x01C3, 0x01D4, 0x023C, 0x023D, 0x023E, 0x023F,
      0x0240, 0x0248, 0x0249, 0x0269, 0x0356, 0x035A, 0x035B, 0x035D, 0x035E,
      0x0360, 0x0364, 0x0365, 0x03B3, 0x03B4, 0x03BC, 0x03BD, 0x03C1, 0x03C2,
      0x03C7, 0x03EC, 0x03ED, 0x0400, 0x0416, 0x041A, 0x0422, 0x0428, 0x042B,
      0x0446, 0x0453, 0x04DB, 0x0570, 0x0597, 0x0635, 0x0637, 0x063A, 0x063B,
      0x06B2, 0x06BD, 0x078E, 0x078F, 0x07A5, 0x07CC, 0x07EA, 0x0801, 0x0802,
      0x0805, 0x0831, 0x0852, 0x0857, 0x0943,
    ]
    as "the movement, camp, chat, cast, death, innate, interaction, quest, inventory and dropped report and request messages are taken only with the player in the world"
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
