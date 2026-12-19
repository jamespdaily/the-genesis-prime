//// A contract turned in at the Protostar Contract Dispenser on the whole server: a real
//// connection, database and listener play a character that holds a contract Achieved, beside the
//// dispenser. Expected values come from these places.
//// - A contract is turned in by the client's 0x35D with reward id 0 and by-communicator 0
////   (`Contract:Complete`, client 0x1406a3ba0), with a unit of interaction kind 85 in reach.
//// - Quest 9884 is a Good PvP contract of the committed fixture (PeriodicQuestGroup 49): 50
////   points on the PvP track 4 (GameFormula 1193), one fixed reward row (Quest2Reward 6877,
////   Item2 92284), one objective.
//// - The answer is the quest-state frame (0x35C), then the track's 0x7D5 with the track id, the
////   new points, the claimed mask and the active bit.
//// - The dispenser's spawn is a stand-in: Creature2 69721 with its display row (37200) and the
////   faction of the spawn 20565 of the world database, which was not read (the row's entity type
////   and faction are the server's guess: a contract turn-in tests range only, so neither is used).

import bots/game_client
import character/quest/quest_turn_in_support
import character/world_entry_support as entry_support
import genesis_prime/character/vendor/vendor
import genesis_prime/data/message/quest_state
import genesis_prime/data/message/quest_turn_in
import genesis_prime/data/message/reward_track_progress
import genesis_prime/shared/creature/spawn
import gleam/dynamic/decode
import gleam/list
import pog
import shared/creature/spawn_support
import support/character_tables
import support/driven_time
import support/game_wire_support.{new_player_at_level, read_settled, send_play}
import support/login_support
import tools/owned_test

/// The Protostar Contract Dispenser's row: Creature2 69721 with its display row 37200 (hit radius
/// 1.1 is the beast's; the stand-in marked above).
fn dispenser_row() -> spawn.Row {
  spawn.Row(
    ..spawn_support.beast_row(number: 20_565),
    creature_id: 69_721,
    display_info_id: 37_200,
    outfit_info_id: 0,
    faction_id: 171,
    base_faction_id: 171,
  )
}

// Whole server: a contract turn-in is a new client path across the connection, the character, the map's picture of the dispenser and the store's transaction (the quest, the item and the points), and the 0x7D5 answer
pub fn the_whole_server_turns_a_contract_in_at_the_dispenser_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let dispenser =
    game_wire_support.beside_the_player(
      row: dispenser_row(),
      vendors: vendor.none(),
      edge_gap: 2.0,
      ahead: False,
    )
  let started =
    game_wire_support.world_with_spawns(
      spawns: [dispenser],
      tables: character_tables.shared(),
      time:,
    )
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 10,
    )
  // The Achieved row of the contract (state 2, its one objective done), as the log saves one.
  let assert Ok(_) =
    pog.query(
      "insert into character_quest (character_id, quest_id, state, completed_at, placeholder_objective_id, tracked, done_mask, progress, quest_ms_left, objective_ms_left, kill_mask, used_objective, used_spawn) values ($1, 9884, 2, null, 0, false, 1, '{1}', 0, '{0}', '{0,0,0,0,0,0}', '{}', '{}')",
    )
    |> pog.parameter(pog.int(character))
    |> pog.execute(pool)
    as "the contract row was inserted"
  send_play(game:, character_id: character)
  let #(_, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
      && list.any(game_client.creatures_created_in(frames:), fn(unit) {
        unit.creature_id == 69_721
      })
    })
  game_client.send_world(
    game:,
    message_id: quest_turn_in.message_id,
    body: quest_turn_in_support.body(scene: quest_turn_in_support.scene(
      quest_id: 9884,
    )),
  )
  let #(answered, _) = read_settled(time:, game:, have:)
  let ids = list.map(answered, fn(frame) { frame.message_id })
  assert list.filter(ids, fn(id) {
      id == quest_state.message_id || id == reward_track_progress.message_id
    })
    == [quest_state.message_id, reward_track_progress.message_id]
    as "the answer is the quest state, then the track's state"
  let assert Ok(progress_frame) =
    list.find(answered, fn(frame) {
      frame.message_id == reward_track_progress.message_id
    })
    as "the turn-in was answered with a 0x7D5"
  let assert Ok(progress) = reward_track_progress.decode(progress_frame.body)
    as "the 0x7D5 decodes"
  assert #(
      progress.reward_track_id,
      progress.points,
      progress.claimed_milestones,
      progress.active,
    )
    == #(4, 50, 0, 1)
    as "a Good PvP contract adds 50 points to the PvP track"
  // The frames read so far hold the login's items too, so the item is found by its id.
  assert list.count(entry_support.items_added(frames: answered), fn(added) {
      added.held_item.item.item_id == 92_284
    })
    == 1
    as "the contract's one reward item, Quest2Reward 6877's, is given"
  // What the store holds.
  let assert Ok(quest) =
    pog.query(
      "select state::int from character_quest where character_id = $1 and quest_id = 9884",
    )
    |> pog.parameter(pog.int(character))
    |> pog.returning({
      use state <- decode.field(0, decode.int)
      decode.success(state)
    })
    |> pog.execute(pool)
    as "the quest row was read"
  assert quest.rows == [3] as "the contract is Completed (state 3)"
  let assert Ok(stored) =
    pog.query(
      "select points, claimed_mask from character_reward_track where character_id = $1 and reward_track_id = 4",
    )
    |> pog.parameter(pog.int(character))
    |> pog.returning({
      use points <- decode.field(0, decode.int)
      use claimed_mask <- decode.field(1, decode.int)
      decode.success(#(points, claimed_mask))
    })
    |> pog.execute(pool)
    as "the track row was read"
  assert stored.rows == [#(50, 0)]
    as "the store holds the 50 points in the same save as the quest"
  login_support.stop(started)
}
