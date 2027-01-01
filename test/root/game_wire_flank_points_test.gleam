//// The Flank Points of "Gates of Fire" (quest 7664) on the whole server, over real sockets, a
//// real database and the content load. Expected values come from these places.
//// - QuestObjective 14041 (use the tank), 14042 (3 Flank Points: type 10, count 3) and 14043
////   (the kill), flags 3, so each opens once the one before it is done. The saved done mask
////   holds one bit for each done goal, by its index. `opcode.0x361` tells the progress of
////   goal 14042, index 1, as a mask with the counted units' own bits.
//// - WorldLocation2 30706 (2856.445, -946.857, 171.062), 30707 (2726.162, -962.240, 194.386)
////   and 30708 (2698.025, -968.324, 29.691) in World 1061, zone 2119, with the radius 1.0,
////   16.37 and 1.0. `priv/places/grimvault.sql` stores a Flank Point (Creature2 38456,
////   display 24404) on each.
//// - Prerequisite 14858 shows a point only while goal 14042 is open (type 43), so all go
////   once it is done.
//// Every wait is for bytes the server writes.

import bots/bot_frames
import bots/game_client
import data/world/terrain_support
import genesis_prime
import genesis_prime/data/message/quest_objective_progress
import genesis_prime/data/message/unit_create_static
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/dynamic/decode
import gleam/erlang/process
import gleam/function
import gleam/list
import pog
import root/ask_support
import support/character_support
import support/character_tables
import support/content_support
import support/driven_time
import support/game_wire_support.{read_settled, send_play}
import support/login_support
import tools/owned_test
import unitest

const dominion = 166

const flank_point = 38_456

const points = [
  #(2856.445, -946.857, 171.062),
  #(2726.162, -962.24, 194.386),
  #(2698.025, -968.324, 29.691),
]

/// A connection in play, and the bytes read beyond what was decoded.
type Play {
  Play(
    time: driven_time.Time,
    game: game_client.Game,
    have: BitArray,
    clock: Int,
  )
}

// Whole server: the walk crosses the map, the player's unit and the character, and a move that carries no unit passes the tests of each of them alone
pub fn a_player_walks_to_three_flank_points_and_the_kill_goal_opens_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let time = driven_time.new()
  let recorded = genesis_prime.load_migrations()
  let started =
    login_support.start_holding(
      time:,
      recorded:,
      change: game_wire_support.with_database_filled(
        fill: fn(_db, database) { plant_points(database) },
        recorded:,
        content: character_tables.content_tables(),
        terrain: terrain_support.flat_reader(),
        adjusted: game_wire_support.game_adjusted(
          tables: character_tables.shared(),
          tutorial: True,
          numbers: function.identity,
          game: function.identity,
        ),
      ),
    )
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Flank Walker",
      class_id: 4,
      level: 46,
    )
  let assert Ok(_) =
    pog.query(
      "update character set faction_id = $2, race_id = 1 where character_id = $1",
    )
    |> pog.parameter(pog.int(character))
    |> pog.parameter(pog.int(dominion))
    |> pog.execute(pool)
    as "the character is Dominion"
  let assert Ok(_) =
    pog.query(
      "insert into character_quest (character_id, quest_id, state, placeholder_objective_id, tracked, done_mask, progress, quest_ms_left, objective_ms_left, kill_mask, used_objective, used_spawn) values ($1, 7664, 1, 0, true, 1, '{1,0,0}', 0, '{0,0,0}', '{0,0,0,0,0,0}', '{}', '{}')",
    )
    |> pog.parameter(pog.int(character))
    |> pog.execute(pool)
    as "the character holds quest 7664 with the tank used"
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: 1061,
    world_zone_id: 2119,
    position: #(2876.445, -946.857, 171.062),
  )
  send_play(game:, character_id: character)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: game_client.entry_ended)
  let #(settled, have) = read_settled(time:, game:, have:)

  // Each point is walked to: first 20 m short of it, outside every reach, then onto it.
  let #(_, walks) =
    list.map_fold(
      points,
      Play(time:, game:, have:, clock: 2000),
      fn(play, point) {
        let #(x, y, z) = point
        let #(play, short) = moved(play, #(x +. 20.0, y, z))
        assert told_progress(short) == [] as "20 m short counts nothing"
        let #(play, there) = moved(play, point)
        #(play, list.append(short, there))
      },
    )
  let assert [first, second, third] = list.map(walks, told_progress)
    as "one answer for each walk"
  let assert [one] = first as "the first point counts once"
  assert list.contains([0b001, 0b010, 0b100], one) as "one point's own bit"
  let assert [two] = second as "the second point counts once"
  assert list.contains([0b011, 0b101, 0b110], two) as "two bits"
  assert third == [0b111] as "the third point completes the mask"

  let seen = list.append(entry, list.append(settled, list.flatten(walks)))
  let point_units =
    game_wire_support.creates(frames: seen, decode: unit_create_static.decode)
    |> list.filter(fn(unit) { unit.creature_id == flank_point })
    |> list.map(fn(unit) { unit.unit_id })
  assert list.length(point_units) == 3 as "the setup: the three points showed"
  let gone = game_wire_support.destroyed_units(frames: list.flatten(walks))
  assert list.all(point_units, list.contains(gone, _))
    as "goal 14042 is no longer open: its points vanish"
  // The quest's row is written with the place: at the latest when the connection ends.
  let assert [connection] =
    ask_support.connections_of(started.settings.game.listener)
    as "the game listener holds the one connection"
  let ending = process.monitor(connection)
  game_client.close(game)
  let _reason =
    ask_support.ended(watched: ending, what: "the connection to end")
  let assert Ok(saved) =
    pog.query(
      "select done_mask from character_quest where character_id = $1 and quest_id = 7664",
    )
    |> pog.parameter(pog.int(character))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(pool)
    as "the quest's row is read"
  assert saved.rows == [0b011]
    as "the tank and the points are done, so the kill of the Monolith Mauler is open"
  login_support.stop(started)
}

/// A Flank Point standing on each of the three places, as the place file stores it.
fn plant_points(database: String) -> Nil {
  content_support.change(
    database:,
    sql: "insert into content.spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id, page_url, captured, facing_guess) values ('client', 10, 38456, 1061, 2119, 2856.445, -946.86, 171.062, 3.1416, 0, 0, 24404, 0, 219, 219, 0, 0, null, null, false), ('client', 10, 38456, 1061, 2119, 2726.162, -962.24, 194.386, 0.0, 0, 0, 24404, 0, 219, 219, 0, 0, null, null, false), ('client', 10, 38456, 1061, 2119, 2698.025, -968.32, 29.691, 3.1416, 0, 0, 24404, 0, 219, 219, 0, 0, null, null, false)",
  )
}

/// The client's move to the place, and what the server wrote for it.
fn moved(play: Play, to: #(Float, Float, Float)) -> #(Play, List(Frame)) {
  game_client.move_to(
    game: play.game,
    clock: play.clock,
    x: to.0,
    y: to.1,
    z: to.2,
  )
  let #(frames, have) =
    read_settled(time: play.time, game: play.game, have: play.have)
  #(Play(..play, have:, clock: play.clock + 1000), frames)
}

/// The masks the frames tell for goal 14042, in order.
fn told_progress(frames: List(Frame)) -> List(Int) {
  bot_frames.decoded(
    frames,
    quest_objective_progress.message_id,
    quest_objective_progress.decode,
  )
  |> list.filter(fn(told) { told.quest_id == 7664 && told.objective_index == 1 })
  |> list.map(fn(told) { told.progress })
}
