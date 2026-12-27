//// A vista claim on the whole server: a real connection and listener play an Explorer of faction
//// 166 (Dominion) who stands at the last place of a vista mission, claims it, and is given the
//// item of the path level the mission's experience reaches. Expected values come from these
//// places.
//// - `opcode.0xf3`: the claim names the PathMission id and the node's number in its area.
//// - `opcode.0x6bb` and `opcode.0x1aa`: the mission's new progress, then the path's new total.
//// - `GameFormula` 378 (`0x14067c010`): a completed mission gives 25 path experience.
//// - The rows: PathMission 2203 is a vista (type 3) of episode 283 (World 1061, WorldZone 2067)
////   and area 261, whose nodes are at WorldLocation2 32622, 42396 and 33870. PathLevel 98 is the
////   Explorer's level 3 at 120 experience, and PathReward row 122 gives it item 12889.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/game_client
import character/world_entry_support
import genesis_prime/data/message/path_experience.{PathExperience}
import genesis_prime/data/message/path_mission_progress.{PathMissionProgress}
import genesis_prime/data/message/path_mission_update.{PathMissionUpdate}
import genesis_prime/data/message/path_place_request.{PathPlaceRequest}
import genesis_prime/data/table/id.{WorldLocation2Id}
import genesis_prime/data/table/world_location2
import gleam/dynamic/decode
import gleam/list
import pog
import support/character_support
import support/connection_rule_support
import support/driven_time
import support/fixture_tables
import support/game_wire_support.{new_player_of_path, send_play}
import support/login_support
import tools/owned_test

const vista_mission = 2203

const level_item = 12_889

// Whole server: the claim passes the connection, the unit and the character, two stores' answers follow one another and write the frames, which no layer below holds together
pub fn a_player_claims_a_vista_and_gets_a_level_reward_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = login_support.start(time:)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    new_player_of_path(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      path: 3,
      level: 9,
      guid_of: connection_rule_support.guid_of,
    )
  // The first two nodes are claimed already, and 100 experience is level 2.
  let assert Ok(_) =
    pog.query(
      "insert into character_path_mission (character_id, path_mission_id, completed, objective_word, state_word) values ($1, $2, false, 3, 0)",
    )
    |> pog.parameter(pog.int(character))
    |> pog.parameter(pog.int(vista_mission))
    |> pog.execute(pool)
    as "the mission's progress is stored"
  let assert Ok(_) =
    pog.query(
      "update character set explorer_experience = 100 where character_id = $1",
    )
    |> pog.parameter(pog.int(character))
    |> pog.execute(pool)
    as "the experience is stored"
  let assert Ok(node) =
    world_location2.get(
      tables: fixture_tables.shared(),
      id: WorldLocation2Id(33_870),
    )
    as "the fixture holds the third node"
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: 1061,
    world_zone_id: 2067,
    position: #(node.position0, node.position1, node.position2),
  )
  send_play(game:, character_id: character)
  let #(_, have) = game_client.read_entry_kept(game:, have: <<>>)
  let assert Ok(body) =
    path_place_request.encode(PathPlaceRequest(
      path_mission_id: vista_mission,
      node: 2,
    ))
    as "the claim encodes"
  game_client.send_world(
    game:,
    message_id: path_place_request.message_id,
    body:,
  )
  let #(frames, _) =
    game_client.read_until(game:, have:, found: fn(frames) {
      list.any(game_client.items_in(frames:), fn(item) {
        item.item_id == level_item
      })
    })
  let assert Ok(update) =
    path_mission_update.decode(
      world_entry_support.only_frame(
        frames:,
        message_id: path_mission_update.message_id,
      ).body,
    )
    as "0x6BB decodes"
  assert update
    == PathMissionUpdate(mission: PathMissionProgress(
      path_mission_id: vista_mission,
      completed: 1,
      objective_word: 7,
      state_word: 0,
    ))
    as "the third node completes the vista"
  assert path_experience.decode(
      world_entry_support.only_frame(
        frames:,
        message_id: path_experience.message_id,
      ).body,
    )
    == Ok(PathExperience(total: 125))
    as "the Explorer's total gains GameFormula 378's 25"
  let assert Ok(paid) =
    pog.query(
      "select path_reward_id from character_path_reward where character_id = $1 and path_reward_id = 122",
    )
    |> pog.parameter(pog.int(character))
    |> pog.returning({
      use id <- decode.field(0, decode.int)
      decode.success(id)
    })
    |> pog.execute(pool)
    as "the ledger is read"
  assert paid.rows == [122] as "the level 3 row is stored as paid"
  game_client.close(game:)
  login_support.stop(started)
}
