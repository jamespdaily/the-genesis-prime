//// The entries and environments the tutorial bot's tests play over: the frames an entry of the
//// Exile's first quest holds for a given bag, the bot's environment on the committed fixture's
//// rows, and a peer the test writes to and reads what the client sent from. The player's vector
//// is the client's (`vector.opcode.0x262.roxo_alive`).

import bots/bot_frames
import bots/fight_plan
import bots/game_client.{type Game}
import bots/login_client
import bots/quest_plan
import bots/route_bot/bot_state
import bots/row_data
import bots/silence
import bots/socket_read
import genesis_prime/character/chat/chat
import genesis_prime/data/message/cast_ability
import genesis_prime/data/message/cast_objective_ability
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/client_control_granted.{ClientControlGranted}
import genesis_prime/data/message/crowd_control_state.{type CrowdControlState}
import genesis_prime/data/message/float32
import genesis_prime/data/message/half_float
import genesis_prime/data/message/interaction_request
import genesis_prime/data/message/movement_command
import genesis_prime/data/message/movement_float_vector.{MovementFloatVector}
import genesis_prime/data/message/movement_path.{MovementPath}
import genesis_prime/data/message/movement_time.{MovementTime}
import genesis_prime/data/message/player_health.{PlayerHealth}
import genesis_prime/data/message/player_movement
import genesis_prime/data/message/relayed_movement
import genesis_prime/data/message/spell_cast_refused.{SpellCastRefused}
import genesis_prime/data/message/spell_position.{SpellPosition}
import genesis_prime/data/message/spell_started.{type SpellStarted, SpellStarted}
import genesis_prime/data/message/static_unit_type
import genesis_prime/data/message/unit_cc_state_applied.{UnitCcStateApplied}
import genesis_prime/data/message/unit_cc_state_ended.{UnitCcStateEnded}
import genesis_prime/data/message/unit_create_creature.{
  type UnitCreateCreature, UnitCreateCreature,
}
import genesis_prime/data/message/unit_create_pinata.{UnitCreatePinata}
import genesis_prime/data/message/unit_create_static.{UnitCreateStatic}
import genesis_prime/data/message/unit_create_tail.{UnitCreateTail}
import genesis_prime/data/message/unit_death_state.{UnitDeathState}
import genesis_prime/data/message/unit_destroyed.{UnitDestroyed}
import genesis_prime/data/message/unit_health.{UnitHealth}
import genesis_prime/data/message/unit_movement.{UnitMovement}
import genesis_prime/data/message/unit_position_command.{UnitPositionCommand}
import genesis_prime/data/message/unit_properties_changed.{UnitPropertiesChanged}
import genesis_prime/data/message/unit_property.{UnitProperty}
import genesis_prime/data/message/world_message
import genesis_prime/platform/socket/cipher.{type Cipher}
import genesis_prime/platform/socket/encrypted_frame
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/shared/chat/chat_channel
import genesis_prime/shared/creature/creature_unit
import genesis_prime/shared/unit/unit_fields
import genesis_prime/unit/cast/frame as cast_frame
import gleam/dict
import gleam/erlang/process.{type Subject}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}
import gleam/string
import mug
import shared/creature/spawn_support
import support/already_there
import support/fixture_tables
import support/frame_peer
import support/loadout_support
import support/message_support
import support/planted_table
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
    ],
    list.map(chat_channel.joined(), chat.joined_frame),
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
pub fn env(spawns spawns: Option(Set(Int))) -> bot_state.Env {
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
) -> bot_state.Env {
  bot_state.Env(
    advance:,
    now: fn() { 0 },
    rows: fight_rows(),
    settled: fn(_) { Nil },
    reading:,
    spawns:,
    places: dict.new(),
    sources:,
    silence: silence.Final,
    heard: fn(_, _) { Nil },
    respawn_waited: fn(_, _) { Nil },
    told: fn(_) { Nil },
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
      group_id: 0,
    )
  })
}

/// The 0x262 that creates a unit of the creature as `created_creature` does, made at the map's
/// time `map_time`, as the server stamps a creature's.
pub fn created_creature_at_time(
  unit_id unit_id: Int,
  creature_id creature_id: Int,
  map_time map_time: Int,
) -> Frame {
  created_changing(fn(beast) {
    UnitCreateCreature(
      ..beast,
      unit_id:,
      creature_id:,
      tail: UnitCreateTail(..beast.tail, server_time_estimate_start: map_time),
    )
  })
}

/// The 0x262 that creates a unit of the creature as `created_creature` does, but lying dead:
/// health 0, as the server creates a corpse for a viewer that comes after the death.
pub fn created_corpse(
  unit_id unit_id: Int,
  creature_id creature_id: Int,
) -> Frame {
  created_changing(fn(beast) {
    UnitCreateCreature(
      ..beast,
      unit_id:,
      creature_id:,
      tail: unit_fields.with_stat(
        tail: beast.tail,
        stat: unit_fields.integer_stat(
          stat_id: unit_fields.health_stat,
          value: 0,
        ),
      ),
    )
  })
}

/// The 0x262 of a creature at the health `health` of the Base Health (property 7)
/// `base_health`, at the beast's place.
pub fn created_with_health(
  unit_id unit_id: Int,
  creature_id creature_id: Int,
  health health: Int,
  base_health base_health: Float,
) -> Frame {
  created_changing(fn(beast) {
    at_health(
      UnitCreateCreature(..beast, unit_id:, creature_id:),
      health:,
      base_health:,
    )
  })
}

/// The unit's creation with this health of that Base Health.
fn at_health(
  unit: UnitCreateCreature,
  health health: Int,
  base_health base_health: Float,
) -> UnitCreateCreature {
  let bits = float32.to_bits(base_health)
  let tail =
    unit_fields.with_stat(
      tail: unit.tail,
      stat: unit_fields.integer_stat(
        stat_id: unit_fields.health_stat,
        value: health,
      ),
    )
  UnitCreateCreature(
    ..unit,
    tail: UnitCreateTail(..tail, properties: [
      UnitProperty(property_id: 7, base: bits, value: bits),
    ]),
  )
}

/// The 0x93a that gives the player this much health at most.
pub fn max_health_told(health health: Int) -> Frame {
  let bits = float32.to_bits(int.to_float(health))
  message_support.encoded_frame(
    unit_properties_changed.message_id,
    unit_properties_changed.encode(
      UnitPropertiesChanged(unit_id: player, properties: [
        UnitProperty(property_id: 7, base: bits, value: bits),
      ]),
    ),
  )
}

/// A unit of the creature and faction standing at (`x`, `z`) on the height of the player's
/// vector, at full health `health`: its creation and its place.
pub fn standing_of(
  unit_id unit_id: Int,
  creature_id creature_id: Int,
  faction_id faction_id: Int,
  health health: Int,
  x x: Float,
  z z: Float,
) -> List(Frame) {
  [
    created_changing(fn(beast) {
      let made =
        at_health(
          UnitCreateCreature(..beast, unit_id:, creature_id:),
          health:,
          base_health: int.to_float(health),
        )
      UnitCreateCreature(..made, tail: UnitCreateTail(..made.tail, faction_id:))
    }),
    moving(unit_id:, commands: [
      relayed_movement.Position(UnitPositionCommand(
        x: float32.to_bits(x),
        y: float32.to_bits(line_y),
        z: float32.to_bits(z),
        blends: 0,
      )),
    ]),
  ]
}

/// The 0x262 that creates a static object of the type, at the beast's place, with the health.
pub fn created_object(
  unit_id unit_id: Int,
  unit_type unit_type: static_unit_type.StaticUnitType,
  creature_id creature_id: Int,
  health health: Int,
) -> Frame {
  let assert Ok(beast) =
    unit_create_creature.decode(message_support.hex(beast_vector))
    as "the vector is a creature's creation"
  let assert Ok(body) =
    unit_create_static.encode(UnitCreateStatic(
      unit_id:,
      unit_type:,
      creature_id:,
      checklist_index: beast.checklist_index,
      tail: unit_fields.with_stat(
        tail: beast.tail,
        stat: unit_fields.integer_stat(
          stat_id: unit_fields.health_stat,
          value: health,
        ),
      ),
    ))
    as "the creation encodes"
  Frame(message_id: 0x0262, body:)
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

/// The 0x0638 that gives the unit `unit_id` the commands.
pub fn moving(
  unit_id unit_id: Int,
  commands commands: List(relayed_movement.RelayedMovement),
) -> Frame {
  moving_at(unit_id:, server_time: 0, commands:)
}

/// The same 0x0638 sent at the map's time `server_time`.
pub fn moving_at(
  unit_id unit_id: Int,
  server_time server_time: Int,
  commands commands: List(relayed_movement.RelayedMovement),
) -> Frame {
  let assert Ok(body) =
    unit_movement.encode(UnitMovement(
      unit_id:,
      server_time:,
      reset_movement: 0,
      kept: 0,
      commands:,
    ))
    as "a 0x0638 encodes"
  Frame(message_id: 0x0638, body:)
}

/// The y and z of the line the player's vector stands on.
pub const line_y = -7.571

pub const line_z = 494.996

/// The 0x0638 that puts the unit `unit_id` at `x` on the line of the player's vector, which
/// puts it `4605.65 - x` metres from the player.
pub fn moved_to(unit_id unit_id: Int, x x: Float) -> Frame {
  moving(unit_id:, commands: [
    relayed_movement.Position(UnitPositionCommand(
      x: float32.to_bits(x),
      y: float32.to_bits(line_y),
      z: float32.to_bits(line_z),
      blends: 0,
    )),
  ])
}

/// The 0x0638 that runs the unit `unit_id` along that line from `from` to `to`, begun at the
/// map time `time`, at `speed` metres a second: a kind 0 and a kind 4, as the server sends a
/// creature's run.
pub fn ran(
  unit_id unit_id: Int,
  time time: Int,
  from from: Float,
  to to: Float,
  speed speed: Float,
) -> Frame {
  let assert Ok(speed) = half_float.to_bits(speed) as "the speed is a half"
  let point = fn(x) {
    MovementFloatVector(
      x: float32.to_bits(x),
      y: float32.to_bits(line_y),
      z: float32.to_bits(line_z),
    )
  }
  moving_at(unit_id:, server_time: time, commands: [
    relayed_movement.Time(MovementTime(time:)),
    relayed_movement.Path(MovementPath(
      points: [point(from), point(to)],
      speed:,
      path_type: 0,
      mode: 0,
    )),
  ])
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
/// the frames taken from the connection.
pub type Peer {
  Peer(
    game: Game,
    socket: mug.Socket,
    connection: frame_peer.Connection,
    sent: Subject(Frame),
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

/// The unit id of the player of `entry_with`.
pub const player = 0x1

/// The 0x88c that marks the unit dead (1) or alive (0).
pub fn death(unit_id unit_id: Int, dead dead: Int) -> Frame {
  let assert Ok(body) =
    unit_death_state.encode(UnitDeathState(
      unit_id:,
      dead:,
      unread_3: 0,
      health: 0,
    ))
    as "0x88c encodes"
  Frame(message_id: 0x088C, body:)
}

/// The start of a cast of the spell by the caster.
pub fn started(
  cast_id cast_id: Int,
  spell4_id spell4_id: Int,
  root root: Int,
  caster caster: Int,
) -> SpellStarted {
  SpellStarted(
    cast_id:,
    spell4_id:,
    root_spell4_id: root,
    parent_spell4_id: 0,
    caster_unit_id: caster,
    caster_item_level: 0,
    primary_target_unit_id: 0,
    position: SpellPosition(x: 0, y: 0, z: 0),
    yaw: 0,
    initial_positions: [],
    telegraph_positions: [],
    own_cast: 1,
    creature_activate: 0,
  )
}

/// The 0x7fc that refuses a press of the spell with this result.
pub fn refused_with(
  client_cast_id client_cast_id: Int,
  spell4_id spell4_id: Int,
  result result: Int,
) -> Frame {
  message_support.encoded_frame(
    0x07FC,
    spell_cast_refused.encode(SpellCastRefused(
      client_cast_id:,
      spell4_id:,
      result: cast_result.from_value(result),
    )),
  )
}

/// What the scripted peer has recorded in the subject, in order, in the run's process; the
/// record is kept for the next call.
pub fn recorded(in subject: process.Subject(a)) -> List(a) {
  let kept =
    already_there.drained(
      from: subject,
      because: "the peer recorded it itself, in this process",
    )
  list.each(kept, process.send(subject, _))
  kept
}

/// How many times the scripted peer has bumped the counter, in the run's process.
pub fn count(of counter: process.Subject(Nil)) -> Int {
  list.length(recorded(in: counter))
}

/// The tool presses (0x9d) among the messages.
pub fn tool_messages(
  sent sent: List(Frame),
) -> List(cast_objective_ability.CastObjectiveAbility) {
  bot_frames.decoded(
    sent,
    cast_objective_ability.message_id,
    cast_objective_ability.decode,
  )
}

/// The 0x7FD that confirms the press with this client cast id as the server's cast 70.
pub fn confirmed_press(
  client_cast_id client_cast_id: Int,
  spell4_id spell4_id: Int,
) -> Frame {
  cast_frame.confirmed_frame(
    client_cast_id:,
    start: started(cast_id: 70, spell4_id:, root: spell4_id, caster: 1),
  )
}

/// The 0x355 that removes a unit.
pub fn destroyed(unit_id unit_id: Int) -> Frame {
  message_support.encoded_frame(
    0x0355,
    unit_destroyed.encode(UnitDestroyed(unit_id:, chest_world_object_delay: 0)),
  )
}

/// The 0x87f that puts the state on the player's unit, which is unit 1 (`opcode.0x87f`).
pub fn put_on_the_player(
  state state: CrowdControlState,
  instance_id instance_id: Int,
) -> Frame {
  message_support.encoded_frame(
    unit_cc_state_applied.message_id,
    unit_cc_state_applied.encode(UnitCcStateApplied(
      unit_id: player,
      state:,
      instance_id:,
    )),
  )
}

/// The 0x880 that ends it (`opcode.0x880`).
pub fn ended_on_the_player(
  state state: CrowdControlState,
  instance_id instance_id: Int,
) -> Frame {
  message_support.encoded_frame(
    unit_cc_state_ended.message_id,
    unit_cc_state_ended.encode(UnitCcStateEnded(
      unit_id: player,
      state:,
      cast_id: 1,
      instance_id:,
      keeps_flag_4_entries: 0,
    )),
  )
}

/// The 0x92f that tells the player's health.
pub fn own_health(health health: Int) -> Frame {
  message_support.encoded_frame(
    0x092F,
    player_health.encode(PlayerHealth(unit_id: player, health:, reason_mask: 0)),
  )
}

/// The client cast ids of the presses of an ability (0x9a) among the messages.
pub fn killer_cast_ids(sent: List(Frame)) -> List(Int) {
  list.filter_map(sent, fn(frame) {
    case cast_ability.decode(frame.body) {
      Ok(press) if frame.message_id == 0x009A -> Ok(press.client_cast_id)
      _ -> Error(Nil)
    }
  })
}

/// The (x, z) of each position the message moves to.
pub fn moved_places(frame: Frame) -> List(#(Float, Float)) {
  case player_movement.decode(frame.body) {
    Ok(report) if frame.message_id == 0x0637 ->
      list.filter_map(report.commands, fn(command) {
        case command {
          movement_command.Position(UnitPositionCommand(x:, z:, ..)) -> {
            use x <- result.try(float32.bits(x) |> result.try(float32.value))
            use z <- result.map(float32.bits(z) |> result.try(float32.value))
            #(x, z)
          }
          _ -> Error(Nil)
        }
      })
    _ -> []
  }
}

/// A unit of Creature2 41884, the Defiled Protector of quest 8604, at this health of 1000,
/// standing at `x`.
pub fn protector(
  unit_id unit_id: Int,
  health health: Int,
  x x: Float,
) -> List(Frame) {
  [
    created_with_health(
      unit_id:,
      creature_id: 41_884,
      health:,
      base_health: 1000.0,
    ),
    moved_to(unit_id:, x:),
  ]
}

/// The 0x93d that tells a unit's health, and that it is dead at 0.
pub fn health_told(unit_id unit_id: Int, health health: Int) -> Frame {
  message_support.encoded_frame(
    unit_health.message_id,
    unit_health.encode(
      UnitHealth(unit_id:, health:, dead: case health {
        0 -> 1
        _ -> 0
      }),
    ),
  )
}

/// What the scripted server writes to a strike (0x9a) that leaves the unit at this health,
/// which kills it at 0.
pub fn strike_leaving(
  frame frame: Frame,
  unit_id unit_id: Int,
  health health: Int,
) -> List(Frame) {
  list.flat_map(killer_cast_ids([frame]), fn(client_cast_id) {
    list.append(
      [
        confirmed_press(client_cast_id:, spell4_id: 1),
        health_told(unit_id:, health:),
      ],
      case health {
        0 -> [death(unit_id:, dead: 1)]
        _ -> []
      },
    )
  })
}

/// The sources of the Exile in the Northern Wilds with a spawn of these creatures, on the
/// fixture's tables with `edits`; `name` stands for one list of edits
/// (`fixture_tables.stored_changes`). The call of quest 4526 (CommunicatorMessages 2082, which
/// rings anywhere in World 426) delivers nothing here: its giver is in no spawn of these runs,
/// so a route would take it by its call ahead of the quest each run is about.
pub fn wilds_sources(
  name name: String,
  edits edits: List(#(String, Int, List(#(String, planted_table.Cell)))),
  spawned spawned: List(Int),
) -> quest_plan.Sources {
  quest_plan_support.zone_sources_over(
    tables: fixture_tables.stored_changes(name:, edits: [
      #("CommunicatorMessages", 2082, [
        #("questIdDelivered", planted_table.Integer(0)),
      ]),
      ..edits
    ]),
    spawned: set.from_list(spawned),
  )
}

/// `wilds_sources` with no spawn and these creatures given one Creature2Difficulty row, 4,
/// so that a hunt of units of equal health takes the nearest.
pub fn one_weight(creatures: List(Int)) -> quest_plan.Sources {
  wilds_sources(
    name: "wilds_one_weight",
    edits: list.map(creatures, fn(creature_id) {
      #("Creature2", creature_id, [
        #("creature2DifficultyId", planted_table.Integer(4)),
      ])
    }),
    spawned: [],
  )
}

/// What the scripted server writes to a tool press that counts: the `progress`th of `of`.
pub fn counted_tool(
  client_cast_id client_cast_id: Int,
  progress progress: Int,
  of of: Int,
) -> List(Frame) {
  list.append(
    [
      confirmed_press(client_cast_id:, spell4_id: 43_164),
      quest_plan_support.credited(quest: 8604, slot: 0, progress:),
    ],
    case progress == of {
      True -> [quest_plan_support.told(quest: 8604, state: 3)]
      False -> []
    },
  )
}

/// The unit of `units` that stands nearest the last place the bot moved to.
pub fn beside(
  units units: List(#(Int, Float)),
  moves moves: List(Float),
) -> Int {
  let assert Ok(at) = list.last(moves)
    as "the bot moves beside a unit before it strikes"
  let assert [#(unit_id, _), ..] =
    list.sort(units, fn(left, right) {
      float.compare(
        float.absolute_value(left.1 -. at),
        float.absolute_value(right.1 -. at),
      )
    })
    as "a unit stands"
  unit_id
}

/// The units the client talked to (0x7EA), in order.
pub fn talked_units(sent sent: List(Frame)) -> List(Int) {
  bot_frames.decoded(
    sent,
    interaction_request.message_id,
    interaction_request.decode,
  )
  |> list.map(fn(talk) { talk.unit_id })
}
