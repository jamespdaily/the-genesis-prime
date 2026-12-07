//// The bot measure on the whole server: a bot of each of the twelve class-and-faction
//// rows plays the tutorial script on a server and clock of its own, then goes on past the
//// landing through its starting zone's quests, and the table of how far each got (the
//// checkpoints, then level, last quest and quests finished after the landing) is held to the
//// committed baseline. The Exile Medic plays the script to the Northern Wilds landing. The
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
import bots/tutorial_bot
import genesis_prime/character/character_state
import genesis_prime/data/message/create_character_result
import genesis_prime/data/message/create_result
import genesis_prime/data/message/enter_world
import genesis_prime/data/message/float32
import genesis_prime/data/message/quest_objective_progress.{
  QuestObjectiveProgress,
}
import genesis_prime/data/message/quest_state.{QuestState}
import genesis_prime/data/table/character_creation as creation_table
import genesis_prime/data/table/id.{
  type Creature2Id, CharacterCreationId, ClassId,
}
import genesis_prime/data/table/quest2
import genesis_prime/data/world/start_place
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{AccountId}
import genesis_prime/root/content/spawn as content_spawn
import genesis_prime/shared/player/place_save
import genesis_prime/shared/player/top_zone
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/quest/quest_row
import gleam/bool
import gleam/dict
import gleam/dynamic/decode
import gleam/float
import gleam/int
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

/// The planted world the measure runs on: the training path and the two landing worlds.
const world_folder = "test/fixture/world_data_bot_measure"

/// The committed baseline the measure is held to.
const baseline_file = "test/fixture/bot_measure/baseline.tsv"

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

/// The Creature2 ids of the spawns the server loaded in a world: its creatures and its
/// static objects, the rows of the file and the creatures the server places for a quest
/// objective.
fn loaded_creatures(
  started started: login_support.Started,
  world_id world_id: Int,
) -> Set(Int) {
  let world = content_spawn.world(key: started.settings.world.spawns, world_id:)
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

/// Where the spawns the server loaded in a world stand, by creature: the places of its
/// creatures and of its static objects.
fn spawn_places(
  started started: login_support.Started,
  world_id world_id: Int,
) -> dict.Dict(Int, List(#(Float, Float, Float))) {
  let world = content_spawn.world(key: started.settings.world.spawns, world_id:)
  let standing = fn(creature_id: Creature2Id, place) {
    #(creature_id.value, [
      #(start_place.x(place), start_place.y(place), start_place.z(place)),
    ])
  }
  list.append(
    list.map(dict.values(world.by_id), fn(spawn) {
      standing(spawn.creature_id, spawn.place)
    }),
    list.map(dict.values(world.objects), fn(object) {
      standing(object.creature_id, object.place)
    }),
  )
  |> list.fold(dict.new(), fn(places, entry) {
    dict.upsert(places, entry.0, fn(held) {
      list.append(option.unwrap(held, []), entry.1)
    })
  })
}

/// Runs one row's bot on a server of its own and a clock of its own, and gives what it
/// measured and where each Quest2 quest stands to its final log. A step the bot cannot tell from
/// a stop fails the test, and so does a final log whose checks cannot be made.
fn run_row(
  row row: bot_measure.Row,
) -> #(bot_measure.Measured, quest_plan.Refusals) {
  use tables <- on_rows_with_turrets_that_never_deflect()
  let time = driven_time.new()
  let started = world_on(folder: world_folder, tables:, time:, tutorial: True)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, created, entry, have) = enter_the_tutorial(started, row:)
  let loaded = loaded_creatures(started:, world_id: 3460)
  let assert Ok(creation) =
    creation_table.get(tables:, id: CharacterCreationId(row.creation_id))
    as "the tables hold the CharacterCreation row"
  let landing =
    tutorial_bot_support.veteran_landing_of(
      tables:,
      creation_id: row.creation_id,
    )
  let in_the_landing_world =
    loaded_creatures(started:, world_id: start_place.world_id(landing))
  assert set.contains(loaded, 73_492) && set.contains(loaded, 73_567)
    as "Creature2 73492 and 73567, 10518's last slay, have no row in spawn.tsv and the server places them for the objective: the loaded spawns hold them, the file does not"
  let sources =
    quest_plan.Sources(
      ..game_wire_support.quest_sources(
        tables:,
        settings: started.settings,
        veteran_landing: landing,
      ),
      zone_family: Some(quest_plan.Family(
        zones: top_zone.chain_or_zone(
          tables:,
          world_zone_id: start_place.world_zone_id(landing),
        ),
        spawned: in_the_landing_world,
        player: prerequisite.player_of(
          tables:,
          race_id: creation_table.race_id(creation),
          class_id: ClassId(row.class_id),
          path: 1,
          gender: creation.sex,
          world_id: start_place.world_id(landing),
          zone: start_place.world_zone_id(landing),
          level: 1,
        ),
        factions: prerequisite.Factions(
          current: row.faction_id,
          base: row.faction_id,
        ),
        item_proficiencies: character_state.item_proficiencies(
          tables:,
          class_id: ClassId(row.class_id),
        ),
      )),
    )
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
        spawns: Some(set.union(loaded, in_the_landing_world)),
        places: spawn_places(started:, world_id: start_place.world_id(landing)),
        sources:,
      ),
      route_start: bot_measure.route_of(row.faction_id).first_quest,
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
  let refusals = case played.refusals {
    Ok(refusals) -> refusals
    Error(reason) ->
      panic as {
        row.key
        <> ": the checks of the final log could not be made: "
        <> quest_plan.describe(reason:)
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
      stood_in: fn(quest_id) { quest_plan.stood_in(sources:, quest_id:) },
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
  #(measured, refusals)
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
  assert table_rows == 515 as "the Quest2 fixture has 515 rows"
  list.each(accounts, fn(account) {
    let #(key, refusals) = account
    assert list.length(refusals.outside)
      + list.length(refusals.held)
      + list.length(refusals.refused)
      + list.length(refusals.offered)
      == table_rows
      as {
        key
        <> ": its outside, held, refused and offered quests are the 515 rows"
      }
  })
}

/// The quests a row's final log refuses with this client code.
fn refused_with_code(
  refusals refusals: quest_plan.Refusals,
  code code: Int,
) -> List(Int) {
  list.filter_map(refusals.refused, fn(refusal) {
    case refusal {
      quest_plan.Declined(quest_id:, code: refused_code)
        if refused_code == code
      -> Ok(quest_id)
      _ -> Error(Nil)
    }
  })
}

/// A Dominion row that ends at level 3 (Warrior and Stalker, where the others end at 4) is
/// refused one quest with code 3, the level too low, which the other four Dominion rows are
/// refused with code 12, the prerequisite unmet: the check list runs the level check (0x42)
/// before the prerequisite check (0x400). No Exile row, which ends at level 4 or more, is
/// refused any quest for its level.
fn the_level_decides_the_dominion_refusal(
  runs: List(#(bot_measure.Measured, quest_plan.Refusals)),
) -> Nil {
  let level_low = fn(run: #(bot_measure.Measured, quest_plan.Refusals)) {
    refused_with_code(refusals: run.1, code: 3)
  }
  let #(dominion, exile) =
    list.partition(runs, fn(run) {
      string.ends_with({ run.0 }.key, " Dominion")
    })
  list.each(exile, fn(run) {
    assert level_low(run) == []
      as {
        { run.0 }.key
        <> " ends at level "
        <> int.to_string({ run.0 }.level)
        <> ": no quest is refused for its level"
      }
  })
  let #(at_level_3, higher) =
    list.partition(dominion, fn(run) { { run.0 }.level == 3 })
  assert list.map(at_level_3, fn(run) { { run.0 }.key })
    == ["Warrior Dominion", "Stalker Dominion"]
    as "Warrior and Stalker Dominion are the Dominion rows that end at level 3"
  let assert Ok(quests) =
    list.try_map(at_level_3, fn(run) {
      case level_low(run) {
        [quest] -> Ok(quest)
        _ -> Error(Nil)
      }
    })
    as "each level 3 Dominion row is refused one quest with code 3"
  let assert [quest, other] = quests
  assert quest == other as "the same quest in both"
  assert list.length(higher) == 4 as "four Dominion rows end higher"
  list.each(higher, fn(run) {
    assert level_low(run) == []
      as { { run.0 }.key <> ": no quest is refused for its level" }
    assert list.contains(refused_with_code(refusals: run.1, code: 12), quest)
      as {
        { run.0 }.key
        <> ": the quest the level 3 rows are refused for their level is refused with code 12"
      }
  })
}

pub fn twelve_bots_on_fresh_servers_match_the_baseline_and_the_medic_reaches_the_landing_test() -> Nil {
  use <- owned_test.run(900_000)
  use <- unitest.tag("bot_measure")
  let rows = bot_measure.rows(creation_table.all(fixture_tables.shared()))
  let runs =
    list.map(rows, fn(row) {
      let began = timestamp.system_time()
      let run = run_row(row)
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
      run
    })
  let measured = list.map(runs, fn(run) { run.0 })
  // The check's summary prints each line that starts with `bot_measure `.
  let assert Ok(table) = bot_measure.table(measured)
    as "no quest set aside holds words the table cannot print"
  list.each(string.split(table, "\n"), fn(line) {
    io.println("bot_measure table\t" <> line)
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
    io.println("bot_measure blocked\t" <> line)
  })
  // Why the zone's other quests are not offered follows: a line for each kind of refusal of the
  // final logs, most rows first, then each row's count of the quests outside the starting
  // zone's family.
  let accounts = list.map(runs, fn(run) { #({ run.0 }.key, run.1) })
  let assert Ok(refused) = bot_measure.refused_by(accounts)
    as "every refusal's client code names a kind"
  list.each(bot_measure.refused_table(refused), fn(line) {
    assert line != "" && !string.contains(line, "\n")
      as { "a refused line is one line: " <> string.inspect(line) }
    io.println("bot_measure refused\t" <> line)
  })
  the_groups_hold_every_quest_once(accounts)
  the_level_decides_the_dominion_refusal(runs)
  let assert Ok(text) = simplifile.read(baseline_file)
    as "the committed baseline is readable"
  let assert Ok(baseline) = bot_measure.parse_baseline(text)
    as "the committed baseline parses"
  list.each(["Medic Exile", "Medic Dominion"], fn(key) {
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
  // creature (Creature2 12484) has no spawn row in this world data. It sets aside 3487 at
  // slot 0, an objective of type 10 the bot has no action for. It sets aside 3781 (slot 0, a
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
        let assert [type_10] = sets_aside(3487)
          as { row.key <> " sets aside quest 3487 once" }
        assert type_10.slot == Some(0)
          && string.contains(type_10.reason, "type 10")
          as {
            row.key
            <> " sets aside 3487 at slot 0, a type 10 objective: "
            <> type_10.reason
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
  list.each(death_rows, fn(key) {
    let assert Ok(row) = list.find(measured, fn(row) { row.key == key })
      as { key <> " is among the twelve rows" }
    assert row.after_landing > 1 || stopped_with(row, " times on quest ")
      as {
        key
        <> " finishes "
        <> int.to_string(row.after_landing)
        <> " quest(s) after the landing and ends with "
        <> string.inspect(row.ended)
      }
  })
  // The other seven rows are as the baseline or better after the landing.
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
}
