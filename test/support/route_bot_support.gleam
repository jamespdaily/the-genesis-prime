//// Plays one route of a new or a made-ready character on a whole server: it makes the
//// character, loads what each leg needs and answers each turn of `tutorial_bot.play_route` by
//// `route_bot`'s rule, telling what the report is gathered from.
////
//// ```
//// Play ─▶ a new character, or one made ready at a leg
////      ─▶ play_route ─ turn(Standing) ─▶ Facts ─▶ route_bot.next ─▶ Turn
////                    ─ heard(frames) ──────────────────────────────▶ tell(Heard)
//// ```
////
//// The callbacks all run in the process that plays, so what one leaves for another (the
//// world the bot is in, its leg, the leg it was sent on to and why the rule stopped) is the
//// one message of a subject of that process. The leg is the one held until the bot arrives
//// in the next, by a ride, a move or its exit.

import bots/bot_frames
import bots/bot_measure
import bots/game_client
import bots/quest_plan
import bots/route_bot.{type Leg}
import bots/route_bot/bot_state
import bots/route_bot/doors
import bots/route_bot/report
import bots/row_data
import bots/tutorial_bot
import genesis_prime
import genesis_prime/data/message/create_result
import genesis_prime/data/message/enter_world
import genesis_prime/data/table/character_creation as creation_table
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  CharacterCreationId, Quest2Id, TaxiNodeId, WorldLocation2Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import genesis_prime/data/table/taxi_node
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/cave_pads
import genesis_prime/data/world/start_place
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/runtime
import genesis_prime/platform/store/store.{AccountId}
import genesis_prime/root/content/spawn as content_spawn
import genesis_prime/shared/creature/creature_quest
import genesis_prime/shared/player/top_zone
import gleam/bool
import gleam/dict.{type Dict}
import gleam/erlang/process.{type Subject}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}
import pog
import simplifile
import support/already_there
import support/character_support
import support/client_tables
import support/connection_rule_support
import support/content_support
import support/database_support
import support/game_wire_support
import support/login_support
import support/quest_walk_support.{type World}
import tools/import_retail_drops
import tools/import_retail_giver
import tools/import_retail_record
import tools/import_retail_vendors
import tools/import_world_data

/// What to play: the character's CharacterCreation row and name, the leg and level it is made
/// ready at (none for one played from its creation), the leg after each leg, and the bounds.
pub type Play {
  Play(
    creation_id: Int,
    name: String,
    prepared: Option(#(route_bot.Leg, Int)),
    onward: fn(route_bot.Leg) -> Option(route_bot.Leg),
    limits: route_bot.Limits,
    /// Quests marked done before the start, a stand-in for playing them.
    done: List(Int),
    /// The quests the run takes up, none for every quest.
    only: Option(Set(Int)),
  )
}

/// A character in the world, ready for `play_route`.
type Entered {
  Entered(
    game: game_client.Game,
    have: BitArray,
    entry: List(Frame),
    first: Leg,
    begin: tutorial_bot.Begin,
    start_zone: Int,
    spawns: Set(Int),
    places: Dict(Int, List(#(Float, Float, Float))),
  )
}

/// What one callback of the route leaves for the next: the world the bot is in, its leg,
/// the area it went into through a door, the leg it was sent on to (with what the report
/// says of the leaving, for a leg with an exit), what the leg's exit was at the last turn,
/// and why the rule stopped.
type Now {
  Now(
    world_id: Int,
    leg: Leg,
    away: Option(doors.Area),
    sent: Option(#(Leg, Option(report.ZoneLeft))),
    exit: Option(report.Unused),
    reason: Option(route_bot.Reason),
  )
}

/// Everything a turn reads that does not change.
type Route {
  Route(
    world: World,
    play: Play,
    creation: creation_table.CharacterCreation,
    sources: quest_plan.Sources,
    family: quest_plan.Family,
    tell: fn(report.Note) -> Nil,
    stood: fn(bot_state.Standing) -> Nil,
    started_ms: Int,
    now: Subject(Now),
  )
}

/// A server on the world a play server holds (`fill_world`), with the lines of what it holds.
pub fn start_world(
  folder folder: String,
  record record: Result(String, Nil),
) -> #(World, List(String)) {
  let held = process.new_subject()
  let world =
    quest_walk_support.start_whole_filled(
      recorded: list.append(
        genesis_prime.load_migrations(),
        genesis_prime.load_places(),
      ),
      fill: fn(db, database) {
        process.send(
          held,
          fill_world(db:, database:, world_data: folder, record:, arguments: []),
        )
      },
    )
  let assert [held] =
    already_there.drained(
      from: held,
      because: "the server's start fills its database in this process before it returns",
    )
  #(world, held)
}

/// Puts into `db`, a database of the migrations alone called `database`, all a play server's
/// holds beside them, in the play server's order, and gives one line for each source with its
/// count of rows and the time it took:
///
/// ```
/// place files ─▶ world database's rows ─▶ givers ─▶ attacks ─▶ drops ─▶ vendors
///                (`world_data`)           └──── the retail record in `record` ────┘
/// ```
///
/// Each import is its tool's own (`tools/import_retail_*`), run with `arguments`: none for a
/// play server's, and a planted record, smaller than what the migrations hold of it, takes
/// `--accept-smaller-read`. `record` is the folder
/// `GENESIS_JABBITHOLE_DIR` names; without its `npcs.jsonl` no import runs and a line says so.
/// An import that refuses panics with its words.
pub fn fill_world(
  db db: pog.Connection,
  database database: String,
  world_data folder: String,
  record record: Result(String, Nil),
  arguments arguments: List(String),
) -> List(String) {
  let places =
    source_line(
      database:,
      source: "place files",
      count: "select count(*)from spawn where place <> ''",
      put: fn() {
        database_support.apply_places(
          with: database_support.settings(),
          database:,
        )
      },
    )
  // Before the world database's rows and the imports, every row of no place is a migration's.
  let migrations =
    source_line(
      database:,
      source: "migrations",
      count: "select count(*)from spawn where place = ''",
      put: fn() { Nil },
    )
  let world_database =
    source_line(
      database:,
      source: "world database",
      count: "select count(*)from spawn where source = 'world_database'",
      put: fn() {
        let assert Ok(_) = import_world_data.import_spawns(db:, folder:)
          as "the world database imports"
        Nil
      },
    )
  let retail = case record {
    Ok(record) ->
      case simplifile.is_file(record <> "/npcs.jsonl") {
        Ok(True) -> imported(db:, database:, record:, arguments:)
        _ -> [no_record]
      }
    Error(Nil) -> [no_record]
  }
  [places, migrations, world_database, ..retail]
}

const no_record =
  "no retail record (GENESIS_JABBITHOLE_DIR holds no npcs.jsonl), so no quest giver, attack, drop list or vendor of it"

/// The four imports of the retail record, each over the rows of those before it.
fn imported(
  db db: pog.Connection,
  database database: String,
  record folder: String,
  arguments arguments: List(String),
) -> List(String) {
  let tables = client_tables.every_table()
  let line = fn(source, count, run: fn() -> Result(String, String)) {
    source_line(database:, source:, count:, put: fn() {
      case run() {
        Ok(_report) -> Nil
        Error(words) ->
          panic as { "the import of the " <> source <> " refused: " <> words }
      }
    })
  }
  // One `let` each, so the imports run in this order.
  let givers =
    line(
      "retail quest givers",
      "select count(*)from spawn where source = 'retail_record' and import_id is not null and retired_by_import is null",
      fn() {
        import_retail_giver.import_over(db:, folder:, tables:, arguments:)
        |> result.map_error(import_retail_giver.describe)
      },
    )
  let attacks =
    line(
      "retail attacks",
      "select ((select count(*) from creature_auto_attack where import_id is not null and retired_by_import is null) + (select count(*) from creature_special where import_id is not null and retired_by_import is null))",
      fn() {
        import_retail_record.import_over(db:, folder:, tables:, arguments:)
        |> result.map_error(import_retail_record.describe)
      },
    )
  let drops =
    line(
      "retail drop lists",
      "select count(*)from creature_drop_list where import_id is not null and retired_by_import is null",
      fn() {
        import_retail_drops.import_over(db:, folder:, tables:, arguments:)
        |> result.map_error(import_retail_drops.describe)
      },
    )
  let vendors =
    line(
      "retail vendors",
      "select count(*)from vendor where source = 'retail_record'",
      fn() {
        import_retail_vendors.import_over(db:, folder:, tables:, arguments:)
        |> result.map_error(import_retail_vendors.describe)
      },
    )
  [givers, attacks, drops, vendors]
}

/// Puts a source's rows in and gives its line: the rows `count` finds afterwards and the time.
fn source_line(
  database database: String,
  source source: String,
  count count: String,
  put put: fn() -> Nil,
) -> String {
  let started = runtime.monotonic_ms()
  put()
  let took = runtime.monotonic_ms() - started
  source
  <> ": "
  <> int.to_string(content_support.count(database:, sql: count))
  <> " rows ("
  <> int.to_string(took)
  <> " ms)"
}

/// Plays the route on the world. `tell` is told what the report is gathered from, and `stood`
/// where the bot stands at each turn.
pub fn play(
  world world: World,
  play play: Play,
  tell tell: fn(report.Note) -> Nil,
  stood stood: fn(bot_state.Standing) -> Nil,
) -> report.Ending {
  let started_ms = runtime.monotonic_ms()
  let settings = world.started.settings
  let assert Ok(creation) =
    creation_table.get(
      tables: world.tables,
      id: CharacterCreationId(play.creation_id),
    )
    as "the CharacterCreation row is in the tables"
  let row =
    bot_measure.Row(
      key: play.name,
      creation_id: play.creation_id,
      class_id: creation.class_id,
      faction_id: creation.faction_id,
    )
  let assert Ok(setup) = row_data.setup(tables: world.tables, settings:, row:)
    as "the tables hold the creation's start"
  let assert Some(family) = setup.sources.zone_family
    as "a creation's setup has the landing's family"
  let route =
    Route(
      world:,
      play:,
      creation:,
      sources: quest_plan.Sources(
        ..setup.sources,
        doors: doors_of(
          world,
          side: creation.faction_id,
          pads: setup.sources.teleporters,
        ),
        only: play.only,
      ),
      family:,
      tell:,
      stood:,
      started_ms:,
      now: process.new_subject(),
    )
  let entered = case play.prepared {
    None -> created(route:, row:, setup:)
    Some(#(leg, level)) -> prepared(route:, leg:, level:)
  }
  process.send(
    route.now,
    Now(
      world_id: 0,
      leg: entered.first,
      away: None,
      sent: None,
      exit: None,
      reason: None,
    ),
  )
  // The world the character entered in: the tutorial's for one played from its creation.
  arrived(route.now, entered.entry)
  let played =
    tutorial_bot.play_route(
      game: entered.game,
      have: entered.have,
      entry: entered.entry,
      env: bot_state.Env(
        ..quest_walk_support.env(
          world:,
          rows: row_data.rows(tables: world.tables, settings:),
          sources: leg_sources(route, entered.first),
          spawns: entered.spawns,
          places: entered.places,
          settled: fn(unit_id) {
            character_support.creature_settled(
              settings:,
              world_id: held(route.now).world_id,
              unit_id:,
            )
          },
          heard: fn(frames, aside) {
            arrived(route.now, frames)
            tell(report.Heard(frames:, aside:))
          },
        ),
        respawn_waited: fn(creature_ids, ms) {
          tell(report.Waited(creature_ids:, ms:))
        },
        told: fn(told) { tell(note(told)) },
      ),
      start_zone: entered.start_zone,
      begin: entered.begin,
      route: bot_state.Route(
        turn: fn(standing) { turn(route, standing) },
        moved: fn(world_id, at) { moved(route, world_id, at) },
        left: fn(refusals, aside) { left(route, refusals, aside) },
      ),
    )
  game_client.close(game: entered.game)
  ended(route, played)
}

/// The report's note of what the bot told.
pub fn note(told: bot_state.Told) -> report.Note {
  case told {
    bot_state.Fell(died:, level:, strikers:) ->
      report.Fell(died:, level:, strikers:)
    bot_state.LeftAlone(creature_id:, why:) ->
      report.LeftAlone(creature_id:, why:)
    bot_state.Telegraph(spell4_id:, came:) ->
      report.Telegraph(spell4_id:, came:)
    bot_state.Fought(ms:, dealt:, taken:) -> report.Fought(ms:, dealt:, taken:)
    bot_state.PassedOver(creature_id:, level:) ->
      report.PassedOver(creature_id:, level:)
    bot_state.Equipped(item2_id:, refused:) ->
      report.Equipped(item2_id:, refused:)
    bot_state.KitSaved(level:, kit:) -> report.KitSaved(level:, kit:)
  }
}

/// What a fight's character wears: the Novice set of its creation, or the gear of its level, as
/// a prepared leg's character does.
pub type Outfit {
  NoviceSet
  LevelGear
}

/// One fight of a route bot: a character of the CharacterCreation row in its outfit, its level
/// typed and put at the place, which hunts the creature once. `number` names its account, 1 for
/// jim's.
pub type Fight {
  Fight(
    number: Int,
    name: String,
    creation_id: Int,
    outfit: Outfit,
    level: Int,
    world_id: Int,
    world_zone_id: Int,
    position: #(Float, Float, Float),
    creature: Int,
  )
}

/// What a fight left: the bot's unit, every frame it read and how the run ended.
pub type Fought {
  Fought(
    own: Int,
    frames: List(Frame),
    played: Result(tutorial_bot.Played, tutorial_bot.Stuck),
  )
}

/// Plays the fight through `tutorial_bot.play_route`, so the bot plays as on a route.
pub fn fight(world world: World, fight fight: Fight) -> Fought {
  fight_with(world:, fight:, changed: fn(env) { env })
}

/// The same fight with the bot's environment changed: what the bot reads and does is the
/// caller's to alter, and the server is as it is.
pub fn fight_with(
  world world: World,
  fight fight: Fight,
  changed changed: fn(bot_state.Env) -> bot_state.Env,
) -> Fought {
  played_once(
    world:,
    fight:,
    holding: fn(_, _) { Nil },
    told: [],
    first: bot_state.HuntOne(creatures: [fight.creature]),
    changed:,
  )
}

/// `fight_with` for a character that `holding` gives more to before its entry, whose route
/// takes the one turn `first` and ends. `told` is heard after the entry's own frames.
pub fn played_once(
  world world: World,
  fight fight: Fight,
  holding holding: fn(pog.Connection, Int) -> Nil,
  told told: List(Frame),
  first first: bot_state.Turn,
  changed changed: fn(bot_state.Env) -> bot_state.Env,
) -> Fought {
  let started = world.started
  let settings = started.settings
  let assert Ok(creation) =
    creation_table.get(
      tables: world.tables,
      id: CharacterCreationId(fight.creation_id),
    )
    as "the CharacterCreation row is in the tables"
  let row =
    bot_measure.Row(
      key: fight.name,
      creation_id: fight.creation_id,
      class_id: creation.class_id,
      faction_id: creation.faction_id,
    )
  let assert Ok(setup) = row_data.setup(tables: world.tables, settings:, row:)
    as "the tables hold the creation's start"
  let pool = pog.named_connection(settings.pool.pool_name)
  let #(game, character_id) = case fight.outfit {
    NoviceSet -> novice(world:, fight:, creation:, pool:)
    LevelGear -> {
      let #(game, character_id, _) =
        quest_walk_support.made_ready(
          world:,
          character: quest_walk_support.Character(
            number: fight.number,
            name: fight.name,
            class_id: creation.class_id,
            path: 1,
            level: fight.level,
            faction_id: creation.faction_id,
            race_id: creation.race_id,
            world_id: fight.world_id,
            world_zone_id: fight.world_zone_id,
            position: fight.position,
          ),
        )
      #(game, character_id)
    }
  }
  holding(pool, character_id)
  game_wire_support.send_play(game:, character_id:)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: game_client.entry_ended)
  let entry = list.append(entry, told)
  let heard = process.new_subject()
  let turned = process.new_subject()
  let played =
    tutorial_bot.play_route(
      game:,
      have:,
      entry:,
      env: changed(
        quest_walk_support.env(
          world:,
          rows: row_data.rows(tables: world.tables, settings:),
          sources: setup.sources,
          spawns: spawned(world, fight.world_id),
          places: places(world, fight.world_id),
          settled: fn(unit_id) {
            character_support.creature_settled(
              settings:,
              world_id: fight.world_id,
              unit_id:,
            )
          },
          heard: fn(frames, _) { process.send(heard, frames) },
        ),
      ),
      start_zone: fight.world_zone_id,
      begin: tutorial_bot.Prepared(level: fight.level),
      route: bot_state.Route(
        turn: fn(_) {
          case
            already_there.drained(
              from: turned,
              because: "this process took the turns it sent",
            )
          {
            [] -> {
              process.send(turned, Nil)
              first
            }
            [_, ..] -> {
              process.send(turned, Nil)
              bot_state.EndRoute
            }
          }
        },
        moved: fn(_, _) { None },
        left: fn(_, _) { Nil },
      ),
    )
  game_client.close(game:)
  Fought(
    own: game_client.unit_create_player_in(frames: entry).unit_id,
    frames: already_there.drained(
      from: heard,
      because: "the run's own process told each read it took",
    )
      |> list.flatten,
    played:,
  )
}

/// A new character made by the create request with its Novice set, its level typed and moved to
/// the fight's place: its connection, not yet in the world, and its character id.
fn novice(
  world world: World,
  fight fight: Fight,
  creation creation: creation_table.CharacterCreation,
  pool pool: pog.Connection,
) -> #(game_client.Game, Int) {
  let started = world.started
  let account = case fight.number {
    1 -> login_support.insert_jim(started)
    number ->
      login_support.insert_other(
        started:,
        login_name: "player" <> int.to_string(number),
        game_account_id: connection_rule_support.wide_guid(0x20 + number),
      )
  }
  let game =
    game_wire_support.in_select(
      started:,
      port: login_support.ports(started).game_port,
      account: AccountId(account),
    )
  game_client.send_create(
    game:,
    body: character_support.create_request_of_row(
      fight.name,
      creation_id: creation.id,
      // A look of no label, as `created` asks it.
      labels: [],
      values: [],
    ),
  )
  let made = game_wire_support.created_result(game)
  assert made.result == create_result.CreateOk
    as "opcode.0xdc: a valid request is created"
  let assert Ok(_) =
    pog.query("update character set level = $2 where character_id = $1")
    |> pog.parameter(pog.int(made.character_id))
    |> pog.parameter(pog.int(fight.level))
    |> pog.execute(pool)
    as "the character is of the level asked"
  character_support.move_to(
    pool:,
    character_id: made.character_id,
    world_id: fight.world_id,
    world_zone_id: fight.world_zone_id,
    position: fight.position,
  )
  #(game, made.character_id)
}

/// How the run ended, with the last leg's quests told.
fn ended(
  route: Route,
  played: Result(tutorial_bot.Played, tutorial_bot.Stuck),
) -> report.Ending {
  let now = held(route.now)
  case now.exit {
    Some(exit) ->
      route.tell(report.StartZone(now.leg.zone, report.NotLeft(exit:)))
    None -> Nil
  }
  case played {
    Error(stuck) -> report.Stuck(words: tutorial_bot.describe_stuck(stuck:))
    Ok(played) -> {
      let now = held(route.now)
      route.tell(report.LegEnded(
        zone: now.leg.zone,
        moved_on: False,
        refusals: played.refusals,
        aside: played.aside,
      ))
      case played.stopped, now.reason {
        Some(stop), _ -> report.BotStopped(stop:)
        None, Some(reason) -> report.RuleStopped(reason:)
        None, None -> report.Stuck(words: "the route ended with no reason")
      }
    }
  }
}

fn held(now: Subject(Now)) -> Now {
  let assert Ok(value) =
    already_there.look(
      now,
      because: "this process left the message here and reads it back",
    )
    as "the route holds what its last callback left"
  process.send(now, value)
  value
}

fn hold(now: Subject(Now), change: fn(Now) -> Now) -> Nil {
  let value = change(held(now))
  let assert Ok(_) =
    already_there.look(now, because: "`held` just put the message back")
    as "the value just held"
  process.send(now, value)
}

/// Keeps the world of the newest 0xAD the bot read.
fn arrived(now: Subject(Now), frames: List(Frame)) -> Nil {
  let entered =
    bot_frames.decoded(frames, enter_world.message_id, enter_world.decode)
  case list.last(entered) {
    Ok(entered) ->
      hold(now, fn(value) { Now(..value, world_id: entered.world_id) })
    Error(Nil) -> Nil
  }
}

/// The doors the server's stored exits and teleporter pads make for the side, with the
/// creatures each world stands.
fn doors_of(
  world: World,
  side side: Int,
  pads pads: List(cave_pads.PlacePad),
) -> doors.Doors {
  let loaded =
    table_store.with_content(
      tables: world.tables,
      key: world.started.settings.world.spawns,
    )
  let rooms = capital_rooms(world)
  let every_place =
    dict.map_values(world.spawned, fn(world_id, _) { places(world, world_id) })
  doors.of(
    side:,
    exits: row_data.exits(tables: loaded),
    pads:,
    stands: doors.stands(rooms:, places: every_place),
    rooms:,
    legs: route_bot.door_legs(),
  )
}

/// The leg's zones, world and doors in place of the landing's, the player's facts kept, with
/// the creatures spawned where the leg's exit lands. The start leg of the creation's landing is
/// that landing itself, so its family is the creation's.
fn leg_sources(route: Route, leg: Leg) -> quest_plan.Sources {
  let family = case leg.level == 1 && leg.world == route.family.world_id {
    True -> route.family
    False ->
      quest_plan.Family(
        ..route.family,
        zones: top_zone.zones_under(
          tables: route.world.tables,
          world_zone_id: leg.zone,
        ),
        // A room's creatures stand behind its door.
        spawned: doors.stands_in(
          doors: route.sources.doors,
          area: doors.ground(leg.world),
        ),
        units: row_data.units_in(
          tables: route.world.tables,
          settings: route.world.started.settings,
          world_id: leg.world,
        ),
        world_id: leg.world,
        zone: leg.zone,
      )
  }
  let past_exit = case leg.exit {
    Some(exit) -> spawned(route.world, exit.lands_in.world)
    None -> set.new()
  }
  quest_plan.Sources(
    ..route.sources,
    zone_family: Some(quest_plan.Family(..family, past_exit:)),
    doors: doors.standing_in(doors: route.sources.doors, world: leg.world),
  )
}

fn spawned(world: World, world_id: Int) -> Set(Int) {
  dict.get(world.spawned, world_id) |> result.unwrap(set.new())
}

fn places(
  world: World,
  world_id: Int,
) -> Dict(Int, List(#(Float, Float, Float))) {
  row_data.places_in(settings: world.started.settings, world_id:)
}

/// The capitals' rooms of the world's tables.
fn capital_rooms(world: World) -> doors.Rooms {
  let assert Ok(rooms) = doors.rooms(tables: world.tables)
    as "the tables hold each room's landing"
  rooms
}

/// The places of the open ground of a world: none of a room's.
fn ground_places(
  world: World,
  world_id: Int,
) -> Dict(Int, List(#(Float, Float, Float))) {
  row_data.area_places(
    settings: world.started.settings,
    rooms: capital_rooms(world),
    area: doors.ground(world_id),
  )
}

/// A new character of the creation row on a new account, played into its start: the entry's
/// frames up to its 0x01BC and its 0x035C.
fn created(
  route route: Route,
  row row: bot_measure.Row,
  setup setup: row_data.Setup,
) -> Entered {
  let started = route.world.started
  let account = AccountId(login_support.insert_jim(started))
  let game =
    game_wire_support.in_select(
      started:,
      port: login_support.ports(started).game_port,
      account:,
    )
  game_client.send_create(
    game:,
    body: character_support.create_request_of_row(
      route.play.name,
      creation_id: row.creation_id,
      // A look of no label, which the server takes for every race: the values of
      // `row_data.labels` are held by race 1 alone.
      labels: [],
      values: [],
    ),
  )
  let made = game_wire_support.created_result(game)
  assert made.result == create_result.CreateOk
    as "opcode.0xdc: a valid request is created"
  game_wire_support.send_play(game:, character_id: made.character_id)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
      && list.any(frames, fn(frame) { frame.message_id == 0x035C })
    })
  let side = route_bot.side_of(faction_id: row.faction_id)
  let assert Ok(first) =
    list.find(route_bot.start_legs(side:), fn(leg) {
      leg.world == route.family.world_id
    })
    as "the creation lands in a start zone's world"
  Entered(
    game:,
    have:,
    entry:,
    first:,
    begin: tutorial_bot.FromCreation(
      route_start: bot_measure.route_of(row.faction_id).first_quest,
    ),
    start_zone: setup.start_zone,
    spawns: setup.spawns,
    places: setup.places,
  )
}

/// A character of the creation row's class, race and faction, made ready at the leg's place
/// and level, with the prerequisites the leg's quests ask marked done by the development
/// command. Each of these is told as a stand-in.
fn prepared(route route: Route, leg leg: Leg, level level: Int) -> Entered {
  let world = route.world
  let creation = route.creation
  let zones =
    top_zone.zones_under(tables: world.tables, world_zone_id: leg.zone)
  let #(game, character_id, worn) =
    quest_walk_support.made_ready(
      world:,
      character: quest_walk_support.Character(
        number: 1,
        name: route.play.name,
        class_id: creation.class_id,
        path: 1,
        level:,
        faction_id: creation.faction_id,
        race_id: creation.race_id,
        world_id: leg.world,
        world_zone_id: leg.zone,
        position: leg_place(world, leg, zones),
      ),
    )
  game_wire_support.send_play(game:, character_id:)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: game_client.entry_ended)
  let done =
    route_bot.marked_done(
      tables: world.tables,
      zones:,
      side: route_bot.side_of(faction_id: creation.faction_id),
    )
    |> list.append(route.play.done)
    |> list.unique
  list.index_map(done, fn(quest_id, at) {
    game_client.say(
      game:,
      text: quest_done_command(quest_id),
      chat_message_id: at + 1,
    )
  })
  let #(told, have) =
    game_wire_support.read_settled(time: world.time, game:, have:)
  route.tell(report.Stood(report.TypedLevel(level:)))
  route.tell(report.Stood(report.Placed(zone: leg.zone)))
  route.tell(report.Stood(report.Geared(items: list.length(worn))))
  route.tell(report.Stood(report.MarkedDone(quests: done)))
  Entered(
    game:,
    have:,
    entry: list.append(entry, told),
    first: leg,
    begin: tutorial_bot.Prepared(level:),
    start_zone: leg.zone,
    spawns: spawned(world, leg.world),
    places: ground_places(world, leg.world),
  )
}

/// Where a leg is begun: its taxi node, else the first spawn of a creature that gives a quest
/// of its zones.
fn leg_place(
  world: World,
  leg: Leg,
  zones: List(Int),
) -> #(Float, Float, Float) {
  case leg.node {
    Some(node_id) -> node_place(world.tables, node_id)
    None -> giver_place(world, leg.world, set.from_list(zones))
  }
}

fn node_place(
  tables: table_store.Tables,
  node_id: Int,
) -> #(Float, Float, Float) {
  let assert Ok(node) = taxi_node.get(tables:, id: TaxiNodeId(node_id))
    as "the leg's TaxiNode is in the tables"
  let assert Ok(location) =
    world_location2.get(tables:, id: WorldLocation2Id(node.world_location2_id))
    as "the node's WorldLocation2 is in the tables"
  let assert Ok(place) = start_place.of_row(row: location)
    as "the node's location is a place"
  #(start_place.x(place), start_place.y(place), start_place.z(place))
}

fn giver_place(
  world: World,
  world_id: Int,
  zones: Set(Int),
) -> #(Float, Float, Float) {
  let places = places(world, world_id)
  let gives_here = fn(row) {
    list.any(creature_quest.given_quest_ids(row), fn(quest_id) {
      quest2.get(tables: world.tables, id: Quest2Id(quest_id))
      |> result.map(fn(quest) { set.contains(zones, quest.world_zone_id) })
      |> result.unwrap(False)
    })
  }
  let assert Ok(place) =
    list.find_map(creature2.all(world.tables), fn(row) {
      case dict.get(places, { creature2.id(row) }.value), gives_here(row) {
        Ok([first, ..]), True -> Ok(first)
        _, _ -> Error(Nil)
      }
    })
    as "a giver of a quest of the leg's zones stands in its world"
  place
}

/// Where the server's move takes the route: on in the leg's exit's landing, when the world
/// is that leg's; else into the area the move put the bot in, with the leg kept.
fn moved(
  route: Route,
  world_id: Int,
  at: #(Float, Float, Float),
) -> Option(bot_state.Onward) {
  let now = held(route.now)
  case now.leg.exit {
    Some(exit) if exit.lands_in.world == world_id -> {
      let to = exit.lands_in
      sent_on(
        route,
        to,
        Some(report.ByExit(creature: exit.creature, to_zone: to.zone)),
      )
      Some(onward_to(route, to))
    }
    _ -> into_an_area(route, now, world_id, at)
  }
}

/// The same leg in the area the move put the bot in: a room, a world behind a door, or back
/// on the leg's ground. None for a move that stays in its area, as a Holocrypt's on the
/// ground: the bot keeps its zone, spawns and places.
fn into_an_area(
  route: Route,
  now: Now,
  world_id: Int,
  at: #(Float, Float, Float),
) -> Option(bot_state.Onward) {
  let doors = route.sources.doors
  let area = doors.area_of(rooms: doors.rooms_of(doors:), world: world_id, at:)
  let ground = doors.ground(now.leg.world)
  let from = option.unwrap(now.away, ground)
  use zone <- option.map(doors.zone_on_arrival(
    doors:,
    from:,
    to: area,
    leg_zone: now.leg.zone,
  ))
  let away = case area == ground {
    True -> None
    False -> Some(area)
  }
  hold(route.now, fn(now) { Now(..now, away:) })
  bot_state.Onward(
    leg: bot_state.SameLeg,
    zone:,
    sources: leg_sources(route, now.leg),
    spawns: Some(spawned(route.world, world_id)),
    places: row_data.area_places(
      settings: route.world.started.settings,
      rooms: doors.rooms_of(doors:),
      area:,
    ),
  )
}

fn sent_on(route: Route, to: Leg, how: Option(report.ZoneLeft)) -> Nil {
  hold(route.now, fn(now) { Now(..now, sent: Some(#(to, how))) })
}

/// The bot arrived in the leg it was sent on to: what it leaves behind is told of the old
/// one, which the new one takes the place of.
fn left(
  route: Route,
  refusals: Result(quest_plan.Refusals, quest_plan.Reason),
  aside: List(quest_plan.Aside),
) -> Nil {
  let now = held(route.now)
  route.tell(report.LegEnded(
    zone: now.leg.zone,
    moved_on: True,
    refusals:,
    aside:,
  ))
  let assert Some(#(to, how)) = now.sent
    as "the bot moves on only where it was sent"
  case how {
    Some(how) -> route.tell(report.StartZone(now.leg.zone, how))
    None -> Nil
  }
  hold(route.now, fn(now) {
    Now(..now, leg: to, away: None, sent: None, exit: None)
  })
}

/// What the leg's exit is for this bot: none for a leg with no exit.
fn exit_now(leg: Leg, standing: bot_state.Standing) -> Option(report.Unused) {
  option.map(leg.exit, fn(exit) {
    case
      standing.exit_tried,
      set.contains(standing.achievements, exit.achievement)
    {
      True, _ -> report.Tried
      False, True -> report.Open
      False, False -> report.Shut(achievement: exit.achievement)
    }
  })
}

/// The rule's facts at this turn, and its order as the bot carries it out.
fn turn(route: Route, standing: bot_state.Standing) -> bot_state.Turn {
  route.stood(standing)
  let world = route.world
  let leg = held(route.now).leg
  let exit = exit_now(leg, standing)
  hold(route.now, fn(now) { Now(..now, exit:) })
  let onward = route.play.onward(leg)
  let prey =
    route_bot.prey(
      spawns: content_spawn.world(
        key: world.started.settings.world.spawns,
        world_id: leg.world,
      ),
      tables: world.tables,
      faction_id: route.creation.faction_id,
      level: standing.level,
      damage_a_second: standing.damage_a_second,
    )
  let order =
    route_bot.next(
      facts: route_bot.Facts(
        level: standing.level,
        credits: standing.credits,
        has_quest: standing.has_quest,
        has_prey: prey != [],
        kills_in_leg: standing.kills_in_leg,
        kills_at_level: standing.kills_at_level,
        hunt_over: standing.hunt_over,
        quests_ended: standing.quests_ended,
        elapsed_ms: runtime.monotonic_ms() - route.started_ms,
        leg:,
        onward:,
        open_exit: case exit {
          Some(report.Open) -> leg.exit
          _ -> None
        },
      ),
      limits: route.play.limits,
    )
  case order {
    route_bot.Quest -> bot_state.PlayQuest
    route_bot.Hunt -> bot_state.HuntOne(creatures: prey)
    route_bot.Travel(to: _, grant:) if grant > 0 -> {
      route.tell(report.Stood(report.Granted(credits: grant)))
      bot_state.AskCredits(total: standing.credits + grant)
    }
    route_bot.Travel(to:, grant: _) -> {
      let how =
        option.map(exit, fn(exit) { report.ByFare(to_zone: to.zone, exit:) })
      sent_on(route, to, how)
      travel(route, standing, from: leg, to:)
    }
    route_bot.Leave(by:) -> bot_state.LeaveBy(creature: by.creature)
    route_bot.Stop(reason:) -> {
      hold(route.now, fn(now) { Now(..now, reason: Some(reason)) })
      bot_state.EndRoute
    }
  }
}

/// A ride where the client asks a fare, else one move to the node's place, which is a
/// stand-in.
fn travel(
  route: Route,
  standing: bot_state.Standing,
  from from: Leg,
  to to: Leg,
) -> bot_state.Turn {
  let world = route.world
  let assert Some(node_id) = to.node as "a leg of the route has a taxi node"
  let onward = onward_to(route, to)
  case to.fare > 0 {
    True -> bot_state.RideTo(node_id:, onward:)
    False -> {
      let place = node_place(world.tables, node_id)
      case
        walk_note(
          away: option.map(held(route.now).away, fn(area) { area.world }),
          from_zone: from.zone,
          to_zone: to.zone,
          from: standing.at,
          to: place,
        )
      {
        Some(note) -> route.tell(note)
        None -> Nil
      }
      bot_state.WalkTo(place:, onward:)
    }
  }
}

/// The note of a walk to the next leg, none for one ordered behind a door (`away` is the
/// world there): the bot takes the way back first, the order comes again on the ground, and
/// no distance lies between places of two worlds.
pub fn walk_note(
  away away: Option(Int),
  from_zone from_zone: Int,
  to_zone to_zone: Int,
  from from: #(Float, Float, Float),
  to to: #(Float, Float, Float),
) -> Option(report.Note) {
  use <- bool.guard(when: option.is_some(away), return: None)
  let assert Ok(metres) =
    float.square_root(
      square(to.0 -. from.0) +. square(to.1 -. from.1) +. square(to.2 -. from.2),
    )
    as "a sum of squares has a root"
  Some(report.Stood(report.Walked(from_zone:, to_zone:, metres:)))
}

/// The leg's zone, with what the bot loads for it.
fn onward_to(route: Route, to: Leg) -> bot_state.Onward {
  bot_state.Onward(
    leg: bot_state.NewLeg,
    zone: to.zone,
    sources: leg_sources(route, to),
    spawns: Some(spawned(route.world, to.world)),
    places: ground_places(route.world, to.world),
  )
}

fn square(number: Float) -> Float {
  number *. number
}

fn quest_done_command(quest_id: Int) -> String {
  "!quest " <> int.to_string(quest_id) <> " done"
}
