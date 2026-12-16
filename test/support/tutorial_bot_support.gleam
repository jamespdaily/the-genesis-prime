//// The entries and environments the tutorial bot's tests play over: the frames an entry of the
//// Exile's first quest holds for a given bag, the bot's environment on the committed fixture's
//// rows, and a peer the test writes to and reads what the client sent from. The player's vector
//// is the client's (`vector.opcode.0x262.roxo_alive`).

import bots/fight_plan
import bots/game_client.{type Game}
import bots/login_client
import bots/quest_plan
import bots/row_data
import bots/silence
import bots/socket_read
import bots/tutorial_bot
import genesis_prime/data/message/chat_channel_joined.{ChatChannelJoined}
import genesis_prime/data/message/client_control_granted.{ClientControlGranted}
import genesis_prime/data/message/float32
import genesis_prime/data/message/relayed_movement
import genesis_prime/data/message/unit_create_creature.{
  type UnitCreateCreature, UnitCreateCreature,
}
import genesis_prime/data/message/unit_create_pinata.{UnitCreatePinata}
import genesis_prime/data/message/unit_create_tail.{UnitCreateTail}
import genesis_prime/data/message/unit_movement.{UnitMovement}
import genesis_prime/data/message/unit_position_command.{UnitPositionCommand}
import genesis_prime/data/message/world_message
import genesis_prime/platform/socket/cipher.{type Cipher}
import genesis_prime/platform/socket/encrypted_frame
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/shared/creature/creature_unit
import gleam/dict
import gleam/erlang/process.{type Subject}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set.{type Set}
import gleam/string
import mug
import shared/creature/spawn_support
import support/already_there
import support/fixture_tables
import support/frame_peer
import support/loadout_support
import support/message_support
import support/quest_plan_support

/// The unit of the character of the client's vector `vector.opcode.0x262.roxo_alive`
/// (`character_message_vector_test`), which the bot places itself by.
const player_vector =
  "0100000054000000000000004000e02105f0068007f006000230054007f006d006000730074007f006e006500630020000000000000000000000000000000001800800000000000010c44cfb639168913c70dfdffd908003000084210000842100000000008053e0140000000000000000000000004000000000000000000040000000000000000000000000"

/// The Medic's bag: Discharge, Gamma Rays and Paralytic Surge, Spell4Base 38201, 16322 and
/// 26543 (Spell4 42352's spell4BaseId) at bag index 0 to 2.
pub const medic_bag = [#(0, 38_201), #(1, 16_322), #(2, 26_543)]

/// The quest the entry grants the Exile (Quest2 10513), which the callers expect the route to
/// start with.
pub const route_start = 10_513

/// The frames of an entry that granted `quest_id` and gave the ability bag `bag`, as
/// bag slot and Spell4Base: the player's unit, the control grant, the zone channel and
/// the grant's 0x35C.
pub fn entry_with(
  quest_id quest_id: Int,
  bag bag: List(#(Int, Int)),
) -> List(Frame) {
  let #(state_id, state_body) =
    message_support.quest_state_frame(quest: quest_id, state: 1)
  list.flatten([
    [
      Frame(message_id: 0x0262, body: message_support.hex(player_vector)),
      message_support.encoded_frame(
        0x0636,
        client_control_granted.encode(ClientControlGranted(
          echo_value: 5,
          reset_movement: 0,
          unit_id: 1,
        )),
      ),
      message_support.encoded_frame(
        0x01BC,
        chat_channel_joined.encode(ChatChannelJoined(
          channel_type: 9,
          channel_id: 1,
          name: "",
          unread_4: 0,
          custom_channel_slot: 0,
          unread_6: 0,
        )),
      ),
    ],
    list.map(bag, fn(held) {
      loadout_support.added(item: loadout_support.item(
        location: 4,
        index: held.0,
        id: held.1,
      ))
    }),
    [Frame(message_id: state_id, body: state_body)],
  ])
}

/// A connection to a peer that writes nothing, whose reads end by `limit`.
pub fn peer_game(limit limit: socket_read.Limit) -> Game {
  let #(listener, port) = frame_peer.listen()
  frame_peer.write_once_accepted(listener, <<>>)
  game_client.new(
    socket: login_client.connect(port),
    cipher: game_client.session_cipher(session_key: <<1:128>>),
    limit:,
  )
}

/// The zone the Exile Medic (CharacterCreation 477) starts in, over the fixture.
pub fn start_zone() -> Int {
  let assert Ok(zone) =
    row_data.start_zone_of(tables: fixture_tables.shared(), creation_id: 477)
    as "the fixture's tables hold the Exile Medic's start"
  zone
}

/// A condition that never ends a run before its last action.
pub fn never(_log: quest_plan.Log) -> Bool {
  False
}

/// The fight rows over the fixture's plans and areas, with the aggro ring the migrations
/// seed (`spawn_support.numbers`).
pub fn fight_rows() -> fight_plan.Rows {
  row_data.rows_over(
    tables: fixture_tables.shared(),
    aggro_range_metres: spawn_support.numbers.aggro_range,
  )
}

/// The bot's environment over the fixture's rows, which moves no clock and reads nothing.
pub fn env(spawns spawns: Option(Set(Int))) -> tutorial_bot.Env {
  env_with(
    spawns:,
    sources: quest_plan_support.sources(),
    advance: fn(_) { Nil },
    reading: fn(_, have) { #([], have) },
  )
}

/// The environment with the plan's sources, the clock and the reading of the caller's.
pub fn env_with(
  spawns spawns: Option(Set(Int)),
  sources sources: quest_plan.Sources,
  advance advance: fn(Int) -> Nil,
  reading reading: fn(Game, BitArray) -> #(List(Frame), BitArray),
) -> tutorial_bot.Env {
  tutorial_bot.Env(
    advance:,
    rows: fight_rows(),
    settled: fn(_) { Nil },
    reading:,
    spawns:,
    places: dict.new(),
    sources:,
    silence: silence.Final,
    heard: fn(_, _) { Nil },
  )
}

/// The beast of the client's vector `opcode.0x262.creature` (Creature2 73464 at (-131.5,
/// -875.25, 333.5)), which a unit of another creature or id is made from.
const beast_vector =
  "01 10 00 00 00 be 47 00 00 02 40 03 00 00 a0 08 00 00 00 00 00 00 00 10 02 00 70 60 18 00 5a 8b 18 00 d8 74 88 03 00 00 fe 01 00 00 00 00 00 00 00 00 00 00 00 00 00 00 10 5a 84 16 00 00 00 00 00 00 00 00 00 00 00 00 08 00 00 00 00 00 00 00 00 00 08 00 00 00 00 00 00 00 a0 f8 0c 00 00"

/// The 0x262 that creates a unit of the creature: the beast's vector with its unit and
/// creature changed.
pub fn created_creature(
  unit_id unit_id: Int,
  creature_id creature_id: Int,
) -> Frame {
  created_changing(fn(beast) {
    UnitCreateCreature(..beast, unit_id:, creature_id:)
  })
}

/// The 0x262 that creates a unit of the creature as `created_creature` does, with the
/// faction its tail gives (`factionId` of the creature's Creature2 row).
pub fn created_creature_of_faction(
  unit_id unit_id: Int,
  creature_id creature_id: Int,
  faction_id faction_id: Int,
) -> Frame {
  created_changing(fn(beast) {
    UnitCreateCreature(
      ..beast,
      unit_id:,
      creature_id:,
      tail: UnitCreateTail(..beast.tail, faction_id:),
    )
  })
}

/// The 0x262 that creates a unit of the creature as `created_creature` does, tagged by the
/// player of unit `tagger_unit_id` in its tail (`creature_unit.with_tagger`, the server's
/// own frame for a viewer that arrives after the tag).
pub fn created_creature_tagged(
  unit_id unit_id: Int,
  creature_id creature_id: Int,
  tagger_unit_id tagger_unit_id: Int,
) -> Frame {
  created_changing(fn(beast) {
    creature_unit.with_tagger(
      unit: UnitCreateCreature(..beast, unit_id:, creature_id:),
      tagger_unit_id:,
    )
  })
}

/// The 0x262 of the beast's vector as `change` makes it.
fn created_changing(
  change change: fn(UnitCreateCreature) -> UnitCreateCreature,
) -> Frame {
  let assert Ok(beast) =
    unit_create_creature.decode(message_support.hex(beast_vector))
    as "the vector is a creature's creation"
  let assert Ok(body) = unit_create_creature.encode(change(beast))
    as "the creation encodes"
  Frame(message_id: 0x0262, body:)
}

/// The creation of a unit of Creature2 73464 under the unit id, as the vector holds it.
pub fn created_beast(unit_id unit_id: Int) -> Frame {
  created_creature(unit_id:, creature_id: 73_464)
}

/// The x of a unit 5 metres from where the player's vector stands (4605.65, -7.571,
/// 494.996), well inside the player's sight.
const beside_x = 4600.65

/// The 0x0638 that puts the unit `unit_id` at `x` on the line of the player's vector, which
/// puts it `4605.65 - x` metres from the player.
pub fn moved_to(unit_id unit_id: Int, x x: Float) -> Frame {
  let assert Ok(body) =
    unit_movement.encode(
      UnitMovement(
        unit_id:,
        server_time: 0,
        reset_movement: 0,
        kept: 0,
        commands: [
          relayed_movement.Position(UnitPositionCommand(
            x: float32.to_bits(x),
            y: float32.to_bits(-7.571),
            z: float32.to_bits(494.996),
            blends: 0,
          )),
        ],
      ),
    )
    as "a 0x0638 encodes"
  Frame(message_id: 0x0638, body:)
}

/// The 0x0638 that puts the unit `unit_id` 5 metres from where the player's vector stands.
pub fn moved_beside_the_player(unit_id unit_id: Int) -> Frame {
  moved_to(unit_id:, x: beside_x)
}

/// A unit of the creature standing beside the player: its creation and its place.
pub fn standing_beside_the_player(
  unit_id unit_id: Int,
  creature_id creature_id: Int,
) -> List(Frame) {
  standing_at(unit_id:, creature_id:, x: beside_x)
}

/// A unit of the creature standing at `x` (see `moved_to`): its creation and its place.
pub fn standing_at(
  unit_id unit_id: Int,
  creature_id creature_id: Int,
  x x: Float,
) -> List(Frame) {
  [created_creature(unit_id:, creature_id:), moved_to(unit_id:, x:)]
}

/// A connection to a peer the test writes to and reads what the client sent from; `sent` holds
/// the frames taken from the connection; `written` holds a message for each `write_frames` the
/// test made, so a run can tell that bytes are on their way to the client.
pub type Peer {
  Peer(
    game: Game,
    socket: mug.Socket,
    connection: frame_peer.Connection,
    sent: Subject(Frame),
    written: Subject(Nil),
    session_key: BitArray,
  )
}

/// A peer that writes nothing until the test does, whose reads end by `limit`.
pub fn scripted_peer(limit limit: socket_read.Limit) -> Peer {
  let session_key = <<1:128>>
  let #(listener, port) = frame_peer.listen()
  let socket = login_client.connect(port)
  let connection = frame_peer.accept(listener)
  Peer(
    game: game_client.new(
      socket:,
      cipher: game_client.session_cipher(session_key:),
      limit:,
    ),
    socket:,
    connection:,
    sent: process.new_subject(),
    written: process.new_subject(),
    session_key:,
  )
}

/// The bytes of the frames as a server writes them under the session cipher of `scripted_peer`
/// and `peer_game`: each frame in the 0x3DC wrapper, each pong (0x1) as the connection's own
/// frame.
pub fn wrapped(frames frames: List(Frame)) -> BitArray {
  let cipher = game_client.session_cipher(session_key: <<1:128>>)
  list.map(frames, fn(frame) {
    case frame.message_id {
      0x0001 -> {
        let assert Ok(bytes) = frame.encode(frame.message_id, frame.body)
          as "a pong encodes"
        bytes
      }
      _ -> {
        let assert Ok(bytes) =
          encrypted_frame.wrap(encrypted_frame.GameWrapper, frame, cipher)
          as "a game message wraps"
        bytes
      }
    }
  })
  |> list.fold(<<>>, fn(held, next) { <<held:bits, next:bits>> })
}

/// Writes the frames to the client in one send, as `wrapped` makes them.
pub fn write_frames(peer peer: Peer, frames frames: List(Frame)) -> Nil {
  process.send(peer.written, Nil)
  frame_peer.write(peer.connection, wrapped(frames:))
}

/// The messages the client sent since the last take, each world message as the frame it
/// carries, in order; the peer keeps them for `all_sent`.
pub fn take_sent(peer peer: Peer) -> List(Frame) {
  let taken = unseen(peer:)
  list.each(taken, process.send(peer.sent, _))
  taken
}

/// Every message the client sent, in order.
pub fn all_sent(peer peer: Peer) -> List(Frame) {
  list.append(
    already_there.drained(
      from: peer.sent,
      because: "the support took each message itself, in this process",
    ),
    unseen(peer:),
  )
}

fn unseen(peer peer: Peer) -> List(Frame) {
  frames_of(
    frame_peer.received(peer.connection, peer.socket),
    game_client.session_cipher(session_key: peer.session_key),
  )
}

/// The frames the bytes hold, each world message (0x38C) opened to the message it carries.
fn frames_of(bytes: BitArray, cipher: Cipher) -> List(Frame) {
  list.map(kinded_frames_of(bytes, cipher), fn(kinded) { kinded.1 })
}

/// The frames the bytes hold as `frames_of` opens them, each with the send kind its 0x38C
/// carried (None for the client's own ping, which no wrapper carries).
fn kinded_frames_of(
  bytes: BitArray,
  cipher: Cipher,
) -> List(#(Option(Int), Frame)) {
  case frame.take(received: bytes) {
    Ok(Some(#(outer, rest))) -> {
      // The client's own ping (0x0) is the one frame it sends outside a wrapper.
      let wrapped = case encrypted_frame.unwrap(outer:, cipher:) {
        Ok(wrapped) -> wrapped
        Error(encrypted_frame.NotAWrapper(message_id: 0x0000)) -> outer
        Error(error) ->
          panic as {
            "the client's frame is not in its wrapper: "
            <> string.inspect(error)
          }
      }
      let sent = case wrapped.message_id {
        0x038C -> {
          let assert Ok(carried) = world_message.decode(wrapped.body)
            as "a world message decodes"
          let assert Ok(inner) = frame.parse(whole: carried.inner_frame)
            as "the world message carries a frame"
          #(Some(carried.send_kind), inner)
        }
        _ -> #(None, wrapped)
      }
      [sent, ..kinded_frames_of(rest, cipher)]
    }
    Ok(None) -> []
    Error(error) -> panic as frame.describe(error:)
  }
}

/// The messages the client sent since the last take, in order, each with the send kind of the
/// 0x38C that carried it (None for the client's own ping).
pub fn take_sent_kinded(peer peer: Peer) -> List(#(Option(Int), Frame)) {
  kinded_frames_of(
    frame_peer.received(peer.connection, peer.socket),
    game_client.session_cipher(session_key: peer.session_key),
  )
}

/// The 0x262 that creates a pickup unit (type 18) with the unit id: the beast's tail and
/// creature id with the pinata's own item fields.
pub fn created_pickup(unit_id unit_id: Int) -> Frame {
  let assert Ok(beast) =
    unit_create_creature.decode(message_support.hex(beast_vector))
    as "the vector is a creature's creation"
  let assert Ok(body) =
    unit_create_pinata.encode(UnitCreatePinata(
      unit_id:,
      creature_id: beast.creature_id,
      item_id: 1,
      item_count: 1,
      loot_type: 0,
      tail: beast.tail,
    ))
    as "the pickup's creation encodes"
  Frame(message_id: 0x0262, body:)
}
