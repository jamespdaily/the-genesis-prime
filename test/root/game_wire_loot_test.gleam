//// A kill drops an item into the killer's bags on the whole server: a Medic of level 1 kills a
//// planted Beast whose drop list holds one item, and the client is written the kill's 0x1AC and
//// then the item's 0x111 with the loot reason. Expected values come from these places.
//// - `Item.CodeEnumItemUpdateReason` 15 is Loot (client-facts "item.update_reason"): the 0x111's
////   reason, which makes the client print "You receive [item]" in the loot channel.
//// - Item2 14838 (the stimpack) stacks to 50 and has no random stat entry
////   (`vendor_purchase_test`), so a pick of a one-item list needs no entropy of the roll.
//// - A list of one item picks that item whatever the connection's seed is
////   (`creature_drop_test`): the entropy is fixed by the list.
//// - The kill and its 0x1AC are as in `game_wire_item_test`.
//// - Quest 1857 holds one objective, 1961 (a kill of one creature in the client's rows), which
////   is made here a type 4 objective that names the stimpack, count 1: the client counts nothing
////   for type 4 and the server sets it to the number held (`objective.settle`), so the drop's
////   item counts as one 0x361 and the quest is Achieved (0x35C state 2).
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/fight_bot
import bots/game_client
import bots/item_bot
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/quest_objective_progress.{
  QuestObjectiveProgress,
}
import genesis_prime/root/server
import genesis_prime/shared/creature/creature_drop.{Row}
import gleam/list
import gleam/option.{Some}
import gleam/set
import pog
import shared/creature/spawn_support
import support/character_tables
import support/driven_time
import support/fixture_tables
import support/game_wire_support.{
  beast_place, new_player_at_level, press_until_dead_reading, send_play,
  without_paralytic_surges_recharge,
}
import support/login_support
import support/planted_table
import tools/owned_test

const stimpack = 14_838

const loot_reason = 15

pub fn a_kill_drops_an_item_into_the_bags_through_the_whole_server_test() -> Nil {
  use <- owned_test.run(120_000)
  use tables <- fixture_tables.changes(edits: [
    without_paralytic_surges_recharge,
    #("QuestObjective", 1961, [
      #("type", planted_table.Integer(4)),
      #("data", planted_table.Integer(stimpack)),
      #("count", planted_table.Integer(1)),
    ]),
  ])
  let assert Ok(lists) =
    creature_drop.select(
      rows: [
        Row(
          creature_id: 73_464,
          list_id: 1,
          kills: 20,
          rank_guess: False,
          item2_id: Some(stimpack),
          drops: Some(3),
        ),
      ],
      tables: character_tables.shared(),
    )
    as "the planted list is of rows the tables hold"
  let time = driven_time.new()
  let started =
    login_support.start_with(time:, change: fn(settings) {
      server.Settings(
        ..settings,
        game: server.Served(
          ..settings.game,
          settings: connection_state.Settings(
            ..settings.game.settings,
            tables:,
            drops: lists,
            held_objectives: set.from_list([1961]),
          ),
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
  let #(game, character) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 1,
    )
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let assert Ok(_) =
    pog.query(
      "insert into character_quest (character_id, quest_id, state, completed_at, placeholder_objective_id, tracked, done_mask, progress, quest_ms_left, objective_ms_left, kill_mask) values ($1, 1857, 1, null, 0, true, 0, '{0}', 0, '{0}', '{0,0,0,0,0,0}')",
    )
    |> pog.parameter(pog.int(character))
    |> pog.execute(pool)
    as "quest 1857 is accepted, its objective at 0 of 1"
  send_play(game:, character_id: character)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      list.any(frames, fn(frame) { frame.message_id == 0x01BC })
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
  let #(more, _) =
    game_client.read_until(game:, have:, found: fn(frames) {
      let ids =
        list.map(list.append(fight, frames), fn(frame) { frame.message_id })
      list.contains(ids, 0x0111) && list.contains(ids, 0x035C)
    })
  let frames = list.append(fight, more)
  let ids = list.map(frames, fn(frame) { frame.message_id })
  let assert Ok(experience_at) = index_of(ids, 0x01AC)
    as "the kill sends its 0x1AC"
  let assert Ok(item_at) = index_of(ids, 0x0111) as "the kill drops an item"
  assert experience_at < item_at as "the experience comes before the item"
  let assert [dropped] = item_bot.answer_in(frames:).added
    as "one item is added"
  assert #(dropped.item.item_id, dropped.item.stack_count, dropped.reason)
    == #(stimpack, 1, loot_reason)
    as "the list's one item, one of it, with the loot reason 15"
  assert dropped.item.location == 1
    as "the drop is in the bags (location 1), a stand-in until the loot window"
  // The collect objective that names the item counts it: one 0x361 at 1 of 1 and the quest's
  // state 2 (Achieved), once the item is held.
  let counted =
    bot_frames.decoded(
      frames,
      quest_objective_progress.message_id,
      quest_objective_progress.decode,
    )
  assert counted
    == [
      QuestObjectiveProgress(quest_id: 1857, objective_index: 0, progress: 1),
    ]
    as "opcode.0x361: the held stimpack counts for the type 4 objective"
  game_client.close(game:)
  login_support.stop(started)
}

fn index_of(list list: List(Int), item item: Int) -> Result(Int, Nil) {
  list.index_map(list, fn(value, index) { #(value, index) })
  |> list.find_map(fn(pair) {
    case pair.0 == item {
      True -> Ok(pair.1)
      False -> Error(Nil)
    }
  })
}
