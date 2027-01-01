//// The teleporter of Exo-Lab A37 on the whole server: the move onto the pad, the placement the
//// client takes and its zone report, over real sockets, a real database and the content load.
//// Expected values come from these places.
//// - `opcode.0x636` and `opcode.0x635`: the placement and the client's echo of it.
//// - `opcode.0x63a`: the client's report that it entered another zone; `WorldLocation2` 24937,
////   the pad, lies in WorldZone 1770, and 24938, its landing, in 1353.
//// - `QuestObjective` 9088, quest 5992's first goal, has no marker, and migration 0199 stores
////   24938 for it. `opcode.0x361` tells its progress.

import bots/game_client
import genesis_prime/data/message/client_control_granted
import genesis_prime/data/message/quest_objective_progress
import genesis_prime/data/message/terrain_loaded.{TerrainLoaded}
import genesis_prime/data/message/world_zone_changed.{WorldZoneChanged}
import genesis_prime/data/world/start_place
import gleam/list
import pog
import support/character_support
import support/content_support
import support/driven_time
import support/game_wire_support.{read_settled, send_play}
import support/quest_plan_support
import tools/owned_test

// Whole server: the step, the echo and the zone report cross the connection, unit and character
pub fn the_pad_of_exo_lab_a37_counts_its_goal_at_the_clients_zone_report_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    game_wire_support.start_with_world_data_on(
      folder: content_support.fixture_folder,
      time:,
      adjusted: game_wire_support.with_script_rows,
    )
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Lab Walker",
      class_id: 4,
      level: 14,
    )
  let assert Ok(_) =
    pog.query(
      "insert into character_quest (character_id, quest_id, state, placeholder_objective_id, tracked, done_mask, progress, quest_ms_left, objective_ms_left, kill_mask, used_objective, used_spawn) values ($1, 5992, 1, 0, true, 0, '{0,0,0}', 0, '{0,0,0}', '{0,0,0,0,0,0}', '{}', '{}')",
    )
    |> pog.parameter(pog.int(character))
    |> pog.execute(pool)
    as "the character holds quest 5992 with nothing done"
  let pad = quest_plan_support.place_of(24_937)
  let on_pad = #(start_place.x(pad), start_place.y(pad), start_place.z(pad))
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: 22,
    world_zone_id: 1770,
    position: #(on_pad.0 +. 6.0, on_pad.1, on_pad.2),
  )
  send_play(game:, character_id: character)
  let #(_, have) =
    game_client.read_until(game:, have: <<>>, found: game_client.entry_ended)
  let #(_, have) = read_settled(time:, game:, have:)
  let assert Ok(loaded) = terrain_loaded.encode(TerrainLoaded(1770))
  game_client.send_world(
    game:,
    message_id: terrain_loaded.message_id,
    body: loaded,
  )
  let #(_, have) = read_settled(time:, game:, have:)

  game_client.move_to(game:, clock: 2000, x: on_pad.0, y: on_pad.1, z: on_pad.2)
  let #(placed, have) = read_settled(time:, game:, have:)
  let assert [granted] =
    game_wire_support.of_id(placed, client_control_granted.message_id)
    as "opcode.0x636: one placement for the step"
  let assert Ok(granted) = client_control_granted.decode(granted.body)
  game_client.echo_control(game:, echo_value: granted.echo_value)
  let #(echoed, have) = read_settled(time:, game:, have:)
  assert game_wire_support.of_id(
      list.append(placed, echoed),
      quest_objective_progress.message_id,
    )
    == []
    as "the placement and its echo settle nothing"

  let assert Ok(body) =
    world_zone_changed.encode(WorldZoneChanged(
      old_world_zone_id: 1770,
      new_world_zone_id: 1353,
    ))
  game_client.send_world(
    game:,
    message_id: world_zone_changed.message_id,
    body:,
  )
  let #(reported, _) = read_settled(time:, game:, have:)
  let assert [progress] =
    game_wire_support.of_id(reported, quest_objective_progress.message_id)
    as "opcode.0x361: the goal counts at the zone report"
  assert quest_objective_progress.decode(progress.body)
    == Ok(quest_objective_progress.QuestObjectiveProgress(
      quest_id: 5992,
      objective_index: 0,
      progress: 1,
    ))
}
