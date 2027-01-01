//// The quest walk on a whole server: a server whose development chat commands are on and a
//// driven clock of its own, and the walker (`bots/quest_walk`) that makes a character for each
//// quest the client's tables let a player start, puts it beside the quest's giver, and plays the
//// quest. One server serves every quest of a run; each quest has an account and a character of
//// its own, so no quest starts from what an earlier one left.

import bots/bot_measure
import bots/fight_plan
import bots/game_client
import bots/quest_plan
import bots/quest_walk
import bots/quest_walk/expect.{type Expectation, type Plan}
import bots/quest_walk/gate.{type Line}
import bots/quest_walk/gear
import bots/route_bot/bot_state
import bots/row_data
import bots/silence
import bots/spell_sweep
import bots/tutorial_bot
import data/world/terrain_support
import genesis_prime
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/spline2
import genesis_prime/data/table/spline2_node
import genesis_prime/data/table/world
import genesis_prime/data/world/start_place
import genesis_prime/platform/game_settings.{type GameSettings, GameSettings}
import genesis_prime/platform/migration
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/root/content/terrain as content_terrain
import genesis_prime/root/server
import gleam/dict.{type Dict}
import gleam/function
import gleam/int
import gleam/list
import gleam/option
import gleam/set.{type Set}
import gleam/string
import pog
import support/character_support
import support/character_tables
import support/client_tables
import support/connection_rule_support
import support/database_support
import support/driven_time
import support/fixture_tables
import support/game_wire_support
import support/login_support
import support/planted_table
import tools/import_world_data

/// The planted world the committed baseline is walked on: the tutorial path's spawn rows and
/// every spawn row of the two landing worlds, 426 and 1387, the world database's own.
pub const fixture_folder = "test/fixture/world_data_bot_measure"

/// A server and its clock, with the creatures each world of the tables stands.
pub type World {
  World(
    started: login_support.Started,
    time: driven_time.Time,
    tables: table_store.Tables,
    spawned: Dict(Int, Set(Int)),
  )
}

/// The server on the client's tables and the world data in `folder`, its game connections
/// accepting the development chat commands, with the tutorial's content load (the scripts the
/// quests' objectives are played by).
pub fn start(folder folder: String) -> World {
  start_adding(folder:, add: fn(_) { Nil })
}

/// As `start`, with `add` run on the database after the planted spawn rows are imported and
/// before the content load reads them.
pub fn start_adding(
  folder folder: String,
  add add: fn(pog.Connection) -> Nil,
) -> World {
  let time = driven_time.new()
  let tables = client_tables.shared()
  let content = character_tables.content_tables()
  let started =
    login_support.start_with(
      time:,
      change: game_wire_support.with_world_data_added(
        folder:,
        content:,
        terrain: terrain_support.flat_reader(),
        add: fn(db) {
          leave_the_open_worlds_to_the_folder(db)
          add(db)
        },
        adjusted: adjusted_for_bots(tables:),
      ),
    )
  World(
    started:,
    time:,
    tables: with_splines(tables:),
    spawned: spawned_in(started:, content:),
  )
}

/// Takes the stands the migrations put in Worlds 22, 51 and 1061 out of the database, so a planted
/// world holds of it what its folder names: with one stand there the server also stands the givers
/// and the units of that world's quests, and the walk would be of another world with each such
/// migration.
fn leave_the_open_worlds_to_the_folder(db: pog.Connection) -> Nil {
  let assert Ok(_) =
    pog.query(
      "delete from content.spawn where world_id in (22, 51, 1061) and source_row is null",
    )
    |> pog.execute(db)
    as "the migrations' stands of the three worlds go"
  Nil
}

/// `tables` with the committed spline rows the server's content was loaded from, which the
/// bot reads a walking creature's route from. Only these two: the other content tables hold
/// the committed rows alone and would replace the client's whole ones.
fn with_splines(tables tables: table_store.Tables) -> table_store.Tables {
  let entries = [spline2.entry(), spline2_node.entry()]
  use folder <- planted_table.in_folder(
    list.map(entries, fn(entry) {
      fixture_tables.file(table_store.schema(entry))
    }),
  )
  let assert Ok(splines) = table_store.read_without_digest(folder:, entries:)
    as "the committed spline rows read"
  table_store.merge(tables:, more: splines)
}

/// The server over a whole world database in `folder` (the spawn files of Jim's world
/// database): the content load reads every table of the client and the real ground, as the
/// whole-data tests' content does (`world_content_support`), and the rest is `start`'s.
pub fn start_whole(folder folder: String) -> World {
  start_whole_with(folder:, add: fn(_) { Nil })
}

/// As `start_whole`, with `add` run on the database after the world database's spawn rows are
/// imported and before the content load reads them.
pub fn start_whole_with(
  folder folder: String,
  add add: fn(pog.Connection) -> Nil,
) -> World {
  start_whole_filled(
    recorded: genesis_prime.load_migrations(),
    fill: fn(db, _database) {
      let assert Ok(_) = import_world_data.import_spawns(db:, folder:)
        as "the world database imports"
      add(db)
    },
  )
}

/// As `start_whole`, over a database `fill` puts all its rows into beside the migrations': it
/// is given the database and its name, and the content load reads what it leaves. `recorded` is
/// what the database must have recorded then: the migrations, and the places where `fill`
/// applies them.
pub fn start_whole_filled(
  recorded recorded: List(migration.Migration),
  fill fill: fn(pog.Connection, String) -> Nil,
) -> World {
  let time = driven_time.new()
  let tables = client_tables.shared()
  let content = client_tables.every_table()
  let started =
    login_support.start_holding(
      time:,
      recorded:,
      change: game_wire_support.with_database_filled(
        fill:,
        recorded:,
        content:,
        terrain: content_terrain.folder_reader(terrain_support.real_folder()),
        adjusted: adjusted_for_bots(tables:),
      ),
    )
  World(
    started:,
    time:,
    // The bot reads what the server's content was loaded from: its routes' spline rows are
    // content rows, and `every_table` holds the client's whole tables.
    tables: table_store.merge(tables:, more: content),
    spawned: spawned_in(started:, content:),
  )
}

/// The settings a bot's server adds to the load's: the dev commands, and the client's whole
/// tables with the zone exits of the migration's rows, which `tables` holds none of.
fn adjusted_for_bots(
  tables tables: table_store.Tables,
) -> fn(server.Settings) -> server.Settings {
  game_wire_support.game_adjusted(
    tables:,
    tutorial: True,
    numbers: function.identity,
    game: with_dev_commands,
  )
}

fn with_dev_commands(held: GameSettings) -> GameSettings {
  GameSettings(..held, dev_commands: True)
}

/// The creatures each world of the content stands, for the worlds that stand any.
fn spawned_in(
  started started: login_support.Started,
  content content: table_store.Tables,
) -> Dict(Int, Set(Int)) {
  world.all(content)
  |> list.map(fn(row) {
    #(
      row.id,
      row_data.creatures_in(settings: started.settings, world_id: row.id),
    )
  })
  |> list.filter(fn(held) { !set.is_empty(held.1) })
  |> dict.from_list
}

/// Puts the items on the character before its entry, each in place of what it wears at that
/// bag index.
pub fn wear(
  pool pool: pog.Connection,
  character_id character_id: Int,
  worn worn: List(gear.Worn),
) -> Nil {
  let bag_indexes = list.map(worn, fn(worn) { worn.bag_index })
  let assert Ok(_) =
    pog.query(
      "delete from character_item where character_id = $1 and location = 0 and bag_index = any($2::int[])",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.parameter(pog.array(pog.int, bag_indexes))
    |> pog.execute(pool)
    as "the items the gear replaces are taken off"
  let assert Ok(_) =
    pog.query(
      "insert into character_item (character_id, item2_id, location, bag_index, stack_count) select $1, worn.item2_id, 0, worn.bag_index, 1 from unnest($2::int[], $3::int[]) as worn (item2_id, bag_index)",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.parameter(pog.array(
      pog.int,
      list.map(worn, fn(worn) { worn.item2_id }),
    ))
    |> pog.parameter(pog.array(pog.int, bag_indexes))
    |> pog.execute(pool)
    as "the gear is put on"
  Nil
}

/// The server stopped.
pub fn stop(world world: World) -> Nil {
  login_support.stop(world.started)
}

/// What the client's tables expect of each Quest2 row, against the creatures the server stands.
pub fn expectations(world world: World) -> List(Expectation) {
  expect.of_tables(tables: world.tables, spawned: world.spawned)
}

/// The way to one character of the world for each plan.
pub fn seat(world world: World) -> quest_walk.Seat {
  let settings = world.started.settings
  let rows = row_data.rows(tables: world.tables, settings:)
  let sources =
    row_data.sources(
      tables: world.tables,
      settings:,
      veteran_landing: veteran_landing(tables: world.tables),
    )
  quest_walk.Seat(play: fn(plan, prepare) {
    play(world:, rows:, sources:, plan:, prepare:)
  })
}

/// The place a Veteran of the Exile starts at, which the quest plan reads as the departure's
/// landing: a quest walked from the world itself never goes there.
fn veteran_landing(tables tables: table_store.Tables) -> start_place.Place {
  let assert Ok(race) = list.first(start_place.playable_races())
    as "the start places name a playable race"
  let assert Ok(place) =
    start_place.of(
      tables:,
      faction_id: bot_measure.exile_faction,
      race_id: race,
      start: start_place.Veteran,
    )
    as "the Exile has a Veteran start place"
  place
}

fn play(
  world world: World,
  rows rows: fight_plan.Rows,
  sources sources: quest_plan.Sources,
  plan plan: Plan,
  prepare prepare: fn(game_client.Game) -> Nil,
) -> Result(tutorial_bot.Played, tutorial_bot.Stuck) {
  let settings = world.started.settings
  let assert Ok(row) =
    expect.row_of(tables: world.tables, quest_id: plan.quest_id)
    as "the plan's quest has a Quest2 row"
  let places = row_data.places_in(settings:, world_id: plan.world_id)
  let assert Ok(spawns) = dict.get(world.spawned, plan.world_id)
    as "the plan's world is one the world stands creatures in"
  let #(x, y, z) = beside(places:, plan:)
  let #(game, character_id, _) =
    made_ready(
      world:,
      character: Character(
        number: plan.quest_id + 1,
        name: "Walker " <> string.capitalise(letters(of: plan.quest_id)),
        class_id: plan.class_id,
        path: option.unwrap(plan.path, 2),
        level: int.max(plan.level, 1),
        faction_id: plan.faction_id,
        race_id: race_of(plan:),
        world_id: plan.world_id,
        world_zone_id: row.world_zone_id,
        position: #(x +. 3.0, y, z),
      ),
    )
  game_wire_support.send_play(game:, character_id:)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: game_client.entry_ended)
  let played =
    tutorial_bot.play_quest(
      game:,
      have:,
      entry:,
      env: env(
        world:,
        rows:,
        sources:,
        spawns:,
        places:,
        settled: fn(unit_id) {
          character_support.creature_settled(
            settings:,
            world_id: plan.world_id,
            unit_id:,
          )
        },
        heard: fn(_, _) { Nil },
      ),
      start_zone: row.world_zone_id,
      row:,
      prepare:,
      until: fn(log) {
        quest_plan.state_of(log:, quest_id: plan.quest_id)
        == option.Some(quest_plan.Completed)
      },
    )
  game_client.close(game:)
  played
}

/// A character to be made ready: what it is, and where in which world it stands.
pub type Character {
  Character(
    number: Int,
    name: String,
    class_id: Int,
    path: Int,
    level: Int,
    faction_id: Int,
    race_id: Int,
    world_id: Int,
    world_zone_id: Int,
    position: #(Float, Float, Float),
  )
}

/// A new character as described, with the gear of its level on: its connection, not yet in the
/// world, its character id and the gear.
pub fn made_ready(
  world world: World,
  character character: Character,
) -> #(game_client.Game, Int, List(gear.Worn)) {
  let started = world.started
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character_id) =
    game_wire_support.new_player_of_path(
      started:,
      number: character.number,
      character_name: character.name,
      class_id: character.class_id,
      path: character.path,
      level: character.level,
      guid_of: connection_rule_support.wide_guid,
    )
  let assert Ok(_) =
    pog.query(
      "update character set faction_id = $2, race_id = $3 where character_id = $1",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.parameter(pog.int(character.faction_id))
    |> pog.parameter(pog.int(character.race_id))
    |> pog.execute(pool)
    as "the character is of the faction and race asked"
  character_support.move_to(
    pool:,
    character_id:,
    world_id: character.world_id,
    world_zone_id: character.world_zone_id,
    position: character.position,
  )
  let worn =
    gear.chosen(
      tables: world.tables,
      class_id: character.class_id,
      race_id: character.race_id,
      faction_id: character.faction_id,
      level: character.level,
    )
  wear(pool:, character_id:, worn:)
  #(game, character_id, worn)
}

/// How a bot plays on this server: on its driven clock, deciding from what the server has
/// written once its processes took all they were sent.
pub fn env(
  world world: World,
  rows rows: fight_plan.Rows,
  sources sources: quest_plan.Sources,
  spawns spawns: Set(Int),
  places places: Dict(Int, List(#(Float, Float, Float))),
  settled settled: fn(Int) -> Nil,
  heard heard: fn(List(Frame), List(quest_plan.Aside)) -> Nil,
) -> bot_state.Env {
  let time = world.time
  bot_state.Env(
    advance: fn(ms) { driven_time.advance(time:, ms:) },
    now: fn() { driven_time.now(time:).monotonic_ms },
    rows:,
    settled:,
    reading: fn(game, have) {
      game_wire_support.read_settled(time:, game:, have:)
    },
    spawns: option.Some(spawns),
    places:,
    sources:,
    silence: silence.Final,
    heard:,
    respawn_waited: fn(_, _) { Nil },
    told: fn(_) { Nil },
  )
}

/// The number as the letters a character name allows (the name rule refuses a digit): base 26,
/// `a` for 0.
fn letters(of number: Int) -> String {
  let digit = string.slice("abcdefghijklmnopqrstuvwxyz", number % 26, 1)
  case number < 26 {
    True -> digit
    False -> letters(of: number / 26) <> digit
  }
}

/// The race the character is: the one the quest asks, else Granok (3, an Exile race) or Draken
/// (5, a Dominion race), the first race of its faction besides the one both factions share
/// (`start_place`'s race lists).
fn race_of(plan plan: Plan) -> Int {
  case plan.race_id, plan.faction_id == bot_measure.exile_faction {
    0, True -> 3
    0, False -> 5
    race, _ -> race
  }
}

/// Where the first creature that begins the quest stands in the plan's world: the quest's
/// giver, or for a quest that completes untaken its receiver.
fn beside(
  places places: Dict(Int, List(#(Float, Float, Float))),
  plan plan: Plan,
) -> #(Float, Float, Float) {
  let creatures = case plan.start {
    expect.Accepts -> plan.givers
    expect.TurnsInUntaken -> plan.receivers
  }
  let assert Ok(place) =
    list.find_map(creatures, fn(creature_id) {
      case dict.get(places, creature_id) {
        Ok([first, ..]) -> Ok(first)
        _ -> Error(Nil)
      }
    })
    as "a creature that begins the quest stands in the plan's world"
  place
}

/// The lines of the quests, one for each expectation, on a server of their own.
pub fn lines_of(
  folder folder: String,
  chosen chosen: fn(List(Expectation)) -> List(Expectation),
) -> List(Line) {
  let world = start(folder:)
  let lines =
    quest_walk.walk_all(
      seat: seat(world:),
      expectations: chosen(expectations(world:)),
      prepare: quest_walk.by_chat,
    )
  stop(world:)
  lines
}

/// The walk of every quest on the fixture world, made once for the run: its lines and the
/// wall time it took in milliseconds.
pub fn fixture_run() -> #(List(Line), Int) {
  database_support.once("quest_walk_fixture_run", fn() {
    spell_sweep.timed(fn() {
      lines_of(folder: fixture_folder, chosen: function.identity)
    })
  })
}

/// Stands Northern Wilds' exit (Creature2 27196) at the marker of quest 3963's objective 5201
/// (WorldLocation2 45401), as a stored row, for a world whose planted spawn files do not hold
/// it.
pub fn stand_the_northern_wilds_exit(db: pog.Connection) -> Nil {
  let sql =
    "insert into spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id) values ('server_choice', 10, 27196, 426, 0, 4518.0458984375, -694.8516845703125, -5164.07421875, 0, 0, 0, 26276, 0, 219, 219, 0, 0)"
  let assert Ok(_) = pog.query(sql) |> pog.execute(db) as sql
  Nil
}
