//// One command reads one bezgelor place, checks each row against the client's tables,
//// grades it, and writes one migration that fills the dungeon tables, the spawns and
//// the boss kits, with a report of every row taken, guessed, moved or left out.
////
////     gleam run -m tools/import_place -- <slug> (--dry-run | <new file.sql>)
////       [--leave-out <goal>,<goal>] [--exit <Creature2>] [--entrance <Creature2>]
////
//// It reads
//// - `$GENESIS_BEZGELOR_DIR`: a checkout of bezgelor, of which only the data files
////   of the place and its events are read, never a script or code;
//// - `$GENESIS_JABBITHOLE_DIR`/npcs.jsonl (Jabbithole's local record);
//// - the client's tables, `en-US.bin` and, through `scripts/data`, its area files
////   (WILDSTAR_CLIENT_EXE);
//// - the database of PGDATABASE, which it only reads: it must hold the import of the
////   world database, and no dungeon of the place's world.
////
//// The walk over the client's floors takes minutes; no check runs it.

import argv
import envoy
import genesis_prime/data/client_folder
import genesis_prime/data/content/refusal
import genesis_prime/data/language_file
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/map_zone
import genesis_prime/data/table/map_zone_world_join
import genesis_prime/data/world/dungeon_rows
import genesis_prime/root/content/creature_kind as content_creature_kind
import genesis_prime/root/content/dungeon as content_dungeon
import genesis_prime/root/content/spawn as content_spawn
import genesis_prime/root/table_loader/table
import genesis_prime/shared/creature/spawn
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/io
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set
import gleam/string
import pog
import shellout
import simplifile
import tools/dev_database
import tools/import_place/client
import tools/import_place/facts.{type Facts, type Sighting}
import tools/import_place/goals
import tools/import_place/grade
import tools/import_place/migration_text
import tools/import_place/place_file.{type Event, type Place, type Point, Point}
import tools/import_place/plan.{type Plan}
import tools/import_place/report
import tools/import_place/scan
import tools/jabbithole_location
import tools/jabbithole_page
import tools/retail_giver_spawn
import tools/table_folder

/// The interpreter the repository's scripts are run with.
const python = "python3.13"

const events_files = [
  "public_event_dungeons.json", "public_event_expeditions.json",
]

/// How near its claimed prop a stand must be, on the ground and in height: this
/// project's own guess.
const prop_on_ground = 0.6

const prop_in_height = 2.5

/// How near a player must get to an arrival's place (the server's least arrival
/// radius) and to a unit that keeps a height of its own (a guess).
const arrival_within = 5.0

const hanging_within = 3.0

/// Why a run stops.
type Stopped {
  Usage
  FileExists(path: String)
  NotSet(variable: String)
  FileFailed(path: String, reason: simplifile.FileError)
  PlaceRefused(refusal: place_file.Refusal)
  NoEventsFile
  CommandFailed(command: String, reason: String)
  DatabaseFailed(table: String, failure: dev_database.Failure)
  SpawnsUnread(failure: content_spawn.ReadFailure)
  KindRowsRefused(count: Int)
  NotImported
  Built(world_id: Int)
  TablesUnloaded(error: table_store.LoadError)
  LanguageUnread(failure: language_file.ReadFailure)
  RecordRefused(refusal: jabbithole_page.Refusal)
  Unplanned(failure: plan.Failure)
  RowsRefused(refusals: List(refusal.Refusal))
  FloorsRefused(refusal: scan.Refusal)
  ScriptAnswered(script: String, output: String)
  Stands(path: String)
}

fn describe(stopped: Stopped) -> String {
  case stopped {
    Usage ->
      "usage: <slug> (--dry-run | <new file.sql>) [--leave-out <goals>] [--exit <Creature2>] [--entrance <Creature2>]"
    FileExists(path:) -> path <> " exists: the import writes a new file only"
    NotSet(variable:) -> variable <> " is not set"
    FileFailed(path:, reason:) ->
      path <> ": " <> simplifile.describe_error(reason)
    PlaceRefused(refusal:) ->
      refusal.file <> ": " <> refusal.field <> ": " <> refusal.why
    NoEventsFile -> "no events file"
    CommandFailed(command:, reason:) -> command <> " failed: " <> reason
    DatabaseFailed(table:, failure:) ->
      dev_database.describe(failure:, change: "read " <> table)
    SpawnsUnread(failure:) -> content_spawn.describe_failure(failure:)
    KindRowsRefused(count:) ->
      "creature_kind holds "
      <> int.to_string(count)
      <> " rows its checks refuse"
    NotImported ->
      "the database holds no import of the world database: run tools/import_world_data"
    Built(world_id:) ->
      "World "
      <> int.to_string(world_id)
      <> " has a dungeon row: the import does not write a built place again"
    TablesUnloaded(error:) ->
      "the client's tables did not load: " <> table_store.describe(error)
    LanguageUnread(failure:) -> language_file.describe_failure(failure:)
    RecordRefused(refusal:) -> jabbithole_page.describe(refusal:)
    Unplanned(failure:) -> plan.describe(failure:)
    RowsRefused(refusals:) ->
      string.join(list.map(refusals, refusal.describe), "\n")
    FloorsRefused(refusal:) -> scan.describe(refusal:)
    ScriptAnswered(script:, output:) -> script <> " answered " <> output
    Stands(path:) -> "the run stops, so " <> path <> " was not written"
  }
}

/// What the command line asks for.
type Command {
  Command(slug: String, target: migration_text.Target, options: plan.Options)
}

pub fn main() -> Nil {
  dev_database.finish(result: run(argv.load().arguments), describe: fn(why) {
    "import_place: " <> describe(why)
  })
}

fn run(arguments: List(String)) -> Result(String, Stopped) {
  use command <- result.try(parse(arguments))
  use Nil <- result.try(case command.target {
    migration_text.ToFile(path) ->
      case simplifile.is_file(path) {
        Ok(False) -> Ok(Nil)
        _ -> Error(FileExists(path))
      }
    migration_text.DryRun -> Ok(Nil)
  })
  use bezgelor <- result.try(variable("GENESIS_BEZGELOR_DIR"))
  use jabbithole <- result.try(variable("GENESIS_JABBITHOLE_DIR"))
  use #(place, event) <- result.try(read_files(bezgelor, command.slug))
  use commit <- result.try(
    command_output("git", ["-C", bezgelor, "rev-parse", "--short=9", "HEAD"])
    |> result.map(string.trim),
  )
  use db <- result.try(
    dev_database.connect()
    |> result.map_error(DatabaseFailed("the database", _)),
  )
  use stored <- result.try(read_database(db, place))
  use tables <- result.try(
    table.read(from: table_folder.path()) |> result.map_error(TablesUnloaded),
  )
  use facts <- result.try(gather(
    tables,
    place,
    event,
    command.options,
    stored,
    jabbithole,
  ))
  use planned <- result.try(
    plan.plan(place:, event:, facts:, options: command.options)
    |> result.map_error(Unplanned),
  )
  use Nil <- result.try(select(planned, tables))
  use walk <- result.try(walk(planned, place, event, facts))
  let said =
    report.text(
      plan: planned,
      context: report.Context(
        slug: command.slug,
        event_id: event.id,
        commit:,
        creature_name: fn(id) {
          dict.get(facts.creatures, id)
          |> result.map(fn(creature) { creature.name })
          |> result.unwrap("")
        },
        walk:,
      ),
    )
  let header = [
    "-- gleam run -m tools/import_place -- " <> string.join(arguments, " "),
    "-- from bezgelor " <> commit,
  ]
  case
    command.target,
    migration_text.text(plan: planned, header:, target: command.target)
  {
    migration_text.DryRun, _ -> Ok(said)
    migration_text.ToFile(path), Some(text) ->
      simplifile.write(path, text)
      |> result.map(fn(_) { said <> "wrote " <> path })
      |> result.map_error(FileFailed(path, _))
    migration_text.ToFile(path), None -> {
      io.println(said)
      Error(Stands(path))
    }
  }
}

fn parse(arguments: List(String)) -> Result(Command, Stopped) {
  case arguments {
    [slug, target, ..rest] -> {
      let target = case target {
        "--dry-run" -> migration_text.DryRun
        path -> migration_text.ToFile(path)
      }
      options(rest, plan.Options(leave_out: [], exit: None, entrance: None))
      |> result.map(Command(slug, target, _))
      |> result.replace_error(Usage)
    }
    _ -> Error(Usage)
  }
}

fn options(
  arguments: List(String),
  chosen: plan.Options,
) -> Result(plan.Options, Nil) {
  case arguments {
    [] -> Ok(chosen)
    ["--leave-out", goals, ..rest] -> {
      use goals <- result.try(list.try_map(string.split(goals, ","), int.parse))
      options(rest, plan.Options(..chosen, leave_out: goals))
    }
    ["--exit", id, ..rest] -> {
      use id <- result.try(int.parse(id))
      options(rest, plan.Options(..chosen, exit: Some(id)))
    }
    ["--entrance", id, ..rest] -> {
      use id <- result.try(int.parse(id))
      options(rest, plan.Options(..chosen, entrance: Some(id)))
    }
    _ -> Error(Nil)
  }
}

fn variable(name: String) -> Result(String, Stopped) {
  envoy.get(name) |> result.replace_error(NotSet(name))
}

fn read_text(path: String) -> Result(String, Stopped) {
  simplifile.read(path) |> result.map_error(FileFailed(path, _))
}

fn read_files(
  bezgelor: String,
  slug: String,
) -> Result(#(Place, Event), Stopped) {
  let data = bezgelor <> "/apps/bezgelor_data/priv/data/"
  let path = data <> "instances/" <> slug <> ".json"
  use text <- result.try(read_text(path))
  use place <- result.try(
    place_file.place(file: path, text:) |> result.map_error(PlaceRefused),
  )
  use found <- result.try(
    list.try_map(events_files, fn(name) {
      use text <- result.map(read_text(data <> name))
      place_file.event(file: data <> name, text:, event_ids: place.event_ids)
      |> result.map_error(PlaceRefused)
    }),
  )
  case result.values(found), found {
    [event, ..], _ -> Ok(#(place, event))
    [], [Error(why), ..] -> Error(why)
    [], _ -> Error(NoEventsFile)
  }
}

/// What the import reads of the database.
type Stored {
  Stored(spawns: List(spawn.Row), kind_creature_ids: List(Int))
}

fn read_database(db: pog.Connection, place: Place) -> Result(Stored, Stopped) {
  let failed = fn(table) {
    fn(error) { DatabaseFailed(table, dev_database.failure_of(error:)) }
  }
  use imported <- result.try(
    content_spawn.import_row(db:) |> result.map_error(SpawnsUnread),
  )
  use Nil <- result.try(case imported {
    Some(_) -> Ok(Nil)
    None -> Error(NotImported)
  })
  use rows <- result.try(content_dungeon.rows(db:, failed:))
  use Nil <- result.try(
    case list.any(rows.dungeons, fn(row) { row.world_id == place.world_id }) {
      True -> Error(Built(place.world_id))
      False -> Ok(Nil)
    },
  )
  use spawns <- result.try(
    content_spawn.rows(db:) |> result.map_error(SpawnsUnread),
  )
  use kinds <- result.map(
    content_creature_kind.rows(db:)
    |> result.map_error(fn(error) {
      case error {
        content_creature_kind.QueryFailed(reason:) ->
          failed("creature_kind")(reason)
        content_creature_kind.RowsRefused(refusals:) ->
          KindRowsRefused(list.length(refusals))
      }
    }),
  )
  Stored(
    spawns:,
    kind_creature_ids: list.map(kinds, fn(row) { row.creature_id }),
  )
}

/// The facts of the place: the client's tables and language, the sightings of the
/// record and the scans of the client's area files.
fn gather(
  tables: table_store.Tables,
  place: Place,
  event: Event,
  options: plan.Options,
  stored: Stored,
  jabbithole: String,
) -> Result(Facts, Stopped) {
  use language <- result.try(
    language_file.read_file(file: client_folder.language_path())
    |> result.map_error(LanguageUnread),
  )
  let text = fn(id) {
    case language_file.text(file: language, text_id: id) {
      Ok(Some(text)) -> text
      _ -> ""
    }
  }
  use record <- result.try(read_text(jabbithole <> "/npcs.jsonl"))
  use pages <- result.try(
    jabbithole_location.read(record) |> result.map_error(RecordRefused),
  )
  let sightings = sightings(tables, place.world_id, pages, text)
  let stands = list.append(place.stands, list.map(place.doors, plan.door_stand))
  let seen =
    list.filter_map(stands, fn(stand) {
      use id <- result.try(option.to_result(stand.creature_id, Nil))
      use creature <- result.try(creature2.get(tables:, id: Creature2Id(id)))
      dict.get(
        sightings,
        grade.key(name: text(creature.localized_text_id_name)),
      )
    })
    |> list.flatten
  let places =
    list.append(
      list.map(stands, fn(stand) { #(stand.at.x, stand.at.z) }),
      list.map(seen, fn(sighting) { #(sighting.x, sighting.z) }),
    )
    |> list.unique
  use floors <- result.try(floors(place.world_id, places))
  use props <- result.try(props(
    place.world_id,
    list.filter_map(stands, fn(stand) {
      case stand.prop > 0 {
        True -> Ok(stand.prop)
        False -> Error(Nil)
      }
    }),
  ))
  let stands_at =
    list.fold(stored.spawns, dict.new(), fn(found, row) {
      dict.upsert(found, row.creature_id, fn(before) {
        [
          #(row.world_id, Point(row.x, row.y, row.z)),
          ..option.unwrap(before, [])
        ]
      })
    })
  Ok(client.facts(
    tables:,
    place:,
    event:,
    reads: client.Reads(
      text:,
      floors: fn(x, z) {
        case dict.get(floors, #(x, z)) {
          Ok(heights) -> heights
          // No floor would be an answer the scan never gave.
          Error(Nil) -> panic as "a place asked of the floors was not scanned"
        }
      },
      prop_at: fn(prop, at) { prop_at(props, prop, at) },
      stands_at: fn(id) { dict.get(stands_at, id) |> result.unwrap([]) },
      sightings: fn(name) { dict.get(sightings, name) |> result.unwrap([]) },
      kind_creature_ids: set.from_list(stored.kind_creature_ids),
      named: option.values([options.exit, options.entrance]),
    ),
  ))
}

/// The sightings on the maps of the world, by plain name.
fn sightings(
  tables: table_store.Tables,
  world_id: Int,
  pages: List(jabbithole_location.Page),
  text: fn(Int) -> String,
) -> Dict(String, List(Sighting)) {
  let names =
    list.map(map_zone.all(tables), fn(row) {
      #(row.id, text(row.localized_text_id_name))
    })
    |> dict.from_list
  let joins =
    list.map(map_zone_world_join.all(tables), fn(row) {
      #(row.map_zone_id, row.world_id)
    })
  let maps =
    retail_giver_spawn.map_worlds_of(map_names: names, joins:)
    |> dict.filter(fn(_, worlds) { set.contains(worlds, world_id) })
    |> dict.keys
    |> set.from_list
  grade.sightings_by_name(pages:, maps:)
}

fn command_output(
  run: String,
  arguments: List(String),
) -> Result(String, Stopped) {
  shellout.command(run:, with: arguments, in: ".", opt: [])
  |> result.map_error(fn(failed) {
    CommandFailed(
      run <> " " <> string.join(list.take(arguments, 3), " "),
      failed.1,
    )
  })
}

fn script(name: String, arguments: List(String)) -> Result(String, Stopped) {
  command_output(python, ["-I", "scripts/data/" <> name, ..arguments])
}

fn floors(
  world_id: Int,
  places: List(#(Float, Float)),
) -> Result(Dict(#(Float, Float), List(Float)), Stopped) {
  case places {
    [] -> Ok(dict.new())
    _ -> {
      use output <- result.try(
        script("dungeon_scan.py", [
          "floors",
          int.to_string(world_id),
          ..list.map(places, scan.argument)
        ]),
      )
      scan.floors(output:, asked: places) |> result.map_error(FloorsRefused)
    }
  }
}

/// The model and place of each claimed prop the client's files hold.
fn props(
  world_id: Int,
  wanted: List(Int),
) -> Result(Dict(Int, #(String, Point)), Stopped) {
  case wanted {
    [] -> Ok(dict.new())
    _ -> {
      use output <- result.try(
        script("place_way.py", [
          "props",
          int.to_string(world_id),
          ..list.map(wanted, int.to_string)
        ]),
      )
      string.split(output, "\n")
      |> list.filter(fn(line) { line != "" })
      |> list.try_map(fn(line) {
        case string.split(line, "\t") {
          [id, model, x, y, z] -> {
            use id <- result.try(int.parse(id))
            use x <- result.try(float.parse(x))
            use y <- result.try(float.parse(y))
            use z <- result.map(float.parse(z))
            #(id, #(model, Point(x, y, z)))
          }
          _ -> Error(Nil)
        }
      })
      |> result.map(dict.from_list)
      |> result.replace_error(ScriptAnswered("the prop scan", output))
    }
  }
}

fn prop_at(
  props: Dict(Int, #(String, Point)),
  prop: Int,
  at: Point,
) -> Option(String) {
  case dict.get(props, prop) {
    Ok(#(model, there)) ->
      case
        grade.ground(at, there.x, there.z) <=. prop_on_ground
        && float.absolute_value(at.y -. there.y) <=. prop_in_height
      {
        True -> Some(model)
        False -> None
      }
    Error(Nil) -> None
  }
}

/// The server's own check of the dungeon rows, for a plan that is whole.
fn select(planned: Plan, tables: table_store.Tables) -> Result(Nil, Stopped) {
  case planned.stops {
    [] ->
      dungeon_rows.select(rows: planned.rows, tables:)
      |> result.map(fn(_) { Nil })
      |> result.map_error(RowsRefused)
    _ -> Ok(Nil)
  }
}

/// The walk's lines: from the start and every place a player is put, to every
/// unit a goal counts and every place a goal sends players to.
fn walk(
  planned: Plan,
  place: Place,
  event: Event,
  facts: Facts,
) -> Result(List(String), Stopped) {
  let location = fn(id) {
    dict.get(facts.locations, id)
    |> result.map(fn(found) { found.at })
  }
  let starts =
    list.flatten([
      list.filter_map(place.entrances, fn(entrance) {
        case entrance.kind, entrance.location_id {
          place_file.Start, Some(id) ->
            location(id) |> result.map(fn(at) { #("the start", at) })
          place_file.Outpost, _ -> Ok(#("the outpost landing", entrance.at))
          _, _ -> Error(Nil)
        }
      }),
      list.filter_map(place.teleports, fn(id) {
        location(id)
        |> result.map(fn(at) {
          #("teleport WorldLocation2 " <> int.to_string(id), at)
        })
      }),
    ])
  let placed = list.append(planned.spawns.placed, planned.doors.placed)
  let stands =
    list.flat_map(planned.goals.goals, fn(goal) {
      let id = goal.row.objective_id
      let objective = list.find(facts.objectives, fn(one) { one.id == id })
      case goal.row.kind, objective {
        dungeon_rows.Arrival, Ok(objective) -> {
          let marked =
            option.unwrap(goal.row.location_id, objective.location_id)
          dict.get(event.centers, id)
          |> result.lazy_or(fn() { location(marked) })
          |> result.map(fn(at) {
            [#(id, "the place to reach", at, arrival_within)]
          })
          |> result.unwrap([])
        }
        _, Ok(objective) -> {
          let counted = goals.creatures(goal: goal.row, objective:)
          list.filter(placed, fn(one) {
            list.contains(counted, one.creature.id)
          })
          |> list.map(fn(one) {
            // A unit that keeps a height of its own may hang where no one stands.
            let within = case one.stand.keep_height || one.stand.prop > 0 {
              True -> hanging_within
              False -> 0.0
            }
            #(id, one.creature.name, one.at, within)
          })
        }
        _, Error(Nil) -> []
      }
    })
  let point = fn(at: Point) {
    [json.float(at.x), json.float(at.y), json.float(at.z)]
  }
  let request =
    json.object([
      #(
        "claimed",
        json.array(planned.door_sources, fn(one) { json.int({ one.0 }.prop) }),
      ),
      #(
        "held",
        json.array(
          list.filter(placed, fn(one) {
            option.map(
              facts.prop_at(one.stand.prop, one.stand.at),
              plan.is_door,
            )
            == Some(True)
          }),
          fn(one) { json.int(one.stand.prop) },
        ),
      ),
      #(
        "starts",
        json.preprocessed_array(
          list.map(starts, fn(start) {
            json.preprocessed_array([json.string(start.0), ..point(start.1)])
          }),
        ),
      ),
      #(
        "stands",
        json.preprocessed_array(
          list.map(stands, fn(stand) {
            json.preprocessed_array([
              json.int(stand.0),
              json.string(stand.1),
              ..list.append(point(stand.2), [json.float(stand.3)])
            ])
          }),
        ),
      ),
    ])
  let path =
    result.unwrap(envoy.get("TMPDIR"), "/tmp")
    <> "/import_place_"
    <> place.slug
    <> ".json"
  use Nil <- result.try(
    simplifile.write(path, json.to_string(request))
    |> result.map_error(FileFailed(path, _)),
  )
  let output =
    script("place_way.py", ["way", int.to_string(place.world_id), path])
  // A request file left behind does no harm: the next run writes it anew.
  let _left = simplifile.delete(path)
  use output <- result.try(output)
  let said = string.split(output, "\n") |> list.filter(fn(line) { line != "" })
  case said {
    [way, doors, ..] ->
      case
        string.starts_with(way, "way ") && string.starts_with(doors, "doors ")
      {
        True -> Ok(said)
        False -> Error(ScriptAnswered("the walk", output))
      }
    _ -> Error(ScriptAnswered("the walk", output))
  }
}
