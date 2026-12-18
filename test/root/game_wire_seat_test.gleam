//// A player sits in a chair and stands up on the whole server: a level 10 player beside a chair
//// sends the client's 0x014E for the chair's unit, is answered with a 0x08CF {player, chair, 0},
//// then sends the client's end-of-emote 0x037E with every field 0 and is answered with a
//// 0x08CF {player, 0}, over real sockets, a real database and the content load's spawn. The
//// chair is Creature2 57200 (activationFlags 2100224, faction 219), the world database's spawn
//// 17423 in World 51, area 1001 (`test/fixture/world_data_chair`). Expected values come from
//// these places.
//// - `opcode.0x14e`: the client sends the chair's unit id and a flag bit of 0 for a chair in
////   its click's range; `opcode.0x8cf` (reader 0x14007ea30): the answer holds the player's unit,
////   the chair's unit and a wait bit of 0 for a unit the client knows.
//// - `0x1403a2550`: the client's end of an emote is a 0x037E with every field 0, to which the
////   server answers the stand-up, a 0x08CF whose chair is 0.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/game_client
import genesis_prime/data/message/chair_sit_request.{ChairSitRequest}
import genesis_prime/data/message/emote_request.{EmoteRequest}
import genesis_prime/data/message/unit_seat_set.{UnitSeatSet}
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list
import pog
import support/character_support
import support/character_tables
import support/driven_time
import support/game_wire_support.{await_settled, read_settled, send_play}
import support/login_support
import tools/owned_test
import unit/cast/cast_support

const folder = "test/fixture/world_data_chair"

/// The chair's place, the world database's spawn 17423: World 51, area 1001.
const chair_place = #(4740.529, -856.678, -2312.313)

fn ids(frames frames: List(Frame)) -> List(Int) {
  cast_support.ids(frames:)
}

/// The unit id of the player the entry creates for the client itself, the one 0x262 of a player.
fn own_unit(frames frames: List(Frame)) -> Int {
  let assert [unit_id] =
    list.filter_map(frames, fn(frame) {
      case frame.message_id == 0x0262 {
        False -> Error(Nil)
        True ->
          case game_client.created_unit(body: frame.body) {
            Ok(game_client.PlayerCreated(unit:)) -> Ok(unit.unit_id)
            _ -> Error(Nil)
          }
      }
    })
    as "opcode.0x262: the entry creates the player's own unit once"
  unit_id
}

/// The unit id of the static object the entry's 0x262 create: the one chair of the spawn.
fn chair_unit(frames frames: List(Frame)) -> Int {
  let assert [unit_id] =
    list.filter_map(frames, fn(frame) {
      case frame.message_id == 0x0262 {
        False -> Error(Nil)
        True ->
          case game_client.created_unit(body: frame.body) {
            Ok(game_client.ObjectCreated(unit_id:, ..)) -> Ok(unit_id)
            _ -> Error(Nil)
          }
      }
    })
    as "opcode.0x262: the entry creates the one chair unit for the player beside it"
  unit_id
}

// Whole server: a 0x014E for a chair and a 0x037E of every field 0 are answered with a 0x08CF each, the chair's and then chair 0, over one real connection, which no layer below holds
pub fn seat_whole_server_sit_and_stand_test() -> Nil {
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
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 10,
    )
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: 51,
    world_zone_id: 1001,
    position: #(chair_place.0 +. 1.0, chair_place.1, chair_place.2),
  )
  send_play(game:, character_id: character)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
    })
  let #(settled, have) = read_settled(time:, game:, have:)
  let seen = list.append(entry, settled)
  let player = own_unit(frames: seen)
  let chair = chair_unit(frames: seen)
  let assert Ok(sit) =
    chair_sit_request.encode(ChairSitRequest(
      chair_unit_id: chair,
      always_zero: 0,
    ))
    as "the 0x014E encodes"
  game_client.send_world(
    game:,
    message_id: chair_sit_request.message_id,
    body: sit,
  )
  let #(sat, have) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the sit's 0x08CF",
      found: fn(frames) { list.contains(ids(frames:), 0x08CF) },
    )
  let assert [seated] = bot_frames.decoded(sat, 0x08CF, unit_seat_set.decode)
    as "opcode.0x14e: one 0x08CF answers the sit"
  assert seated
    == UnitSeatSet(unit_id: player, chair_unit_id: chair, wait_for_unit: 0)
    as "it seats the player's own unit in the chair, and the client knows the unit"
  let assert Ok(stand) =
    emote_request.encode(EmoteRequest(
      emote_id: 0,
      seed: 0,
      target_unit_id: 0,
      has_target: 0,
      silent: 0,
    ))
    as "the 0x037E encodes"
  game_client.send_world(
    game:,
    message_id: emote_request.message_id,
    body: stand,
  )
  let #(stood, _) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the stand-up's 0x08CF",
      found: fn(frames) { list.contains(ids(frames:), 0x08CF) },
    )
  let assert [up] = bot_frames.decoded(stood, 0x08CF, unit_seat_set.decode)
    as "opcode.0x37e: one 0x08CF answers the end of the emote"
  assert up == UnitSeatSet(unit_id: player, chair_unit_id: 0, wait_for_unit: 0)
    as "it stands the player's own unit up: chair 0"
  game_client.close(game:)
  login_support.stop(started)
}
