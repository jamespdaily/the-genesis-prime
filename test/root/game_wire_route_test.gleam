//// A creature that walks a route, on the whole server: a player sees it walk, a second player 10 s later
//// sees it walk at its own place in the route, a strike stops it for both, and a player who comes after its death
//// is sent no walk. Expected values come from these places.
//// - The route: a back-and-forth walk (mode 1) of one leg of 100 along x from the spawn's own place, at
////   0.5 units a second, so the whole walk takes 200 s a pass and the creature stays within a player's reach for
////   the length of the test; a 0x638's kind 5 carries the data's spline, speed (a 32-bit float), mode and the
////   time offset of the route's own clock (`movement_command.kind_5.timing`).
//// - Two viewers' offsets: the route's clock is the map's, so a viewer that sees the creature 10 s later is sent
////   an offset 10,000 ms later (`creature_route_phase.time_offset`).
//// - A strike takes a patroller off its route where it stands: the viewers are sent a 0x638 that resets their
////   movement and carries no kind 5 (the Design, section 5).
//// - The fight and the kill are as in `game_wire_loot_test`.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/fight_bot
import bots/game_client.{type Game}
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/movement_kind_5.{type MovementKind5}
import genesis_prime/data/message/relayed_movement
import genesis_prime/data/message/unit_movement
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/root/server
import gleam/list
import shared/creature/spawn_support
import support/driven_time
import support/fixture_tables
import support/game_wire_support.{
  await_settled, beast_place, new_player_at_level, press_until_dead_reading,
  read_settled, send_play, without_paralytic_surges_recharge,
}
import support/login_support
import support/route_walk_support as route_support
import tools/owned_test

/// The speed of the data's route, as the 32-bit float the 0x638 carries: 0.5.
const speed_bits = 0x3F000000

/// The movements the frames carry for the unit, one for each 0x638 of it.
fn movements_of(
  frames frames: List(Frame),
  unit unit: Int,
) -> List(unit_movement.UnitMovement) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id == 0x0638 {
      False -> Error(Nil)
      True -> {
        let assert Ok(moved) = unit_movement.decode(frame.body)
          as "a 0x638 the server wrote decodes"
        case moved.unit_id == unit {
          True -> Ok(moved)
          False -> Error(Nil)
        }
      }
    }
  })
}

/// The walks of the unit that the frames carry, in order: the kind 5 of each 0x638 that holds one.
fn walks_of(frames frames: List(Frame), unit unit: Int) -> List(MovementKind5) {
  list.flat_map(movements_of(frames:, unit:), walks_in)
}

fn walks_in(moved: unit_movement.UnitMovement) -> List(MovementKind5) {
  list.filter_map(moved.commands, fn(command) {
    case command {
      relayed_movement.SplineWalk(walk) -> Ok(walk)
      _ -> Error(Nil)
    }
  })
}

/// How many 0x638 of the unit reset the client's movement of it and carry no walk.
fn stops_of(frames frames: List(Frame), unit unit: Int) -> Int {
  list.count(movements_of(frames:, unit:), fn(moved) {
    moved.reset_movement == 1 && walks_in(moved) == []
  })
}

/// Reads until the creature is created and walks, and gives the frames read, the bytes beyond, the creature's unit
/// and its first walk.
fn sees_it_walk(
  time time: driven_time.Time,
  game game: Game,
  have have: BitArray,
) -> #(List(Frame), BitArray, Int, MovementKind5) {
  let #(frames, have) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the creature's picture and its walk",
      found: fn(frames) {
        case game_client.creatures_created_in(frames:) {
          [beast, ..] -> walks_of(frames:, unit: beast.unit_id) != []
          [] -> False
        }
      },
    )
  let assert [beast, ..] = game_client.creatures_created_in(frames:)
    as "the creature is in sight"
  let assert [walk, ..] = walks_of(frames:, unit: beast.unit_id)
    as "its picture carries a walk"
  #(frames, have, beast.unit_id, walk)
}

pub fn a_routed_creature_is_seen_walks_is_struck_and_dies_through_the_whole_server_test() -> Nil {
  use <- owned_test.run(180_000)
  use tables <- fixture_tables.changes(edits: [
    without_paralytic_surges_recharge,
  ])
  let place = beast_place(x: 1.5, z: 0.5)
  let book =
    route_support.book_of([
      route_support.Planted(
        ..route_support.plain(spawn: 1, mode: 1, speed: 0.5),
        world: 1387,
        base: #(1.5, 2.5, 0.5),
        length: 100.0,
      ),
    ])
  let time = driven_time.new()
  let started =
    login_support.start_with(time:, change: fn(settings) {
      server.Settings(
        ..settings,
        game: server.Served(
          ..settings.game,
          settings: connection_state.Settings(..settings.game.settings, tables:),
        ),
        world: server.World(
          ..settings.world,
          spawns: spawn_support.key_in_routed(
            world_id: 1387,
            spawns: [spawn_support.beast_without_deflect_at(number: 1, place:)],
            book:,
            respawn_ms: 1000,
          ),
        ),
      )
    })
  let #(first, character) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 1,
    )
  send_play(game: first, character_id: character)
  let #(_, have_first) = game_client.read_entry_kept(game: first, have: <<>>)
  let #(first_frames, have_first, unit, first_walk) =
    sees_it_walk(time:, game: first, have: have_first)
  assert #(first_walk.spline_id, first_walk.speed, first_walk.mode)
    == #(1, speed_bits, 1)
    as "the walk is the data's spline at 0.5 units a second, back and forth"
  assert #(first_walk.offset_x, first_walk.offset_y, first_walk.offset_z)
    == #(0, 0, 0)
    as "the route has no offset"
  assert list.length(game_client.creatures_created_in(frames: first_frames))
    == 1
    as "the one creature of the world"
  // A second player, 10 s later, is sent the walk at the route's own clock: 10,000 ms on.
  driven_time.advance(time:, ms: 10_000)
  let #(second, second_character) =
    new_player_at_level(
      started:,
      number: 2,
      character_name: "Ann Qu",
      class_id: 4,
      level: 1,
    )
  send_play(game: second, character_id: second_character)
  let #(_, have_second) = game_client.read_entry_kept(game: second, have: <<>>)
  let #(_, have_second, second_unit, second_walk) =
    sees_it_walk(time:, game: second, have: have_second)
  assert second_unit == unit as "both see one unit"
  assert #(second_walk.spline_id, second_walk.speed, second_walk.mode)
    == #(1, speed_bits, 1)
    as "the same route for the second viewer"
  assert second_walk.time_offset - first_walk.time_offset == 10_000
    as "the second viewer is 10,000 ms along the route's clock from the first"
  // The first player strikes it dead: the creature stops where it stands, for both viewers.
  game_client.face(
    game: first,
    yaw: game_client.yaw_toward(from: #(1.5, 3.5), target: #(1.5, 0.5)),
    clock: 100,
  )
  let #(_have_first, _healths, fight) =
    press_until_dead_reading(
      time:,
      game: first,
      have: have_first,
      bag_index: 2,
      cast_ms: fight_bot.paralytic_surge_cast_ms,
      lingers_ms: fight_bot.paralytic_surge_lingers_ms,
      beast: unit,
      cast_id: 1,
    )
  assert walks_of(frames: fight, unit:) == []
    as "the strike's frames to the striker carry no walk: the creature does not return to its route"
  assert stops_of(frames: fight, unit:) >= 1
    as "the striker's client is sent a 0x638 that resets the unit's movement"
  let #(more, _) =
    await_settled(
      time:,
      game: second,
      have: have_second,
      what: "the stop of the walk",
      found: fn(frames) { stops_of(frames:, unit:) >= 1 },
    )
  assert walks_of(frames: more, unit:) == []
    && stops_of(frames: more, unit:) >= 1
    as "the second viewer is sent the same stop and no walk"
  // A player that comes after its death is sent no walk.
  let #(third, third_character) =
    new_player_at_level(
      started:,
      number: 3,
      character_name: "Cy Qu",
      class_id: 4,
      level: 1,
    )
  send_play(game: third, character_id: third_character)
  let #(_, have_third) = game_client.read_entry_kept(game: third, have: <<>>)
  let #(late, _) = read_settled(time:, game: third, have: have_third)
  assert list.map(game_client.creatures_created_in(frames: late), fn(created) {
      created.unit_id
    })
    == [unit]
    as "the late viewer is sent the creature, as a corpse"
  assert walks_of(frames: late, unit:) == []
    as "and no walk: the creature does not return to its route"
  game_client.close(game: first)
  game_client.close(game: second)
  game_client.close(game: third)
  login_support.stop(started)
}
