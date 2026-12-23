//// A path mission on the whole server: a real connection and listener play a Soldier of faction
//// 166 (Dominion) who kills the planted Beast its mission names, camps and plays again. Expected
//// values come from these places.
//// - `opcode.0x6bb` (handler `0x14056f150`): one mission's new progress; `opcode.0x1aa`
////   (handler `0x14056e610`): the new total of the current path.
//// - `GameFormula` 378 (`0x14067c010`): a completed mission gives 25 path experience.
//// - `opcode.0x6b5`: the episode's missions with their progress, at the next entry.
//// - The rows: PathMission 1790 is a Soldier's kill mission (type 4, PathSoldierAssassinate 68,
////   count 1). It is moved here from episode 253 to episode 226 (World 1387, WorldZone 1304,
////   path 0), and row 68 names the planted Beast (Creature2 73464) instead of creature 32807.
//// - The kill and its 0x1AC are as in `game_wire_item_test`.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/fight_bot
import bots/game_client
import character/world_entry_support
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/path_episode_progress
import genesis_prime/data/message/path_experience.{PathExperience}
import genesis_prime/data/message/path_mission_progress.{PathMissionProgress}
import genesis_prime/data/message/path_mission_update.{PathMissionUpdate}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{AccountId}
import genesis_prime/root/server
import gleam/list
import pog
import shared/creature/spawn_support
import support/character_support
import support/connection_rule_support
import support/driven_time
import support/fixture_tables
import support/game_wire_support.{
  beast_place, connected_as, press_until_dead_reading, send_play,
  without_paralytic_surges_recharge,
}
import support/login_support
import support/planted_table
import tools/owned_test

const beast_creature = 73_464

/// The frames with one of the two ids a completion writes.
fn completion_frames(frames frames: List(Frame)) -> List(Frame) {
  list.filter(frames, fn(frame) {
    frame.message_id == path_mission_update.message_id
    || frame.message_id == path_experience.message_id
  })
}

// Whole server: a kill reaches the character from the creature, the store's answer writes the frames and the next entry reads the rows back, which no layer below holds together
pub fn a_kill_moves_a_mission_and_the_next_login_keeps_it_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- fixture_tables.changes(edits: [
    without_paralytic_surges_recharge,
    #("PathMission", 1790, [#("pathEpisodeId", planted_table.Integer(226))]),
    #("PathSoldierAssassinate", 68, [
      #("creature2Id", planted_table.Integer(beast_creature)),
    ]),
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
          spawns: spawn_support.key_in(
            world_id: 1387,
            spawns: [
              spawn_support.beast_without_deflect_at(
                number: 1,
                place: beast_place(x: 1.5, z: 0.5),
              ),
            ],
            respawn_ms: 1000,
          ),
        ),
      )
    })
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let account = AccountId(login_support.insert_jim(started))
  let character =
    character_support.insert_at_level(
      pool:,
      account:,
      name: "Zed Qu",
      class_id: 4,
      path: 0,
      level: 1,
    )
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: 1387,
    world_zone_id: 1304,
    position: #(1.5, 2.5, 3.5),
  )
  let game =
    connected_as(
      started:,
      port: login_support.ports(started).game_port,
      account:,
      login_name: "jim",
      game_account_id: connection_rule_support.jim().game_account_id,
      key: connection_rule_support.guid_of(1),
    )
  send_play(game:, character_id: character)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
      && list.length(game_client.creatures_created_in(frames:)) >= 1
    })
  let assert [beast] = game_client.creatures_created_in(frames: entry)
    as "the Beast is in sight"
  let own = game_client.unit_create_player_in(frames: entry)
  let own_place = game_client.placed_at(unit: own)
  game_client.face(
    game:,
    yaw: game_client.yaw_toward(from: #(own_place.0, own_place.2), target: #(
      1.5,
      0.5,
    )),
    clock: 100,
  )
  let #(have, _, fight) =
    press_until_dead_reading(
      time:,
      game:,
      have:,
      bag_index: 2,
      cast_ms: fight_bot.paralytic_surge_cast_ms,
      lingers_ms: fight_bot.paralytic_surge_lingers_ms,
      beast: beast.unit_id,
      cast_id: 1,
    )
  let #(more, have) =
    game_client.read_until(game:, have:, found: fn(frames) {
      list.length(completion_frames(list.append(fight, frames))) >= 2
    })
  let assert [update, gained] = completion_frames(list.append(fight, more))
    as "one 0x6BB and one 0x1AA for the one kill"
  assert path_mission_update.decode(update.body)
    == Ok(
      PathMissionUpdate(mission: PathMissionProgress(
        path_mission_id: 1790,
        completed: 1,
        objective_word: 1,
        state_word: 0,
      )),
    )
    as "the 0x6BB says mission 1790 is complete with one kill"
  assert path_experience.decode(gained.body) == Ok(PathExperience(total: 25))
    as "then the 0x1AA gives the Soldier's total, GameFormula 378's 25"
  // The client camps back to character select on the same connection and plays again.
  game_client.send_world(game:, message_id: 0x00BF, body: <<1>>)
  let #(_, have) = read_to(game:, have:, message_id: 0x0092)
  game_client.send_world(game:, message_id: 0x00C0, body: <<>>)
  let #(_, have) = read_to(game:, have:, message_id: 0x0594)
  game_client.send(game:, message_id: 0x07E0, body: <<>>)
  let #(_, have) =
    game_client.read_until(game:, have:, found: fn(frames) {
      list.length(frames) >= 5
    })
  send_play(game:, character_id: character)
  let #(second, _) = game_client.read_entry_kept(game:, have:)
  let assert Ok(progress) =
    path_episode_progress.decode(
      world_entry_support.only_frame(
        frames: second,
        message_id: path_episode_progress.message_id,
      ).body,
    )
    as "0x6B5 decodes"
  assert progress.path_episode_id == 226
  assert list.filter(progress.missions, fn(mission) {
      mission.path_mission_id == 1790
    })
    == [
      PathMissionProgress(
        path_mission_id: 1790,
        completed: 1,
        objective_word: 1,
        state_word: 0,
      ),
    ]
    as "the next entry carries the stored progress"
  game_client.close(game:)
  login_support.stop(started)
}

/// The frames read up to and including one of `message_id`, and what is left unread.
fn read_to(
  game game: game_client.Game,
  have have: BitArray,
  message_id message_id: Int,
) -> #(List(Frame), BitArray) {
  game_client.read_until(game:, have:, found: fn(frames) {
    list.any(frames, fn(frame) { frame.message_id == message_id })
  })
}
