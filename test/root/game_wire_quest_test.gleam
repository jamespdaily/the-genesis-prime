//// The bot measure on the whole server: a bot of each of the twelve class-and-faction
//// rows plays the tutorial script on a server and clock of its own, and the table of how
//// far each got is held to the committed baseline. The Exile Medic plays the script to
//// the Northern Wilds landing. The conditions are the fixture's, not the real world's:
//// the planted world of `test/fixture/world_data_tutorial_path` (65 spawn rows), no
//// Sim-Turret deflect, no recharge of Paralytic Surge and none of the other five classes'
//// stuns: Kick (Spell4 58591), Zap (41438), Crush (32812), Stagger (38791) and Gate (34355)
//// (`on_rows_with_turrets_that_never_deflect`). The turret fights of all six Exile rows rest
//// on these planted recharges: with the client's 20 to 35 s, a second opening's interrupt is
//// refused.
//// Every wait is for bytes the server writes, with a deadline a passing test never
//// reaches. The tree, the logins and the players come from `game_wire_support`.

import bots/bot_frames
import bots/bot_measure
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
import genesis_prime/data/table/character_creation as creation_table
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{AccountId}
import genesis_prime/root/content/spawn as content_spawn
import genesis_prime/shared/player/place_save
import gleam/dict
import gleam/dynamic/decode
import gleam/float
import gleam/io
import gleam/list
import gleam/option.{None, Some}
import gleam/set.{type Set}
import gleam/string
import gleam/time/duration
import gleam/time/timestamp
import pog
import simplifile
import support/character_support
import support/driven_time
import support/event_wait
import support/fixture_tables
import support/game_wire_support.{
  created_result, in_select, on_rows_with_turrets_that_never_deflect,
  read_settled, send_play, world_on,
}
import support/login_support
import support/tutorial_bot_support
import tools/owned_test
import unitest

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

/// The planted world the measure runs on, the Exile's training path.
const world_folder = "test/fixture/world_data_tutorial_path"

/// The committed baseline the measure is held to.
const baseline_file = "test/fixture/bot_measure/baseline.tsv"

/// The Exile Medic's row (CharacterCreation 477), the one that reaches the landing.
const exile_medic_creation_id = 477

/// The skin label of the row's faction (CharacterCustomizationLabel 21, faction2Id 166, the
/// Dominion; 22, 167, the Exile), which a look of race 1, sex 1 holds at value 1 beside
/// label 2 (CharacterCustomization 603 and 4004).
fn skin_label(faction_id: Int) -> Int {
  case faction_id {
    166 -> 21
    _ -> 22
  }
}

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

/// Creates the character "Zed Qu" of the CharacterCreation row on the account of
/// `insert_jim` and plays it into the tutorial world: the connection, the created result,
/// and the entry's frames up to its 0x01BC and its 0x035C, with the bytes beyond them.
fn enter_the_tutorial(
  started: login_support.Started,
  row row: bot_measure.Row,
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
    body: character_support.create_request_of_row(
      "Zed Qu",
      creation_id: row.creation_id,
      labels: [2, skin_label(row.faction_id)],
      values: [1, 1],
    ),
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

/// The Creature2 ids of the spawns the server loaded in the tutorial world: its creatures
/// and its static objects, the rows of the file and the creatures the server places for a
/// quest objective.
fn loaded_creatures(started started: login_support.Started) -> Set(Int) {
  let world =
    content_spawn.world(key: started.settings.world.spawns, world_id: 3460)
  set.union(
    set.from_list(
      list.map(dict.values(world.by_id), fn(spawn) { spawn.creature_id.value }),
    ),
    set.from_list(
      list.map(dict.values(world.objects), fn(object) {
        object.creature_id.value
      }),
    ),
  )
}

/// Runs one row's bot on a server of its own and a clock of its own, and gives what it
/// measured. A step the bot cannot tell from a stop fails the test.
fn run_row(row row: bot_measure.Row) -> bot_measure.Measured {
  use tables <- on_rows_with_turrets_that_never_deflect()
  let time = driven_time.new()
  let started = world_on(folder: world_folder, tables:, time:, tutorial: True)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, created, entry, have) = enter_the_tutorial(started, row:)
  let loaded = loaded_creatures(started:)
  assert set.contains(loaded, 73_492) && set.contains(loaded, 73_567)
    as "Creature2 73492 and 73567, 10518's last slay, have no row in spawn.tsv and the server places them for the objective: the loaded spawns hold them, the file does not"
  let played =
    tutorial_bot.play(
      game:,
      have:,
      entry:,
      env: tutorial_bot.Env(
        advance: fn(ms) { driven_time.advance(time:, ms:) },
        rows: game_wire_support.fight_rows(tables:, settings: started.settings),
        settled: fn(unit_id) {
          character_support.marker_creature_settled(
            settings: started.settings,
            unit_id:,
          )
        },
        reading: fn(game, have) { read_settled(time:, game:, have:) },
        spawns: Some(loaded),
        sources: game_wire_support.quest_sources(
          tables:,
          settings: started.settings,
        ),
      ),
      route_start: 10_513,
      start_zone: tutorial_bot_support.start_zone_of(
        tables:,
        creation_id: row.creation_id,
      ),
      until: tutorial_bot_support.never,
    )
  let played = case played {
    Ok(played) -> played
    Error(stuck) ->
      panic as {
        row.key
        <> ": the bot ran into a step that is no stop: "
        <> tutorial_bot.describe_stuck(stuck:)
      }
  }
  let reached = bot_measure.reached(played.frames)
  let assert Ok(ended) =
    bot_measure.ended(
      reached:,
      stopped: option.map(played.stopped, tutorial_bot.describe),
    )
    as { row.key <> ": a run that stopped nowhere did not reach the landing" }
  let measured =
    bot_measure.Measured(
      key: row.key,
      route: bot_measure.route_name,
      reached:,
      ended:,
    )
  case row.creation_id == exile_medic_creation_id {
    True -> {
      the_medic_reached_the_landing(entry:, played:)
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
    }
    False -> Nil
  }
  game_client.close(game:)
  login_support.stop(started)
  measured
}

/// The checks of the Medic's run: the entry's order and grant, the chain's completions,
/// 10528's objectives and Achieved state, and the landing's world and place.
fn the_medic_reached_the_landing(
  entry entry: List(Frame),
  played played: tutorial_bot.Played,
) -> Nil {
  let entry_ids = list.map(entry, fn(frame) { frame.message_id })
  assert list.filter(entry_ids, fn(id) { id == 0x035F || id == 0x035C })
    == [0x035F, 0x035C]
    as "opcode.0x35f.entry_order: the log, then the one grant after it"
  assert bot_frames.decoded(entry, quest_state.message_id, quest_state.decode)
    == [QuestState(quest_id: 10_513, state: 1, objective_id: 0)]
    as "opcode.0x35c.add_unaccepted: the entry into World 3460 gives 10513 in state 1"
  assert played.stopped == None as "the Medic's script ends at the landing"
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
}

pub fn twelve_bots_on_fresh_servers_match_the_baseline_and_the_medic_reaches_the_landing_test() -> Nil {
  use <- owned_test.run(900_000)
  use <- unitest.tag("bot_measure")
  let rows = bot_measure.rows(creation_table.all(fixture_tables.shared()))
  let measured =
    list.map(rows, fn(row) {
      let began = timestamp.system_time()
      let measured = run_row(row)
      let seconds =
        timestamp.difference(began, timestamp.system_time())
        |> duration.to_seconds
      io.println(
        "bot_measure time "
        <> row.key
        <> " took "
        <> float.to_string(float.to_precision(seconds, 1))
        <> " s",
      )
      measured
    })
  // The check's summary prints each line that starts with `bot_measure `.
  list.each(string.split(bot_measure.table(measured), "\n"), fn(line) {
    io.println("bot_measure table\t" <> line)
  })
  let assert Ok(text) = simplifile.read(baseline_file)
    as "the committed baseline is readable"
  let assert Ok(baseline) = bot_measure.parse_baseline(text)
    as "the committed baseline parses"
  let failures = bot_measure.compare(baseline:, measured:, rows:)
  assert failures == [] as { string.join(failures, "\n") }
  assert list.any(measured, fn(row) {
    row.key == "Medic Exile" && row.ended == bot_measure.Finished
  })
    as "the Exile Medic reaches the landing"
}
