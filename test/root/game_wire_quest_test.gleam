//// The bot measure on the whole server, in two tests of six rows (one per faction): a bot of
//// each class-and-faction row of the half plays the tutorial script on a server and clock
//// of its own, then goes on past the landing through its starting zone's quests, and the
//// table of how far each got (the checkpoints, then level, last quest and quests finished
//// after the landing) is held to the committed baseline. The Exile Medic plays the script
//// to the Northern Wilds landing. The
//// conditions are the fixture's, not the real world's: the planted world of
//// `test/fixture/world_data_bot_measure` (the tutorial path's 65 spawn rows and every spawn
//// row of the landing worlds 426 and 1387, the world database's own), no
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
import bots/quest_plan
import bots/row_data
import bots/silence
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
import genesis_prime/data/table/quest2
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{AccountId}
import genesis_prime/shared/player/place_save
import genesis_prime/shared/quest/quest_row
import gleam/bool
import gleam/dynamic/decode
import gleam/float
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set
import gleam/string
import gleam/time/duration
import gleam/time/timestamp
import pog
import simplifile
import support/character_support
import support/driven_time
import support/event_wait
import support/fixed_seed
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

/// The planted world the measure runs on: the training path and the two landing worlds.
const world_folder = "test/fixture/world_data_bot_measure"

/// The committed baseline the measure is held to.
const baseline_file = "test/fixture/bot_measure/baseline.tsv"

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
      labels: row_data.labels(row:),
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

/// Runs one row's bot on a server of its own and a clock of its own, and gives what it
/// measured and where each Quest2 quest stands to its final log, or the stop of the first check
/// that could not be made (the run's own stop, which the baseline holds). A step the bot cannot
/// tell from a stop fails the test.
fn run_row(
  row row: bot_measure.Row,
) -> #(bot_measure.Measured, Result(quest_plan.Refusals, quest_plan.Reason)) {
  use tables <- on_rows_with_turrets_that_never_deflect()
  let time = driven_time.new()
  let started = world_on(folder: world_folder, tables:, time:, tutorial: True)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, created, entry, have) = enter_the_tutorial(started, row:)
  let assert Ok(setup) =
    row_data.setup(tables:, settings: started.settings, row:)
    as { row.key <> ": the tables hold the row's creation and its start" }
  assert set.contains(setup.spawns, 73_492)
    && set.contains(setup.spawns, 73_567)
    as "Creature2 73492 and 73567, 10518's last slay, have no row in spawn.tsv and the server places them for the objective: the loaded spawns hold them, the file does not"
  let played =
    tutorial_bot.play(
      game:,
      have:,
      entry:,
      env: tutorial_bot.Env(
        advance: fn(ms) { driven_time.advance(time:, ms:) },
        rows: row_data.rows(tables:, settings: started.settings),
        settled: fn(unit_id) {
          character_support.marker_creature_settled(
            settings: started.settings,
            unit_id:,
          )
        },
        reading: fn(game, have) { read_settled(time:, game:, have:) },
        spawns: Some(setup.spawns),
        places: setup.places,
        sources: setup.sources,
        silence: silence.Final,
        heard: fn(_, _) { Nil },
      ),
      route_start: bot_measure.route_of(row.faction_id).first_quest,
      start_zone: setup.start_zone,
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
  let reached =
    bot_measure.reached(faction_id: row.faction_id, frames: played.frames)
  let assert Ok(ended) =
    bot_measure.ended(
      faction_id: row.faction_id,
      reached:,
      stopped: option.map(played.stopped, tutorial_bot.describe),
    )
    as { row.key <> ": a run that stopped nowhere did not reach the landing" }
  let finishes =
    bot_measure.finished_after_landing(
      frames: played.frames,
      stood_in: fn(quest_id) {
        quest_plan.stood_in(sources: setup.sources, quest_id:)
      },
    )
  let measured =
    bot_measure.Measured(
      key: row.key,
      route: bot_measure.route_name(faction_id: row.faction_id),
      reached:,
      ended:,
      level: bot_measure.level_reached(frames: played.frames),
      last_quest: bot_measure.last_quest(frames: played.frames),
      after_landing: finishes.played,
      stood_in: finishes.stood_in,
      set_aside: played.aside,
    )
  case row.key == "Medic Exile" || row.key == "Medic Dominion" {
    True -> {
      let ending = ending_of(faction_id: row.faction_id)
      the_medic_reached_the_landing(entry:, played:, ending:)
      // The quest log is saved with the player when the save timer fires. Past the landing
      // the bot turns the departure quest in and takes the zone's quests, so the store holds
      // the tutorial's rows, the departure quest Achieved or Completed, and more.
      driven_time.advance(time:, ms: place_save.save_period_ms)
      event_wait.until("the store holds the quest log the bot played", fn() {
        let rows = quest_rows(pool:, character_id: created.character_id)
        list.all(ending.saved, fn(saved) {
          list.contains(rows, saved)
          || saved == #(ending.departure_quest, 2)
          && list.contains(rows, #(ending.departure_quest, 3))
        })
      })
    }
    False -> Nil
  }
  game_client.close(game:)
  login_support.stop(started)
  #(measured, played.refusals)
}

/// Where a Medic's run ends, by faction: the chain it completes in order, the departure's
/// quest and terminal, the landing's world and place, and the quest rows the save holds.
type Ending {
  Ending(
    faction_id: Int,
    completed: List(Int),
    departure_quest: Int,
    terminal: String,
    landing: String,
    world_id: Int,
    x: Float,
    y: Float,
    z: Float,
    saved: List(#(Int, Int)),
  )
}

fn ending_of(faction_id faction_id: Int) -> Ending {
  use <- bool.guard(
    when: faction_id == bot_measure.dominion_faction,
    return: dominion_ending(),
  )
  exile_ending()
}

fn dominion_ending() -> Ending {
  Ending(
    faction_id: bot_measure.dominion_faction,
    completed: [10_521, 10_532, 10_524, 10_533, 10_526, 10_541, 10_522, 10_523],
    departure_quest: 10_530,
    terminal: "Levian Bay Terminal 74773",
    landing: "WorldLocation2 42148, the Veteran start of a Dominion Cassian and the landing of Terminal 74773",
    world_id: 1387,
    x: -3835.7451171875,
    y: -980.21728515625,
    z: -6053.263671875,
    saved: [
      #(10_521, 3),
      #(10_522, 3),
      #(10_523, 3),
      #(10_524, 3),
      #(10_526, 3),
      #(10_530, 2),
      #(10_532, 3),
      #(10_533, 3),
      #(10_541, 3),
    ],
  )
}

fn exile_ending() -> Ending {
  Ending(
    faction_id: bot_measure.exile_faction,
    completed: [10_513, 10_527, 10_518, 10_529, 10_525, 10_540, 10_519, 10_520],
    departure_quest: 10_528,
    terminal: "Departures Terminal 73606",
    landing: "WorldLocation2 42074, the landing of Departures Terminal 73606",
    world_id: 426,
    x: 4098.16015625,
    y: -665.9780883789062,
    z: -5165.10009765625,
    saved: [
      #(10_513, 3),
      #(10_518, 3),
      #(10_519, 3),
      #(10_520, 3),
      #(10_525, 3),
      #(10_527, 3),
      #(10_528, 2),
      #(10_529, 3),
      #(10_540, 3),
    ],
  )
}

/// The checks of the Medic's run: the entry's order and grant, the chain's completions,
/// the departure quest's objectives and Achieved state, and the landing's world and place.
fn the_medic_reached_the_landing(
  entry entry: List(Frame),
  played played: tutorial_bot.Played,
  ending ending: Ending,
) -> Nil {
  let entry_ids = list.map(entry, fn(frame) { frame.message_id })
  assert list.filter(entry_ids, fn(id) { id == 0x035F || id == 0x035C })
    == [0x035F, 0x035C]
    as "opcode.0x35f.entry_order: the log, then the one grant after it"
  assert bot_frames.decoded(entry, quest_state.message_id, quest_state.decode)
    == [
      QuestState(
        quest_id: bot_measure.route_of(ending.faction_id).first_quest,
        state: 1,
        objective_id: 0,
      ),
    ]
    as "opcode.0x35c.add_unaccepted: the entry into World 3460 gives the faction's first quest in state 1"
  let frames = bot_frames.at_enter_world(played.frames, nth: 2).0
  let states =
    bot_frames.decoded(frames, quest_state.message_id, quest_state.decode)
  assert list.filter_map(states, fn(told) {
      case told.state {
        3 -> Ok(told.quest_id)
        _ -> Error(Nil)
      }
    })
    == ending.completed
    as "Quest2's chain from the first quest: each quest is Completed in the order the path gives it, the chain's by the server and the turn-ins at the receivers"
  let progress =
    bot_frames.decoded(
      frames,
      quest_objective_progress.message_id,
      quest_objective_progress.decode,
    )
  let departure = ending.departure_quest
  assert list.contains(
      progress,
      QuestObjectiveProgress(
        quest_id: departure,
        objective_index: 1,
        progress: 1,
      ),
    )
    && list.contains(
      progress,
      QuestObjectiveProgress(
        quest_id: departure,
        objective_index: 2,
        progress: 1,
      ),
    )
    && list.contains(
      states,
      QuestState(quest_id: departure, state: 2, objective_id: 0),
    )
    as {
      "the yes at "
      <> ending.terminal
      <> " counts the travel (index 1) and the choice (index 2) of the departure quest, and the quest is Achieved"
    }
  let assert [entered, ..] =
    list.reverse(bot_frames.decoded(
      frames,
      enter_world.message_id,
      enter_world.decode,
    ))
    as "the landing's 0xAD"
  assert entered.world_id == ending.world_id
    && entered.position_x == float32.to_bits(ending.x)
    && entered.position_y == float32.to_bits(ending.y)
    && entered.position_z == float32.to_bits(ending.z)
    as { ending.landing <> ": its world and place" }
}

fn faction_of(key key: String) -> Int {
  case string.ends_with(key, "Dominion") {
    True -> bot_measure.dominion_faction
    False -> bot_measure.exile_faction
  }
}

/// Each row's outside, held, refused and offered quests add up to the Quest2 table, whose
/// rows the final log's check puts in one group each.
fn the_groups_hold_every_quest_once(
  accounts: List(#(String, quest_plan.Refusals)),
) -> Nil {
  let table_rows = list.length(quest2.all(fixture_tables.shared()))
  assert table_rows > 0 as "the Quest2 fixture has rows"
  list.each(accounts, fn(account) {
    let #(key, refusals) = account
    assert quest_plan.counted(refusals:) == table_rows
      as {
        key
        <> ": its outside, held, refused and offered quests are the fixture's rows"
      }
  })
}

pub fn six_exile_bots_on_fresh_servers_match_the_baseline_and_the_medic_reaches_the_landing_test() -> Nil {
  use <- owned_test.run(891_000)
  use <- unitest.tag("bot_measure_exile")
  // The seeds come from the test's name (`fixed_seed`), so renaming the test changes the
  // dice, and a row must reach the baseline's quests on whatever dice the name gives.
  a_half_matches_the_baseline_and_its_medic_reaches_the_landing(
    faction_id: bot_measure.exile_faction,
    tag: "bot_measure_exile",
  )
}

pub fn the_exile_medic_row_reaches_the_baseline_quests_on_three_seeds_test() -> Nil {
  use <- owned_test.run(300_000)
  use <- unitest.tag("bot_measure_exile")
  let rows =
    bot_measure.half(
      rows: bot_measure.rows(creation_table.all(fixture_tables.shared())),
      faction_id: bot_measure.exile_faction,
    )
  let assert Ok(text) = simplifile.read(baseline_file)
    as "the committed baseline is readable"
  let assert Ok(committed) = bot_measure.parse_baseline(text)
    as "the committed baseline parses"
  let assert Ok(before) =
    list.find(bot_measure.restrict(runs: committed, to: rows), fn(row) {
      row.key == "Medic Exile"
    })
    as "the baseline holds the Medic Exile row"
  // The Medic's dice come from its connection's seed, which the test's name, the seed name and
  // the connection's ordinal fix, but its fights also run on real time, so the same seed has
  // both finished and died on quest 3486 in runs of the existing code. "exile 1", "exile 4" and
  // "exile 5" died there in one run of the lone row (as did "exile 6" and "exile 7"), where
  // "exile 2", "exile 3" and the bare name finished.
  // A lone Medic row stands for the sixth row of a half: each row has its own fresh server.
  let medic_row = list.filter(rows, fn(row) { row.key == "Medic Exile" })
  assert list.length(medic_row) == 1 as "the half holds one Medic row"
  list.each(["exile 1", "exile 4", "exile 5"], fn(name) {
    fixed_seed.name_the_seed(name:)
    let assert [#(medic, _)] =
      run_rows(rows: medic_row, tag: "bot_measure_exile")
    assert medic.ended == before.ended
      as {
        name
        <> ": the Medic ends as the baseline's row does: "
        <> string.inspect(medic.ended)
      }
    assert medic.last_quest == before.last_quest
      as { name <> ": the Medic's last quest" }
    assert medic.reached == before.reached
      as { name <> ": the Medic's reached quests" }
    assert medic.after_landing == before.after_landing
      as { name <> ": the Medic's quests after the landing" }
    assert medic.set_aside == before.set_aside
      as {
        name
        <> ": the Medic's set-aside quests: "
        <> string.inspect(medic.set_aside)
      }
    // The same quests give the Medic 4305 XP and level 5 needs 4320 (`XpPerLevel`), so the
    // level is 4, or 5 when the Medic happens to kill a few more creatures on the way; the
    // baseline holds the 5 that the six-row run's seeds gave.
    assert medic.level == before.level || medic.level == before.level - 1
      as { name <> ": the Medic's level" }
  })
}

pub fn six_dominion_bots_on_fresh_servers_match_the_baseline_and_the_medic_reaches_the_landing_test() -> Nil {
  use <- owned_test.run(786_000)
  use <- unitest.tag("bot_measure_dominion")
  a_half_matches_the_baseline_and_its_medic_reaches_the_landing(
    faction_id: bot_measure.dominion_faction,
    tag: "bot_measure_dominion",
  )
}

/// Each row on a fresh server, one after the other in the order given, with the seconds its
/// run took printed under the part's tag.
fn run_rows(
  rows rows: List(bot_measure.Row),
  tag tag: String,
) -> List(
  #(bot_measure.Measured, Result(quest_plan.Refusals, quest_plan.Reason)),
) {
  list.map(rows, fn(row) {
    let began = timestamp.system_time()
    let run = run_row(row)
    let seconds =
      timestamp.difference(began, timestamp.system_time())
      |> duration.to_seconds
    io.println(
      tag
      <> " time "
      <> row.key
      <> " took "
      <> float.to_string(float.to_precision(seconds, 1))
      <> " s",
    )
    run
  })
}

/// The six rows of one faction, each on a fresh server one after the other, held to the
/// baseline's rows of that faction; the faction's own medic plays to the landing. Each line it
/// prints starts with the part's tag, which the check's summary looks for.
fn a_half_matches_the_baseline_and_its_medic_reaches_the_landing(
  faction_id faction_id: Int,
  tag tag: String,
) -> Nil {
  let rows =
    bot_measure.half(
      rows: bot_measure.rows(creation_table.all(fixture_tables.shared())),
      faction_id:,
    )
  assert list.length(rows) == 6 as "a half is six rows"
  let runs = run_rows(rows:, tag:)
  let measured = list.map(runs, fn(run) { run.0 })
  // The check's summary prints each line that starts with the part's tag and a space.
  let assert Ok(table) = bot_measure.table(measured)
    as "no quest set aside holds words the table cannot print"
  list.each(string.split(table, "\n"), fn(line) {
    io.println(tag <> " table\t" <> line)
  })
  // What blocks the bots follows the table: a line for each kind of quest set aside, most rows
  // blocked first. Each line is one line, so the prefix the check looks for starts it. Both are
  // printed before the baseline is read, so a baseline that does not parse still has the lines
  // to record it from.
  let blocked_lines =
    bot_measure.blocked_table(bot_measure.blocked_by(measured))
  list.each(blocked_lines, fn(line) {
    assert line != "" && !string.contains(line, "\n")
      as { "a blocked line is one line: " <> string.inspect(line) }
    io.println(tag <> " blocked\t" <> line)
  })
  // Why the zone's other quests are not offered follows: a line for each kind of refusal of the
  // final logs, most rows first, then each row's count of the quests outside the starting
  // zone's family.
  // A run whose final checks could not be made is a stop the baseline holds: it has no account
  // here, is named, and fails the test after the baseline has been compared.
  let accounts =
    list.filter_map(runs, fn(run) {
      result.map(run.1, fn(refusals) { #({ run.0 }.key, refusals) })
    })
  let unreadable =
    list.filter_map(runs, fn(run) {
      case run.1 {
        Ok(_) -> Error(Nil)
        Error(reason) ->
          Ok({ run.0 }.key <> ": " <> quest_plan.describe(reason:))
      }
    })
  let refused = bot_measure.refused_by(accounts)
  // A refusal whose code names no kind prints no lines; the test fails on it after the baseline.
  refused
  |> result.map(bot_measure.refused_table)
  |> result.unwrap(or: [])
  |> list.each(fn(line) {
    assert line != "" && !string.contains(line, "\n")
      as { "a refused line is one line: " <> string.inspect(line) }
    io.println(tag <> " refused\t" <> line)
  })
  let assert Ok(text) = simplifile.read(baseline_file)
    as "the committed baseline is readable"
  let assert Ok(committed) = bot_measure.parse_baseline(text)
    as "the committed baseline parses"
  let baseline = bot_measure.restrict(runs: committed, to: rows)
  let medics =
    list.filter(rows, fn(row) { row.class_id == 4 })
    |> list.map(fn(row) { row.key })
  assert list.length(medics) == 1 as "a half holds one medic, its own faction's"
  list.each(medics, fn(key) {
    assert list.any(measured, fn(row) {
      row.key == key
      && row.reached
      == list.length(bot_measure.route(faction_id: faction_of(key)))
    })
      as { key <> " passes every checkpoint of the tutorial, to the landing" }
  })
  // A quest the bot cannot play is set aside and the next one is played. Each Exile row plays
  // the type 5 quests of its zone by the class of script the server gives them: 3667 (slot 0,
  // QuestObjective 4770, a place script) and 4526 (slot 0, a place script, then a stand-in) as
  // played. It sets aside 3673, a checklist whose group lists no creature. It plays 3486,
  // whose slot 1 is a type 32 objective no creature links: the slot counts by the creatures
  // of its reward pane (`virtual_pane`). Quest 3668's receiver (Creature2 12737) stands at
  // the quest's receiver circle, so the bot accepts 3668 and sets it aside at slot 0, whose
  // creature (Creature2 12484) has no spawn row in this world data. It sets aside 3487 before
  // it is accepted, naming its giver (Creature2 12959): the world data holds no spawn row of
  // 12959 to walk to, and no unit of it stands within sight of the bot, so the bot does not
  // reach the quest's type 10 objective. It sets aside 3781 (slot 0, a
  // stand-in alone) before it is accepted: Quest2 3781 names no receiver circle, only an
  // alternate one (WorldLocation2 12354), which gets no stand, so its receivers (Creature2
  // 12959 and 16622) stand in this world only at the receiver circle of quest 3487, and no
  // unit of them stands within sight of the bot at 3781. Each Dominion row plays quest 5868,
  // whose receivers (Creature2 26072, 26199, 26200 and 30240) stand at its receiver circle,
  // finishes the run, and finishes at least 3 quests after the landing. Its only aside is
  // quest 5856, set aside before it is accepted: Creature2 26025, its receiver, has the
  // visibility prerequisite 9208 (types 68 and 6 on quest 5868, each comparison 2 "not
  // found", values 0 and 3), which holds while objective 0 of 5868 is not done, and the
  // plan plays 5868 first, so 26025 leaves the bot's sight once the bot has pressed 5868's
  // first objective (the map's `UnitUnseen` for the unit, right after the press).
  // Quest 8967 completes without being taken (Quest2 flags bit 0) and Creature2 51101
  // ("Suspicious Pile of Rocks - Quest Giver Q8967 - Levian Bay - KLW") gives and receives it:
  // the bot turns it in at once, and does not set it aside. A quest the server
  // stores as Accepted whose required objectives are all done, or that has none (Quest2 6142
  // has all six objective columns 0), is Achieved as the client reads it (`quest_view.state`,
  // `0x1405fbc40`), and the server's own turn-in check reads it so
  // (`quest_turn_in.row_and_state`): the server never writes a state change for it, so the bot
  // turns it in instead of waiting for one.
  list.each(measured, fn(row) {
    let sets_aside = fn(quest_id) {
      list.filter(row.set_aside, fn(aside) { aside.quest_id == quest_id })
    }
    case string.ends_with(row.key, " Dominion") {
      True -> {
        assert row.ended == bot_measure.Finished
          as { row.key <> " finishes the run: no stop ends it at 5868" }
        assert row.after_landing >= 3
          as { row.key <> " finishes at least 3 quests after the landing" }
        assert sets_aside(5868) == []
          as {
            row.key
            <> " plays quest 5868: its receivers stand at its receiver circle, so the bot does not set it aside"
          }
        assert sets_aside(8967) == []
          as { row.key <> " does not set aside quest 8967" }
        let assert [aside] = row.set_aside
          as { row.key <> " sets aside one quest only" }
        assert aside.quest_id == 5856
          && aside.slot == None
          && string.contains(aside.reason, "26025")
          as {
            row.key
            <> " sets aside 5856 before it is accepted, naming Creature2 26025 (hidden by prerequisite 9208 once 5868's first objective is done): "
            <> string.inspect(aside)
          }
      }
      False -> {
        assert row.after_landing >= 3
          as { row.key <> " finishes at least 3 quests after the landing" }
        list.each([3667, 4526], fn(quest_id) {
          assert sets_aside(quest_id) == []
            as {
              row.key
              <> " plays quest "
              <> int.to_string(quest_id)
              <> " by its script class and does not set it aside"
            }
        })
        let assert [past_the_stand_in] = sets_aside(3781)
          as { row.key <> " sets aside quest 3781 once" }
        assert past_the_stand_in.slot == None
          && string.contains(past_the_stand_in.reason, "12959")
          as {
            row.key
            <> " sets aside 3781 before it is accepted, naming Creature2 12959: "
            <> past_the_stand_in.reason
          }
        let assert [no_spawn] = sets_aside(3668)
          as {
            row.key <> " sets aside quest 3668 once, past its receiver's stand"
          }
        assert no_spawn.slot == Some(0)
          && string.contains(no_spawn.reason, "12484")
          as {
            row.key
            <> " sets aside 3668 at slot 0, naming Creature2 12484: "
            <> no_spawn.reason
          }
        let assert [no_giver] = sets_aside(3487)
          as { row.key <> " sets aside quest 3487 once" }
        assert no_giver.slot == None
          && string.contains(no_giver.reason, "12959")
          as {
            row.key
            <> " sets aside 3487 before it is accepted, naming Creature2 12959, its giver: "
            <> no_giver.reason
          }
        assert sets_aside(3486) == []
          as {
            row.key
            <> " plays quest 3486: its type 32 slot 1 counts by the creatures of its reward pane, so the bot no longer sets it aside"
          }
        let assert [aside] = sets_aside(3673)
          as { row.key <> " still sets aside the checklist 3673 once" }
        assert aside.slot == Some(0)
          as { row.key <> " names slot 0 of quest 3673" }
      }
    }
  })
  // No row waits for the next state of a quest that has no objective: the plan turns it in.
  list.each(measured, fn(row) {
    list.each(row.set_aside, fn(aside) {
      let has_no_objective = case
        quest_row.quest_of(tables: fixture_tables.shared(), id: aside.quest_id)
      {
        Ok(quest) -> quest.objectives == []
        Error(..) -> False
      }
      assert !{
        has_no_objective
        && string.contains(aside.reason, "await its next state")
      }
        as {
          row.key
          <> " sets aside quest "
          <> int.to_string(aside.quest_id)
          <> ", which has no objective, for waiting on its next state: "
          <> aside.reason
        }
    })
  })
  // A bot whose unit dies answers the server's offer (`death_answer`): no row stops with its
  // unit dead and no choice sent, and each of the five rows below, whose unit dies to a
  // level-3 creature, finishes more than 1 quest after the landing or ends with the stop of
  // a unit that died three times on one quest.
  let death_rows = [
    "Warrior Exile",
    "ESPer Exile",
    "Spellslinger Exile",
    "Stalker Exile",
    "Medic Exile",
  ]
  let stopped_with = fn(row: bot_measure.Measured, words) {
    case row.ended {
      bot_measure.Stopped(reason:) -> string.contains(reason, words)
      bot_measure.Finished -> False
    }
  }
  list.each(measured, fn(row) {
    assert !stopped_with(row, "the bot's unit was dead")
      as { row.key <> " stops on its own death: " <> string.inspect(row.ended) }
  })
  let half_death_rows =
    list.filter(death_rows, fn(key) {
      list.any(rows, fn(row) { row.key == key })
    })
  list.each(half_death_rows, fn(key) {
    let assert Ok(row) = list.find(measured, fn(row) { row.key == key })
      as { key <> " is among the six rows" }
    assert row.after_landing > 1 || stopped_with(row, " times on quest ")
      as {
        key
        <> " finishes "
        <> int.to_string(row.after_landing)
        <> " quest(s) after the landing and ends with "
        <> string.inspect(row.ended)
      }
  })
  // The rows that are no death row are as the baseline or better after the landing.
  list.each(measured, fn(row) {
    case list.contains(death_rows, row.key) {
      True -> Nil
      False -> {
        let assert Ok(before) =
          list.find(baseline, fn(before) { before.key == row.key })
          as { row.key <> " has a row in the committed baseline" }
        assert row.reached >= before.reached
          && row.after_landing >= before.after_landing
          as {
            row.key
            <> " is less far than the baseline: "
            <> int.to_string(row.reached)
            <> " checkpoints and "
            <> int.to_string(row.after_landing)
            <> " quests after the landing, the baseline "
            <> int.to_string(before.reached)
            <> " and "
            <> int.to_string(before.after_landing)
          }
      }
    }
  })
  // The baseline last: the checks above name the cause of a difference before this one lists it.
  let failures = bot_measure.compare(baseline:, measured:, rows:)
  assert failures == [] as { string.join(failures, "\n") }
  // What blocks the bots is what the baseline's rows block, kinds, rows and stops alike; the
  // gate above decides pass or fail, so a difference in the lines is named there first.
  assert blocked_lines
    == bot_measure.blocked_table(bot_measure.blocked_by(baseline))
    as "the blocked lines hold the baseline's kinds, rows blocked and stops, most rows first"
  // The refusals last: the baseline's difference is named before a refusal that has no kind or
  // a row whose checks could not be made.
  assert unreadable == []
    as {
      "the checks of the final log could not be made: "
      <> string.join(unreadable, "; ")
    }
  let assert Ok(_) = refused as "every refusal's client code names a kind"
  the_groups_hold_every_quest_once(accounts)
}
