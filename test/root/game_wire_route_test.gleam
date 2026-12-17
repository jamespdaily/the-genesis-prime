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
//// - A player who walks up to a patroller is noticed where it has walked to: the Dagun (hostile to the tests' Dominion
////   characters, aggro range 10, reach 7, run speed 10, leash range 55; `spawn_support.dagun`) starts at its spawn point, the
////   far end of its route, and a player 9 units behind where it has walked to is struck at and chased from there.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/fight_bot
import bots/game_client.{type Game}
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/movement_kind_5.{type MovementKind5}
import genesis_prime/data/message/relayed_movement
import genesis_prime/data/message/terrain_loaded.{TerrainLoaded}
import genesis_prime/data/message/unit_combat_state
import genesis_prime/data/message/unit_movement
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/root/server
import genesis_prime/shared/creature/creature_spawn
import gleam/int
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

// Whole server: a creature that walks a route is seen by viewers of one clock, which needs the map, the creature and the connections together under a listener
pub fn a_routed_creature_is_seen_walks_is_struck_and_dies_through_the_whole_server_test() -> Nil {
  use <- owned_test.run(60_000)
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

/// One thing a creature's frames say, in the order they were written: a stop where it stands (reset 1, no walk), a run
/// along a path (reset 0), a walk of its route, a stand at a place (a kind 2 position with a stopped move), the
/// threat frames, and the combat state.
pub type Said {
  Stopped(at: #(Float, Float, Float))
  Ran
  Walked
  Stood(at: #(Float, Float, Float))
  Threat
  InCombat(Bool)
}

/// What the frames say of the creature `unit`, in order.
fn said_of(frames frames: List(Frame), unit unit: Int) -> List(Said) {
  list.flat_map(frames, fn(frame) {
    case frame.message_id {
      0x0638 -> {
        let assert Ok(moved) = unit_movement.decode(frame.body)
          as "a 0x638 the server wrote decodes"
        case moved.unit_id == unit {
          False -> []
          True -> said_of_movement(moved)
        }
      }
      0x0908 | 0x090A -> [Threat]
      0x089A -> {
        let assert Ok(state) = unit_combat_state.decode(frame.body)
          as "a 0x89a the server wrote decodes"
        case state.unit_id == unit {
          True -> [InCombat(state.in_combat == 1)]
          False -> []
        }
      }
      _ -> []
    }
  })
}

fn said_of_movement(moved: unit_movement.UnitMovement) -> List(Said) {
  let placed =
    list.find_map(moved.commands, fn(command) {
      case command {
        relayed_movement.Position(position) ->
          Ok(game_client.standing(position))
        _ -> Error(Nil)
      }
    })
  let ran =
    list.any(moved.commands, fn(command) {
      case command {
        relayed_movement.Path(_) -> True
        _ -> False
      }
    })
  let stopped_move =
    list.any(moved.commands, fn(command) {
      case command {
        relayed_movement.MoveAsked(_) -> True
        _ -> False
      }
    })
  case walks_in(moved), placed, ran {
    [_, ..], _, _ -> [Walked]
    [], Ok(at), _ if moved.reset_movement == 1 -> [Stopped(at:)]
    [], Ok(at), _ if stopped_move -> [Stood(at:)]
    [], _, True -> [Ran]
    [], _, _ -> []
  }
}

/// How far along its leg of 100 a creature of a back-and-forth route at 0.5 units a second is at this time of the
/// route's clock: it goes out for 200 s and comes back for 200 s.
fn along_the_route(offset_ms offset_ms: Int) -> Float {
  let in_cycle = offset_ms % 400_000
  let out = case in_cycle <= 200_000 {
    True -> in_cycle
    False -> 400_000 - in_cycle
  }
  0.5 *. int.to_float(out) /. 1000.0
}

// Whole server: a player who walks up to a patroller: the map's gate, the creature's distance rule and the connection's frames in a new order need all three under a listener
pub fn a_player_walks_up_to_a_patroller_and_is_noticed_where_it_walked_to_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- fixture_tables.changes(edits: [
    without_paralytic_surges_recharge,
  ])
  // The route runs along x from 100 behind the spawn point to the spawn point (the far end), 100 units from the
  // player's start, at 0.5 units a second.
  let base = #(-48.5, 2.5, -96.5)
  let spawn_point_x = 51.5
  let spawn_point = beast_place(x: spawn_point_x, z: -96.5)
  let book =
    route_support.book_of([
      route_support.Planted(
        ..route_support.plain(spawn: 1, mode: 1, speed: 0.5),
        world: 1387,
        base:,
        length: 100.0,
        stands: 100.0,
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
            spawns: [
              creature_spawn.Spawn(
                ..spawn_support.dagun(number: 1, x: 0.0),
                place: spawn_point,
              ),
            ],
            book:,
            respawn_ms: 1000,
          ),
        ),
      )
    })
  let #(player, character) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 1,
    )
  send_play(game: player, character_id: character)
  let #(_, have) = game_client.read_entry_kept(game: player, have: <<>>)
  let #(_, have, unit, first_walk) = sees_it_walk(time:, game: player, have:)
  // The player's client has loaded the terrain, so the map counts it ready: its rings hold it.
  let assert Ok(loaded) =
    terrain_loaded.encode(TerrainLoaded(world_zone_id: 1100))
  game_client.send_world(
    game: player,
    message_id: terrain_loaded.message_id,
    body: loaded,
  )
  // The stay's first 0xF2 writes the creature's walk again from where its route holds it now. The driven clock has not
  // moved since the first walk, so it is the same walk.
  let #(again, have) =
    await_settled(
      time:,
      game: player,
      have:,
      what: "the creature's walk again at the first 0xF2",
      found: fn(frames) { walks_of(frames:, unit:) != [] },
    )
  assert walks_of(frames: again, unit:) == [first_walk]
    as "the first 0xF2 writes the walk of the route once, from the route's time now"
  // The creature starts at its spawn point and walks back along its route: 60 s on it has walked 30 units.
  driven_time.advance(time:, ms: 60_000)
  let walked_x =
    base.0 +. along_the_route(offset_ms: first_walk.time_offset + 60_000)
  let at_walked = #(walked_x, 2.5, base.2)
  // The player steps up to 9 units behind it: inside the aggro range 10, beyond the Dagun's reach 7.
  let player_x = walked_x -. 9.0
  assert spawn_point_x -. player_x >. 10.0
    as "the player stands more than 10 from the spawn point, so a ring at the spawn point would not notice it"
  game_client.move_to(game: player, clock: 100, x: player_x, y: 2.5, z: base.2)
  let #(noticed, have) = read_settled(time:, game: player, have:)
  assert said_of(frames: noticed, unit:)
    == [Stopped(at: at_walked), Threat, InCombat(True), Ran]
    as "the creature stops where it has walked to (0x638 reset 1 at that place, no walk), holds the player in its threat and in combat, and runs at it with the 0x638 of reset 0"
  // The player runs on, 100 units further from the creature: the chase goes to the leash circle, 55 from where
  // the creature was first hit and not from its spawn point, which is 30 from there; it leashes, runs back to the
  // place its route has reached (the route's walker goes 0.5 a second, so the runner at 10 catches it in seconds) and
  // walks its route on from there: the route command of the arrival, no stop at the spawn point.
  game_client.move_to(
    game: player,
    clock: 200,
    x: player_x -. 100.0,
    y: 2.5,
    z: base.2,
  )
  let #(fled, have) = read_settled(time:, game: player, have:)
  driven_time.advance(time:, ms: 40_000)
  let #(later, _have) = read_settled(time:, game: player, have:)
  let said =
    list.append(said_of(frames: fled, unit:), said_of(frames: later, unit:))
  assert list.filter(said, fn(one) { one != Ran })
    == [
      Stood(at: #(walked_x -. 55.0, 2.5, base.2)),
      Threat,
      InCombat(False),
      Walked,
    ]
    as "it chases to the circle's edge and stands there, then the threat is erased and the combat ends, and it walks its route again"
  assert list.drop_while(said, fn(one) { one != InCombat(False) })
    == [InCombat(False), Ran, Walked]
    as "after the leash it runs back to its route, once, and walks the route on from there: no stand at the spawn point"
  game_client.close(game: player)
  login_support.stop(started)
}
