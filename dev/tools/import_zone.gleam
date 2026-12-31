//// One command reads bezgelor's two files that hold an open-world zone, checks each
//// stand against the client's tables and floors, the retail record and the stands
//// already stored (`import_zone/stand_rule`), and writes the zone's place file, with
//// a report that names every row, taken, changed or left out.
////
////     gleam run -m tools/import_zone -- <world> [--zone <WorldZone>]
////       (--dry-run | <new file.sql>) [--kill <QuestObjective>,<QuestObjective>]
////
//// A world of one zone needs no `--zone`; a world of several is refused without it.
//// A row's zone is the top WorldZone of its area. A row with no area, or one under
//// WorldZone 4189 "Hazardous Area", takes the area of the nearest WorldLocation2 row
//// that is not under 4189, and its stand is written with that area.
////
//// It only reads the database `PGDATABASE` names: a test database with the
//// migrations, the places and the world database (`tools/import_world_data`), never
//// the play database, whose stands of a retail import and of circles are not those
//// the file meets. It compares the rows with the stored stands, leaving out those of
//// a retail stands import and of the place it writes (the file's name), so a second
//// run gives the same file; a dry run names no place and compares with every one. It
//// refuses a named zone that holds no stand of the world database, and a database
//// with none at all. The file's header names the SHA-256 of the `spawn.tsv` it was
//// compared with, so a new world database file asks for the file again.
////
//// `--kill` names type 5 objectives that the server is to count as kills, which get a
//// `kill_objective` row in the file, under its quest and text: the client's data cannot
//// say which they are. A condition in a text that the server does not check is a
//// `-- Gap:` line of the file. The file's name is the place's name, and its header is
//// finished by hand.
////
//// It reads
//// - `$GENESIS_BEZGELOR_DIR`: a checkout of bezgelor, of which only the two data files
////   of stands are read, never a script or code;
//// - `$GENESIS_JABBITHOLE_DIR`/npcs.jsonl (Jabbithole's local record);
//// - the client's tables, `en-US.bin` and, through `scripts/data`, its area files
////   (WILDSTAR_CLIENT_EXE).
////
//// The walk over the client's floors takes minutes; no check runs it.

import argv
import envoy
import genesis_prime/character/quest/kill_objective
import genesis_prime/data/client_folder
import genesis_prime/data/language_file
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Quest2Id, QuestObjectiveId, WorldLocation2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/path_mission
import genesis_prime/data/table/quest2
import genesis_prime/data/table/quest_objective
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/path_mission_target
import genesis_prime/data/world/target_group
import genesis_prime/root/content/sql as content_sql
import genesis_prime/root/table_loader/table
import genesis_prime/shared/player/path_target
import genesis_prime/shared/player/top_zone
import genesis_prime/shared/unit/faction_level
import gleam/bool
import gleam/dict.{type Dict}
import gleam/dynamic/decode
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}
import gleam/string
import pog
import simplifile
import tools/dev_database
import tools/import_place/client
import tools/import_place/facts.{Facts}
import tools/import_place/grade
import tools/import_place/migration_text
import tools/import_place/place_file.{Point}
import tools/import_place/scan
import tools/import_zone/sql
import tools/import_zone/stand_rule.{type Known, type Mark, Known, Mark}
import tools/import_zone/zone_file.{type Row}
import tools/import_zone/zone_quests.{type Asked}
import tools/jabbithole_location
import tools/jabbithole_page
import tools/retail_zone_match
import tools/table_folder

const data_folder = "/apps/bezgelor_data/priv/data/"

const sightings_file = "creature_spawns_jabbithole.json"

const designed_file = "designed_spawns.json"

/// Units of Farside's files that an ability or a drop makes, each by what its Creature2
/// row says of it. None stands. Creature2 27502 ("Farside Environmental Hazard [4s
/// Telegraph]") does stand: nothing says an ability or a drop makes it.
const made_units = [
  // "Beneficial Invis Unit for fields".
  16_341,
  // "Invisible Loot Unit".
  42_806,
  // "Invisible Unit s71975 - Aquatic Buffer": Spell4 71975 is a cast of that name.
  69_390,
  // "Invis Unit - Q6161 Battle Suit Drop".
  28_423,
]

/// Units of the files that stand in another world than the files put them, each by
/// what says so. None stands.
const units_of_another_world = [
  // "Defiled Console - Q8357 Objective 1": QuestDirection 489 places all six at
  // WorldLocation2 34637 to 34642, in World 1982 "The Core".
  42_552,
]

/// The WorldZone "Hazardous Area", which covers parts of other zones.
const hazardous_area = 4189

/// How long the read of the stored stands may hold its connection: a world database
/// holds some 80,000.
const read_deadline_ms = 120_000

/// The units of the files that do not stand, each with why.
pub fn unstood() -> Dict(Int, stand_rule.Reason) {
  let with = fn(creatures, reason) {
    list.map(creatures, fn(creature) { #(creature, reason) })
  }
  list.append(
    with(made_units, stand_rule.MadeUnit),
    with(units_of_another_world, stand_rule.PlacedInAnotherWorld),
  )
  |> dict.from_list
}

/// Why the stored stands cannot be compared with.
pub type Refused {
  /// No stand of the world database is where the file's zone is: the database holds
  /// no world database, or not this zone's.
  NoWorldDatabaseStand
  Unread(failure: dev_database.Failure)
}

/// The stands the file's rows are compared with: every stored stand but those of a
/// retail stands import and of `place`. Refused where no stand of the world database
/// is one `holds` takes.
pub fn compared(
  db db: pog.Connection,
  place place: String,
  holds holds: fn(stand_rule.Stored) -> Bool,
) -> Result(List(stand_rule.Stored), Refused) {
  use returned <- result.try(
    dev_database.transaction(db:, deadline_ms: read_deadline_ms, work: fn(db) {
      sql.load_stored_stands(db, place)
      |> result.map_error(dev_database.failure_of)
    })
    |> result.map_error(fn(failure) {
      Unread(dev_database.error_of(failure:, wrap: fn(cause) { cause }))
    }),
  )
  let read =
    list.map(returned.rows, fn(row) {
      #(
        row.source,
        stand_rule.Stored(
          creature_id: row.creature_id,
          world_id: row.world_id,
          area_id: row.area_id,
          at: Point(row.x, row.y, row.z),
        ),
      )
    })
  case list.any(read, fn(one) { one.0 == "world_database" && holds(one.1) }) {
    True -> Ok(list.map(read, fn(one) { one.1 }))
    False -> Error(NoWorldDatabaseStand)
  }
}

/// The top zone of an area, the area itself where the table holds no row for it.
fn top_of(tables: table_store.Tables) -> fn(Int) -> Int {
  let tops = top_zone.top_zones(tables:)
  fn(area) {
    top_zone.of(top_zones: tops, world_zone_id: area) |> result.unwrap(area)
  }
}

/// The area a row's stand is written with, from the area the row carries and its
/// place, over the WorldLocation2 rows of its world.
pub fn zone_areas(
  tables tables: table_store.Tables,
  locations locations: Dict(Int, facts.Location),
) -> fn(Option(Int), place_file.Point) -> Int {
  let top = top_of(tables)
  let hazard = fn(area) { top(area) == hazardous_area }
  let clear =
    dict.filter(locations, fn(_, location) { !hazard(location.area_id) })
  let world_id =
    dict.values(clear)
    |> list.first
    |> result.map(fn(location) { location.world_id })
    |> result.unwrap(0)
  fn(own, at) {
    case own |> option.map(fn(area) { #(area, hazard(area)) }) {
      Some(#(area, False)) -> area
      Some(#(_, True)) | None ->
        facts.nearest(locations: clear, world_id:, at:)
        |> result.map(fn(location) { location.area_id })
        |> result.unwrap(0)
    }
  }
}

/// The zone a run takes: the one named, or none for a world of one top zone. The
/// error holds the world's top zones.
pub fn zone_taken(
  tables tables: table_store.Tables,
  locations locations: Dict(Int, facts.Location),
  named named: Option(Int),
) -> Result(Option(Int), List(Int)) {
  let top = top_of(tables)
  let tops =
    dict.values(locations)
    |> list.map(fn(location) { top(location.area_id) })
    |> list.unique
    |> list.sort(int.compare)
  case named, tops {
    Some(zone), _ -> Ok(Some(zone))
    None, [] | None, [_] -> Ok(None)
    None, several -> Error(several)
  }
}

/// Why a run stops.
type Stopped {
  Usage
  FileExists(path: String)
  NotSet(variable: String)
  FileFailed(path: String, reason: simplifile.FileError)
  FileRefused(refusal: place_file.Refusal)
  ScriptFailed(failure: scan.Failure)
  TablesUnloaded(error: table_store.LoadError)
  LanguageUnread(failure: language_file.ReadFailure)
  RecordRefused(refusal: jabbithole_page.Refusal)
  NotAKill(objective_id: Int)
  SeveralZones(tops: List(Int))
  NotCompared(refused: Refused)
  DatabaseFailed(failure: dev_database.Failure)
}

fn describe(stopped: Stopped) -> String {
  case stopped {
    Usage ->
      "usage: <world> [--zone <WorldZone>] (--dry-run | <new file.sql>) [--kill <QuestObjectives>]"
    FileExists(path:) -> path <> " exists: the import writes a new file only"
    NotSet(variable:) -> variable <> " is not set"
    FileFailed(path:, reason:) ->
      path <> ": " <> simplifile.describe_error(reason)
    FileRefused(refusal:) ->
      refusal.file <> ": " <> refusal.field <> ": " <> refusal.why
    ScriptFailed(failure:) -> scan.describe(failure:)
    TablesUnloaded(error:) ->
      "the client's tables did not load: " <> table_store.describe(error)
    LanguageUnread(failure:) -> language_file.describe_failure(failure:)
    RecordRefused(refusal:) -> jabbithole_page.describe(refusal:)
    NotAKill(objective_id:) ->
      "QuestObjective "
      <> int.to_string(objective_id)
      <> " is no type 5 objective of a quest with a reward pane"
    SeveralZones(tops:) ->
      "the world has several zones, so --zone names one of WorldZone "
      <> string.join(list.map(tops, int.to_string), ", ")
    NotCompared(refused: NoWorldDatabaseStand) ->
      "the database holds no stand of the world database for this zone, or no record of its spawn.tsv: import it first (tools/import_world_data)"
    NotCompared(refused: Unread(failure:)) | DatabaseFailed(failure:) ->
      dev_database.describe(failure:, change: "read the stored stands")
  }
}

/// What the command line asks for.
type Command {
  Command(
    world_id: Int,
    zone: Option(Int),
    target: migration_text.Target,
    kills: Set(Int),
  )
}

pub fn main() -> Nil {
  dev_database.finish(result: run(argv.load().arguments), describe: fn(why) {
    "import_zone: " <> describe(why)
  })
}

fn parse(arguments: List(String)) -> Result(Command, Stopped) {
  case arguments {
    [world, "--zone", zone, ..rest] -> parse_from(world, Some(zone), rest)
    [world, ..rest] -> parse_from(world, None, rest)
    [] -> Error(Usage)
  }
}

fn parse_from(
  world: String,
  zone: Option(String),
  rest: List(String),
) -> Result(Command, Stopped) {
  case rest {
    [target, ..rest] ->
      {
        use world_id <- result.try(int.parse(world))
        use zone <- result.try(case zone {
          None -> Ok(None)
          Some(zone) -> int.parse(zone) |> result.map(Some)
        })
        use target <- result.try(case target, string.ends_with(target, ".sql") {
          "--dry-run", _ -> Ok(migration_text.DryRun)
          path, True -> Ok(migration_text.ToFile(path))
          _, False -> Error(Nil)
        })
        use kills <- result.map(case rest {
          [] -> Ok([])
          ["--kill", ids] -> list.try_map(string.split(ids, ","), int.parse)
          _ -> Error(Nil)
        })
        Command(world_id:, zone:, target:, kills: set.from_list(kills))
      }
      |> result.replace_error(Usage)
    [] -> Error(Usage)
  }
}

/// The name of the place a file at the path makes: its name without `.sql`.
fn place_of(target: migration_text.Target) -> String {
  case target {
    migration_text.ToFile(path) ->
      list.last(string.split(path, "/"))
      |> result.unwrap(path)
      |> string.drop_end(4)
    migration_text.DryRun -> ""
  }
}

fn variable(name: String) -> Result(String, Stopped) {
  envoy.get(name) |> result.replace_error(NotSet(name))
}

fn read_text(path: String) -> Result(String, Stopped) {
  simplifile.read(path) |> result.map_error(FileFailed(path, _))
}

fn read_rows(bezgelor: String, world_id: Int) -> Result(List(Row), Stopped) {
  let folder = bezgelor <> data_folder
  use text <- result.try(read_text(folder <> sightings_file))
  use captured <- result.try(
    zone_file.captured(file: sightings_file, text:, world_id:)
    |> result.map_error(FileRefused),
  )
  use text <- result.try(read_text(folder <> designed_file))
  use designed <- result.map(
    zone_file.designed(file: designed_file, text:, world_id:)
    |> result.map_error(FileRefused),
  )
  list.append(captured, designed)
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
  use rows <- result.try(read_rows(bezgelor, command.world_id))
  use commit <- result.try(
    scan.commit(of: bezgelor) |> result.map_error(ScriptFailed),
  )
  use tables <- result.try(
    table.read(from: table_folder.path()) |> result.map_error(TablesUnloaded),
  )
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
  let locations = locations(tables, command.world_id)
  use zone_id <- result.try(
    zone_taken(tables:, locations:, named: command.zone)
    |> result.map_error(SeveralZones),
  )
  let top = top_of(tables)
  let in_zone = fn(area) {
    case zone_id {
      Some(zone) -> top(area) == zone
      None -> True
    }
  }
  // Each row of the zone with the area its stand is written with, and whether that
  // is not the row's own.
  let area = zone_areas(tables:, locations:)
  let here =
    list.filter_map(rows, fn(row) {
      let taken = area(row.area_id, row.stand.at)
      case in_zone(taken) {
        True ->
          Ok(#(
            zone_file.Row(..row, area_id: Some(taken)),
            row.area_id != Some(taken),
          ))
        False -> Error(Nil)
      }
    })
  let of_world = list.length(rows)
  let nearest = list.count(here, fn(one) { one.1 })
  let rows = list.map(here, fn(one) { one.0 })
  use #(stored, spawn_file) <- result.try(read_stored(command, zone_id, in_zone))
  use zone <- result.try(gather(
    tables,
    command,
    locations,
    rows,
    record,
    text,
    stored,
    in_zone,
  ))
  use kill_rows <- result.try(kill_rows(tables, command.kills, text))
  let ruled = stand_rule.rule(rows:, zone:)
  let said =
    string.join(
      [
        "rows of the world "
          <> int.to_string(of_world)
          <> ", of the zone "
          <> int.to_string(list.length(rows))
          <> ", with the nearest location's area "
          <> int.to_string(nearest),
        ..stand_rule.report(ruled:)
      ],
      "\n",
    )
  case command.target {
    migration_text.DryRun -> Ok(said)
    migration_text.ToFile(path) -> {
      let place = place_of(command.target)
      let statements =
        [
          migration_text.stands(
            world_id: command.world_id,
            placed: ruled.placed,
          ),
          migration_text.levels(place:, levels: ruled.levels),
          migration_text.kill_objectives(rows: kill_rows),
        ]
        |> list.filter(fn(statement) { statement != "" })
      let header = [
        "-- gleam run -m tools/import_zone -- " <> string.join(arguments, " "),
        "-- from bezgelor " <> commit,
        "-- compared with spawn.tsv " <> spawn_file,
      ]
      io.println(said)
      migration_text.write(
        path:,
        text: string.join(list.append(header, statements), "\n") <> "\n",
      )
      |> result.map(fn(_) { "wrote " <> path })
      |> result.map_error(FileFailed(path, _))
    }
  }
}

/// The stored stands of the database, and the SHA-256 of the `spawn.tsv` its world
/// database stands are from.
fn read_stored(
  command: Command,
  zone_id: Option(Int),
  in_zone: fn(Int) -> Bool,
) -> Result(#(List(stand_rule.Stored), String), Stopped) {
  use db <- result.try(
    dev_database.connect() |> result.map_error(DatabaseFailed),
  )
  let holds = fn(stand: stand_rule.Stored) {
    case zone_id {
      Some(_) -> stand.world_id == command.world_id && in_zone(stand.area_id)
      None -> True
    }
  }
  use stored <- result.try(
    compared(db:, place: place_of(command.target), holds:)
    |> result.map_error(NotCompared),
  )
  use record <- result.try(
    content_sql.load_spawn_import(db)
    |> result.map_error(fn(error) {
      DatabaseFailed(dev_database.failure_of(error:))
    }),
  )
  case record.rows {
    [row, ..] -> Ok(#(stored, row.sha256))
    [] -> Error(NotCompared(NoWorldDatabaseStand))
  }
}

/// Each named objective with the reason its row states: the quest and the client's text
/// of the objective.
fn kill_rows(
  tables: table_store.Tables,
  kills: Set(Int),
  text: fn(Int) -> String,
) -> Result(List(#(Int, String)), Stopped) {
  let asked = zone_quests.asked(tables:, kills:, clicks: set.new())
  set.to_list(kills)
  |> list.sort(int.compare)
  |> list.try_map(fn(objective_id) {
    {
      use found <- result.try(
        list.find(asked, fn(one) {
          one.objective_id == objective_id && one.ask == zone_quests.Kill
        }),
      )
      use quest <- result.try(quest2.get(tables:, id: Quest2Id(found.quest_id)))
      use objective <- result.map(quest_objective.get(
        tables:,
        id: QuestObjectiveId(objective_id),
      ))
      #(
        objective_id,
        "Quest2 "
          <> int.to_string(quest.id)
          <> " \""
          <> text(quest.localized_text_id_title)
          <> "\", objective text \""
          <> text(objective.localized_text_id_full)
          <> "\"; a kill of a creature of its reward pane counts",
      )
    }
    |> result.replace_error(NotAKill(objective_id))
  })
}

/// Everything the rule asks of the client, the record and the floors.
fn gather(
  tables: table_store.Tables,
  command: Command,
  locations: Dict(Int, facts.Location),
  rows: List(Row),
  record: String,
  text: fn(Int) -> String,
  stored: List(stand_rule.Stored),
  in_zone: fn(Int) -> Bool,
) -> Result(stand_rule.Zone, Stopped) {
  let world_id = command.world_id
  use pages <- result.try(
    jabbithole_location.read(record) |> result.map_error(RecordRefused),
  )
  let maps = client.maps(tables, world_id, text)
  let sightings = grade.sightings_by_name(pages:, maps:)
  use said <- result.try(
    read_said(record, maps) |> result.map_error(RecordRefused),
  )
  let #(creatures, namesakes) = creatures(tables, rows, text)
  let at_world = fn(marker_id) {
    world_location2.get(tables:, id: WorldLocation2Id(marker_id))
    |> result.try(fn(row) {
      case row.world_id == world_id {
        True ->
          Ok(stand_rule.Circle(
            Point(row.position0, row.position1, row.position2),
            row.radius,
          ))
        False -> Error(Nil)
      }
    })
  }
  let asked =
    zone_quests.asked(tables:, kills: command.kills, clicks: set.new())
  let people =
    zone_quests.people(tables:, asked:)
    |> dict.map_values(fn(_, markers) {
      list.filter_map(markers, at_world)
      |> list.map(fn(circle) { circle.at })
    })
  let levels = faction_level.build(tables:)
  let places =
    list.map(rows, fn(row) { #(row.stand.at.x, row.stand.at.z) }) |> list.unique
  use floors <- result.map(
    scan.of_world(world_id:, places:) |> result.map_error(ScriptFailed),
  )
  stand_rule.Zone(
    facts: Facts(
      creatures: dict.new(),
      locations:,
      world_id:,
      objectives: [],
      finder_maps: dict.new(),
      floors: fn(x, z) {
        case dict.get(floors, #(x, z)) {
          Ok(heights) -> heights
          Error(Nil) -> panic as "a place asked of the floors was not scanned"
        }
      },
      prop_at: fn(_, _) { None },
      stands_at: fn(_) { [] },
      sightings: fn(name) { dict.get(sightings, name) |> result.unwrap([]) },
      cannot_attack: fn(_) { [] },
      spell_refusals: fn(_) { [] },
    ),
    creatures:,
    namesakes:,
    marks: fn(name) { dict.get(said.marks, name) |> result.unwrap([]) },
    levels: fn(name) { dict.get(said.levels, name) |> option.from_result },
    attackable: fn(player, unit) {
      faction_level.attackable_by(levels:, player:, unit:)
    },
    steps: steps(asked, at_world),
    people:,
    path_named: path_named(tables, dict.keys(creatures)),
    unstood: unstood(),
    stored:,
    in_zone:,
    used: stand_rule.used(asked:, people: dict.keys(people)),
  )
}

/// The steps with a circle in the world, and the checklists with a circle anywhere,
/// since a stand in any world takes a checklist's circle units away.
fn steps(
  asked: List(Asked),
  at_world: fn(Int) -> Result(stand_rule.Circle, Nil),
) -> List(stand_rule.Step) {
  list.filter_map(asked, fn(one) {
    let circles = list.filter_map(one.markers, at_world)
    let count = case one.ask {
      zone_quests.Checklist(count:) if one.markers != [] -> Some(count)
      _ -> None
    }
    use <- bool.guard(circles == [] && count == None, Error(Nil))
    Ok(stand_rule.Step(
      objective_id: one.objective_id,
      creatures: one.creatures,
      circles:,
      count:,
    ))
  })
}

/// The Creature2 rows of the files' creatures and of every row of their names, and
/// the ids of each plain name.
fn creatures(
  tables: table_store.Tables,
  rows: List(Row),
  text: fn(Int) -> String,
) -> #(Dict(Int, Known), Dict(String, List(Int))) {
  let all = creature2.all(tables)
  let by_name =
    list.group(all, fn(row) {
      grade.key(
        retail_zone_match.without_plural_marks(text(row.localized_text_id_name)),
      )
    })
    |> dict.delete("")
  let by_id =
    list.map(all, fn(row) { #(row.id, row) })
    |> dict.from_list
  let filed =
    list.filter_map(rows, fn(row) {
      option.to_result(row.stand.creature_id, Nil)
      |> result.try(dict.get(by_id, _))
    })
    |> list.unique
  let names =
    list.map(filed, fn(row) {
      grade.key(
        retail_zone_match.without_plural_marks(text(row.localized_text_id_name)),
      )
    })
    |> list.unique
  let namesakes =
    dict.take(by_name, names)
    |> dict.map_values(fn(_, rows) {
      list.map(rows, fn(row) { row.id }) |> list.sort(int.compare)
    })
  let wanted =
    list.flatten(dict.values(namesakes))
    |> list.append(list.map(filed, fn(row) { row.id }))
    |> list.unique
  let facts = client.creature_facts(tables, text, wanted)
  let known =
    dict.to_list(facts)
    |> list.filter_map(fn(entry) {
      use row <- result.map(dict.get(by_id, entry.0))
      #(
        entry.0,
        Known(
          creature: entry.1,
          min_level: row.min_level,
          max_level: row.max_level,
          hidden_by: row.prerequisite_id_visibility,
          non_player: kill_objective.fights(tables:, creature_id: row.id),
        ),
      )
    })
    |> dict.from_list
  #(known, namesakes)
}

/// The creatures a path mission names: a mission's beacon among `creature_ids`
/// (`path_target`), the creature or group it counts, and its unlock and contact.
fn path_named(tables: table_store.Tables, creature_ids: List(Int)) -> Set(Int) {
  let beacons =
    list.filter(creature_ids, fn(creature_id) {
      result.is_ok(path_target.beacon_mission(tables:, creature_id:))
    })
  list.flat_map(path_mission.all(tables), fn(mission) {
    let counted = case path_mission_target.of_mission(tables:, mission:) {
      Ok(target) -> [
        target.creature_id,
        ..target_group.listed_creatures(tables:, group: target.group_id)
      ]
      Error(Nil) -> []
    }
    [
      mission.creature2_id_unlock,
      mission.creature2_id_contact_override,
      ..counted
    ]
  })
  |> list.append(beacons)
  |> set.from_list
}

/// The world's WorldLocation2 rows that name an area.
pub fn locations(
  tables: table_store.Tables,
  world_id: Int,
) -> Dict(Int, facts.Location) {
  world_location2.all(tables)
  |> list.filter(fn(row) { row.world_id == world_id && row.world_zone_id != 0 })
  |> list.map(fn(row) {
    #(
      row.id,
      facts.Location(
        id: row.id,
        world_id:,
        at: Point(row.position0, row.position1, row.position2),
        radius: row.radius,
        area_id: row.world_zone_id,
      ),
    )
  })
  |> dict.from_list
}

/// What the pages of the world's maps say of a plain name: whether it is friendly to
/// each side, and its level range.
type Said {
  Said(marks: Dict(String, List(Mark)), levels: Dict(String, #(Int, Int)))
}

/// A page's friendliness to a side (disposition 2 is friendly) and level text.
type Info {
  Info(name: String, maps: List(String), marks: List(Mark), levels: List(Int))
}

fn read_said(
  record: String,
  maps: Set(String),
) -> Result(Said, jabbithole_page.Refusal) {
  let maps = set.map(maps, grade.map_key)
  use pages <- result.map(
    jabbithole_page.read_pages(
      text: record,
      decoder: info_decoder(),
      wanted: fn(info: Info) {
        // A page names few maps at many places, so each is made plain once.
        list.any(list.unique(info.maps), fn(map) {
          set.contains(maps, grade.map_key(map))
        })
      },
    ),
  )
  let by_name = list.group(pages, fn(info) { grade.key(info.name) })
  Said(
    marks: dict.map_values(by_name, fn(_, pages) {
      list.flat_map(pages, fn(info) { info.marks }) |> list.unique
    }),
    levels: dict.to_list(by_name)
      |> list.filter_map(fn(entry) {
        let levels = list.flat_map(entry.1, fn(info) { info.levels })
        use low <- result.try(list.reduce(levels, int.min))
        use high <- result.map(list.reduce(levels, int.max))
        #(entry.0, #(low, high))
      })
      |> dict.from_list,
  )
}

fn info_decoder() -> decode.Decoder(#(Info, Option(String))) {
  use variant <- decode.field("variant", decode.optional(decode.string))
  use name <- decode.field("name", decode.string)
  use maps <- decode.field(
    "locations",
    decode.list(decode.at(["map"], decode.string)),
  )
  use marks <- decode.then(decode.optionally_at(
    ["info", "Reaction"],
    [],
    decode.list(mark_decoder()),
  ))
  use level <- decode.then(decode.optionally_at(
    ["info", "Level"],
    "",
    decode.string,
  ))
  let levels =
    string.split(level, " - ")
    |> list.filter_map(int.parse)
  decode.success(#(Info(name:, maps:, marks:, levels:), variant))
}

fn mark_decoder() -> decode.Decoder(Mark) {
  use faction <- decode.field("faction", decode.string)
  use disposition <- decode.field("disposition", decode.int)
  case faction {
    "E" -> decode.success(Mark(faction_level.exile_faction, disposition == 2))
    "D" ->
      decode.success(Mark(faction_level.dominion_faction, disposition == 2))
    _ -> decode.failure(Mark(0, False), "E or D")
  }
}
