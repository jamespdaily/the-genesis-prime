//// The training hoverboard on a whole server: the tutorial's two projectors, the ride between
//// them and the two objectives. Expected values come from these places:
//// - Quest2 10527 `objectives`: 21321, 21322, 21324 (the use of the Hoverboard Projector,
////   73419), 21323 (the arrival at WorldLocation2 51734) and 21325 (the use of the Combat
////   Projector, 73735), so their indexes are 2, 3 and 4.
//// - The two projectors' places are the spawn fixture's (test/fixture/world_data_tutorial_path);
////   WorldLocation2 51734 is where the Combat Projector stands.
//// - `opcode.0x262.mount`, `opcode.0x636`, `opcode.0x635`, `opcode.0x1af`: the mount, its
////   control, the client's echo and its ask to get off. `opcode.0x7fc`: a refused press;
////   CastResult 67, the caster cannot be piloting (Spell4Conditions bit 0x20).

import bots/bot_frames
import bots/game_client
import genesis_prime/data/message/cast_activate.{CastActivate}
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/leave_ride_request
import genesis_prime/data/message/quest_objective_progress
import genesis_prime/data/message/spell_cast_refused
import genesis_prime/data/message/unit_create_mount
import genesis_prime/data/message/unit_movement
import genesis_prime/data/message/world_zone_changed.{WorldZoneChanged}
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list
import pog
import support/character_support
import support/character_tables
import support/driven_time
import support/game_wire_support
import support/login_support
import support/ride_support
import tools/owned_test

fn click(game: game_client.Game, number: Int, unit: Int) -> Nil {
  let assert Ok(body) =
    cast_activate.encode(CastActivate(
      client_cast_id: number,
      target_unit_id: unit,
    ))
    as "the press encodes"
  game_client.send_world(game:, message_id: cast_activate.message_id, body:)
}

fn progressed(frames: List(Frame)) -> List(Int) {
  bot_frames.decoded(
    frames,
    quest_objective_progress.message_id,
    quest_objective_progress.decode,
  )
  |> list.map(fn(progress) { progress.objective_index })
}

/// The frames of the casts that end once the clock has moved past a projector's cast.
fn after_the_cast(
  time: driven_time.Time,
  game: game_client.Game,
  have: BitArray,
) -> #(List(Frame), BitArray) {
  let #(started, have) = game_wire_support.read_settled(time:, game:, have:)
  driven_time.advance(time:, ms: 2000)
  let #(ended, have) = game_wire_support.read_settled(time:, game:, have:)
  #(list.append(started, ended), have)
}

/// The Exile's Combat Simulation (Quest2 10527) with the objectives before the hoverboard
/// done, which opens the Hoverboard Projector to the character.
fn given_the_simulation(pool: pog.Connection, character: Int) -> Nil {
  let assert Ok(_) =
    pog.query(
      "insert into character_quest (character_id, quest_id, state, placeholder_objective_id, tracked, done_mask, progress, quest_ms_left, objective_ms_left, kill_mask, used_objective, used_spawn) values ($1, 10527, 1, 0, true, 3, '{1,1,0,0,0}', 0, '{0,0,0,0,0}', '{0,0,0,0,0,0}', '{}', '{}')",
    )
    |> pog.parameter(pog.int(character))
    |> pog.execute(pool)
    as "the character holds the Combat Simulation with its first two objectives done"
  Nil
}

// Whole server: the board is a cast, a unit of its own and a quest: the press, the mount, the client's echo and move, the refusal while riding and the ask to get off need the connection, the unit, the map, the character and the store together under a listener
pub fn the_tutorial_board_reaches_the_finish_line_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    game_wire_support.world_on(
      folder: "test/fixture/world_data_tutorial_path",
      tables: character_tables.shared(),
      time:,
      tutorial: False,
    )
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Rida Vex",
      class_id: 4,
      level: 3,
    )
  character_support.exile_at(
    pool:,
    character_id: character,
    world_id: 3460,
    world_zone_id: 5967,
    position: #(58.4379, -848.928, -501.248),
  )
  given_the_simulation(pool, character)
  game_wire_support.send_play(game:, character_id: character)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
    })
  let #(settled, have) = game_wire_support.read_settled(time:, game:, have:)
  let shown = list.append(entry, settled)
  let board =
    game_wire_support.object_unit_of(
      frames: shown,
      creature_id: ride_support.projector,
    )

  click(game, 1, board)
  let #(boarding, have) = after_the_cast(time, game, have)
  let assert [mount] =
    bot_frames.decoded(
      boarding,
      unit_create_mount.message_id,
      unit_create_mount.decode,
    )
    as "the use of the projector creates the board"
  assert progressed(boarding) == [2] as "objective 21324, the use"
  let assert [#(controlled, value)] = ride_support.controls(frames: boarding)
    as "one 0x636"
  assert controlled == mount.unit_id
  game_client.echo_control(game:, echo_value: value)

  // The ride: the client's own move of the mount to the finish line.
  game_wire_support.send_move(
    game:,
    position: #(48.0406, -830.3301, 156.467),
    rotation: #(0.0, 0.0, 0.0),
  )
  let assert Ok(zone) =
    world_zone_changed.encode(WorldZoneChanged(
      old_world_zone_id: 5967,
      new_world_zone_id: 6010,
    ))
    as "0x63a encodes"
  game_client.send_world(
    game:,
    message_id: world_zone_changed.message_id,
    body: zone,
  )
  let #(ridden, have) = game_wire_support.read_settled(time:, game:, have:)
  assert progressed(ridden) == [3] as "objective 21323, the arrival"
  let combat =
    game_wire_support.object_unit_of(
      frames: list.flatten([shown, boarding, ridden]),
      creature_id: 73_735,
    )

  click(game, 2, combat)
  let #(refused, have) = after_the_cast(time, game, have)
  let assert [refusal] =
    bot_frames.decoded(
      refused,
      spell_cast_refused.message_id,
      spell_cast_refused.decode,
    )
    as "a press from the board is refused"
  assert refusal.result == cast_result.CasterCannotBePiloting
  assert progressed(refused) == []

  game_client.send_world(
    game:,
    message_id: leave_ride_request.message_id,
    body: <<>>,
  )
  let #(left, have) = game_wire_support.read_settled(time:, game:, have:)
  assert game_wire_support.destroyed_units(frames: left) == [mount.unit_id]
  let assert [#(rider, value)] = ride_support.controls(frames: left)
    as "one 0x636"
  assert rider != mount.unit_id
  game_client.echo_control(game:, echo_value: value)

  click(game, 3, combat)
  let #(used, _) = after_the_cast(time, game, have)
  assert progressed(used) == [4] as "objective 21325, the use"

  game_client.close(game:)
  login_support.stop(started)
}

/// The frames among `frames` that tell a viewer of the ride, by id: the mount's create, the
/// seat taken and left, and the removal of the unit `mount`.
fn ride_frames(frames: List(Frame), mount: Int) -> List(Int) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id, unit_create_mount.decode(frame.body) {
      0x0262, Ok(_) | 0x086F, _ | 0x08C7, _ -> Ok(frame.message_id)
      0x0355, _ ->
        case game_wire_support.destroyed_units(frames: [frame]) == [mount] {
          True -> Ok(frame.message_id)
          False -> Error(Nil)
        }
      _, _ -> Error(Nil)
    }
  })
}

/// The units of the mounts the 0x262s among the frames create; every other unit type is
/// refused by the mount's reader and left out.
fn mount_units(frames: List(Frame)) -> List(Int) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id, unit_create_mount.decode(frame.body) {
      0x0262, Ok(mount) -> Ok(mount.unit_id)
      _, _ -> Error(Nil)
    }
  })
}

fn moved_units(frames: List(Frame)) -> List(Int) {
  bot_frames.decoded(frames, unit_movement.message_id, unit_movement.decode)
  |> list.map(fn(movement) { movement.unit_id })
}

// Whole server: two players and a third that arrives: what the rider's unit tells each viewer's unit and what the map hands a new viewer need their connections, their units, the map and the store together under a listener
pub fn two_players_see_each_other_ride_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    game_wire_support.world_on(
      folder: "test/fixture/world_data_tutorial_path",
      tables: character_tables.shared(),
      time:,
      tutorial: False,
    )
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let beside_the_projector = fn(number, character_name) {
    let #(game, character) =
      game_wire_support.new_player_at_level(
        started:,
        number:,
        character_name:,
        class_id: 4,
        level: 3,
      )
    character_support.exile_at(
      pool:,
      character_id: character,
      world_id: 3460,
      world_zone_id: 5967,
      position: #(58.4379, -848.928, -501.248),
    )
    #(game, character)
  }
  let plays = fn(game: game_client.Game, character: Int) {
    game_wire_support.send_play(game:, character_id: character)
    let #(entry, have) =
      game_client.read_until(game:, have: <<>>, found: fn(frames) {
        game_client.entry_ended(frames)
      })
    let #(settled, have) = game_wire_support.read_settled(time:, game:, have:)
    #(list.append(entry, settled), have)
  }
  let #(rider, rider_character) = beside_the_projector(1, "Rida Vex")
  let #(watcher, watcher_character) = beside_the_projector(2, "Wata Vex")
  let #(late, late_character) = beside_the_projector(3, "Lata Vex")
  given_the_simulation(pool, rider_character)
  let #(shown, have) = plays(rider, rider_character)
  let #(_, watched) = plays(watcher, watcher_character)
  let board =
    game_wire_support.object_unit_of(
      frames: shown,
      creature_id: ride_support.projector,
    )

  click(rider, 1, board)
  let #(boarding, have) = after_the_cast(time, rider, have)
  let assert [mount] = mount_units(boarding) as "the rider has its board"
  let assert [#(_, value)] = ride_support.controls(frames: boarding)
  let #(seen, watched) =
    game_wire_support.read_settled(time:, game: watcher, have: watched)
  assert mount_units(seen) == [mount]
  assert ride_frames(seen, mount) == [0x0262, 0x086F]

  game_client.echo_control(game: rider, echo_value: value)
  game_wire_support.send_move(
    game: rider,
    position: #(55.0, -848.928, -501.248),
    rotation: #(0.0, 0.0, 0.0),
  )
  let #(_, have) = game_wire_support.read_settled(time:, game: rider, have:)
  let #(riding, watched) =
    game_wire_support.read_settled(time:, game: watcher, have: watched)
  assert list.contains(moved_units(riding), mount)

  let #(arrived, late_have) = plays(late, late_character)
  assert mount_units(arrived) == [mount]
  assert ride_frames(arrived, mount) == [0x0262, 0x086F]

  game_client.send_world(
    game: rider,
    message_id: leave_ride_request.message_id,
    body: <<>>,
  )
  let #(_, _) = game_wire_support.read_settled(time:, game: rider, have:)
  list.each([#(watcher, watched), #(late, late_have)], fn(viewer) {
    let #(game, have) = viewer
    let #(left, _) = game_wire_support.read_settled(time:, game:, have:)
    assert ride_frames(left, mount) == [0x08C7, 0x0355]
    assert game_wire_support.destroyed_units(frames: left) == [mount]
  })

  game_client.close(game: rider)
  game_client.close(game: watcher)
  game_client.close(game: late)
  login_support.stop(started)
}
