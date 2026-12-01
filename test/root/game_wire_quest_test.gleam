//// Quests on the whole server: the objective progress a move, an activated target, a crate, a
//// mine or a kill sends (0x35c and the objective messages), what a relog keeps of it, a timed
//// quest botched, the quest bot and the tutorial played to the Northern Wilds landing.
//// Every wait is for bytes the server writes, with a deadline a passing test never
//// reaches. The tree, the logins and the players come from `game_wire_support`.

import bots/bot_frames
import bots/game_client
import bots/tutorial_bot
import genesis_prime/data/message/create_character_result
import genesis_prime/data/message/create_result
import genesis_prime/data/message/enter_world
import genesis_prime/data/message/float32
import genesis_prime/data/message/quest_objective_progress.{
  QuestObjectiveProgress,
}
import genesis_prime/data/message/quest_state.{QuestState}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{AccountId}
import genesis_prime/shared/player/place_save
import gleam/dynamic/decode
import gleam/list
import pog
import support/character_support
import support/driven_time
import support/event_wait
import support/game_wire_support.{
  created_result, in_select, on_rows_with_turrets_that_never_deflect,
  read_settled, send_play, world_on,
}
import support/login_support
import tools/owned_test

// ---- an objective's progress is saved ----

// ---- two players see each other ----

// ---- a quest bot ----

// The tutorial boss, Creature2 73499 (QuestObjective 21296 and 21310, type 2, count 1,
// marker 51744). Marker 51744 is at (429.29544, -388.88251, 253.77565) in World 3460,
// zone 5968 (`table_rows -- WorldLocation2 51744`), and a lone target stands at the
// marker's centre. The Creature2 row gives factionId 219, Friendly to both player
// factions, so the server stands it with faction 233, Hostile to the parent 165 of the
// Dominion 166 and the Exile 167 (Faction2Relationship 746, migration 0027). Quest 10520
// (Quest2 10520, questPlayerFactionEnum 0, the Exile's) holds the kill as its fourth
// objective, index 3 (Quest2 objective03 21296), and opens it once the objectives of
// index 0 and 2 are done (0x140553790: the objectives of index 1 and 4 hold flag 0x21
// and the visit's 0x3; the objective_test header gives the shape).

/// The quest rows the store holds for the character: each quest and its state, by quest.
fn quest_rows(
  pool pool: pog.Connection,
  character_id character_id: Int,
) -> List(#(Int, Int)) {
  let assert Ok(returned) =
    pog.query(
      "select quest_id, state::int from character_quest where character_id = $1 order by quest_id",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.returning({
      use quest_id <- decode.field(0, decode.int)
      use state <- decode.field(1, decode.int)
      decode.success(#(quest_id, state))
    })
    |> pog.execute(pool)
    as "the quest rows read"
  returned.rows
}

/// Creates the medic "Zed Qu" on the account of `insert_jim` and plays it into the
/// tutorial world: the connection, the created result, and the entry's frames up to its
/// 0x01BC and its 0x035C, with the bytes beyond them.
fn enter_the_tutorial(
  started: login_support.Started,
) -> #(
  game_client.Game,
  create_character_result.CreateCharacterResult,
  List(Frame),
  BitArray,
) {
  let account = AccountId(login_support.insert_jim(started))
  let game =
    in_select(started:, port: login_support.ports(started).game_port, account:)
  game_client.send_create(
    game:,
    body: character_support.medic_create_request("Zed Qu"),
  )
  let created = created_result(game)
  assert created.result == create_result.CreateOk
    as "opcode.0xdc: a valid request is created"
  send_play(game:, character_id: created.character_id)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      list.any(frames, fn(frame) { frame.message_id == 0x01BC })
      && list.any(frames, fn(frame) { frame.message_id == 0x035C })
    })
  #(game, created, entry, have)
}

pub fn a_bot_creates_an_exile_and_plays_the_tutorial_to_the_northern_wilds_landing_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- on_rows_with_turrets_that_never_deflect()
  let time = driven_time.new()
  let started =
    world_on(
      folder: "test/fixture/world_data_tutorial_path",
      tables:,
      time:,
      tutorial: True,
    )
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, created, entry, have) = enter_the_tutorial(started)
  let entry_ids = list.map(entry, fn(frame) { frame.message_id })
  assert list.filter(entry_ids, fn(id) { id == 0x035F || id == 0x035C })
    == [0x035F, 0x035C]
    as "opcode.0x35f.entry_order: the log, then the one grant after it"
  assert bot_frames.decoded(entry, quest_state.message_id, quest_state.decode)
    == [QuestState(quest_id: 10_513, state: 1, objective_id: 0)]
    as "opcode.0x35c.add_unaccepted: the entry into World 3460 gives 10513 in state 1"
  let assert Ok(played) =
    tutorial_bot.play(
      game:,
      have:,
      entry:,
      env: tutorial_bot.Env(
        advance: fn(ms) { driven_time.advance(time:, ms:) },
        recharge_ms: 0,
        settled: fn(unit_id) {
          character_support.marker_creature_settled(
            settings: started.settings,
            unit_id:,
          )
        },
        reading: fn(game, have) { read_settled(time:, game:, have:) },
      ),
    )
    as "the bot plays every step of the tutorial's path"
  let states =
    bot_frames.decoded(
      played.frames,
      quest_state.message_id,
      quest_state.decode,
    )
  assert list.filter_map(states, fn(told) {
      case told.state {
        3 -> Ok(told.quest_id)
        _ -> Error(Nil)
      }
    })
    == [10_513, 10_527, 10_518, 10_529, 10_525, 10_540, 10_519, 10_520]
    as "Quest2's chain from 10513: each quest is Completed in the order the path gives it, the chain's by the server and the turn-ins at 73421, Dorian 73491 and 74812"
  let progress =
    bot_frames.decoded(
      played.frames,
      quest_objective_progress.message_id,
      quest_objective_progress.decode,
    )
  assert list.contains(
      progress,
      QuestObjectiveProgress(quest_id: 10_528, objective_index: 1, progress: 1),
    )
    && list.contains(
      progress,
      QuestObjectiveProgress(quest_id: 10_528, objective_index: 2, progress: 1),
    )
    && list.contains(
      states,
      QuestState(quest_id: 10_528, state: 2, objective_id: 0),
    )
    as "Quest2 10528: the yes at Departures Terminal 73606 counts the travel (index 1) and the Northern Wilds choice (index 2), and the quest is Achieved"
  let assert [entered, ..] =
    list.reverse(bot_frames.decoded(
      played.frames,
      enter_world.message_id,
      enter_world.decode,
    ))
    as "the landing's 0xAD"
  assert entered.world_id == 426
    && entered.position_x == float32.to_bits(4098.16015625)
    && entered.position_y == float32.to_bits(-665.9780883789062)
    && entered.position_z == float32.to_bits(-5165.10009765625)
    as "WorldLocation2 42074, the landing of Departures Terminal 73606: world 426 at (4098.16015625, -665.9780883789062, -5165.10009765625)"
  // The quest log is saved with the player when the save timer fires.
  driven_time.advance(time:, ms: place_save.save_period_ms)
  event_wait.until("the store holds the quest log the bot played", fn() {
    quest_rows(pool:, character_id: created.character_id)
    == [
      #(10_513, 3),
      #(10_518, 3),
      #(10_519, 3),
      #(10_520, 3),
      #(10_525, 3),
      #(10_527, 3),
      #(10_528, 2),
      #(10_529, 3),
      #(10_540, 3),
    ]
  })
  game_client.close(game:)
  login_support.stop(started)
}
