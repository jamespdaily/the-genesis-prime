//// A scripted client's side of a game connection, over TCP against the game
//// listener: the hello it reads, the 0x58F it answers with, the cipher it keys
//// from the session key, and the messages it sends and reads after that. It is
//// written from the fact file's records (opcode.0x3, opcode.0x58f,
//// opcode.0x244, opcode.0x3dc, opcode.0x25c, opcode.0x38c) and shares only the
//// message codec, the frame and the cipher with the server, each tested
//// against the client's own vectors.
////
//// The client reads the server's hello inside 0x3DC under the base key, sends
//// 0x58F inside 0x244 under the base key, and keys its cipher from the session
//// key right after sending it (HandleLoginGameServerHello 0x140038120). Every
//// message after that goes inside 0x244 under the session key's cipher, and
//// every message from the server arrives inside 0x3DC under it.

import bots/frame_reader
import bots/login_client
import bots/socket_failure.{Silent}
import bots/socket_read.{type Limit}
import genesis_prime/data/message/ability_hold
import genesis_prime/data/message/ability_tiers
import genesis_prime/data/message/action_set
import genesis_prime/data/message/action_set_save.{ActionSetSave}
import genesis_prime/data/message/action_set_tier_change.{ActionSetTierChange}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/cancel_cast
import genesis_prime/data/message/cast_ability
import genesis_prime/data/message/cast_ability_at_point
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/chat_channel_joined
import genesis_prime/data/message/chat_line
import genesis_prime/data/message/chat_line_accepted.{type ChatLineAccepted}
import genesis_prime/data/message/choose_resurrection.{ChooseResurrection}
import genesis_prime/data/message/client_control_echoed.{ClientControlEchoed}
import genesis_prime/data/message/client_default_attack.{ClientDefaultAttack}
import genesis_prime/data/message/client_set_target.{ClientSetTarget}
import genesis_prime/data/message/combat_result
import genesis_prime/data/message/float32
import genesis_prime/data/message/game_hello_reply.{GameHelloReply}
import genesis_prime/data/message/guild_bank_item_added.{type GuildBankItemAdded}
import genesis_prime/data/message/guild_bank_item_count.{type GuildBankItemCount}
import genesis_prime/data/message/guild_bank_item_removed.{
  type GuildBankItemRemoved,
}
import genesis_prime/data/message/guild_bank_tab.{type GuildBankTab}
import genesis_prime/data/message/half_float
import genesis_prime/data/message/held_item.{type HeldItem}
import genesis_prime/data/message/innate_index_set
import genesis_prime/data/message/interaction_request.{InteractionRequest}
import genesis_prime/data/message/item_added
import genesis_prime/data/message/item_count_changed.{type ItemCountChanged}
import genesis_prime/data/message/loot_notify.{type LootNotify}
import genesis_prime/data/message/loot_remove
import genesis_prime/data/message/loot_taken.{type LootTaken}
import genesis_prime/data/message/loot_vacuum.{LootVacuum}
import genesis_prime/data/message/movement_command.{type MovementCommand}
import genesis_prime/data/message/movement_float_vector
import genesis_prime/data/message/movement_kind_5.{type MovementKind5}
import genesis_prime/data/message/movement_path
import genesis_prime/data/message/movement_rotation.{MovementRotation}
import genesis_prime/data/message/movement_state_flags.{MovementStateFlags}
import genesis_prime/data/message/play_character.{PlayCharacter}
import genesis_prime/data/message/player_health
import genesis_prime/data/message/player_movement.{PlayerMovement}
import genesis_prime/data/message/relayed_movement
import genesis_prime/data/message/replay_level_up.{ReplayLevelUp}
import genesis_prime/data/message/resurrection_window.{type ResurrectionWindow}
import genesis_prime/data/message/send_chat_line.{SendChatLine}
import genesis_prime/data/message/send_whisper.{SendWhisper}
import genesis_prime/data/message/server_hello
import genesis_prime/data/message/shared_item.{type SharedItem}
import genesis_prime/data/message/spell_cast_confirmed
import genesis_prime/data/message/spell_cast_refused
import genesis_prime/data/message/spell_effect_info
import genesis_prime/data/message/spell_effect_result
import genesis_prime/data/message/spell_effect_tick
import genesis_prime/data/message/spell_finished
import genesis_prime/data/message/spell_go
import genesis_prime/data/message/spell_missed
import genesis_prime/data/message/spell_position.{type SpellPosition}
import genesis_prime/data/message/spell_started
import genesis_prime/data/message/spell_targets_removed
import genesis_prime/data/message/spell_threshold_closed
import genesis_prime/data/message/spell_threshold_ended
import genesis_prime/data/message/spell_threshold_index
import genesis_prime/data/message/spell_threshold_opened
import genesis_prime/data/message/start_movement
import genesis_prime/data/message/static_unit_type
import genesis_prime/data/message/take_loot.{TakeLoot}
import genesis_prime/data/message/toggle_weapons.{ToggleWeapons}
import genesis_prime/data/message/unit_combat_state
import genesis_prime/data/message/unit_create_bind_point
import genesis_prime/data/message/unit_create_creature.{type UnitCreateCreature}
import genesis_prime/data/message/unit_create_destructible.{
  type UnitCreateDestructible,
}
import genesis_prime/data/message/unit_create_door
import genesis_prime/data/message/unit_create_ghost.{type UnitCreateGhost}
import genesis_prime/data/message/unit_create_harvest.{type UnitCreateHarvest}
import genesis_prime/data/message/unit_create_mailbox
import genesis_prime/data/message/unit_create_mount.{type UnitCreateMount}
import genesis_prime/data/message/unit_create_pet.{type UnitCreatePet}
import genesis_prime/data/message/unit_create_pinata.{type UnitCreatePinata}
import genesis_prime/data/message/unit_create_player.{type UnitCreatePlayer}
import genesis_prime/data/message/unit_create_plug.{type UnitCreatePlug}
import genesis_prime/data/message/unit_create_portal
import genesis_prime/data/message/unit_create_static
import genesis_prime/data/message/unit_create_tail.{type UnitCreateTail}
import genesis_prime/data/message/unit_death_state
import genesis_prime/data/message/unit_destroyed
import genesis_prime/data/message/unit_health
import genesis_prime/data/message/unit_movement
import genesis_prime/data/message/unit_position_command.{UnitPositionCommand}
import genesis_prime/data/message/unit_property
import genesis_prime/data/message/unit_pvp_flags
import genesis_prime/data/message/unit_stat_absorption.{UnitStatAbsorption}
import genesis_prime/data/message/unit_stat_change
import genesis_prime/data/message/unit_stat_changed
import genesis_prime/data/message/unit_stat_interrupt_armor.{
  UnitStatInterruptArmor,
}
import genesis_prime/data/message/unit_stat_level.{UnitStatLevel}
import genesis_prime/data/message/unit_stat_sheathed.{UnitStatSheathed}
import genesis_prime/data/message/unit_stat_shield.{UnitStatShield}
import genesis_prime/data/message/unit_tag
import genesis_prime/data/message/unit_target
import genesis_prime/data/message/unit_threat
import genesis_prime/data/message/world_message.{WorldMessage}
import genesis_prime/data/message/world_zone_changed.{WorldZoneChanged}
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{GameFormulaId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place
import genesis_prime/link/link as game_link
import genesis_prime/platform/socket/cipher.{type Cipher}
import genesis_prime/platform/socket/encrypted_frame.{ClientWrapper}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/shared/chat/chat_channel
import genesis_prime/shared/combat/area.{Point}
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/creature/creature_route
import genesis_prime/shared/creature/static_object
import genesis_prime/shared/spell/target_mechanic.{type Kind}
import genesis_prime/shared/unit/unit_fields
import gleam/bit_array
import gleam/bool
import gleam/dict.{type Dict}
import gleam/erlang/process.{type Subject}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import mug
import tools/open_wait

/// A connection that has sent 0x58F: the socket and the cipher the session
/// key made, and `kept`, a mailbox of the process that made the connection,
/// where `read` leaves the bytes it read beyond the count it was asked for, so
/// the next read of any kind starts there however the socket's reads were
/// split. Only the process that made the connection reads it. Its reads wait
/// by its `limit`: a test's have none of their own (`socket_read.Open`), and a
/// load client's stop the process when the server does not answer in time
/// (`socket_read.Within`).
pub type Game {
  Game(
    socket: mug.Socket,
    cipher: Cipher,
    kept: Subject(BitArray),
    limit: Limit,
  )
}

/// A connection over `socket` whose messages come under `cipher`, with nothing
/// kept from an earlier read, and reads that wait by `limit`.
pub fn new(
  socket socket: mug.Socket,
  cipher cipher: Cipher,
  limit limit: Limit,
) -> Game {
  Game(socket:, cipher:, kept: process.new_subject(), limit:)
}

/// The cipher the client keys from the session key right after sending 0x58F
/// (HandleLoginGameServerHello 0x140038120).
pub fn session_cipher(session_key session_key: BitArray) -> Cipher {
  let assert Ok(session) = game_link.rekeyed(session_key:)
    as "the session key makes a cipher"
  session
}

/// The bytes the client writes for a message: its frame inside 0x244 under
/// `cipher`.
pub fn client_bytes(
  message_id message_id: Int,
  body body: BitArray,
  cipher cipher: Cipher,
) -> BitArray {
  let assert Ok(bytes) =
    encrypted_frame.wrap(ClientWrapper, Frame(message_id, body), cipher)
    as "the message wraps"
  bytes
}

/// The body of 0x58F: the account id of the 0x03DB the client was handed, the
/// 16-byte session key, a 64-bit 0, the account name and the 32-bit 3
/// (opcode.0x58f).
pub fn hello_reply_body(
  account_id account_id: Int,
  session_key session_key: BitArray,
  account_name account_name: String,
) -> BitArray {
  let assert Ok(body) =
    game_hello_reply.encode(GameHelloReply(
      account_id:,
      session_key:,
      zero: 0,
      account_name:,
      three: 3,
    ))
    as "0x58F encodes"
  body
}

/// The bytes of 0x58F inside 0x244 under the base key.
fn hello_reply(
  account_id account_id: Int,
  session_key session_key: BitArray,
  account_name account_name: String,
) -> BitArray {
  client_bytes(
    message_id: game_hello_reply.message_id,
    body: hello_reply_body(account_id:, session_key:, account_name:),
    cipher: cipher.base(),
  )
}

/// The message inside a 0x3DC frame the server wrote, opened under `cipher`.
pub fn in_the_game_wrapper(outer outer: Frame, cipher cipher: Cipher) -> Frame {
  assert outer.message_id == 0x03DC
    as "opcode.0x3dc: every game server message arrives inside 0x3DC"
  let assert Ok(inner) = encrypted_frame.unwrap(outer, cipher)
    as "the message opens under the cipher"
  inner
}

/// Connects to the game listener and reads its hello: message 3 inside 0x3DC
/// under the base key, with the build and the message table checksum the client
/// checks (opcode.0x3).
fn open(port: Int, limit: Limit) -> mug.Socket {
  let socket = login_client.connect(port)
  let waiting_for = "the game server's hello"
  let outers =
    socket_failure.received(
      frame_reader.read(have: <<>>, count: 1, next: fn() {
        socket_read.receive(socket:, limit:, what: waiting_for)
      }),
      waiting_for:,
      limit:,
    )
  let assert [outer, ..] = outers as "a read of one frame gives it"
  assert outer.message_id == 0x03DC
    as "opcode.0x3dc: the game server's hello arrives inside 0x3DC"
  let assert Ok(hello) = encrypted_frame.unwrap(outer, cipher.base())
    as "the hello opens under the base key, which the game connection holds until 0x58F"
  assert hello.message_id == 0x0003 as "opcode.0x3: the hello is message 3"
  let assert Ok(decoded) = server_hello.decode(hello.body)
    as "the hello decodes"
  assert decoded.build == 16_042 && decoded.message_table_checksum == 0x097998A0
    as "opcode.0x3: the client checks build 16042 and checksum 0x097998A0"
  socket
}

/// Answers the hello with 0x58F inside 0x244 under the base key, then keys
/// the cipher from the session key.
pub fn answer_hello(
  socket socket: mug.Socket,
  account_id account_id: Int,
  session_key session_key: BitArray,
  account_name account_name: String,
  limit limit: Limit,
) -> Game {
  socket_failure.sent(
    mug.send(socket, hello_reply(account_id:, session_key:, account_name:)),
    during: "the reply to the game server's hello",
  )
  new(socket:, cipher: session_cipher(session_key:), limit:)
}

/// Connects, reads the hello and answers it with the account id of the 0x03DB
/// the client was handed. The reads of the game it gives wait by `limit`.
pub fn connect(
  port port: Int,
  account_id account_id: Int,
  session_key session_key: BitArray,
  account_name account_name: String,
  limit limit: Limit,
) -> Game {
  answer_hello(
    socket: open(port, limit),
    account_id:,
    session_key:,
    account_name:,
    limit:,
  )
}

/// Sends a message inside 0x244 under the session cipher.
pub fn send(
  game game: Game,
  message_id message_id: Int,
  body body: BitArray,
) -> Nil {
  send_bytes(
    game:,
    bytes: client_bytes(message_id:, body:, cipher: game.cipher),
  )
}

/// Sends a create-character request the way LuaCreateCharacter does: the 0x25B
/// frame goes into 0x25C as plain bytes, and the whole 0x25C frame is ciphered
/// once, after its length, inside 0x244 (opcode.0x25c; LuaCreateCharacter
/// 0x140023e90, the one cipher call 0x140024b0c).
pub fn send_create(game game: Game, body body: BitArray) -> Nil {
  let assert Ok(plain) = frame.encode(0x025B, body) as "0x25B frames"
  send(game:, message_id: 0x025C, body: plain)
}

/// The body of 0x38C that carries a world message: its 5-bit value `kind` and
/// the message's whole frame (opcode.0x38c).
pub fn world_body(
  kind kind: Int,
  message_id message_id: Int,
  body body: BitArray,
) -> BitArray {
  let assert Ok(inner) = frame.encode(message_id, body) as "the message frames"
  let assert Ok(carried) =
    world_message.encode(WorldMessage(send_kind: kind, inner_frame: inner))
    as "0x38C encodes"
  carried
}

/// The ids the client sends through SendWorldMessageKind0B, at the kind 11
/// (0x1403f4740; `opcode.0x38c.send_kind`).
const world_ids_at_kind_11 = [
  0x01BA, 0x01BD, 0x01BE, 0x01C3, 0x01CD, 0x01CE, 0x01CF, 0x01D0, 0x01D2, 0x01D4,
  0x0398, 0x03B3, 0x03B4, 0x03B7, 0x03BC, 0x03BD, 0x03BF, 0x03C1, 0x03C2, 0x03C7,
  0x03C8, 0x0406, 0x0408, 0x0411, 0x0412, 0x0428, 0x042B, 0x042E, 0x0446, 0x044A,
  0x045C, 0x0463, 0x0490, 0x04B1, 0x0512, 0x0513, 0x0515, 0x0518, 0x052A, 0x052C,
  0x052D, 0x052F, 0x0538, 0x0546, 0x0549, 0x054B, 0x057C, 0x0597, 0x059C, 0x0693,
  0x0719, 0x071B, 0x076E, 0x076F, 0x07B4, 0x07B6, 0x07CC, 0x0959,
]

/// The ids the client sends on the game connection through 0x140016010, also at
/// the kind 11 (`opcode.0x38c.send_kind`).
const game_ids_at_kind_11 = [
  0x03F2, 0x078F, 0x0799, 0x079A, 0x079E, 0x0828, 0x0839,
]

/// The ids the client sends on the game connection through SendGameMessageKind13,
/// at the kind 19 (0x1400161d0; `opcode.0x38c.send_kind`).
const game_ids_at_kind_19 = [
  0x0233, 0x0397, 0x039B, 0x039D, 0x039E, 0x03A1, 0x03A2, 0x03A7, 0x03AC, 0x03AF,
  0x03CD, 0x03D3, 0x03D4, 0x03E7, 0x03F1, 0x0770, 0x07C6, 0x0823, 0x0825, 0x082A,
  0x082C, 0x082D, 0x082E,
]

/// The 5-bit kind the client writes in 0x038C for a message id
/// (`opcode.0x38c.send_kind`): 19 for the ids of SendGameMessageKind13, 11 for
/// those of SendWorldMessageKind0B and of 0x140016010, and 3 for every other id,
/// which is SendWorldMessage's. No id goes through two senders, and an id no sender
/// writes goes at 3.
pub fn world_send_kind(message_id message_id: Int) -> Int {
  case
    list.contains(game_ids_at_kind_19, message_id),
    list.contains(world_ids_at_kind_11, message_id)
    || list.contains(game_ids_at_kind_11, message_id)
  {
    True, _ -> 19
    False, True -> 11
    False, False -> 3
  }
}

/// The body of 0x38C the client sends for a world message: the kind of the
/// sender it sends this id through (`world_send_kind`), then the message's whole
/// frame.
pub fn world_message_body(
  message_id message_id: Int,
  body body: BitArray,
) -> BitArray {
  world_body(kind: world_send_kind(message_id:), message_id:, body:)
}

/// Sends a world message as the client does: inside 0x038C
/// (`world_message_body`), inside 0x244 under the session cipher.
pub fn send_world(
  game game: Game,
  message_id message_id: Int,
  body body: BitArray,
) -> Nil {
  send(game:, message_id: 0x038C, body: world_message_body(message_id:, body:))
}

/// The bytes of a message the bot built whole. A message that does not encode is the bot's own
/// fault, which stops it.
pub fn encoded_body(encoded: Result(BitArray, error)) -> BitArray {
  case encoded {
    Ok(body) -> body
    Error(error) ->
      panic as { "the bot's message encodes: " <> string.inspect(error) }
  }
}

/// Sends the encoded message as a world message, and reads nothing.
pub fn send_encoded(
  game game: Game,
  message_id message_id: Int,
  encoded encoded: Result(BitArray, error),
) -> Nil {
  send_world(game:, message_id:, body: encoded_body(encoded))
}

/// Sends a click on a unit as the client does (0x07EA): `kind` is the interaction the client
/// marks the unit with.
pub fn click(game game: Game, unit_id unit_id: Int, kind kind: Int) -> Nil {
  let assert Ok(body) =
    interaction_request.encode(InteractionRequest(unit_id:, kind:))
    as "0x7EA encodes"
  send_world(game:, message_id: interaction_request.message_id, body:)
}

/// Sends world messages, in the order given, in one socket write, so the connection takes them
/// from one read: the ones after a message that asks wait until its answer and are taken right
/// after it, before anything another process sent meanwhile.
pub fn send_worlds(
  game game: Game,
  messages messages: List(#(Int, BitArray)),
) -> Nil {
  send_bytes(
    game:,
    bytes: bit_array.concat(
      list.map(messages, fn(message) {
        client_bytes(
          message_id: 0x038C,
          body: world_message_body(message_id: message.0, body: message.1),
          cipher: game.cipher,
        )
      }),
    ),
  )
}

/// Writes bytes to the socket as the client's one write.
fn send_bytes(game game: Game, bytes bytes: BitArray) -> Nil {
  socket_failure.sent(
    mug.send(game.socket, bytes),
    during: "a message to the game server",
  )
}

/// Sends a world message and then the ping with `number` in one socket write, so
/// the connection takes both from one read and writes its pong right after its
/// own answer to the message, before any message another process writes in
/// answer to it. `read_through_pong` reads the answer.
pub fn send_world_then_ping(
  game game: Game,
  message_id message_id: Int,
  body body: BitArray,
  number number: Int,
) -> Nil {
  let assert Ok(ping) = frame.encode(0x0000, <<number:size(8)>>)
    as "a ping frames"
  socket_failure.sent(
    mug.send(
      game.socket,
      bit_array.concat([
        client_bytes(
          message_id: 0x038C,
          body: world_message_body(message_id:, body:),
          cipher: game.cipher,
        ),
        ping,
      ]),
    ),
    during: "a world message and a ping to the game server",
  )
}

/// The target unit id the client names in the press of a spell of this target mechanic
/// (`PickCastTarget 0x14055bdc0`, `Spell4TargetMechanics.targetType`): the caster's own unit id
/// for kinds 0, 2, 6 and 7, the unit the player has selected (0 for none) for 1, 3, 5 and 8, and
/// none (0) for any other kind. A press of a spell of cast method 3 names none either; no
/// ability the sweep presses has that method.
pub fn picked_target(
  kind kind: Kind,
  caster caster: Int,
  selected selected: Int,
) -> Int {
  case kind {
    target_mechanic.Caster -> caster
    target_mechanic.Targeted -> selected
    target_mechanic.Ground | target_mechanic.Unread(..) -> 0
  }
}

/// Presses the ability held at `bag_index` with the cast message 0x9a (opcode.0x9a; the client's
/// default key sends 0x4db, see `hold_ability`): its own cast id, the bag index, the target (0 for none) and the
/// press bit 1.
pub fn press_ability(
  game game: Game,
  client_cast_id client_cast_id: Int,
  bag_index bag_index: Int,
  target target: Int,
) -> Nil {
  let #(message_id, body) = unplaced_press(client_cast_id:, bag_index:, target:)
  send_world(game:, message_id:, body:)
}

fn unplaced_press(
  client_cast_id client_cast_id: Int,
  bag_index bag_index: Int,
  target target: Int,
) -> #(Int, BitArray) {
  #(
    cast_ability.message_id,
    press_body(client_cast_id:, bag_index:, target:, press: 1),
  )
}

/// The message a press of an ability of this targeting kind sends, and its body: a Ground
/// ability's is 0x009B with the point and no target, any other's 0x009A with no point.
pub fn press_message(
  kind kind: Kind,
  client_cast_id client_cast_id: Int,
  bag_index bag_index: Int,
  target target: Int,
  point point: #(Float, Float, Float),
) -> #(Int, BitArray) {
  case kind {
    target_mechanic.Ground -> {
      let assert Ok(body) =
        cast_ability_at_point.encode(cast_ability_at_point.CastAbilityAtPoint(
          client_cast_id:,
          bag_index:,
          x: float32.to_bits(point.0),
          y: float32.to_bits(point.1),
          z: float32.to_bits(point.2),
        ))
        as "a placed press encodes"
      #(cast_ability_at_point.message_id, body)
    }
    target_mechanic.Caster
    | target_mechanic.Targeted
    | target_mechanic.Unread(..) ->
      unplaced_press(client_cast_id:, bag_index:, target:)
  }
}

/// Where each cast that the caster's press started stands: the position of the 0x7fd
/// that confirms the client cast id, and of each 0x7ff of a cast under the pressed Spell4.
pub fn cast_starts_in(
  frames frames: List(Frame),
  client_cast_id client_cast_id: Int,
  spell4_id spell4_id: Int,
  caster_unit_id caster_unit_id: Int,
) -> List(#(Float, Float, Float)) {
  let confirmed =
    decoded_in(
      frames:,
      message_id: spell_cast_confirmed.message_id,
      decode: spell_cast_confirmed.decode,
      name: "0x7fd",
    )
    |> list.filter(fn(confirmed) { confirmed.client_cast_id == client_cast_id })
    |> list.map(fn(confirmed) { spell_point(confirmed.position) })
  let started =
    decoded_in(
      frames:,
      message_id: spell_started.message_id,
      decode: spell_started.decode,
      name: "0x7ff",
    )
    |> list.filter(fn(started) {
      started.root_spell4_id == spell4_id
      && started.caster_unit_id == caster_unit_id
    })
    |> list.map(fn(started) { spell_point(started.position) })
  list.append(confirmed, started)
}

fn spell_point(position: SpellPosition) -> #(Float, Float, Float) {
  #(finite(position.x), finite(position.y), finite(position.z))
}

/// A float32 the server wrote, in a position or a property.
pub fn finite(bits: Int) -> Float {
  let assert Ok(value) = float32.bits(bits) |> result.try(float32.value)
    as "the server writes a finite float32"
  value
}

/// The twelve slots of action set 0's bar as the frames' last 0x019D give them: the Spell4Base id
/// of the type 4 shortcut in each slot, 0 for a slot with none.
pub fn bar_in(frames frames: List(Frame)) -> List(Int) {
  let shortcuts =
    decoded_in(
      frames:,
      message_id: action_set.message_id,
      decode: action_set.decode,
      name: "0x019D",
    )
    |> list.filter(fn(set) { set.action_set_index == 0 })
    |> list.last
    |> result.map(fn(set) { set.shortcuts })
    |> result.unwrap([])
    |> list.filter(fn(shortcut) { shortcut.shortcut_type == 4 })
  int.range(from: 11, to: -1, with: [], run: list.prepend)
  |> list.map(fn(slot) {
    list.find(shortcuts, fn(shortcut) { shortcut.bag_index == slot })
    |> result.map(fn(shortcut) { shortcut.object_id })
    |> result.unwrap(0)
  })
}

/// The result of each 0x019D of action set 0 among the frames, in order: 1 for a save the server
/// accepted, another for the check it refused with.
pub fn action_set_results_in(frames frames: List(Frame)) -> List(Int) {
  decoded_in(
    frames:,
    message_id: action_set.message_id,
    decode: action_set.decode,
    name: "0x019D",
  )
  |> list.filter(fn(set) { set.action_set_index == 0 })
  |> list.map(fn(set) { set.result })
}

/// Sends the ability builder's Save (0x00B1, opcode.0xb1) for action set 0: the bar as it is,
/// the AMPs (EldanAugmentation ids) the set holds, and each `#(Spell4Base id, tier)` as a tier
/// edit.
pub fn save_tiers(
  game game: Game,
  bar bar: List(Int),
  changes changes: List(#(Int, Int)),
  amp_ids amp_ids: List(Int),
) -> Nil {
  send_encoded(
    game:,
    message_id: action_set_save.message_id,
    encoded: action_set_save.encode(ActionSetSave(
      spell4_base_ids: bar,
      action_set_index: 0,
      tier_changes: list.map(changes, fn(change) {
        ActionSetTierChange(spell4_base_id: change.0, tier: change.1)
      }),
      amp_ids:,
    )),
  )
}

/// Sets the player's target as the client does (opcode.0x185): the unit id alone, 0 for none.
pub fn set_target(game game: Game, unit_id unit_id: Int) -> Nil {
  send_world(
    game:,
    message_id: client_set_target.message_id,
    body: bit_stream.must(ClientSetTarget(unit_id:), client_set_target.encode),
  )
}

/// Presses the default attack as the client does (opcode.0xe3): the button bit 1.
pub fn default_attack(game game: Game) -> Nil {
  send_world(
    game:,
    message_id: client_default_attack.message_id,
    body: bit_stream.must(
      ClientDefaultAttack(button_pressed: 1),
      client_default_attack.encode,
    ),
  )
}

/// Draws the player's weapons (`sheathe` False) or sheathes them (True) as the client does
/// (opcode.0x177).
pub fn toggle_weapons(game game: Game, sheathe sheathe: Bool) -> Nil {
  send_world(
    game:,
    message_id: toggle_weapons.message_id,
    body: bit_stream.must(
      ToggleWeapons(sheathe: case sheathe {
        True -> 1
        False -> 0
      }),
      toggle_weapons.encode,
    ),
  )
}

/// Takes one drop as a click on its pickup unit does (opcode.0x14f): the corpse's unit id, the
/// loot id (the pickup unit's id) and the one-item bit clear.
pub fn take_loot(
  game game: Game,
  owner_unit_id owner_unit_id: Int,
  loot_id loot_id: Int,
) -> Nil {
  send_world(
    game:,
    message_id: take_loot.message_id,
    body: bit_stream.must(
      TakeLoot(owner_unit_id:, loot_id:, one_item: 0),
      take_loot.encode,
    ),
  )
}

/// Vacuums the loot in range as the client's vacuum does (opcode.0x1ad): an empty body.
pub fn loot_vacuum(game game: Game) -> Nil {
  send_world(
    game:,
    message_id: loot_vacuum.message_id,
    body: bit_stream.must(LootVacuum, loot_vacuum.encode),
  )
}

/// Asks for the fanfare of a level, as the client's level-up fanfare and the Level Up
/// Unlocks window's Replay button do (opcode.0x7a5): the level in 32 bits.
pub fn replay_level_up(game game: Game, level level: Int) -> Nil {
  send_world(
    game:,
    message_id: replay_level_up.message_id,
    body: bit_stream.must(ReplayLevelUp(level:), replay_level_up.encode),
  )
}

/// The body of the client's 0x9a (opcode.0x9a): its cast id, the bag index, the
/// target and the press bit.
pub fn press_body(
  client_cast_id client_cast_id: Int,
  bag_index bag_index: Int,
  target target: Int,
  press press: Int,
) -> BitArray {
  let assert Ok(body) =
    cast_ability.encode(cast_ability.CastAbility(
      client_cast_id:,
      bag_index:,
      target_unit_id: target,
      press:,
    ))
    as "a press fits the message"
  body
}

/// Presses (`held` 1) or releases (`held` 0) the key of the ability held at
/// `bag_index`, as the client's action bar does under its default hold-to-continue
/// setting (opcode.0x4db): no cast id of its own, the bag index, the target (0 for
/// none) and the held bit.
pub fn hold_ability(
  game game: Game,
  bag_index bag_index: Int,
  target target: Int,
  held held: Int,
) -> Nil {
  send_world(
    game:,
    message_id: ability_hold.message_id,
    body: hold_body(bag_index:, target:, held:),
  )
}

/// The body of the client's 0x4db (opcode.0x4db): the bag index, the target and
/// the held bit.
pub fn hold_body(
  bag_index bag_index: Int,
  target target: Int,
  held held: Int,
) -> BitArray {
  let assert Ok(body) =
    ability_hold.encode(ability_hold.AbilityHold(
      bag_index:,
      target_unit_id: target,
      held:,
    ))
    as "a hold fits the message"
  body
}

/// Ends the open threshold of the cast `cast_id` as the client's cancel does (opcode.0x801):
/// the server's cast id, reason 0 (no reason) and the cancelled bit 0.
pub fn cancel_threshold(game game: Game, cast_id cast_id: Int) -> Nil {
  case
    cancel_cast.encode(cancel_cast.CancelCast(
      cast_id:,
      reason: cast_result.from_value(0),
      cancelled: 0,
    ))
  {
    Ok(body) -> send_world(game:, message_id: cancel_cast.message_id, body:)
    Error(error) ->
      panic as { "a cancel fits the message: " <> string.inspect(error) }
  }
}

/// What the client's reader makes of a cast message of the server's.
pub type CastEvent {
  /// 0x7fc: the press with this client id was refused with this result
  /// (opcode.0x7fc).
  CastRefused(client_cast_id: Int, spell4_id: Int, result: Int)
  /// 0x7fd: the press was accepted and has this server id (opcode.0x7fd).
  CastConfirmed(client_cast_id: Int, server_cast_id: Int)
  /// 0x7ff: a unit starts a cast, with its root and parent (opcode.0x7ff).
  CastStarted(
    cast_id: Int,
    spell4_id: Int,
    root_spell4_id: Int,
    parent_spell4_id: Int,
    caster_unit_id: Int,
    primary_target_unit_id: Int,
  )
  /// 0x7f4: a cast goes off, in this phase (opcode.0x7f4).
  CastWent(cast_id: Int, phase: Int)
  /// 0x7fe: a cast ends (opcode.0x7fe).
  CastFinished(cast_id: Int)
  /// 0x816: a threshold opens for the spell, with the value the client sends back
  /// in a 0x801 (opcode.0x816).
  ThresholdOpened(spell4_id: Int, cancel_cast_id: Int)
  /// 0x817: the open threshold's index is set (opcode.0x817).
  ThresholdIndex(spell4_id: Int, index: Int)
  /// 0x814: the threshold closes, starting the cooldowns when the bit is set
  /// (opcode.0x814).
  ThresholdClosed(spell4_id: Int, start_cooldowns: Int)
  /// 0x815: the threshold ends (opcode.0x815).
  ThresholdEnded(spell4_id: Int)
}

/// The cast id and caster of each 0x7ff among the events that starts `spell4_id`.
pub fn starts_of(
  events events: List(CastEvent),
  spell4_id spell4_id: Int,
) -> List(#(Int, Int)) {
  list.filter_map(events, fn(event) {
    case event {
      CastStarted(cast_id:, spell4_id: started, caster_unit_id:, ..)
        if started == spell4_id
      -> Ok(#(cast_id, caster_unit_id))
      _ -> Error(Nil)
    }
  })
}

/// The cast messages among the frames, in order, each as the client's reader
/// takes it; every other frame is skipped.
pub fn casts_in(frames frames: List(Frame)) -> List(CastEvent) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id {
      0x07FC -> {
        let assert Ok(refused) = spell_cast_refused.decode(frame.body)
          as "0x7fc decodes"
        Ok(CastRefused(
          client_cast_id: refused.client_cast_id,
          spell4_id: refused.spell4_id,
          result: cast_result.to_value(refused.result),
        ))
      }
      0x07FD -> {
        let assert Ok(confirmed) = spell_cast_confirmed.decode(frame.body)
          as "0x7fd decodes"
        Ok(CastConfirmed(
          client_cast_id: confirmed.client_cast_id,
          server_cast_id: confirmed.server_cast_id,
        ))
      }
      0x07FF -> {
        let assert Ok(started) = spell_started.decode(frame.body)
          as "0x7ff decodes"
        Ok(CastStarted(
          cast_id: started.cast_id,
          spell4_id: started.spell4_id,
          root_spell4_id: started.root_spell4_id,
          parent_spell4_id: started.parent_spell4_id,
          caster_unit_id: started.caster_unit_id,
          primary_target_unit_id: started.primary_target_unit_id,
        ))
      }
      0x07F4 -> {
        let assert Ok(go) = spell_go.decode(frame.body) as "0x7f4 decodes"
        Ok(CastWent(cast_id: go.cast_id, phase: go.phase))
      }
      0x07FE -> {
        let assert Ok(finished) = spell_finished.decode(frame.body)
          as "0x7fe decodes"
        Ok(CastFinished(cast_id: finished.cast_id))
      }
      0x0816 -> {
        let assert Ok(opened) = spell_threshold_opened.decode(frame.body)
          as "0x816 decodes"
        Ok(ThresholdOpened(
          spell4_id: opened.spell4_id,
          cancel_cast_id: opened.cancel_cast_id,
        ))
      }
      0x0817 -> {
        let assert Ok(moved) = spell_threshold_index.decode(frame.body)
          as "0x817 decodes"
        Ok(ThresholdIndex(spell4_id: moved.spell4_id, index: moved.index))
      }
      0x0814 -> {
        let assert Ok(closed) = spell_threshold_closed.decode(frame.body)
          as "0x814 decodes"
        Ok(ThresholdClosed(
          spell4_id: closed.spell4_id,
          start_cooldowns: closed.start_cooldowns,
        ))
      }
      0x0815 -> {
        let assert Ok(ended) = spell_threshold_ended.decode(frame.body)
          as "0x815 decodes"
        Ok(ThresholdEnded(spell4_id: ended.spell4_id))
      }
      _ -> Error(Nil)
    }
  })
}

/// The server cast id the first 0x7fd among the frames gives the press with this client
/// cast id; `Error(Nil)` when no 0x7fd answers that press.
pub fn confirmed_cast_of(
  frames frames: List(Frame),
  client_cast_id client_cast_id: Int,
) -> Result(Int, Nil) {
  list.find_map(casts_in(frames:), fn(event) {
    case event {
      CastConfirmed(client_cast_id: pressed, server_cast_id:)
        if pressed == client_cast_id
      -> Ok(server_cast_id)
      CastConfirmed(..)
      | CastRefused(..)
      | CastStarted(..)
      | CastWent(..)
      | CastFinished(..)
      | ThresholdOpened(..)
      | ThresholdIndex(..)
      | ThresholdClosed(..)
      | ThresholdEnded(..) -> Error(Nil)
    }
  })
}

/// The units each 0x811 among the frames takes off a cast, in order, by cast id.
pub fn targets_removed_in(
  frames frames: List(Frame),
) -> List(#(Int, List(Int))) {
  list.map(
    decoded_in(
      frames:,
      message_id: 0x0811,
      decode: spell_targets_removed.decode,
      name: "0x811",
    ),
    fn(removed) { #(removed.cast_id, removed.unit_ids) },
  )
}

/// The units each go (0x7f4) among the frames names, in order, by cast id: the target
/// infos' unit ids in the order sent (opcode.0x7f4.target_info).
pub fn go_targets_in(frames frames: List(Frame)) -> List(#(Int, List(Int))) {
  list.map(
    decoded_in(
      frames:,
      message_id: 0x07F4,
      decode: spell_go.decode,
      name: "0x7f4",
    ),
    fn(go) {
      #(go.cast_id, list.map(go.targets, fn(target) { target.unit_id }))
    },
  )
}

/// The units each miss (0x7fb) among the frames names, in order, by cast id
/// (opcode.0x7fb).
pub fn missed_in(frames frames: List(Frame)) -> List(#(Int, List(Int))) {
  list.map(
    decoded_in(
      frames:,
      message_id: 0x07FB,
      decode: spell_missed.decode,
      name: "0x7fb",
    ),
    fn(missed) {
      #(missed.cast_id, list.map(missed.misses, fn(miss) { miss.unit_id }))
    },
  )
}

/// Each 0x7f8 among the frames, in order: the cast, the row, the unit and the health
/// damage of each of its descriptions, less the overkill (opcode.0x7f8).
pub fn ticks_in(
  frames frames: List(Frame),
) -> List(#(Int, Int, Int, List(Int))) {
  list.map(decoded_ticks(frames:), fn(tick) {
    #(
      tick.cast_id,
      tick.spell4_effects_id,
      tick.unit_id,
      list.map(tick.descriptions, fn(description) {
        description.health_damage_with_overkill - description.overkill
      }),
    )
  })
}

fn decoded_ticks(
  frames frames: List(Frame),
) -> List(spell_effect_tick.SpellEffectTick) {
  decoded_in(
    frames:,
    message_id: 0x07F8,
    decode: spell_effect_tick.decode,
    name: "0x7f8",
  )
}

/// What `decode` gives of each frame among `frames` whose message is `message_id`, in order,
/// typed as the message's own record; every other frame is skipped, and a body that does not
/// decode stops the test naming the message `name`.
fn decoded_in(
  frames frames: List(Frame),
  message_id message_id: Int,
  decode decode: fn(BitArray) -> Result(decoded, error),
  name name: String,
) -> List(decoded) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id == message_id {
      True -> {
        let assert Ok(decoded) = decode(frame.body) as { name <> " decodes" }
        Ok(decoded)
      }
      False -> Error(Nil)
    }
  })
}

/// The health each 0x937 among the frames gives, in order: the unit, its health and
/// whether it is dead (opcode.0x937).
pub fn health_in(frames frames: List(Frame)) -> List(#(Int, Int, Bool)) {
  list.map(
    decoded_in(
      frames:,
      message_id: 0x0937,
      decode: unit_health.decode,
      name: "0x937",
    ),
    fn(health) { #(health.unit_id, health.health, health.dead == 1) },
  )
}

/// The unit and the PvP flags of each 0x8bd among the frames, in order (opcode.0x8bd).
pub fn pvp_flags_in(frames frames: List(Frame)) -> List(#(Int, Int)) {
  list.map(
    decoded_in(
      frames:,
      message_id: 0x08BD,
      decode: unit_pvp_flags.decode,
      name: "0x8bd",
    ),
    fn(flags) { #(flags.unit_id, flags.pvp_flags) },
  )
}

/// The units each 0x88c among the frames marks dead or alive, in order
/// (opcode.0x88c).
pub fn deaths_in(frames frames: List(Frame)) -> List(#(Int, Bool)) {
  list.map(
    decoded_in(
      frames:,
      message_id: 0x088C,
      decode: unit_death_state.decode,
      name: "0x88c",
    ),
    fn(state) { #(state.unit_id, state.dead == 1) },
  )
}

/// Whether the unit is alive after the frames, given whether it was alive before: a 0x88c that
/// marks it dead or alive sets it (opcode.0x88c), and a 0x262 that creates it as a creature
/// makes it alive (the respawn, 0x1404586e0), or dead at a health of 0: the body a character
/// that enters finds (opcode.0x262.creature).
pub fn alive_after(
  alive alive: Bool,
  unit_id unit_id: Int,
  frames frames: List(Frame),
) -> Bool {
  list.fold(frames, alive, fn(alive, frame) {
    case frame.message_id {
      0x088C ->
        list.fold(deaths_in(frames: [frame]), alive, fn(alive, death) {
          case death.0 == unit_id {
            True -> !death.1
            False -> alive
          }
        })
      0x0262 ->
        case created_unit(body: frame.body) {
          Ok(CreatureCreated(unit:)) if unit.unit_id == unit_id ->
            unit_fields.stat(tail: unit.tail, stat_id: unit_fields.health_stat)
            != Ok(0)
          _ -> alive
        }
      _ -> alive
    }
  })
}

/// The frames after the last 0x88c that marks the unit dead, or all of them when none does:
/// what the server wrote after that death, as the 0x636 that gives the ghost control
/// (opcode.0x88c, opcode.0x636).
pub fn after_death_of(
  frames frames: List(Frame),
  unit unit: Int,
) -> List(Frame) {
  list.fold(frames, [], fn(after, frame) {
    case list.contains(deaths_in(frames: [frame]), #(unit, True)) {
      True -> []
      False -> [frame, ..after]
    }
  })
  |> list.reverse
}

/// The units each 0x88c among the frames marks dead, in order: the dead ones of
/// `deaths_in` (opcode.0x88c).
pub fn dead_in(frames frames: List(Frame)) -> List(Int) {
  list.filter_map(deaths_in(frames:), fn(death) {
    case death.1 {
      True -> Ok(death.0)
      False -> Error(Nil)
    }
  })
}

/// The resurrection offers each 0x1b3 among the frames makes, in order (opcode.0x1b3): the
/// window opens with its dead bit set and closes with it clear.
pub fn offers_in(frames frames: List(Frame)) -> List(ResurrectionWindow) {
  decoded_in(
    frames:,
    message_id: resurrection_window.message_id,
    decode: resurrection_window.decode,
    name: "0x1b3",
  )
}

/// The units each 0x355 among the frames removes, in order (opcode.0x355).
pub fn removals_in(frames frames: List(Frame)) -> List(Int) {
  list.map(
    decoded_in(
      frames:,
      message_id: 0x0355,
      decode: unit_destroyed.decode,
      name: "0x355",
    ),
    fn(gone) { gone.unit_id },
  )
}

/// The loot notices each 0x7f2 among the frames gives, in order (opcode.0x7f2).
pub fn loot_notices_in(frames frames: List(Frame)) -> List(LootNotify) {
  decoded_in(
    frames:,
    message_id: loot_notify.message_id,
    decode: loot_notify.decode,
    name: "0x7f2",
  )
}

/// The corpses whose loot each 0x8a1 among the frames removes, in order (opcode.0x8a1).
pub fn loot_removals_in(frames frames: List(Frame)) -> List(Int) {
  decoded_in(
    frames:,
    message_id: loot_remove.message_id,
    decode: loot_remove.decode,
    name: "0x8a1",
  )
  |> list.map(fn(removed) { removed.owner_unit_id })
}

/// The drops each 0x8a5 among the frames reports taken, in order (opcode.0x8a5).
pub fn loot_taken_in(frames frames: List(Frame)) -> List(LootTaken) {
  decoded_in(
    frames:,
    message_id: loot_taken.message_id,
    decode: loot_taken.decode,
    name: "0x8a5",
  )
}

/// A pickup unit (type 18) a 0x262 creates: its unit id is the loot id of its drop.
pub type Pickup {
  Pickup(loot_id: Int, item_id: Int, place: #(Float, Float, Float))
}

/// The pickup units the 0x262 among the frames create, in order, each at the place its
/// tail gives (opcode.0x262).
pub fn pickups_in(frames frames: List(Frame)) -> List(Pickup) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id {
      0x0262 ->
        case created_unit(body: frame.body) {
          Ok(PickupCreated(unit:)) ->
            Ok(Pickup(
              loot_id: unit.unit_id,
              item_id: unit.item_id,
              place: placed_by_tail(tail: unit.tail),
            ))
          Ok(PlayerCreated(..))
          | Ok(GhostCreated(..))
          | Ok(CreatureCreated(..))
          | Ok(HarvestCreated(..))
          | Ok(DestructibleCreated(..))
          | Ok(PlugCreated(..))
          | Ok(PetCreated(..))
          | Ok(MountCreated(..))
          | Ok(ObjectCreated(..))
          | Error(Nil) -> Error(Nil)
        }
      _ -> Error(Nil)
    }
  })
}

/// The stack changes each 0x17F among the frames makes, in order.
pub fn count_changes_in(frames frames: List(Frame)) -> List(ItemCountChanged) {
  decoded_in(
    frames:,
    message_id: item_count_changed.message_id,
    decode: item_count_changed.decode,
    name: "0x017F",
  )
}

/// The items each 0x111 among the frames adds, in order, each with the reason it names.
pub fn held_items_in(frames frames: List(Frame)) -> List(HeldItem) {
  decoded_in(
    frames:,
    message_id: item_added.message_id,
    decode: item_added.decode,
    name: "0x0111",
  )
  |> list.map(fn(added) { added.held_item })
}

/// The guild bank tab contents each 0x47A among the frames gives, in order.
pub fn bank_tabs_in(frames frames: List(Frame)) -> List(GuildBankTab) {
  decoded_in(
    frames:,
    message_id: guild_bank_tab.message_id,
    decode: guild_bank_tab.decode,
    name: "0x047A",
  )
}

/// The items each 0x46F among the frames puts in a guild bank tab, in order.
pub fn bank_items_added_in(
  frames frames: List(Frame),
) -> List(GuildBankItemAdded) {
  decoded_in(
    frames:,
    message_id: guild_bank_item_added.message_id,
    decode: guild_bank_item_added.decode,
    name: "0x046F",
  )
}

/// The items each 0x470 among the frames takes out of a guild bank tab, in order.
pub fn bank_items_removed_in(
  frames frames: List(Frame),
) -> List(GuildBankItemRemoved) {
  decoded_in(
    frames:,
    message_id: guild_bank_item_removed.message_id,
    decode: guild_bank_item_removed.decode,
    name: "0x0470",
  )
}

/// The guild bank stack counts each 0x476 among the frames gives, in order.
pub fn bank_item_counts_in(
  frames frames: List(Frame),
) -> List(GuildBankItemCount) {
  decoded_in(
    frames:,
    message_id: guild_bank_item_count.message_id,
    decode: guild_bank_item_count.decode,
    name: "0x0476",
  )
}

/// The unit, its tagger and the tagger's group each 0x93e among the frames names, in order
/// (opcode.0x93e).
pub fn tags_in(frames frames: List(Frame)) -> List(#(Int, Int, Int)) {
  list.map(
    decoded_in(
      frames:,
      message_id: 0x093E,
      decode: unit_tag.decode,
      name: "0x93e",
    ),
    fn(tag) { #(tag.unit_id, tag.tagger_unit_id, tag.group_id) },
  )
}

/// The yaw of a unit at `from` that faces `target`: atan2(-dx, -dz), since a unit
/// faces (-sin yaw, -cos yaw) (`movement_command.kind_14.facing`, `0x1401b3170`).
pub fn yaw_toward(
  from from: #(Float, Float),
  target target: #(Float, Float),
) -> Float {
  area.bearing(
    from: Point(x: from.0, z: from.1),
    target: Point(x: target.0, z: target.1),
    yaw: 0.0,
  )
}

/// What `read_until` waits for, as the wait and its failure name it.
const satisfying_frames =
  "frames from the game server that satisfy the test's condition"

/// Reads game messages, waiting on the server and never for a fixed time, until the
/// frames read so far satisfy `found`, and gives all of them in order with the bytes
/// kept; a connection that ends raises `socket_failure.Closed`. An open game's wait has no limit
/// of its own (`open_wait`): a message that never comes keeps the test waiting past its deadline,
/// which warns; a game with a bound raises `socket_failure.Silent`.
pub fn read_until(
  game game: Game,
  have have: BitArray,
  found found: fn(List(Frame)) -> Bool,
) -> #(List(Frame), BitArray) {
  open_wait.named(satisfying_frames, fn() {
    read_until_from(game:, have:, frames: [], found:)
  })
}

fn read_until_from(
  game game: Game,
  have have: BitArray,
  frames frames: List(Frame),
  found found: fn(List(Frame)) -> Bool,
) -> #(List(Frame), BitArray) {
  use <- bool.guard(when: found(frames), return: #(frames, have))
  case poll_open(game:, have:) {
    Ok(#(more, have)) ->
      read_until_from(game:, have:, frames: list.append(frames, more), found:)
    Error(error) ->
      socket_failure.read_failed(
        error:,
        waiting_for: satisfying_frames,
        limit: game.limit,
      )
  }
}

/// Camps the player and plays the same character again, as the client does: 0xBF
/// answered by 0x92, 0xC0 answered by 0x594, 0x7E0 answered by the list's 0x117, then
/// 0x7DD for the character. Gives the frames of the new entry, up to its 0x1BC, and
/// the bytes beyond.
pub fn camp_and_play(
  game game: Game,
  have have: BitArray,
  character_id character_id: Int,
) -> #(List(Frame), BitArray) {
  send_world(game:, message_id: 0x00BF, body: <<1>>)
  let #(_, have) = read_message(game:, have:, message_id: 0x0092)
  send_world(game:, message_id: 0x00C0, body: <<>>)
  let #(_, have) = read_message(game:, have:, message_id: 0x0594)
  send(game:, message_id: 0x07E0, body: <<>>)
  let #(_, have) = read_message(game:, have:, message_id: 0x0117)
  let assert Ok(play) = play_character.encode(PlayCharacter(character_id:))
    as "0x07DD encodes"
  send(game:, message_id: 0x07DD, body: play)
  read_until(game:, have:, found: entry_ended)
}

/// Whether the frames hold every 0x1BC of a world entry: one per channel the
/// server joins the player to (`chat_channel.joined`), the last frame of the entry.
pub fn entry_ended(frames: List(Frame)) -> Bool {
  list.count(frames, fn(frame) { frame.message_id == 0x01BC })
  >= list.length(chat_channel.joined())
}

/// The movement command of kind 2 that puts the player at x, y, z with its
/// bit clear, as the client's movement update sends it (opcode.0x637).
pub fn position_command(x x: Float, y y: Float, z z: Float) -> MovementCommand {
  movement_command.Position(UnitPositionCommand(
    x: float32.to_bits(x),
    y: float32.to_bits(y),
    z: float32.to_bits(z),
    blends: 0,
  ))
}

/// The movement command of kind 14 that turns the player to yaw, pitch and
/// roll in radians, with its bit clear (opcode.0x637).
pub fn rotation_command(
  yaw yaw: Float,
  pitch pitch: Float,
  roll roll: Float,
) -> MovementCommand {
  movement_command.Rotation(MovementRotation(
    yaw: float32.to_bits(yaw),
    pitch: float32.to_bits(pitch),
    roll: float32.to_bits(roll),
    blends: 0,
  ))
}

/// The body of 0x0637 that holds `commands`, sent when the client's own clock
/// reads `client_clock` milliseconds (opcode.0x637).
pub fn moves_body(
  client_clock client_clock: Int,
  commands commands: List(MovementCommand),
) -> BitArray {
  let assert Ok(body) =
    player_movement.encode(PlayerMovement(client_clock:, commands:))
    as "0x0637 encodes"
  body
}

/// Turns the player to `yaw` on the client's clock `clock` (opcode.0x637).
pub fn face(game game: Game, yaw yaw: Float, clock clock: Int) -> Nil {
  send_world(
    game:,
    message_id: 0x0637,
    body: moves_body(client_clock: clock, commands: [
      rotation_command(yaw:, pitch: 0.0, roll: 0.0),
    ]),
  )
}

/// Moves the player to x, y, z on the client's clock `clock` (opcode.0x637).
pub fn move_to(
  game game: Game,
  clock clock: Int,
  x x: Float,
  y y: Float,
  z z: Float,
) -> Nil {
  send_world(
    game:,
    message_id: 0x0637,
    body: moves_body(client_clock: clock, commands: [
      position_command(x:, y:, z:),
    ]),
  )
}

/// The client's 0x63a: its terrain names the WorldZone `new`, after `old`.
pub fn report_zone(game game: Game, old old: Int, new new: Int) -> Nil {
  let assert Ok(body) =
    world_zone_changed.encode(WorldZoneChanged(
      old_world_zone_id: old,
      new_world_zone_id: new,
    ))
    as "0x063A encodes"
  send_world(game:, message_id: world_zone_changed.message_id, body:)
}

/// Chooses how the dead player comes back as the client's Death window does (opcode.0x15a):
/// the player's own unit id, not the ghost's, the choice number and the value 0 the window
/// always sends. The choice is the window's own, 1 or 2; a value the message cannot hold ends
/// the process.
pub fn choose_resurrection(
  game game: Game,
  unit_id unit_id: Int,
  choice choice: Int,
) -> Nil {
  let body =
    bit_stream.must(
      ChooseResurrection(unit_id:, choice:, caster_unit_id: 0),
      choose_resurrection.encode,
    )
  send_world(game:, message_id: choose_resurrection.message_id, body:)
}

/// Answers the server's 0x636 as the client does (opcode.0x635): the same echo value.
pub fn echo_control(game game: Game, echo_value echo_value: Int) -> Nil {
  let assert Ok(body) =
    client_control_echoed.encode(ClientControlEchoed(echo_value:))
    as "0x0635 encodes"
  send_world(game:, message_id: client_control_echoed.message_id, body:)
}

/// Reads until `count` messages have arrived from the server, each opened from
/// its 0x3DC wrapper under the session cipher, in order. The bytes read beyond
/// them stay with the connection for the next read, so what a test reads does
/// not depend on how many messages one socket read held. Kept bytes go in front
/// of a `have` the caller holds, so `read` must not be mixed with a `have` the
/// caller still holds from `read_kept`: a test that threads `have` goes on
/// threading it.
pub fn read(game game: Game, count count: Int) -> List(Frame) {
  let #(frames, rest) = read_kept(game:, have: <<>>, count:)
  keep(game:, rest:)
  frames
}

/// Reads the world entry's messages, up to its last, 0x1BC, as `read_kept`
/// keeps the bytes beyond them, without the messages of the innate passive's
/// cast (`without_passive_cast`), which the entry's last effect writes between
/// 0x61 and 0x1DA, and how many depends on the class.
pub fn read_entry_kept(
  game game: Game,
  have have: BitArray,
) -> #(List(Frame), BitArray) {
  let #(frames, _update, rest) = read_entry_and_update_kept(game:, have:)
  #(frames, rest)
}

/// `read_entry_kept`, and the daily login window's state (0x96E) the character writes right
/// after the unit's burst at a play entry (`genesis_prime/character/daily_login`), which
/// `read_entry_kept` takes off the connection and leaves out.
pub fn read_entry_and_update_kept(
  game game: Game,
  have have: BitArray,
) -> #(List(Frame), Frame, BitArray) {
  let #(frames, rest) = entry_read(game:, have:, read: [])
  let #(update, rest) = next(game:, have: rest)
  assert update.message_id == 0x096E
    as "the character writes the daily login window's state right after the unit's burst at a play entry"
  #(frames, update, rest)
}

fn entry_read(
  game game: Game,
  have have: BitArray,
  read read: List(Frame),
) -> #(List(Frame), BitArray) {
  let #(frame, rest) = next(game:, have:)
  let read = [frame, ..read]
  case entry_ended(read) {
    True -> #(frames_without_passive_cast(frames: list.reverse(read)), rest)
    False -> entry_read(game:, have: rest, read:)
  }
}

/// `read_entry_kept`, the bytes beyond the entry left on the connection for the
/// next `read`.
pub fn read_entry(game game: Game) -> List(Frame) {
  let #(frames, rest) = read_entry_kept(game:, have: <<>>)
  keep(game:, rest:)
  frames
}

/// Leaves `rest` on the connection for the next read.
fn keep(game game: Game, rest rest: BitArray) -> Nil {
  case rest {
    <<>> -> Nil
    _ -> process.send(game.kept, rest)
  }
}

/// Asserts the server has written nothing beyond what the test read: no byte is
/// kept from an earlier `read`, and none is waiting on the socket right now (a
/// connection the server has closed holds none). It does not wait, so it
/// catches what has already arrived; a test that means "nothing more" has first
/// read the message that comes last.
pub fn nothing_more(game game: Game) -> Nil {
  assert with_kept(game:, have: <<>>) == <<>>
    as "the game server wrote a message the test does not read"
  case mug.receive(game.socket, timeout_milliseconds: 0) {
    Ok(_) -> panic as "the game server wrote a message the test does not read"
    Error(mug.Timeout)
    | Error(mug.Closed)
    | Error(mug.Econnreset)
    | Error(mug.Econnaborted) -> Nil
    Error(error) ->
      socket_failure.read_failed(
        error:,
        waiting_for: "a check that the game server wrote nothing more",
        limit: socket_read.Open,
      )
  }
}

/// What `read` left on the connection, in front of `have`, which the caller
/// holds from its own earlier reads. Nothing is left after this.
fn with_kept(game game: Game, have have: BitArray) -> BitArray {
  case process.receive(game.kept, 0) {
    Ok(kept) -> <<kept:bits, have:bits>>
    Error(Nil) -> have
  }
}

/// Reads the next message the server wrote, still inside its 0x3DC wrapper (or
/// bare, like a pong), keeping the bytes read beyond it in `have`, so a read
/// that held several messages loses none. The next call is given the bytes
/// returned.
fn next_outer(game game: Game, have have: BitArray) -> #(Frame, BitArray) {
  let assert #([outer], rest) = outers_kept(game:, have:, count: 1)
    as "read_kept with count 1 gives exactly one message, and outers_kept ends the test on an error"
  #(outer, rest)
}

/// Reads `count` messages as the server wrote them, keeping the bytes beyond
/// them. An open game's wait has no limit of its own: a connection that ends stops the
/// test, and a message that never comes keeps it waiting past its deadline, which warns; a
/// game with a bound raises `socket_failure.Silent`.
fn outers_kept(
  game game: Game,
  have have: BitArray,
  count count: Int,
) -> #(List(Frame), BitArray) {
  let waiting_for =
    "the game server to write " <> int.to_string(count) <> " message(s)"
  socket_failure.received(
    frame_reader.read_kept(have: with_kept(game:, have:), count:, next: fn() {
      socket_read.receive(
        socket: game.socket,
        limit: game.limit,
        what: waiting_for,
      )
    }),
    waiting_for:,
    limit: game.limit,
  )
}

/// Reads the next game message, opened from its 0x3DC wrapper under the session
/// cipher, keeping the bytes beyond it.
pub fn next(game game: Game, have have: BitArray) -> #(Frame, BitArray) {
  let #(outer, rest) = next_outer(game:, have:)
  #(in_the_game_wrapper(outer:, cipher: game.cipher), rest)
}

/// Reads `count` game messages in order, keeping the bytes beyond them.
pub fn read_kept(
  game game: Game,
  have have: BitArray,
  count count: Int,
) -> #(List(Frame), BitArray) {
  let #(outers, rest) = outers_kept(game:, have:, count:)
  #(list.map(outers, in_the_game_wrapper(_, game.cipher)), rest)
}

/// Reads until the server writes a message with this id, and gives it with the
/// bytes kept beyond it. Every message before it is dropped, the connection's
/// own included, so a test that needs those checks them with `next` instead.
/// However many messages come first, the wait has no limit of its own.
pub fn read_message(
  game game: Game,
  have have: BitArray,
  message_id message_id: Int,
) -> #(Frame, BitArray) {
  open_wait.named(
    "message " <> frame.message_text(message_id:) <> " from the game server",
    fn() { read_message_from(game:, have:, message_id:) },
  )
}

fn read_message_from(
  game game: Game,
  have have: BitArray,
  message_id message_id: Int,
) -> #(Frame, BitArray) {
  let #(frame, rest) = next(game:, have:)
  case frame.message_id == message_id {
    True -> #(frame, rest)
    False -> read_message_from(game:, have: rest, message_id:)
  }
}

/// Takes what the server has already written, without waiting for more, and gives the
/// whole messages in it in their 0x3DC wrapper, unopened (`opened` opens them): the bytes of
/// a message not yet whole are kept, so the next read starts where the stream is. For a
/// client that walks among other players and opens only what it counts of them.
pub fn drain(game game: Game, have have: BitArray) -> #(List(Frame), BitArray) {
  drained(game:, have: with_kept(game:, have:), read: [])
}

fn drained(
  game game: Game,
  have have: BitArray,
  read read: List(Frame),
) -> #(List(Frame), BitArray) {
  let assert Ok(#(outers, rest)) = frame_reader.decode(received: have)
    as "the server wrote bytes that are frames"
  let read = list.append(read, outers)
  case mug.receive(game.socket, timeout_milliseconds: 0) {
    Ok(more) -> drained(game:, have: <<rest:bits, more:bits>>, read:)
    Error(mug.Timeout) -> #(read, rest)
    Error(error) ->
      socket_failure.read_failed(
        error:,
        waiting_for: "the game server's messages, drained",
        limit: socket_read.Open,
      )
  }
}

/// Gives each game message already held whole in `have`, or else waits up to
/// `wait_ms` for the server to write, and gives each game message
/// that has arrived whole, opened from its 0x3DC wrapper under the session
/// cipher, keeping the bytes of one not yet whole. A wait that ends with nothing
/// written gives no message; the connection ending gives the reason, for a client
/// that stays on it for long and ends cleanly when the server closes it.
pub fn poll(
  game game: Game,
  have have: BitArray,
  wait_ms wait_ms: Int,
) -> Result(#(List(Frame), BitArray), mug.Error) {
  let assert Ok(#(held, rest)) =
    frame_reader.decode(received: with_kept(game:, have:))
    as "the server wrote bytes that are frames"
  case held {
    [_, ..] -> Ok(#(opened(game:, outers: held), rest))
    [] ->
      case mug.receive(game.socket, timeout_milliseconds: wait_ms) {
        Ok(more) -> {
          let assert Ok(#(outers, rest)) =
            frame_reader.decode(received: <<rest:bits, more:bits>>)
            as "the server wrote bytes that are frames"
          Ok(#(opened(game:, outers:), rest))
        }
        Error(mug.Timeout) -> Ok(#([], rest))
        Error(error) -> Error(error)
      }
  }
}

/// Gives the game messages that have arrived, waiting for the server to write
/// when it has written none whole, by the game's limit: an open game looks again
/// after each `socket_read.look_ms`, so the wait has no limit; a game with a
/// bound stops the process when the server writes nothing whole within it.
fn poll_open(
  game game: Game,
  have have: BitArray,
) -> Result(#(List(Frame), BitArray), mug.Error) {
  case game.limit {
    socket_read.Open ->
      case poll(game:, have:, wait_ms: socket_read.look_ms) {
        Ok(#([], have)) -> poll_open(game:, have:)
        found -> found
      }
    socket_read.Within(wait_ms:) ->
      case poll(game:, have:, wait_ms:) {
        Ok(#([], more)) if more != have -> poll_open(game:, have: more)
        Ok(#([], _)) ->
          socket_failure.fail(Silent(
            waiting_for: "a message from the game server",
            wait_ms:,
          ))
        found -> found
      }
  }
}

/// The messages of `outers`, each opened from its 0x3DC wrapper under the session cipher.
pub fn opened(game game: Game, outers outers: List(Frame)) -> List(Frame) {
  list.map(outers, in_the_game_wrapper(_, game.cipher))
}

/// Reads until the server's answer to a ping, the bare pong, and gives its number and
/// the game messages that came first, other players' units among them, in their 0x3DC
/// wrapper, unopened (`opened` opens them). The bytes beyond the pong are kept.
pub fn pong_among_messages(
  game game: Game,
  have have: BitArray,
) -> #(Int, List(Frame), BitArray) {
  pong_among(game:, have:, read: [])
}

fn pong_among(
  game game: Game,
  have have: BitArray,
  read read: List(Frame),
) -> #(Int, List(Frame), BitArray) {
  let #(outer, rest) = next_outer(game:, have:)
  case outer {
    Frame(message_id: 0x0001, body: <<number:size(8)>>) -> #(
      number,
      list.reverse(read),
      rest,
    )
    Frame(..) -> pong_among(game:, have: rest, read: [outer, ..read])
  }
}

/// Where another player's unit stands, as the client's unit would: the last
/// kind 2 position it was given.
pub type Others =
  Dict(Int, #(Float, Float, Float))

/// The map's times the frames carry: the time each 0x638 was sent at and the time each 0x262
/// was made at, which is 0 in the player's own.
pub fn map_times_in(frames frames: List(Frame)) -> List(Int) {
  use frame <- list.filter_map(frames)
  case frame.message_id {
    0x0638 -> Ok(movement_in(frame.body).server_time)
    0x0262 -> {
      use unit <- result.map(created_unit(body: frame.body))
      let tail = case unit {
        PlayerCreated(unit:) -> unit.tail
        GhostCreated(unit:) -> unit.tail
        CreatureCreated(unit:) -> unit.tail
        PickupCreated(unit:) -> unit.tail
        HarvestCreated(unit:) -> unit.tail
        DestructibleCreated(unit:) -> unit.tail
        PlugCreated(unit:) -> unit.tail
        PetCreated(unit:) -> unit.tail
        MountCreated(unit:) -> unit.tail
        ObjectCreated(tail:, ..) -> tail
      }
      tail.server_time_estimate_start
    }
    _ -> Error(Nil)
  }
}

/// How a unit the client was told of moves: standing at a point, along a path the server's own
/// rule places a creature on (`creature_path.place_at`), or walking a spline route from one
/// kind 5 command.
pub type Motion {
  Still(at: #(Float, Float, Float))
  Along(path: creature_path.Path)
  SplineWalking(route: creature_route.Route, offset_ms: Int, started_ms: Int)
}

pub type Motions =
  Dict(Int, Motion)

/// The motions after a message of the server, with `route_of` building the route a kind 5
/// command names: a 0x262 stands its unit where it creates it, a 0x638 for a unit held
/// moves it by each command it carries, and a 0x355 removes it (`observe`).
pub fn motions(
  motions motions: Motions,
  frame frame: Frame,
  route_of route_of: fn(MovementKind5) -> Result(creature_route.Route, Nil),
) -> Motions {
  case frame.message_id {
    0x0262 ->
      created(others: dict.new(), body: frame.body)
      |> dict.map_values(fn(_, at) { Still(at) })
      |> dict.merge(motions, _)
    0x0638 -> {
      let moved = movement_in(frame.body)
      case dict.get(motions, moved.unit_id) {
        Error(Nil) -> motions
        Ok(held) ->
          dict.insert(
            motions,
            moved.unit_id,
            commanded(
              held:,
              server_time_ms: moved.server_time,
              commands: moved.commands,
              route_of:,
            ),
          )
      }
    }
    0x0355 -> dict.delete(motions, destroyed_in(frame.body).unit_id)
    _ -> motions
  }
}

/// The motions after the frames that create, move or remove the unit `unit_id`, the others
/// left unread: only the unit's own routes are built.
pub fn motions_of(
  motions motions_held: Motions,
  frames frames: List(Frame),
  unit_id unit_id: Int,
  route_of route_of: fn(MovementKind5) -> Result(creature_route.Route, Nil),
) -> Motions {
  use held, frame <- list.fold(frames, motions_held)
  case names(frame:, unit_id:) {
    True -> motions(motions: held, frame:, route_of:)
    False -> held
  }
}

/// Whether the message creates, moves or removes the unit.
fn names(frame frame: Frame, unit_id unit_id: Int) -> Bool {
  case frame.message_id {
    0x0262 ->
      dict.has_key(created(others: dict.new(), body: frame.body), unit_id)
    0x0638 -> movement_in(frame.body).unit_id == unit_id
    0x0355 -> destroyed_in(frame.body).unit_id == unit_id
    _ -> False
  }
}

/// The motion after a 0x638's commands, in order: a kind 0 gives the map time the path after
/// it starts at, which is the message's own time before one.
fn commanded(
  held held: Motion,
  server_time_ms server_time_ms: Int,
  commands commands: List(relayed_movement.RelayedMovement),
  route_of route_of: fn(MovementKind5) -> Result(creature_route.Route, Nil),
) -> Motion {
  let assert Ok(#(motion, _)) =
    list.try_fold(commands, #(held, server_time_ms), fn(so_far, command) {
      after_command(so_far:, command:, route_of:)
    })
    as "a path the server sends can be followed"
  motion
}

/// The motion and path start time after one command. `Error(Nil)` for a path with no point,
/// a speed that is not a number or a spline no route is made of.
fn after_command(
  so_far so_far: #(Motion, Int),
  command command: relayed_movement.RelayedMovement,
  route_of route_of: fn(MovementKind5) -> Result(creature_route.Route, Nil),
) -> Result(#(Motion, Int), Nil) {
  let #(_, time) = so_far
  case command {
    relayed_movement.Time(started) -> Ok(#(so_far.0, started.time))
    relayed_movement.Position(placed) -> Ok(#(Still(standing(placed)), time))
    relayed_movement.Path(path) ->
      run(path:, started_ms: time) |> result.map(fn(motion) { #(motion, time) })
    relayed_movement.TimedPath(path) -> {
      use points <- result.try(list.try_map(path.points, point_place))
      case list.zip(path.times, points) {
        [first, ..rest] ->
          Ok(#(Along(creature_path.Timed(first:, rest:, turned_to: None)), time))
        [] -> Error(Nil)
      }
    }
    relayed_movement.SplineWalk(walk) ->
      route_of(walk)
      |> result.map(fn(route) {
        #(
          SplineWalking(route:, offset_ms: walk.time_offset, started_ms: time),
          time,
        )
      })
    relayed_movement.Platform(_)
    | relayed_movement.Velocity(_)
    | relayed_movement.VelocityDefault(_)
    | relayed_movement.MoveAsked(_)
    | relayed_movement.MoveDefault(_)
    | relayed_movement.Rotation(_)
    | relayed_movement.Spin(_)
    | relayed_movement.RotationDefault(_)
    | relayed_movement.FaceUnit(_)
    | relayed_movement.FacePoint(_)
    | relayed_movement.StateFlags(_)
    | relayed_movement.StateDefault(_)
    | relayed_movement.Mode(_) -> Ok(so_far)
  }
}

/// The run a kind 4 path makes from the map time `started_ms`.
fn run(
  path path: movement_path.MovementPath,
  started_ms started_ms: Int,
) -> Result(Motion, Nil) {
  use speed <- result.try(
    half_float.client_value(bits: path.speed) |> result.replace_error(Nil),
  )
  use points <- result.try(list.try_map(path.points, point_place))
  case points {
    [] -> Error(Nil)
    [from, ..rest] ->
      case list.reverse(rest) {
        [] -> Ok(Still(point_of(from)))
        [to, ..via] ->
          Ok(
            Along(creature_path.Running(
              from:,
              via: list.reverse(via),
              to:,
              started_ms:,
              speed:,
            )),
          )
      }
  }
}

/// The point as the server's path rule takes it: a motion is read for its x, y and z only, so
/// its world, zone and facing are not the unit's.
fn point_place(
  point point: movement_float_vector.MovementFloatVector,
) -> Result(start_place.Place, Nil) {
  start_place.place(
    world_id: 1,
    world_zone_id: 0,
    x: finite(point.x),
    y: finite(point.y),
    z: finite(point.z),
    facing: start_place.unturned,
  )
}

/// The place's point, the form the bot holds a position in.
pub fn point_of(place place: start_place.Place) -> #(Float, Float, Float) {
  #(start_place.x(place), start_place.y(place), start_place.z(place))
}

/// Where the unit of this motion is at the map time `now_ms`.
pub fn place_of(
  motion motion: Motion,
  now_ms now_ms: Int,
) -> #(Float, Float, Float) {
  case motion {
    Still(at:) -> at
    Along(path:) -> point_of(creature_path.place_at(path:, now_ms:))
    SplineWalking(route:, offset_ms:, started_ms:) ->
      creature_route.drawn_at(
        route:,
        elapsed_ms: offset_ms + int.max(0, now_ms - started_ms),
      )
  }
}

/// Whether the unit runs a path out of a fight and has not arrived by `now_ms`: a creature
/// walking back to its place refuses every strike until it stands.
pub fn walking_home(
  motion motion: Motion,
  in_combat in_combat: Bool,
  now_ms now_ms: Int,
) -> Bool {
  case motion {
    Along(creature_path.Running(speed:, ..) as path) ->
      !in_combat
      && creature_path.runs(speed:)
      && now_ms < creature_path.arrives_ms(path:, now_ms:)
    Still(..)
    | Along(creature_path.Standing(..))
    | Along(creature_path.Timed(..))
    | Along(creature_path.Routed(..))
    | SplineWalking(..) -> False
  }
}

/// What the client's view of other units holds after a message of the server:
/// 0x262, of a player, a creature or a static object, creates a unit at its first kind 2
/// position (0x1404586e0), 0x638 moves
/// the unit it names to each kind 2 position it carries, in order, so the last
/// is where it stands (0x140787150), a 0x638 for a unit the client does not hold
/// is dropped, as the client logs it and goes on (opcode.0x638), and 0x355
/// removes the unit (0x1403d98f0). Any other message changes nothing. The first
/// 0x262 of a connection is the player's own, so a caller keeps its model from
/// the messages after the entry's burst.
pub fn observe(others others: Others, frame frame: Frame) -> Others {
  case frame.message_id {
    0x0262 -> created(others:, body: frame.body)
    0x0638 -> moved(others:, body: frame.body)
    0x0355 -> removed(others:, body: frame.body)
    _ -> others
  }
}

/// The unit a 0x262 creates: a player's, a player's ghost (type 23), a creature's, a pickup's
/// (type 18), a harvest node's (type 5), a destructible's (type 2), a player's bot's (type 24)
/// or a static object's.
pub type Created {
  PlayerCreated(unit: UnitCreatePlayer)
  GhostCreated(unit: UnitCreateGhost)
  CreatureCreated(unit: UnitCreateCreature)
  /// A pickup unit (type 18, the loot pinata): it has no creature and no place of its own
  /// beyond its tail.
  PickupCreated(unit: UnitCreatePinata)
  /// A harvest node (type 5): a creature that only a gathering tool's use names.
  HarvestCreated(unit: UnitCreateHarvest)
  /// A destructible (type 2), created by its Creature2 id alone.
  DestructibleCreated(unit: UnitCreateDestructible)
  /// A house plot's plug (type 15), which a housing world holds.
  PlugCreated(unit: UnitCreatePlug)
  /// A bot a player owns (type 24, `opcode.0x262.pet`).
  PetCreated(unit: UnitCreatePet)
  MountCreated(unit: UnitCreateMount)
  ObjectCreated(
    unit_id: Int,
    creature_id: Int,
    unit_type: static_object.UnitType,
    tail: UnitCreateTail,
  )
}

/// The unit the 0x262 creates and whether it lies dead, for the types the client creates dead
/// with health 0 (`0x140457bc5`): a creature, a destructible (type 2), a harvest node
/// (type 5), a mount (type 7), a turret (type 13), a player's bot (type 24) and a solid
/// object (type 32).
/// The other static objects are of types it never creates dead, and a player's health is read
/// where its own life is.
pub fn life_created_in(frame frame: Frame) -> Result(#(Int, Bool), Nil) {
  use created <- result.try(created_unit(body: frame.body))
  let life = fn(unit_id, tail) {
    let health = unit_fields.stat(tail:, stat_id: unit_fields.health_stat)
    Ok(#(unit_id, result.unwrap(health, 0) == 0))
  }
  case created {
    CreatureCreated(unit:) -> life(unit.unit_id, unit.tail)
    HarvestCreated(unit:) -> life(unit.unit_id, unit.tail)
    DestructibleCreated(unit:) -> life(unit.unit_id, unit.tail)
    PetCreated(unit:) -> life(unit.unit_id, unit.tail)
    MountCreated(unit:) -> life(unit.unit_id, unit.tail)
    ObjectCreated(unit_id:, unit_type: static_object.Turret, tail:, ..)
    | ObjectCreated(
        unit_id:,
        unit_type: static_object.SimpleCollidable,
        tail:,
        ..,
      ) -> life(unit_id, tail)
    ObjectCreated(..)
    | PlayerCreated(..)
    | GhostCreated(..)
    | PickupCreated(..)
    | PlugCreated(..) -> Error(Nil)
  }
}

/// The unit the body of a 0x262 creates: a player's when the body reads as one,
/// else a ghost's (type 23), else a creature's, else a pickup's, else a harvest node's
/// (`opcode.0x262.harvest`), else a destructible's (`opcode.0x262.destructible`), else a
/// player's bot's, else a mount's (`opcode.0x262.mount`), else a plot's plug's
/// (`opcode.0x262.plug`), else a static object's of type 4, 8, 10, 11, 12, 13, 14 or 32
/// (the type is in the body, `opcode.0x262`, `opcode.0x262.simple`), or `Error(Nil)` for a body
/// that is none of them.
pub fn created_unit(body body: BitArray) -> Result(Created, Nil) {
  unit_create_player.decode(body)
  |> result.map(PlayerCreated)
  |> result.lazy_or(fn() {
    unit_create_ghost.decode(body) |> result.map(GhostCreated)
  })
  |> result.lazy_or(fn() {
    unit_create_creature.decode(body) |> result.map(CreatureCreated)
  })
  |> result.lazy_or(fn() {
    unit_create_pinata.decode(body) |> result.map(PickupCreated)
  })
  |> result.lazy_or(fn() {
    unit_create_harvest.decode(body) |> result.map(HarvestCreated)
  })
  |> result.lazy_or(fn() {
    unit_create_destructible.decode(body) |> result.map(DestructibleCreated)
  })
  |> result.lazy_or(fn() {
    unit_create_pet.decode(body) |> result.map(PetCreated)
  })
  |> result.lazy_or(fn() {
    unit_create_mount.decode(body) |> result.map(MountCreated)
  })
  |> result.lazy_or(fn() {
    unit_create_plug.decode(body) |> result.map(PlugCreated)
  })
  |> result.replace_error(Nil)
  |> result.lazy_or(fn() { object_created(body:) })
}

/// The static object the body creates, or `Error(Nil)` for one whose type is not
/// a static object's.
fn object_created(body body: BitArray) -> Result(Created, Nil) {
  unit_create_door.decode(body)
  |> result.map(fn(unit) {
    ObjectCreated(unit.unit_id, unit.creature_id, static_object.Door, unit.tail)
  })
  |> result.replace_error(Nil)
  |> result.lazy_or(fn() {
    unit_create_mailbox.decode(body)
    |> result.map(fn(unit) {
      ObjectCreated(
        unit.unit_id,
        unit.creature_id,
        static_object.Mailbox,
        unit.tail,
      )
    })
    |> result.replace_error(Nil)
  })
  |> result.lazy_or(fn() {
    unit_create_bind_point.decode(body)
    |> result.map(fn(unit) {
      ObjectCreated(
        unit.unit_id,
        unit.creature_id,
        static_object.BindPoint,
        unit.tail,
      )
    })
    |> result.replace_error(Nil)
  })
  |> result.lazy_or(fn() {
    unit_create_portal.decode(body)
    |> result.map(fn(unit) {
      ObjectCreated(
        unit.unit_id,
        unit.creature_id,
        static_object.InstancePortal,
        unit.tail,
      )
    })
    |> result.replace_error(Nil)
  })
  |> result.lazy_or(fn() { checklist_object_created(body:) })
}

/// The static object of a type whose reader takes a checklist index (types 8, 10,
/// 11, 13 and 32), or `Error(Nil)` for any other type, types 4, 12, 14 and 19 among
/// them: their readers take no checklist index.
fn checklist_object_created(body body: BitArray) -> Result(Created, Nil) {
  use unit <- result.try(
    unit_create_static.decode(body) |> result.replace_error(Nil),
  )
  use unit_type <- result.try(
    static_object.unit_type_of(entity_type: static_unit_type.to_value(
      unit.unit_type,
    )),
  )
  case unit_type {
    static_object.Creature
    | static_object.Door
    | static_object.Mailbox
    | static_object.InstancePortal
    | static_object.BindPoint -> Error(Nil)
    static_object.Collectible
    | static_object.Simple
    | static_object.Platform
    | static_object.Turret
    | static_object.SimpleCollidable ->
      Ok(ObjectCreated(unit.unit_id, unit.creature_id, unit_type, unit.tail))
  }
}

/// The units after a 0x262. A body that is none of the types the bot reads is one the
/// client's own reader would refuse, so it crashes the bot.
fn created(others others: Others, body body: BitArray) -> Others {
  let assert Ok(unit) = created_unit(body:)
    as "0x0262 decodes as a player's, a ghost's, a creature's, a pickup's, a harvest node's, a player's bot's, a mount's, a plug's or a static object's"
  case unit {
    PlayerCreated(unit:) -> dict.insert(others, unit.unit_id, placed_at(unit:))
    GhostCreated(unit:) ->
      dict.insert(others, unit.unit_id, placed_by_tail(tail: unit.tail))
    CreatureCreated(unit:) ->
      dict.insert(others, unit.unit_id, placed_by_tail(tail: unit.tail))
    PickupCreated(unit:) ->
      dict.insert(others, unit.unit_id, placed_by_tail(tail: unit.tail))
    HarvestCreated(unit:) ->
      dict.insert(others, unit.unit_id, placed_by_tail(tail: unit.tail))
    DestructibleCreated(unit:) ->
      dict.insert(others, unit.unit_id, placed_by_tail(tail: unit.tail))
    PetCreated(unit:) ->
      dict.insert(others, unit.unit_id, placed_by_tail(tail: unit.tail))
    MountCreated(unit:) ->
      dict.insert(others, unit.unit_id, placed_by_tail(tail: unit.tail))
    PlugCreated(unit:) ->
      dict.insert(others, unit.unit_id, placed_by_tail(tail: unit.tail))
    ObjectCreated(unit_id:, tail:, ..) ->
      dict.insert(others, unit_id, placed_by_tail(tail:))
  }
}

/// Where a 0x262's tail places its unit, whatever its type (a player's, a creature's
/// or a static object's): the kind 2 command that is the first of its commands
/// (0x1404586e0).
pub fn placed_by_tail(tail tail: UnitCreateTail) -> #(Float, Float, Float) {
  let assert [start_movement.Position(placed), ..] = tail.movement_commands
    as "0x0262 places the unit with a kind 2 command first"
  standing(placed)
}

/// The creatures the 0x262 among the messages create, in the order sent: a 0x262
/// that is a player's or a static object's is left out.
pub fn creatures_created_in(
  frames frames: List(Frame),
) -> List(UnitCreateCreature) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id {
      0x0262 ->
        case created_unit(body: frame.body) {
          Ok(CreatureCreated(unit:)) -> Ok(unit)
          Ok(PlayerCreated(..))
          | Ok(GhostCreated(..))
          | Ok(PickupCreated(..))
          | Ok(HarvestCreated(..))
          | Ok(DestructibleCreated(..))
          | Ok(PlugCreated(..))
          | Ok(PetCreated(..))
          | Ok(MountCreated(..))
          | Ok(ObjectCreated(..))
          | Error(Nil) -> Error(Nil)
        }
      _ -> Error(Nil)
    }
  })
}

/// Where a 0x262 places its unit: the kind 2 command that is the first of its
/// commands (0x1404586e0).
pub fn placed_at(unit unit: UnitCreatePlayer) -> #(Float, Float, Float) {
  placed_by_tail(tail: unit.tail)
}

fn moved(others others: Others, body body: BitArray) -> Others {
  let moved = movement_in(body)
  case dict.get(others, moved.unit_id) {
    Error(Nil) -> others
    Ok(held) ->
      dict.insert(
        others,
        moved.unit_id,
        list.fold(moved.commands, held, last_position),
      )
  }
}

/// Where a unit stands after one more command: a kind 2 puts it there, any
/// other kind leaves it.
pub fn last_position(
  at: #(Float, Float, Float),
  command: relayed_movement.RelayedMovement,
) -> #(Float, Float, Float) {
  case command {
    relayed_movement.Position(placed) -> standing(placed)
    _ -> at
  }
}

fn removed(others others: Others, body body: BitArray) -> Others {
  dict.delete(others, destroyed_in(body).unit_id)
}

fn movement_in(body: BitArray) -> unit_movement.UnitMovement {
  let assert Ok(moved) = unit_movement.decode(body) as "0x0638 decodes"
  moved
}

fn destroyed_in(body: BitArray) -> unit_destroyed.UnitDestroyed {
  let assert Ok(gone) = unit_destroyed.decode(body) as "0x0355 decodes"
  gone
}

/// Where a kind 2 command puts its unit.
pub fn standing(
  placed: unit_position_command.UnitPositionCommand,
) -> #(Float, Float, Float) {
  #(finite(placed.x), finite(placed.y), finite(placed.z))
}

/// The ids of the messages that put a player in the world from character select,
/// in the order the client needs (opcode.0xad, opcode.0x262, opcode.0x19b,
/// opcode.0x25e, opcode.0x6bc, opcode.0x636, opcode.0xf1, opcode.0x61): 0xAD
/// first; 0x262 before 0x19B; the reward properties (0x92C) right after 0x19B,
/// where the server sends them (the client does not prove the place,
/// `world_entry`); the ability points (0x169) right after them, before 0x25E, whose
/// handler raises the event the interface menu's Abilities button reads them at
/// (`lua.Abilities.UpdateInterfaceMenuAlerts`); the character's flight path nodes (0x188,
/// opcode.0x188: the server's place, after 0x19B, which sets the faction its filter reads, and sent
/// also with none, so an earlier character's set is replaced); 0x19B before the character's own
/// state (0x25E,
/// opcode.0x25e.entry_order), the achievements list (0xAE, opcode.0xae: the server's place right
/// after the character's own state, which seeds the entries it overwrites), the friends list and the
/// player's own status (0x3BE and 0x3A6,
/// opcode.0x3be and opcode.0x3a6: the server's place), the neighbour list (0x507, opcode.0x507: the
/// server's place), the tradeskills (0x856: every character holds
/// Cooking), the quest log (0x35F, opcode.0x35f.entry_order),
/// the reward tracks of the Contracts window and the day's Good contract (0x7D3 and 0x252,
/// opcode.0x7d3.body and opcode.0x252.body: the server's place right after the quest log, whose
/// contracts they sit beside), the six armor items, the weapon, the three
/// abilities and the innate (0x111, opcode.0x111.ability_bag,
/// opcode.0x111.equipped_set), their tiers (0x1A0, opcode.0x1a0), the action
/// set (0x19D, opcode.0x19d), 0x19F, which points the innate button
/// (opcode.0x19f), 0x6BC, 0x6B4 (opcode.0x6b4: the clear after the path), 0x636 and 0x61; then the zone channel (opcode.0x1da,
/// opcode.0x1bc) and the three channels that follow it (ZonePvP, Trade and Nexus, one 0x1bc each,
/// `chat_channel.joined`), and between 0x61 and the zone channel the player's property 100 at 1.5 (0x93A,
/// the out-of-combat sprint's change: `shared/spell/sprint`). Each of the client's classes holds an innate (Class
/// `spell4IdInnateAbilityActive00` is not 0 in all six rows) and three level-1
/// spells, so the seven worn items, three abilities, the innate and the Recall Ability, House and
/// Escape House items (`shared/spell/recall_spells`) are 14 items.
pub const world_entry_ids = [
  0x00AD,
  0x0262,
  0x019B,
  0x092C,
  0x0169,
  0x0188,
  0x025E,
  0x00AE,
  0x03BE,
  0x03A6,
  0x0507,
  0x0856,
  0x035F,
  0x07D3,
  0x0252,
  0x0111,
  0x0111,
  0x0111,
  0x0111,
  0x0111,
  0x0111,
  0x0111,
  0x0111,
  0x0111,
  0x0111,
  0x0111,
  0x0111,
  0x0111,
  0x0111,
  0x01A0,
  0x019D,
  0x019F,
  0x06BC,
  0x06B4,
  0x0636,
  0x00F1,
  0x0061,
  0x093A,
  0x01DA,
  0x01BC,
  0x01BC,
  0x01BC,
  0x01BC,
]

/// The ids the character writes after the unit's burst at a play entry, which the unit-level
/// connection tests see after `world_entry_ids` in the order written: the daily login window's
/// state (0x96E, opcode.0x96e; `genesis_prime/character/daily_login`).
pub const world_entry_character_ids = [0x096E]

/// The ids of everything the server writes at a play entry, in the order written.
pub fn world_entry_written_ids() -> List(Int) {
  list.append(world_entry_ids, world_entry_character_ids)
}

/// The ids without the messages of the innate passive's cast and the sprint's (0x7FF, 0x7F4 and
/// 0x7FE): the entry's last effects start them (`world_entry.StartStanding`, `shared/spell/sprint`),
/// and which messages their casts write is the cast flow's, which its own tests
/// check. The three classes with a passive write them after 0x61, so the same
/// ids before it stay.
pub fn without_passive_cast(ids ids: List(Int)) -> List(Int) {
  after_entered(ids, fn(id) { id })
}

/// The items without the passive's cast ids from the first 0x61 on.
fn after_entered(items: List(a), id_of: fn(a) -> Int) -> List(a) {
  let #(before, from) =
    list.split_while(items, fn(item) { id_of(item) != 0x0061 })
  list.append(
    before,
    list.filter(from, fn(item) {
      let id = id_of(item)
      id != 0x07FF && id != 0x07F4 && id != 0x07FE
    }),
  )
}

/// The ids of the messages of the Holocrypt's join: the entry's, but with no
/// 0x25E, since the join is a 0xAD in the world on the client's same game object
/// (0x1403b6de0), where a second copy would add its items and pets again
/// (opcode.0x25e.entry_order), no 0x188, 0xAE, 0x3BE, 0x3A6, 0x507 or 0x856, whose lists the object keeps, and no 0x35F, since the client's quest log
/// belongs to that same object and the quests are unchanged by the join, and no 0x7D3 or 0x252
/// either, which the server sends only at a play (the Holocrypt's own 0x252 is a question for a
/// live sitting).
pub fn holocrypt_entry_ids() -> List(Int) {
  list.filter(world_entry_ids, fn(id) {
    id != 0x025E
    && id != 0x0188
    && id != 0x00AE
    && id != 0x03BE
    && id != 0x03A6
    && id != 0x0507
    && id != 0x0856
    && id != 0x035F
    && id != 0x07D3
    && id != 0x0252
  })
}

/// The frames without those of the innate passive's cast (`without_passive_cast`).
pub fn frames_without_passive_cast(frames frames: List(Frame)) -> List(Frame) {
  after_entered(frames, fn(frame) { frame.message_id })
}

/// The 0x262 among the messages of an entry, decoded: the player the burst
/// creates.
pub fn unit_create_player_in(frames frames: List(Frame)) -> UnitCreatePlayer {
  let assert Ok(player) = player_created_in(frames:)
    as "the burst holds 0x0262, which decodes"
  player
}

/// The first 0x262 among the frames, decoded as the player the burst creates; none when the
/// frames hold no 0x262 or it is not a player's.
pub fn player_created_in(
  frames frames: List(Frame),
) -> Result(UnitCreatePlayer, Nil) {
  use created <- result.try(
    list.find(frames, fn(frame) { frame.message_id == 0x0262 }),
  )
  unit_create_player.decode(created.body) |> result.replace_error(Nil)
}

/// The id of the zone channel the entry's burst joins the player to: the channel
/// of the 0x1bc among the messages of an entry (opcode.0x1bc), whose type is 9.
pub fn zone_channel_in(frames frames: List(Frame)) -> Int {
  let assert Ok(Frame(body:, ..)) =
    list.find(frames, fn(frame) { frame.message_id == 0x01BC })
    as "the burst holds 0x01BC"
  let assert Ok(joined) = chat_channel_joined.decode(body) as "0x01BC decodes"
  assert joined.channel_type == 9 as "the burst's channel is the zone channel"
  joined.channel_id
}

/// Sends the network layer's ping with the number, bare: never wrapped and
/// never ciphered (opcode.0x0).
pub fn send_ping(game game: Game, number number: Int) -> Nil {
  let assert Ok(bytes) = frame.encode(0x0000, <<number:size(8)>>)
    as "a ping frames"
  socket_failure.sent(
    mug.send(game.socket, bytes),
    during: "a ping to the game server",
  )
}

/// Reads the server's answer to a ping: the bare pong and its number
/// (opcode.0x1). The bytes beyond it stay with the connection, as `read`'s do.
pub fn read_pong(game game: Game) -> Int {
  let waiting_for = "the game server's pong"
  let kept =
    socket_failure.received(
      frame_reader.read_kept(
        have: with_kept(game:, have: <<>>),
        count: 1,
        next: fn() {
          socket_read.receive(
            socket: game.socket,
            limit: game.limit,
            what: waiting_for,
          )
        },
      ),
      waiting_for:,
      limit: game.limit,
    )
  let assert #([Frame(message_id: 0x0001, body: <<number:size(8)>>)], rest) =
    kept
    as "the game server answered the ping with a bare pong"
  keep(game:, rest:)
  number
}

/// What `await_closed` waits for, as the wait names it.
const closing_connection = "the game server to close the connection"

/// Waits until the server closes the connection: what it sends meanwhile is read
/// and dropped, and a reset counts as a close, as does a socket no longer
/// connected, which is what an earlier read that saw the close (`nothing_more`)
/// leaves. The wait has no limit of its own, whatever the game's limit: only a
/// test waits for a close, and a connection that stays open keeps the test waiting
/// past its deadline, which warns.
pub fn await_closed(game game: Game) -> Nil {
  open_wait.named(closing_connection, fn() { closing(game:) })
}

fn closing(game game: Game) -> Nil {
  case socket_read.looking(game.socket) {
    Ok(_) -> closing(game:)
    Error(mug.Closed)
    | Error(mug.Econnreset)
    | Error(mug.Econnaborted)
    | Error(mug.Enotconn) -> Nil
    Error(error) ->
      socket_failure.read_failed(
        error:,
        waiting_for: closing_connection,
        limit: socket_read.Open,
      )
  }
}

/// Closes the client's end of the connection, as a client that leaves does. A
/// connection the server closed first has nothing left to close, so a failed
/// close is no failure of the test.
pub fn close(game game: Game) -> Nil {
  mug.shutdown(game.socket) |> result.unwrap(Nil)
}

// ---- chat: what the client sends and reads ----

/// A line the client's chat sends: the channel's type and id, the text (as its
/// UTF-16 units, of characters below 0x10000) and the slot the client keeps it
/// in until the server answers (opcode.0x1c3). The client's ids start at 1
/// (0x140405cb0).
pub fn send_line(
  game game: Game,
  channel_type channel_type: Int,
  channel_id channel_id: Int,
  text text: String,
  chat_message_id chat_message_id: Int,
) -> Nil {
  let assert Ok(body) =
    send_chat_line.encode(SendChatLine(
      channel_type:,
      channel_id:,
      text: bit_stream.utf16_units(text),
      formats: [],
      chat_message_id:,
    ))
    as "a line of the bot's text fits its fields"
  send_world(game:, message_id: send_chat_line.message_id, body:)
}

/// Says a line on Say, channel (4, 0), which the client makes itself.
pub fn say(
  game game: Game,
  text text: String,
  chat_message_id chat_message_id: Int,
) -> Nil {
  send_line(game:, channel_type: 4, channel_id: 0, text:, chat_message_id:)
}

/// Whispers a line to a character by name, with an empty realm name and the
/// account bit clear, as the client's whisper does (opcode.0x1d4).
pub fn whisper(
  game game: Game,
  target target: String,
  text text: String,
  chat_message_id chat_message_id: Int,
) -> Nil {
  let assert Ok(body) =
    send_whisper.encode(SendWhisper(
      target_name: bit_stream.utf16_units(target),
      target_realm_name: [],
      text: bit_stream.utf16_units(text),
      formats: [],
      chat_message_id:,
      account: 0,
    ))
    as "a whisper of the bot's text fits its fields"
  send_world(game:, message_id: send_whisper.message_id, body:)
}

/// A line as the client's chat shows another player's: the channel it arrived
/// on, the sender's name and the text (opcode.0x1c8).
pub type HeardLine {
  HeardLine(channel_type: Int, channel_id: Int, sender: String, text: String)
}

/// The line a 0x1c8 shows, by its channel, strSender and text.
pub fn heard_line(frame frame: Frame) -> Result(HeardLine, Nil) {
  use <- bool.guard(
    when: frame.message_id != chat_line.message_id,
    return: Error(Nil),
  )
  let assert Ok(line) = chat_line.decode(frame.body) as "0x01C8 decodes"
  Ok(HeardLine(
    channel_type: line.channel_type,
    channel_id: line.channel_id,
    sender: line.sender_name,
    text: from_units(line.text),
  ))
}

/// Reads until the next 0x1c8 and gives the line it shows, dropping the
/// messages before it and keeping the bytes beyond it.
pub fn read_chat(
  game game: Game,
  have have: BitArray,
) -> #(HeardLine, BitArray) {
  let #(frame, rest) =
    read_message(game:, have:, message_id: chat_line.message_id)
  let assert Ok(line) = heard_line(frame:) as "a 0x01C8 shows a line"
  #(line, rest)
}

/// Reads until the server answers the line sent with `chat_message_id`: the 0x1c2
/// it gives, dropping the messages before it. An answer that is a refusal (0x1d3)
/// or a failed whisper (0x1d9) for that slot stops the caller with its message.
/// The wait has no limit of its own, however many messages come first.
pub fn read_accepted(
  game game: Game,
  have have: BitArray,
  chat_message_id chat_message_id: Int,
) -> #(ChatLineAccepted, BitArray) {
  open_wait.named(
    "the game server to accept chat line " <> int.to_string(chat_message_id),
    fn() { accepted_from(game:, have:, chat_message_id:) },
  )
}

fn accepted_from(
  game game: Game,
  have have: BitArray,
  chat_message_id chat_message_id: Int,
) -> #(ChatLineAccepted, BitArray) {
  let #(frame, rest) = next(game:, have:)
  case frame.message_id {
    0x01C2 -> {
      let assert Ok(accept) = chat_line_accepted.decode(frame.body)
        as "0x01C2 decodes"
      case accept.chat_message_id == chat_message_id {
        True -> #(accept, rest)
        False -> accepted_from(game:, have: rest, chat_message_id:)
      }
    }
    0x01D3 | 0x01D9 ->
      panic as "the server refused the bot's line instead of accepting it"
    _ -> accepted_from(game:, have: rest, chat_message_id:)
  }
}

/// Pings and reads every message the connection wrote up to its pong, which is all
/// that the connection itself wrote before it took the ping: the messages come back
/// in order, and the bytes beyond the pong are kept. It holds what another
/// connection told this one only after a ping and pong of that connection that took
/// its steps first. A message written from any other process (a creature, a map, a
/// cast timer) is not ordered against the pong, so a test that waits for one reads
/// with `read_until` for that message.
pub fn read_until_pong(
  game game: Game,
  have have: BitArray,
  number number: Int,
) -> #(List(Frame), BitArray) {
  send_ping(game:, number:)
  read_through_pong(game:, have:, number:)
}

/// Reads every message the connection wrote up to its pong with `number`, as
/// `read_until_pong` does, for a ping already sent.
pub fn read_through_pong(
  game game: Game,
  have have: BitArray,
  number number: Int,
) -> #(List(Frame), BitArray) {
  open_wait.named("the game server's pong " <> int.to_string(number), fn() {
    collect_until_pong(game:, have:, number:, found: [])
  })
}

fn collect_until_pong(
  game game: Game,
  have have: BitArray,
  number number: Int,
  found found: List(Frame),
) -> #(List(Frame), BitArray) {
  let #(outer, rest) = next_outer(game:, have:)
  case outer {
    Frame(message_id: 0x0001, body: <<answered:size(8)>>)
      if answered == number
    -> #(list.reverse(found), rest)
    Frame(message_id: 0x0001, ..) ->
      collect_until_pong(game:, have: rest, number:, found:)
    Frame(..) ->
      collect_until_pong(game:, have: rest, number:, found: [
        in_the_game_wrapper(outer:, cipher: game.cipher),
        ..found
      ])
  }
}

/// How many of the lines show no sender name, which is where the client would
/// have no name to show: a count of the lookups of a name (0x597) it would have
/// to ask for, which is none while every line carries its sender's name
/// (chat.name_lookup).
pub fn name_lookups_needed(lines lines: List(HeardLine)) -> Int {
  list.count(lines, fn(line) { line.sender == "" })
}

/// The text of a line's UTF-16 units, with a unit that pairs with no other shown
/// as the replacement character, as a client's text box would show it.
pub fn from_units(units: List(Int)) -> String {
  bit_stream.from_utf16(units) |> result.unwrap(or: "\u{FFFD}")
}

/// A scripted client's chat: its connection and the chat message id of its next
/// line. The client's ids start at 1 (0x140405cb0), and each line takes the next.
pub type Chatter {
  Chatter(game: Game, next_id: Int)
}

/// A chatter that has sent no line.
pub fn chatter(game game: Game) -> Chatter {
  Chatter(game:, next_id: 1)
}

/// Sends a line on the channel with the chatter's next id, which is given back
/// with the chatter that holds the one after it.
pub fn line_next(
  chatter chatter: Chatter,
  channel_type channel_type: Int,
  channel_id channel_id: Int,
  text text: String,
) -> #(Chatter, Int) {
  send_line(
    game: chatter.game,
    channel_type:,
    channel_id:,
    text:,
    chat_message_id: chatter.next_id,
  )
  #(Chatter(..chatter, next_id: chatter.next_id + 1), chatter.next_id)
}

/// Says a line on Say, with the chatter's next id, as `line_next` sends one.
pub fn say_next(
  chatter chatter: Chatter,
  text text: String,
) -> #(Chatter, Int) {
  line_next(chatter:, channel_type: 4, channel_id: 0, text:)
}

/// Whispers a line with the chatter's next id, as `say_next` says one.
pub fn whisper_next(
  chatter chatter: Chatter,
  target target: String,
  text text: String,
) -> #(Chatter, Int) {
  whisper(game: chatter.game, target:, text:, chat_message_id: chatter.next_id)
  #(Chatter(..chatter, next_id: chatter.next_id + 1), chatter.next_id)
}

/// What the entry's items, tiers and action set give the player's action bar, as
/// the client keeps them: the weapon equipped in slot 16, the other equipped
/// items (armor pieces and the shield) by bag index, the abilities in the bag by
/// bag index, the innate the class's button casts (the ability in the bag that no
/// action set names, once 0x19F has set the client's innate index) and the bar
/// slots of action set 0 whose ability the client can show (the ability's item is
/// held, and its tier is set for action set 0).
pub type Loadout {
  Loadout(
    weapon: Option(Int),
    armor: List(#(Int, Int)),
    abilities: List(#(Int, Int)),
    innate: Option(#(Int, Int)),
    bar: List(#(Int, Int)),
  )
}

/// The items the 0x0111 messages among the frames add, in order, each with the place it is held at.
pub fn items_in(frames frames: List(Frame)) -> List(SharedItem) {
  held_items_in(frames:) |> list.map(fn(held) { held.item })
}

/// The loadout the messages of an entry give (opcode.0x111.ability_bag: an item
/// at location 4 is an ability, its item id the Spell4Base id and its bag index
/// the slot a press names; lua.ActionBarFrame.InitializeBars: the weapon is the
/// item equipped in slot 16, location 0, and any other item at location 0 is an
/// equipped piece at its bag index (opcode.0x111.equipped_set); opcode.0x1a0: a tier per base and set;
/// opcode.0x19d: a type 4 shortcut is an ability by its Spell4Base id, in the bar
/// slot its bag index names, and the client shows it when it holds the ability,
/// 0x1403c1bf0; lua.ActionBarFrame.ActionBarInnate: the innate button casts the bag
/// item of the class's innate, which is in no action set, and points at it only
/// after 0x19F, opcode.0x19f).
pub fn loadout_in(frames frames: List(Frame)) -> Loadout {
  let items = items_in(frames:)
  let weapon =
    list.find(items, fn(item) { item.location == 0 && item.bag_index == 16 })
    |> result.map(fn(item) { item.item_id })
    |> option.from_result
  let armor =
    list.filter(items, fn(item) { item.location == 0 && item.bag_index != 16 })
    |> list.map(fn(item) { #(item.bag_index, item.item_id) })
  let in_the_bag =
    list.filter(items, fn(item) { item.location == 4 })
    |> list.map(fn(item) { #(item.bag_index, item.item_id) })
  let sets =
    decoded_in(
      frames:,
      message_id: action_set.message_id,
      decode: action_set.decode,
      name: "0x019D",
    )
  let on_a_bar =
    list.flat_map(sets, fn(set) { set.shortcuts })
    |> list.filter(fn(shortcut) { shortcut.shortcut_type == 4 })
    |> list.map(fn(shortcut) { shortcut.object_id })
  let innate = case
    list.any(frames, fn(frame) {
      frame.message_id == innate_index_set.message_id
    })
  {
    True ->
      list.find(in_the_bag, fn(held) { !list.contains(on_a_bar, held.1) })
      |> option.from_result
    False -> None
  }
  let abilities = list.filter(in_the_bag, fn(held) { Some(held) != innate })
  let held_with_tier =
    decoded_in(
      frames:,
      message_id: ability_tiers.message_id,
      decode: ability_tiers.decode,
      name: "0x01A0",
    )
    |> list.flat_map(fn(tiers) { tiers.tiers })
    |> list.filter(fn(tier) { tier.action_set_index == 0 })
    |> list.map(fn(tier) { tier.spell4_base_id })
  let bar =
    sets
    |> list.filter(fn(set) { set.action_set_index == 0 && set.result == 1 })
    |> list.flat_map(fn(set) { set.shortcuts })
    |> list.filter(fn(shortcut) {
      shortcut.shortcut_type == 4
      && list.any(abilities, fn(ability) { ability.1 == shortcut.object_id })
      && list.contains(held_with_tier, shortcut.object_id)
    })
    |> list.map(fn(shortcut) { #(shortcut.bag_index, shortcut.object_id) })
  Loadout(weapon:, armor:, abilities:, innate:, bar:)
}

/// The bag index a press of the ability names (opcode.0x9a): the slot of its Spell4Base id among
/// the abilities and the innate the frames' 0x0111 messages hold, or nothing when the bag has none.
pub fn bag_index_of_ability(
  frames frames: List(Frame),
  spell4_base_id spell4_base_id: Int,
) -> Result(Int, Nil) {
  let held = loadout_in(frames:)
  let innate = case held.innate {
    Some(slot) -> [slot]
    None -> []
  }
  list.find(list.append(held.abilities, innate), fn(slot) {
    slot.1 == spell4_base_id
  })
  |> result.map(fn(slot) { slot.0 })
}

/// The figures the character sheet shows (lua.Character.UpdateAttributes), whole
/// numbers.
pub type Sheet {
  Sheet(
    assault_power: Int,
    support_power: Int,
    max_health: Int,
    max_shield: Int,
  )
}

/// The GameFormula row that holds the factors from a rating to a power: its
/// first value for Assault Power (0x14064c960) and its second for Support Power
/// (0x14064ca50).
const power_formula = 1266

/// The factor Assault Power uses when the table has no GameFormula row 1266:
/// the client's own 0.25 (0x14064c960). Support Power has no read fallback, so a
/// table without the row stops the bot.
const assault_power_without_the_row = 0.25

/// The sheet's figures for the player a 0x262 creates, with the client's
/// tables: Assault Power is property 35 times GameFormula 1266's first value
/// (0x14064c960), Support Power is property 36 times its second value
/// (0x14064ca50), Max Health is property 7 cut to a whole number (0x14064a6d0)
/// and Max Shields is property 41 (0x14064faa0); a property the 0x262 does not
/// set is 0. Power and shields show rounded to the whole number.
pub fn sheet(
  unit unit: UnitCreatePlayer,
  tables tables: table_store.Tables,
) -> Sheet {
  let power = game_formula.get(tables:, id: GameFormulaId(power_formula))
  let assault_factor = case power {
    Ok(row) -> row.datafloat0
    Error(Nil) -> assault_power_without_the_row
  }
  let assert Ok(support_factor) = result.map(power, fn(row) { row.datafloat01 })
    as "the client's tables hold GameFormula row 1266, whose second value 0x14064ca50 reads"
  let property = fn(id) {
    result.unwrap(property_of(unit:, property_id: id), 0.0)
  }
  Sheet(
    assault_power: float.round(property(35) *. assault_factor),
    support_power: float.round(property(36) *. support_factor),
    max_health: float.truncate(property(7)),
    max_shield: float.round(property(41)),
  )
}

/// The value the property `property_id` holds in the 0x262 of a player, `Error(Nil)` when
/// the 0x262 does not set it.
pub fn property_of(
  unit unit: UnitCreatePlayer,
  property_id property_id: Int,
) -> Result(Float, Nil) {
  list.find(unit.tail.properties, fn(property) {
    property.property_id == property_id
  })
  |> result.map(property_value)
}

/// The float a property holds as its value.
fn property_value(property: unit_property.UnitProperty) -> Float {
  finite(property.value)
}

/// What a frame says of a fight, as the client reads it.
pub type FightEvent {
  /// 0x908: the unit targets another with this threat (opcode.0x908).
  Targeted(unit_id: Int, target_unit_id: Int, threat: Int)
  /// 0x90a: the unit holds this threat toward another, 0 erasing it (opcode.0x90a).
  Threatens(unit_id: Int, other_unit_id: Int, threat: Int)
  /// 0x89a: the unit is in a fight or out of one (opcode.0x89a).
  InCombat(unit_id: Int, in_combat: Bool)
  /// 0x938 of stat 10: the unit's level (opcode.0x938).
  LevelIs(unit_id: Int, level: Int)
  /// 0x938 of stat 20: the unit's shield (opcode.0x938).
  ShieldIs(unit_id: Int, shield: Int)
  /// 0x938 of stat 21: the unit's current Interrupt Armor (opcode.0x938.interrupt_armor).
  InterruptArmorIs(unit_id: Int, armor: Int)
  /// 0x938 of stat 22: the unit's absorption (opcode.0x938).
  AbsorptionIs(unit_id: Int, absorption: Int)
  /// 0x938 of stat 15: the unit's weapon is sheathed (non-zero) or drawn (0)
  /// (`unit.weapon_sheathed`).
  SheathedIs(unit_id: Int, sheathed: Int)
  /// 0x92f: the player's own health (opcode.0x92f).
  OwnHealthIs(unit_id: Int, health: Int)
  /// 0x638: the unit's command kinds in order, and the place the commands leave the
  /// unit at when they hold one: a kind 4 path's last point (movement_command.kind_4),
  /// or a kind 2 position with its blend bit clear, which places the unit at once
  /// (`0x140714120`); the bit the 0x638 keeps and the flags of each kind 24 command.
  Moves(
    unit_id: Int,
    kinds: List(Int),
    ends_at: Option(#(Float, Float, Float)),
    kept: Int,
    state_flags: List(Int),
  )
  /// 0x7f4: each target's unit with the damage of each of its effects
  /// (opcode.0x7f4).
  Went(cast_id: Int, targets: List(#(Int, List(Blow))))
  /// 0x7ff: a unit's cast starts (opcode.0x7ff), with the spell that started it (0 for none),
  /// its primary target and each initial position it carries as the unit, x, z and yaw.
  Started(
    cast_id: Int,
    caster_unit_id: Int,
    spell4_id: Int,
    parent_spell4_id: Int,
    target_unit_id: Int,
    places: List(#(Int, Float, Float, Float)),
  )
  /// 0x937: a unit's health (opcode.0x937).
  HealthIs(unit_id: Int, health: Int)
}

/// One damage effect of a 0x7f4 as its description gives it (opcode.0x7f4): the
/// Spell4Effects id, the damage before any critical hit, the part a glance took off,
/// the part mitigation and absorbs took, the part the shield took, and the health
/// damage with the overkill; `critical` is whether its combat result is a critical hit.
pub type Blow {
  Blow(
    effect_id: Int,
    critical: Bool,
    raw_damage: Int,
    glance: Int,
    absorbed: Int,
    shield_absorbed: Int,
    health_damage: Int,
  )
}

/// The levels the frames tell of these units (0x938 stat 10), in the order told.
pub fn levels_in(
  frames frames: List(Frame),
  units units: List(Int),
) -> List(Int) {
  list.filter_map(fight_in(frames:), fn(event) {
    case event {
      LevelIs(unit_id:, level:) ->
        case list.contains(units, unit_id) {
          True -> Ok(level)
          False -> Error(Nil)
        }
      _ -> Error(Nil)
    }
  })
}

/// The weapon state each 0x938 of stat 15 gives for a unit other than the bot's own, as the
/// unit and the stat's value (non-zero sheathed, 0 drawn), in order: the server tells the stat
/// to the other players only.
pub fn sheathed_in(
  frames frames: List(Frame),
  own_unit_id own_unit_id: Int,
) -> List(#(Int, Int)) {
  list.filter_map(fight_in(frames:), fn(event) {
    case event {
      SheathedIs(unit_id:, sheathed:) if unit_id != own_unit_id ->
        Ok(#(unit_id, sheathed))
      _ -> Error(Nil)
    }
  })
}

/// The fight's frames among the frames, in order.
pub fn fight_in(frames frames: List(Frame)) -> List(FightEvent) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id {
      0x0908 -> {
        let assert Ok(target) = unit_target.decode(frame.body)
          as "0x908 decodes"
        Ok(Targeted(
          unit_id: target.unit_id,
          target_unit_id: target.target_unit_id,
          threat: target.threat,
        ))
      }
      0x090A -> {
        let assert Ok(threat) = unit_threat.decode(frame.body)
          as "0x90a decodes"
        Ok(Threatens(
          unit_id: threat.unit_id,
          other_unit_id: threat.other_unit_id,
          threat: threat.threat,
        ))
      }
      0x089A -> {
        let assert Ok(state) = unit_combat_state.decode(frame.body)
          as "0x89a decodes"
        Ok(InCombat(unit_id: state.unit_id, in_combat: state.in_combat == 1))
      }
      0x0938 -> {
        let assert Ok(changed) = unit_stat_changed.decode(frame.body)
          as "0x938 decodes: the server sends it only for stats 10, 15, 20, 21 and 22"
        Ok(case changed.change {
          unit_stat_change.Level(UnitStatLevel(value:)) ->
            LevelIs(unit_id: changed.unit_id, level: value)
          unit_stat_change.Shield(UnitStatShield(value:)) ->
            ShieldIs(unit_id: changed.unit_id, shield: value)
          unit_stat_change.InterruptArmor(UnitStatInterruptArmor(value:)) ->
            InterruptArmorIs(unit_id: changed.unit_id, armor: value)
          unit_stat_change.Absorption(UnitStatAbsorption(value:)) ->
            AbsorptionIs(unit_id: changed.unit_id, absorption: value)
          unit_stat_change.Sheathed(UnitStatSheathed(value:)) ->
            SheathedIs(unit_id: changed.unit_id, sheathed: value)
        })
      }
      0x092F -> {
        let assert Ok(health) = player_health.decode(frame.body)
          as "0x92f decodes"
        Ok(OwnHealthIs(unit_id: health.unit_id, health: health.health))
      }
      0x0937 -> {
        let assert Ok(health) = unit_health.decode(frame.body)
          as "0x937 decodes"
        Ok(HealthIs(unit_id: health.unit_id, health: health.health))
      }
      0x0638 -> {
        let moved = movement_in(frame.body)
        let ends_at =
          list.find_map(moved.commands, ends_at_of) |> option.from_result
        Ok(Moves(
          unit_id: moved.unit_id,
          kinds: list.map(moved.commands, relayed_kind),
          ends_at:,
          kept: moved.kept,
          state_flags: list.filter_map(moved.commands, state_flags_of),
        ))
      }
      0x07F4 -> {
        let assert Ok(go) = spell_go.decode(frame.body) as "0x7f4 decodes"
        Ok(Went(
          cast_id: go.cast_id,
          targets: list.map(go.targets, fn(target) {
            #(target.unit_id, list.filter_map(target.effects, damage_of))
          }),
        ))
      }
      0x07FF -> {
        let assert Ok(start) = spell_started.decode(frame.body)
          as "0x7ff decodes"
        Ok(Started(
          cast_id: start.cast_id,
          caster_unit_id: start.caster_unit_id,
          spell4_id: start.spell4_id,
          parent_spell4_id: start.parent_spell4_id,
          target_unit_id: start.primary_target_unit_id,
          places: list.map(start.initial_positions, fn(held) {
            #(
              held.unit_id,
              finite(held.position.x),
              finite(held.position.z),
              finite(held.yaw),
            )
          }),
        ))
      }
      _ -> Error(Nil)
    }
  })
}

/// The flags of a kind 24 command, or `Error(Nil)` for another command.
fn state_flags_of(
  command: relayed_movement.RelayedMovement,
) -> Result(Int, Nil) {
  case command {
    relayed_movement.StateFlags(MovementStateFlags(flags:)) -> Ok(flags)
    _ -> Error(Nil)
  }
}

/// The last point of a kind 4 path command, or the place of a kind 2 position
/// command with its blend bit clear, or `Error(Nil)` for another command.
fn ends_at_of(
  command: relayed_movement.RelayedMovement,
) -> Result(#(Float, Float, Float), Nil) {
  case command {
    relayed_movement.Path(path) -> {
      use point <- result.try(list.last(path.points))
      use x <- result.try(float32.bits(point.x) |> result.try(float32.value))
      use y <- result.try(float32.bits(point.y) |> result.try(float32.value))
      use z <- result.try(float32.bits(point.z) |> result.try(float32.value))
      Ok(#(x, y, z))
    }
    relayed_movement.Position(position) if position.blends == 0 ->
      Ok(standing(position))
    _ -> Error(Nil)
  }
}

/// An effect info's damage, or `Error(Nil)` for an effect that is not damage.
fn damage_of(effect: spell_effect_info.SpellEffectInfo) -> Result(Blow, Nil) {
  case effect.result {
    spell_effect_result.Damage(damage) ->
      Ok(Blow(
        effect_id: effect.spell4_effects_id,
        critical: damage.description.combat_result == combat_result.Critical,
        raw_damage: damage.description.raw_damage,
        glance: damage.description.glance,
        absorbed: damage.description.absorbed,
        shield_absorbed: damage.description.shield_absorbed,
        health_damage: damage.description.health_damage_with_overkill,
      ))
    _ -> Error(Nil)
  }
}

/// A relayed command's kind, its first 5 bits (opcode.0x638).
fn relayed_kind(command: relayed_movement.RelayedMovement) -> Int {
  case command {
    relayed_movement.Time(..) -> 0
    relayed_movement.Platform(..) -> 1
    relayed_movement.Position(..) -> 2
    relayed_movement.TimedPath(..) -> 3
    relayed_movement.Path(..) -> 4
    relayed_movement.SplineWalk(..) -> 5
    relayed_movement.Velocity(..) -> 8
    relayed_movement.VelocityDefault(..) -> 10
    relayed_movement.MoveAsked(..) -> 11
    relayed_movement.MoveDefault(..) -> 13
    relayed_movement.Rotation(..) -> 14
    relayed_movement.FaceUnit(..) -> 18
    relayed_movement.FacePoint(..) -> 19
    relayed_movement.Spin(..) -> 20
    relayed_movement.RotationDefault(..) -> 21
    relayed_movement.StateFlags(..) -> 24
    relayed_movement.StateDefault(..) -> 26
    relayed_movement.Mode(..) -> 27
  }
}

/// The health each 0x937 among the events gives `unit`, in order.
pub fn health_of(events events: List(FightEvent), unit unit: Int) -> List(Int) {
  list.filter_map(events, fn(event) {
    case event {
      HealthIs(unit_id:, health:) if unit_id == unit -> Ok(health)
      _ -> Error(Nil)
    }
  })
}

/// The shield each 0x938 of stat 20 among the events gives `unit`, in order.
pub fn shield_of(events events: List(FightEvent), unit unit: Int) -> List(Int) {
  list.filter_map(events, fn(event) {
    case event {
      ShieldIs(unit_id:, shield:) if unit_id == unit -> Ok(shield)
      _ -> Error(Nil)
    }
  })
}

/// The health each 0x92f among the events gives `unit`, in order.
pub fn own_health_of(
  events events: List(FightEvent),
  unit unit: Int,
) -> List(Int) {
  list.filter_map(events, fn(event) {
    case event {
      OwnHealthIs(unit_id:, health:) if unit_id == unit -> Ok(health)
      _ -> Error(Nil)
    }
  })
}

/// Each 0x638 of `unit` among the events: its command kinds and the place its
/// commands leave it at, when they hold one.
pub fn moves_of(
  events events: List(FightEvent),
  unit unit: Int,
) -> List(#(List(Int), Option(#(Float, Float, Float)))) {
  list.filter_map(events, fn(event) {
    case event {
      Moves(unit_id:, kinds:, ends_at:, ..) if unit_id == unit ->
        Ok(#(kinds, ends_at))
      _ -> Error(Nil)
    }
  })
}
