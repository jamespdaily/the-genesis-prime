//// The kind the scripted client puts in 0x038C for a message id
//// (`game_client.world_send_kind`): each id at the kind of the sender the
//// client's own code sends it through. Expected values come from the fact
//// records of the four senders (`opcode.0x38c.send_kind`; 0x1403f4900,
//// 0x1403f4740, 0x140016010 and 0x1400161d0): the ids each lists and the
//// count of ids at 11 and at 19.

import bots/game_client
import bots/socket_read
import genesis_prime/data/message/send_chat_line
import genesis_prime/data/message/send_whisper
import genesis_prime/data/message/world_message
import genesis_prime/platform/socket/frame.{Frame}
import gleam/int
import gleam/list
import gleam/option.{Some}
import support/tutorial_bot_support
import tools/owned_test

pub fn each_message_id_goes_at_the_kind_of_the_sender_the_client_uses_test() -> Nil {
  use <- owned_test.run(5000)
  let rows = [
    // SendWorldMessage: 3.
    #(0x0637, 3, "the movement report"),
    #(0x009A, 3, "the ability press"),
    #(0x07A5, 3, "the level-up fanfare replay"),
    #(0x0956, 3, "the last id of the first sender's list"),
    // SendWorldMessageKind0B and the game connection's 0x140016010: 11.
    #(send_chat_line.message_id, 11, "a chat line"),
    #(send_whisper.message_id, 11, "a whisper"),
    #(0x07CC, 11, "the reward rotation"),
    #(0x03F2, 11, "the first id of the game connection's sender of 11"),
    #(0x0959, 11, "the last id of SendWorldMessageKind0B"),
    // SendGameMessageKind13: 19.
    #(0x082D, 19, "the store catalog ask"),
    #(0x0233, 19, "the first id of the sender of 19"),
  ]
  list.each(rows, fn(row) {
    let #(message_id, kind, reason) = row
    assert game_client.world_send_kind(message_id) == kind
      as { reason <> ": 0x" <> int.to_base16(message_id) }
    let sent = game_client.world_message_body(message_id:, body: <<1>>)
    let assert Ok(carried) = world_message.decode(sent)
      as { reason <> ": 0x038C decodes" }
    assert carried.send_kind == kind
      as { reason <> ": the sent 0x038C carries the kind" }
    let assert Ok(inner) = frame.encode(message_id, <<1>>)
    assert carried.inner_frame == inner
      as { reason <> ": and the message's own frame" }
  })
}

pub fn sixty_five_ids_go_at_11_and_twenty_three_at_19_and_none_at_another_kind_test() -> Nil {
  use <- owned_test.run(5000)
  let kinds =
    int.range(from: 0, to: 0x10000, with: [], run: fn(kinds, message_id) {
      [game_client.world_send_kind(message_id), ..kinds]
    })
  let count = fn(kind) { list.count(kinds, fn(found) { found == kind }) }
  assert count(11) == 65 as "the 58 ids of SendWorldMessageKind0B and 7 more"
  assert count(19) == 23 as "the ids of SendGameMessageKind13"
  assert count(3) == 0x10000 - 65 - 23 as "every other id is at 3"
}

pub fn the_bots_target_attack_and_weapon_sends_are_the_clients_bytes_test() -> Nil {
  use <- owned_test.run(5000)
  // Each body is what the client's own sender writes: 0x185 the unit id in 32 bits (546 is
  // 0x222; 0 clears the target), 0xE3 the button bit 1, 0x177 the sheathe bit (0 draws, 1
  // sheathes); each rides the 0x38C at kind 3, the kind of SendWorldMessage.
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  game_client.set_target(game: peer.game, unit_id: 546)
  game_client.set_target(game: peer.game, unit_id: 0)
  game_client.default_attack(game: peer.game)
  game_client.toggle_weapons(game: peer.game, sheathe: False)
  game_client.toggle_weapons(game: peer.game, sheathe: True)
  assert tutorial_bot_support.take_sent_kinded(peer:)
    == [
      #(Some(3), Frame(message_id: 0x0185, body: <<0x22, 0x02, 0x00, 0x00>>)),
      #(Some(3), Frame(message_id: 0x0185, body: <<0, 0, 0, 0>>)),
      #(Some(3), Frame(message_id: 0x00E3, body: <<1>>)),
      #(Some(3), Frame(message_id: 0x0177, body: <<0>>)),
      #(Some(3), Frame(message_id: 0x0177, body: <<1>>)),
    ]
    as "target 546, target 0, the default attack, draw and sheathe, each at kind 3"
}

pub fn the_take_loot_body_carries_owner_loot_id_and_the_one_item_bit_clear_test() -> Nil {
  use <- owned_test.run(5000)
  // 0x14F is what the client's click sends (opcode.0x14f): the corpse's unit id in 32 bits (77
  // is 0x4D), the loot id in 32 bits (5) and the one-item bit, 0 for a click, padded to the ninth byte; the id is in none
  // of the kind lists, so it rides the 0x38C at kind 3, SendWorldMessage's.
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  game_client.take_loot(game: peer.game, owner_unit_id: 77, loot_id: 5)
  assert tutorial_bot_support.take_sent_kinded(peer:)
    == [
      #(
        Some(3),
        Frame(message_id: 0x014F, body: <<
          0x4D,
          0x00,
          0x00,
          0x00,
          0x05,
          0x00,
          0x00,
          0x00,
          0x00,
        >>),
      ),
    ]
    as "owner 77, loot id 5 and the one-item bit clear, at kind 3"
}

pub fn the_loot_vacuum_body_is_empty_and_its_id_is_0x1ad_test() -> Nil {
  use <- owned_test.run(5000)
  // 0x1AD is the vacuum (opcode.0x1ad) and carries no field; it rides the 0x38C at kind 3.
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  game_client.loot_vacuum(game: peer.game)
  assert tutorial_bot_support.take_sent_kinded(peer:)
    == [#(Some(3), Frame(message_id: 0x01AD, body: <<>>))]
    as "an empty body at kind 3"
}
