//// The scripted client's reads: they give the messages a test asks for however
//// the server's bytes were split across socket reads. A peer that writes
//// several messages in one send makes one read hold more than the test asks
//// for; the message beyond the count belongs to the next read (a game message
//// arrives inside 0x03DC with every byte after its length enciphered:
//// opcode.0x3dc; the pong answering a ping arrives bare: opcode.0x1).

import bots/game_client.{type Game}
import bots/login_client
import bots/socket_read
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/loot_item.{LootItem}
import genesis_prime/data/message/loot_taken.{LootTaken}
import genesis_prime/data/message/unit_create_creature
import genesis_prime/data/message/unit_stat_change
import genesis_prime/data/message/unit_stat_changed.{UnitStatChanged}
import genesis_prime/data/message/unit_stat_sheathed.{UnitStatSheathed}
import genesis_prime/platform/socket/encrypted_frame.{GameWrapper}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/shared/creature/creature_unit
import genesis_prime/shared/unit/unit_frame
import gleam/bit_array
import gleam/erlang/process
import gleam/list
import gleam/option.{None}
import root/ask_support
import shared/creature/spawn_support
import support/event_wait
import support/frame_peer
import support/loadout_support
import support/message_support
import support/tutorial_bot_support
import tools/owned_test

/// A connection to a peer that writes `messages` inside 0x03DC, then the bare
/// `after` bytes, all in one send.
fn written_in_one_send(messages: List(Frame), after after: BitArray) -> Game {
  let #(listener, port) = frame_peer.listen()
  let cipher = game_client.session_cipher(session_key: <<1:128>>)
  let assert Ok(wrapped) =
    list.try_map(messages, encrypted_frame.wrap(GameWrapper, _, cipher))
    as "the messages wrap"
  frame_peer.write_once_accepted(
    listener,
    bit_array.concat([bit_array.concat(wrapped), after]),
  )
  game_client.new(
    socket: login_client.connect(port),
    cipher:,
    limit: socket_read.Open,
  )
}

/// Whether `body` crashed, run in a process of its own so the test goes on.
fn crashes(body: fn() -> Nil) -> Bool {
  let monitor = process.spawn_unlinked(body) |> process.monitor
  case ask_support.ended(watched: monitor, what: "the process to end") {
    process.Normal -> False
    process.Killed | process.Abnormal(_) -> True
  }
}

pub fn a_poll_after_a_read_gives_the_messages_the_read_kept_test() -> Nil {
  use <- owned_test.run(60_000)
  let game =
    written_in_one_send(
      [
        unit_frame.unit_removed_frame(unit_id: 1),
        unit_frame.unit_removed_frame(unit_id: 2),
      ],
      after: <<>>,
    )
  assert game_client.read(game:, count: 1)
    == [unit_frame.unit_removed_frame(unit_id: 1)]
  assert game_client.poll(game:, have: <<>>, wait_ms: 0)
    == Ok(#([unit_frame.unit_removed_frame(unit_id: 2)], <<>>))
    as "the message the read kept, though the socket holds no more"
  game_client.close(game:)
}

pub fn a_read_that_holds_more_messages_than_asked_for_keeps_the_rest_for_the_next_read_test() -> Nil {
  use <- owned_test.run(60_000)
  let game =
    written_in_one_send(
      [
        unit_frame.unit_removed_frame(unit_id: 1),
        unit_frame.unit_removed_frame(unit_id: 2),
        unit_frame.unit_removed_frame(unit_id: 3),
      ],
      after: <<>>,
    )
  assert game_client.read(game:, count: 2)
    == [
      unit_frame.unit_removed_frame(unit_id: 1),
      unit_frame.unit_removed_frame(unit_id: 2),
    ]
    as "the first two messages, though the one read held a third"
  assert game_client.read(game:, count: 1)
    == [unit_frame.unit_removed_frame(unit_id: 3)]
    as "the third message, which the first read kept"
  game_client.nothing_more(game:)
  game_client.close(game:)
}

pub fn a_pong_that_arrives_with_the_message_before_it_is_read_after_that_message_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(pong) = frame.encode(0x0001, <<7:size(8)>>) as "a pong frames"
  let game =
    written_in_one_send(
      [unit_frame.unit_removed_frame(unit_id: 1)],
      after: pong,
    )
  assert game_client.read(game:, count: 1)
    == [unit_frame.unit_removed_frame(unit_id: 1)]
    as "the message, though the one read held the pong too"
  assert game_client.read_pong(game:) == 7 as "the pong, which the read kept"
  game_client.nothing_more(game:)
  game_client.close(game:)
}

pub fn nothing_more_fails_when_a_read_kept_a_message_the_test_did_not_read_test() -> Nil {
  use <- owned_test.run(60_000)
  assert crashes(fn() {
    let game =
      written_in_one_send(
        [
          unit_frame.unit_removed_frame(unit_id: 1),
          unit_frame.unit_removed_frame(unit_id: 2),
        ],
        after: <<>>,
      )
    assert game_client.read(game:, count: 1)
      == [unit_frame.unit_removed_frame(unit_id: 1)]
    game_client.nothing_more(game:)
  })
    as "the second message was written and not read"
}

fn bare(message_id: Int) -> Frame {
  Frame(message_id, <<>>)
}

pub fn the_innate_passives_cast_is_dropped_only_after_the_0x61_of_an_entry_test() -> Nil {
  use <- owned_test.run(60_000)
  // 0x7FF, 0x7F4 and 0x7FE before 0x61 are not the passive's cast (the entry's
  // last effect writes it after 0x61, `world_entry.StartStanding`).
  let frames = [
    bare(0x00AD),
    bare(0x07FF),
    bare(0x07F4),
    bare(0x0061),
    bare(0x07FF),
    bare(0x07F4),
    bare(0x07FE),
    bare(0x01DA),
    bare(0x01BC),
    bare(0x01BC),
    bare(0x01BC),
    bare(0x01BC),
  ]
  let kept = [
    bare(0x00AD),
    bare(0x07FF),
    bare(0x07F4),
    bare(0x0061),
    bare(0x01DA),
    bare(0x01BC),
    bare(0x01BC),
    bare(0x01BC),
    bare(0x01BC),
  ]
  // The character writes the daily login window's state after the unit's burst
  // (`game_client.world_entry_character_ids`); the entry read takes it off the connection.
  let game =
    written_in_one_send(list.append(frames, [bare(0x096E)]), after: <<>>)
  assert game_client.read_entry(game:) == kept
    as "the entry read drops the cast after 0x61 and keeps the same ids before it"
  game_client.close(game:)
  assert game_client.frames_without_passive_cast(frames:) == kept
    as "the frames drop the cast after 0x61 alike"
  assert game_client.without_passive_cast(
      ids: list.map(frames, fn(frame) { frame.message_id }),
    )
    == list.map(kept, fn(frame) { frame.message_id })
    as "the ids drop the cast after 0x61 alike"
}

pub fn a_read_returns_its_message_after_any_number_of_other_frames_test() -> Nil {
  use <- owned_test.run(60_000)
  // Three hundred other messages come first: the read drops each and goes on, with
  // no count of reads or time that ends it before the wanted message.
  let others =
    list.repeat(Nil, times: 300)
    |> list.index_map(fn(_, index) {
      unit_frame.unit_removed_frame(unit_id: index + 1)
    })
  let wanted = bare(0x01C8)
  let game = written_in_one_send(list.append(others, [wanted]), after: <<>>)
  assert game_client.read_message(game:, have: <<>>, message_id: 0x01C8)
    == #(wanted, <<>>)
    as "the wanted message, with nothing kept beyond it"
  game_client.nothing_more(game:)
  game_client.close(game:)
}

pub fn a_read_until_waits_for_the_rest_of_a_message_that_arrives_in_parts_test() -> Nil {
  use <- owned_test.run(60_000)
  // One socket read gives at most the system's buffer (9216 bytes on macOS), so
  // a message the server wrote whole can reach the client in parts. The peer
  // writes the rest only once the client has taken the first part.
  let #(listener, port) = frame_peer.listen()
  let client = login_client.connect(port)
  let peer = frame_peer.accept(listener)
  let cipher = game_client.session_cipher(session_key: <<1:128>>)
  let assert Ok(whole) =
    encrypted_frame.wrap(
      GameWrapper,
      unit_frame.unit_removed_frame(unit_id: 5),
      cipher,
    )
    as "the message wraps"
  let assert Ok(first) = bit_array.slice(whole, 0, 5)
  let assert Ok(rest) =
    bit_array.slice(whole, 5, bit_array.byte_size(whole) - 5)
  frame_peer.write(peer, first)
  let _writer =
    process.spawn(fn() {
      event_wait.until("the client to have taken the first part", fn() {
        frame_peer.bytes_received(client) >= bit_array.byte_size(first)
      })
      frame_peer.write(peer, rest)
    })
  let game = game_client.new(socket: client, cipher:, limit: socket_read.Open)
  assert game_client.read_until(game:, have: <<>>, found: fn(frames) {
      frames != []
    })
    == #([unit_frame.unit_removed_frame(unit_id: 5)], <<>>)
    as "the message, though its bytes came in two reads"
  game_client.close(game:)
}

/// The 0x938 that changes the weapon state (stat 15) of the unit to this value.
fn sheathed_frame(unit_id unit_id: Int, value value: Int) -> Frame {
  let assert Ok(body) =
    unit_stat_changed.encode(UnitStatChanged(
      unit_id:,
      change: unit_stat_change.Sheathed(UnitStatSheathed(value:)),
    ))
    as "the stat change encodes"
  Frame(message_id: 0x0938, body:)
}

pub fn a_stat_15_of_another_players_unit_reaches_the_bot_as_its_weapons_state_test() -> Nil {
  use <- owned_test.run(5000)
  // The client's ApplyUnitStat case 15 reads the integer: non-zero sheathes the unit, 0 draws
  // it. The server tells the stat to the other players only, so the bot's own unit is not read.
  let frames = [
    sheathed_frame(unit_id: 9, value: 1),
    sheathed_frame(unit_id: 9, value: 0),
    sheathed_frame(unit_id: 77, value: 0),
    Frame(message_id: 0x0001, body: <<>>),
  ]
  assert game_client.sheathed_in(frames:, own_unit_id: 77) == [#(9, 1), #(9, 0)]
    as "unit 9's two states in order, the bot's own unit 77 ignored, a non-stat frame ignored"
  assert game_client.sheathed_in(frames:, own_unit_id: 9) == [#(77, 0)]
    as "another own unit ignores that unit's states"
}

/// The body of the loot notice the client's own reader took whole (`vector.opcode.0x7f2.body`):
/// the corpse 77, the parent 12, the explosion bit set and two items, loot ids 5 and 6.
const notice_vector =
  "4d0000000c000000050000000a00000000000000da0700000a00000016a60e00a0a279eb00000000000065cdbd09000000000000c000000040000000c07d0000a00000006061ea00002a9ab70e000000000050d6dc9b00000004000000feffffffffffffffffff00600c00000000000000"

pub fn the_bot_reads_a_loot_notify_into_owner_parent_explosion_and_items_test() -> Nil {
  use <- owned_test.run(5000)
  let frames = [
    tutorial_bot_support.created_beast(unit_id: 1),
    Frame(message_id: 0x07F2, body: message_support.hex(notice_vector)),
  ]
  let assert [notice] = game_client.loot_notices_in(frames:)
    as "the one 0x07F2 among the frames is read, the 0x0262 beside it left"
  assert notice.owner_unit_id == 77 as "the corpse's unit id"
  assert notice.parent_unit_id == 12 as "the parent unit id"
  assert notice.explosion == 1 as "the message's explosion bit"
  assert list.map(notice.items, fn(item) { item.loot_id }) == [5, 6]
    as "the loot ids of its items, in order"
  assert game_client.loot_notices_in(frames: [
      Frame(message_id: 0x0355, body: <<>>),
    ])
    == []
    as "a frame of another message holds no notice"
}

pub fn the_bot_reads_a_loot_remove_and_a_loot_taken_test() -> Nil {
  use <- owned_test.run(5000)
  assert game_client.loot_removals_in(frames: [
      Frame(message_id: 0x08A1, body: message_support.hex("4d000000")),
    ])
    == [77]
    as "0x08A1 gives the corpse whose loot is gone"
  let item =
    LootItem(
      loot_id: 5,
      loot_type: 1,
      item_id: 14_838,
      amount: 1,
      can_loot: 1,
      requires_roll: 0,
      master_only: 0,
      explosion: 0,
      roll_time_ms: 0,
      circuit_random: 0,
      glyph_random: 0,
      item_quality_id: 0,
      master_list: [],
    )
  let taken = LootTaken(owner_unit_id: 77, looter_unit_id: 0x3001, item:)
  assert game_client.loot_taken_in(frames: [
      Frame(message_id: 0x08A5, body: bit_stream.must(taken, loot_taken.encode)),
    ])
    == [taken]
    as "0x08A5 gives the corpse, the looter and the drop"
  let added =
    loadout_support.added_for(
      item: loadout_support.item(location: 1, index: 3, id: 14_838),
      reason: 15,
    )
  let assert [held] = game_client.held_items_in(frames: [added])
    as "0x0111 gives its item"
  assert held.reason == 15 && held.item.item_id == 14_838
    as "with the reason it was added for"
}

pub fn the_bot_reads_a_type_18_unit_into_a_pickup_with_its_loot_id_and_server_position_test() -> Nil {
  use <- owned_test.run(5000)
  let beast = tutorial_bot_support.created_beast(unit_id: 3)
  let assert [creature] = game_client.creatures_created_in(frames: [beast])
    as "the beast's creation is a creature's"
  let place = game_client.placed_by_tail(tail: creature.tail)
  assert game_client.pickups_in(frames: [
      beast,
      tutorial_bot_support.created_pickup(unit_id: 4242),
    ])
    == [game_client.Pickup(loot_id: 4242, item_id: 1, place:)]
    as "the pickup unit's id is its loot id and its place is the tail's first position command; a creature is no pickup"
}

pub fn a_creature_created_at_health_0_is_a_body_test() -> Nil {
  use <- owned_test.run(5000)
  // `opcode.0x262.creature`: stat 0 at 0 creates the creature dead, which a character that
  // enters beside a body is sent.
  let alive_after_creation = fn(alive, health) {
    let assert Ok(body) =
      unit_create_creature.encode(creature_unit.create(
        spawn: spawn_support.battle_beast(number: 1, x: 0.0),
        unit_id: 42,
        health:,
        shield: None,
        interrupt_armor: None,
        server_time_estimate_start: 0,
      ))
      as "a creature's 0x262 encodes"
    game_client.alive_after(alive:, unit_id: 42, frames: [
      Frame(message_id: 0x0262, body:),
    ])
  }
  assert !alive_after_creation(True, 0) as "a body, whatever stood before"
  assert alive_after_creation(False, 52) as "a creature that came back"
}
