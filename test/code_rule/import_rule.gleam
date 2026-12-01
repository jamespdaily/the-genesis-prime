//// The import and build rule: who may import or build what. Its one table is `Rule`. Four
//// rows read the levels matrix below: the table of levels (`LevelTable`), the imports the
//// matrix forbids (`LevelImports`), the root modules only a root module imports
//// (`RootImports`) and the shared folder (`SharedFolder`). The others are one row for each
//// other place a file may not
//// import, build or hold: a message module with a function (`MessageModule`), a `UnitRef`,
//// the quest log imported by a unit, map or shared module (`QuestLogImport`), a quest view
//// built outside the log (`QuestViewBuilder`), a unit fact read that no routing row names
//// (`UnitFacts`), a client message decoded in a rule module (`NoDecode`), a service that
//// asks (`ServiceAskers`) and a character id made outside its makers (`CharacterIdMakers`).
//// Each row's evidence is in its type's doc comment; `real_breaches` reads it over the tree.
////
//// The levels rule: every hand-written module of `src` has one row in the
//// levels table (`levels.txt`, `module level`), and a module of an
//// enforced level imports only what its level allows. A module's level says
//// which part of the server it belongs to, so a module of one process's
//// state cannot reach into another's.
////
//// Each line below is a level, the levels whose modules it may import, and
//// the levels whose message modules (its `contract`) it may import, since
//// what crosses between processes is a typed message. A level always may
//// import its own modules.
////
//// level data      imports data messages of
//// level platform  imports data platform messages of
//// level shared    imports data platform shared messages of
//// level link      imports data platform shared link messages of character unit
//// level character imports data platform shared character messages of unit map link
//// level unit      imports data platform shared unit messages of character map link
//// level map       imports data platform shared map messages of unit
//// level connection imports data platform shared link character connection messages of unit map
//// level root      imports data platform shared link character unit map connection root messages of
////
//// Enforced levels: data platform shared link character unit map connection
////
//// - data: client tables, content tables and readers of world data, and the
////   vocabulary a table row decodes into.
//// - platform: the process model (step, service, store, hand-off, wire
////   recording), the ids that name a process, and the connection modules
////   the STS, auth and game listeners share.
//// - shared: pure vocabulary and rules read by more than one level. Its
////   modules live in `genesis_prime/shared/` and no module outside that folder
////   has this level (`shared_folder_breaches`).
//// - link, character, unit: the game connection, one character's rows and the
////   body in a map run.
//// - map: the relations between units, spawns, respawn and unit ids. It imports
////   only data, platform, shared and its own modules, and the message modules of
////   the levels it talks to.
//// - connection: the process of one player's link and character, which runs their code
////   and carries out their effects. It imports the message modules of the unit and the map and
////   no other module of them; no other level imports it, except the root.
//// - root: the modules that start the server and its tables and import every
////   level. No module of another level imports a root module, enforced or
////   not (`root_breaches`).
////
//// The levels that are not enforced are not checked; a module of the
//// enforced levels may import only the levels the lines above give it, except
//// the imports listed in `level_imports.txt` (`importer imported`). The list
//// can only shrink: a listed import that the matrix allows or that is gone is
//// a breach at its row, and a forbidden import not listed is a breach at the
//// import.
////
//// A module of `src` needs one row, in order, unless its first line says it
//// is generated (`generated_markers`); a row for a module that is gone is a
//// breach at the row. An import of a module with no row (a library, a
//// generated module) is not checked.

import code_rule/list_file
import code_rule/repository
import code_rule/source.{type Breach, type SourceFile, Breach, SourceFile}
import code_rule/syntax
import genesis_prime/link/routing
import glance
import gleam/int
import gleam/list
import gleam/option.{type Option, Some}
import gleam/result
import gleam/string

/// A level of the server.
pub type Level {
  Data
  Platform
  Shared
  Link
  Character
  Unit
  Map
  Connection
  Root
}

/// A row of the levels table: the module's full name, its level and the row's
/// line of the table (from 1).
pub type Row {
  Row(module: String, level: Level, line: Int)
}

/// The levels table.
pub const list_path = "test/code_rule/levels.txt"

/// The level a module takes from its first folder under `genesis_prime/`; the entry
/// `genesis_prime` is root. A module loose under `genesis_prime/`, under a folder that
/// names no level, or outside `genesis_prime/` has none.
pub fn folder_level(module module: String) -> Result(Level, Nil) {
  let _unread = module
  Error(Nil)
}

/// The levels whose imports are checked. Every other level is read from the
/// table but its imports are not checked.
pub const enforced: List(Level) = [
  Data,
  Platform,
  Shared,
  Link,
  Character,
  Unit,
  Map,
  Connection,
]

/// What one level may import: the levels whose modules it may import, and the
/// levels whose message modules it may import.
type Imports {
  Imports(modules: List(Level), messages: List(Level))
}

/// Every level.
pub fn all_levels() -> List(Level) {
  [Data, Platform, Shared, Link, Character, Unit, Map, Connection, Root]
}

/// The level's word in the table and in the diagram.
pub fn name(level: Level) -> String {
  case level {
    Data -> "data"
    Platform -> "platform"
    Shared -> "shared"
    Link -> "link"
    Character -> "character"
    Unit -> "unit"
    Map -> "map"
    Connection -> "connection"
    Root -> "root"
  }
}

fn imports(level: Level) -> Imports {
  let above = [Data, Platform, Shared]
  case level {
    Data -> Imports([Data], [])
    Platform -> Imports([Data, Platform], [])
    Shared -> Imports(above, [])
    Link -> Imports(list.append(above, [Link]), [Character, Unit])
    Character -> Imports(list.append(above, [Character]), [Unit, Map, Link])
    Unit -> Imports(list.append(above, [Unit]), [Character, Map, Link])
    Map -> Imports(list.append(above, [Map]), [Unit])
    Connection ->
      Imports(list.append(above, [Connection, Link, Character]), [Unit, Map])
    Root -> Imports(all_levels(), [])
  }
}

/// The levels whose modules the level may import, itself among them.
pub fn imported_levels(level: Level) -> List(Level) {
  imports(level).modules
}

/// The levels whose message modules the level may import.
pub fn message_levels(level: Level) -> List(Level) {
  imports(level).messages
}

/// The message modules of a level: the only modules of it that a level
/// talking to it may import.
pub fn contract(level: Level) -> List(String) {
  case level {
    Link -> ["genesis_prime/link/message"]
    Character -> [
      "genesis_prime/character/message",
      "genesis_prime/character/intent/character",
    ]
    Unit -> [
      "genesis_prime/unit/intent/unit", "genesis_prime/unit/exchange",
      "genesis_prime/unit/input", "genesis_prime/unit/mail",
      "genesis_prime/unit/message", "genesis_prime/unit/start",
    ]
    Map -> ["genesis_prime/map/message"]
    Data | Platform | Shared | Connection | Root -> []
  }
}

fn from_name(word: String) -> Option(Level) {
  list.find(all_levels(), fn(level) { name(level) == word })
  |> option.from_result
}

/// The rows of the table as its file writes them: `module level` on each
/// line.
pub fn parse_rows(text text: String) -> List(Row) {
  list_file.pairs(text:, what: "is not a module and a level")
  |> list.map(fn(entry) {
    let #(module, word, line) = entry
    let assert Some(level) = from_name(word)
      as list_file.bad_row(line:, what: "names no level")
    Row(module:, level:, line:)
  })
}

/// The module name of each import of the file and the line of the import
/// (from 1), in the order written.
pub fn imports_of(file file: SourceFile) -> List(#(Int, String)) {
  let imported = syntax.import_offsets(file)
  let lines =
    syntax.lines_of(
      text: file.text,
      byte_offsets: list.map(imported, fn(found) { found.0 }),
    )
  list.zip(lines, list.map(imported, fn(found) { found.1 }))
}

/// A forbidden import that stays: the importing module, the module it
/// imports, the line of the list's row (from 1) and why the matrix cannot say it.
pub type Allowed {
  Allowed(importer: String, imported: String, line: Int, reason: String)
}

/// The forbidden imports the list allows.
pub const allowed_path = "test/code_rule/level_imports.txt"

/// The rows of the list of allowed imports as its file writes them: `importer imported
/// reason` on each line, the reason being the rest of the line. A row with no reason panics.
pub fn parse_allowed(text text: String) -> List(Allowed) {
  list_file.rows(text:)
  |> list.map(fn(entry) {
    let #(row, line) = entry
    let assert [importer, imported, ..reason_words] = string.split(row, " ")
      as list_file.bad_row(
        line:,
        what: "is not an importer, an import and a reason",
      )
    let assert [_, ..] = reason_words
      as list_file.bad_row(line:, what: "has no reason")
    Allowed(importer:, imported:, line:, reason: string.join(reason_words, " "))
  })
}

/// The first line of a generated module names its generator or says it holds
/// the code of its queries; no row is kept for such a module.
pub const generated_markers = [
  "//// Generated", "//// This module contains the code to run the sql queries",
]

/// Whether the module's first line marks it as generated.
pub fn is_generated(file: SourceFile) -> Bool {
  let first = case string.split_once(file.text, "\n") {
    Ok(#(first, _)) -> first
    Error(Nil) -> file.text
  }
  list.any(generated_markers, string.starts_with(first, _))
}

fn module_of(file: SourceFile) -> String {
  syntax.module_name(file.path)
}

/// A breach for each hand-written module with no row, at the module's first
/// line; each row for a module that is not among the files, at the row's
/// line of the table; and each row out of order or repeated.
pub fn table_breaches(
  files files: List(SourceFile),
  rows rows: List(Row),
) -> List(Breach) {
  let modules =
    files
    |> list.filter(fn(file) { !is_generated(file) })
  let unlisted =
    list.filter_map(modules, fn(file) {
      case list.any(rows, fn(row) { row.module == module_of(file) }) {
        True -> Error(Nil)
        False ->
          Ok(Breach(
            path: file.path,
            line: 1,
            rule: module_of(file) <> " has no row in the levels table",
          ))
      }
    })
  let gone =
    list.filter_map(rows, fn(row) {
      case list.any(modules, fn(file) { module_of(file) == row.module }) {
        True -> Error(Nil)
        False ->
          Ok(Breach(
            path: list_path,
            line: row.line,
            rule: row.module <> " is a row for a module that is not in src",
          ))
      }
    })
  let disordered =
    list_file.disordered(
      rows:,
      compare: fn(before, row) { string.compare(before.module, row.module) },
      path: list_path,
      line: fn(row) { row.line },
      name: fn(row) { row.module },
      what: "is out of order or repeated in the levels table",
    )
  list.flatten([unlisted, gone, disordered])
}

/// A breach, at its line, for each import of a module of an enforced level
/// that the matrix forbids and the list does not allow: a module that has a
/// row, at a level the importer's level may not import, unless it is a
/// message module of a level the importer talks to. An allowed import that
/// the matrix permits or that is gone is a breach at its row of the list, and
/// so is a row out of order or repeated.
pub fn import_breaches(
  files files: List(SourceFile),
  rows rows: List(Row),
  enforced enforced: List(Level),
  allowed allowed: List(Allowed),
) -> List(Breach) {
  let forbidden = forbidden_imports(files:, rows:, enforced:)
  let unlisted =
    list.filter_map(forbidden, fn(found) {
      let #(importer, imported, breach) = found
      case
        list.any(allowed, fn(each) {
          each.importer == importer && each.imported == imported
        })
      {
        True -> Error(Nil)
        False -> Ok(breach)
      }
    })
  let gone =
    list.filter_map(allowed, fn(each) {
      case
        list.any(forbidden, fn(found) {
          found.0 == each.importer && found.1 == each.imported
        })
      {
        True -> Error(Nil)
        False ->
          Ok(Breach(
            path: allowed_path,
            line: each.line,
            rule: each.importer
              <> " does not import "
              <> each.imported
              <> " against the matrix, so its row is gone from the list",
          ))
      }
    })
  let disordered =
    list_file.disordered(
      rows: allowed,
      compare: fn(before, each) {
        string.compare(
          before.importer <> " " <> before.imported,
          each.importer <> " " <> each.imported,
        )
      },
      path: allowed_path,
      line: fn(each) { each.line },
      name: fn(each) { each.importer <> " " <> each.imported },
      what: "is out of order or repeated in the list of allowed imports",
    )
  list.flatten([unlisted, gone, disordered])
}

/// The shared per-file import scan: for each file whose module has a row, each
/// import `check` turns into a breach. `check` gets the importer's file and level
/// and the import (its line and module); a file with no row has no breach. Gives
/// the importer's module, the imported module and the breach.
pub fn import_breaches_by(
  files files: List(SourceFile),
  rows rows: List(Row),
  check check: fn(SourceFile, Level, #(Int, String)) -> Result(Breach, Nil),
) -> List(#(String, String, Breach)) {
  list.flat_map(files, fn(file) {
    case level_of(rows:, module: module_of(file)) {
      Ok(from) ->
        list.filter_map(imports_of(file:), fn(found) {
          check(file, from, found)
          |> result.map(fn(breach) { #(module_of(file), found.1, breach) })
        })
      Error(Nil) -> []
    }
  })
}

/// Each import of a module of an enforced level that the matrix forbids:
/// the importer, the imported module and the breach.
fn forbidden_imports(
  files files: List(SourceFile),
  rows rows: List(Row),
  enforced enforced: List(Level),
) -> List(#(String, String, Breach)) {
  import_breaches_by(files:, rows:, check: fn(file, from, found) {
    case list.contains(enforced, from) {
      True -> breach_of_import(file:, rows:, from:, found:)
      False -> Error(Nil)
    }
  })
}

/// A breach, at its line, for each import of a root module by a module of
/// another level, whether or not that level is enforced.
pub fn root_breaches(
  files files: List(SourceFile),
  rows rows: List(Row),
) -> List(Breach) {
  import_breaches_by(files:, rows:, check: fn(file, from, found) {
    case from {
      Root -> Error(Nil)
      _ -> root_import_breach(file:, rows:, from:, found:)
    }
  })
  |> list.map(fn(found) { found.2 })
}

/// The level of a module's row, when it has one.
pub fn level_of(
  rows rows: List(Row),
  module module: String,
) -> Result(Level, Nil) {
  list.find(rows, fn(row) { row.module == module })
  |> result.map(fn(row) { row.level })
}

/// The breach of one import `found` (its line and module) of a file of level
/// `from`, when the imported module is a root module.
fn root_import_breach(
  file file: SourceFile,
  rows rows: List(Row),
  from from: Level,
  found found: #(Int, String),
) -> Result(Breach, Nil) {
  let #(line, imported) = found
  use level <- result.try(level_of(rows:, module: imported))
  case level {
    Root ->
      Ok(Breach(
        path: file.path,
        line:,
        rule: name(from)
          <> " module "
          <> module_of(file)
          <> " imports the root module "
          <> imported
          <> ", which only root modules may import",
      ))
    _ -> Error(Nil)
  }
}

/// The breach of one import `found` (its line and module) of a file of level
/// `from`, when the imported module has a row and the matrix forbids it.
fn breach_of_import(
  file file: SourceFile,
  rows rows: List(Row),
  from from: Level,
  found found: #(Int, String),
) -> Result(Breach, Nil) {
  let #(line, imported) = found
  use row <- result.try(list.find(rows, fn(row) { row.module == imported }))
  case may_import(from:, to: row.level, module: imported) {
    True -> Error(Nil)
    False ->
      Ok(Breach(
        path: file.path,
        line:,
        rule: name(from)
          <> " module "
          <> module_of(file)
          <> " imports the "
          <> name(row.level)
          <> " module "
          <> imported
          <> ", and a "
          <> name(from)
          <> " module may import "
          <> string.join(list.map(imported_levels(from), name), ", ")
          <> " modules and the message modules of "
          <> string.join(list.map(message_levels(from), name), ", ")
          <> " (listed in contract)",
      ))
  }
}

fn may_import(from from: Level, to to: Level, module module: String) -> Bool {
  list.contains(imported_levels(from), to)
  || {
    list.contains(message_levels(from), to)
    && list.contains(contract(to), module)
  }
}

/// The folder every shared module lives in.
pub const shared_folder = "genesis_prime/shared/"

/// A breach for each row at level shared whose module is outside the shared
/// folder (at the row's line of the table), and for each file inside the
/// shared folder whose row names another level (at the file's first line).
pub fn shared_folder_breaches(
  files files: List(SourceFile),
  rows rows: List(Row),
) -> List(Breach) {
  let misplaced =
    list.filter_map(rows, fn(row) {
      case
        row.level == Shared && !string.starts_with(row.module, shared_folder)
      {
        True ->
          Ok(Breach(
            path: list_path,
            line: row.line,
            rule: row.module
              <> " is a shared row for a module outside "
              <> shared_folder,
          ))
        False -> Error(Nil)
      }
    })
  let stray =
    list.filter_map(files, fn(file) {
      let module = module_of(file)
      case string.starts_with(module, shared_folder), level_of(rows:, module:) {
        True, Ok(found) if found != Shared ->
          Ok(Breach(
            path: file.path,
            line: 1,
            rule: module
              <> " is under "
              <> shared_folder
              <> " and its row says "
              <> name(found),
          ))
        _, _ -> Error(Nil)
      }
    })
  list.append(misplaced, stray)
}

// ── The rows of the build rule ──────────────────────────────────────────────

/// One row of the rule's table: what a file may not import, build or hold.
pub type Rule {
  /// Every hand-written module has one row of the levels table, in order, and each row
  /// names a module of `src`.
  LevelTable(rows: List(Row))
  /// A hand-written module of `src` sits in a folder under `genesis_prime/` that names a level
  /// (`folder_level`).
  LevelFolder
  /// A module of an enforced level imports no level the matrix forbids, except the imports
  /// `allowed` lists, which can only shrink.
  LevelImports(rows: List(Row), enforced: List(Level), allowed: List(Allowed))
  /// A module of another level imports no root module, enforced level or not.
  RootImports(rows: List(Row))
  /// A module is under `genesis_prime/shared/` exactly when its row says shared.
  SharedFolder(rows: List(Row))
  /// The message module at `path` holds types and no function; `types` are the ones it must
  /// define.
  MessageModule(path: String, types: List(String))
  /// No file names `UnitRef`: a quest remembers an object by its spawn, because a unit of a
  /// map run names an object only until the map restarts.
  UnitRef
  /// A module whose row says unit, map or shared imports the quest log.
  QuestLogImport(rows: List(Row))
  /// A call of `quest_view.of` outside the quest log and the view's own module.
  QuestViewBuilder
  /// A character feature's `take` reads a unit fact no row taken after the unit names;
  /// `rows` are the owner and `reads` of each routing row the feature's messages have.
  UnitFacts(feature: String, rows: List(#(routing.Owner, List(routing.Fact))))
  /// The rule module of an owner decodes no client message and names no decode error.
  NoDecode(owner: routing.Owner, enforced: List(routing.Owner))
  /// A service started without `directory: service.no_asks,`, whose module is no asker.
  ServiceAskers
  /// A reference to `store.character_id`, which makes a character id from an Int.
  CharacterIdMakers
  /// Each constructor of the type `type_name` in the unit's message module has a field
  /// `field` of the type `field_type`: a message of the character names its sender, so the unit
  /// takes it only from the character it is attached to (the Design of #1483, 4.2a).
  SenderNamed(type_name: String, field: String, field_type: String)
}

/// The name a row's breaches carry.
pub fn rule_name(rule rule: Rule) -> String {
  case rule {
    LevelTable(..) -> "level table"
    LevelFolder -> "level folder"
    LevelImports(..) -> "level imports"
    RootImports(..) -> "root imports"
    SharedFolder(..) -> "shared folder"
    MessageModule(..) -> "message module"
    UnitRef -> "unit ref"
    QuestLogImport(..) -> "quest log import"
    QuestViewBuilder -> "quest view builder"
    UnitFacts(..) -> "unit facts"
    NoDecode(..) -> "no decode in rules"
    ServiceAskers -> "service askers"
    CharacterIdMakers -> "character id makers"
    SenderNamed(..) -> "sender named"
  }
}

/// The modules, by path, whose service rule may ask. Empty: no service asks.
const askers: List(String) = []

/// The files that may make a character id, each with its reason.
pub const character_id_makers = [
  #(
    "src/genesis_prime/platform/store/store.gleam",
    "defines the type and the maker",
  ),
  #(
    "src/genesis_prime/platform/store/worker.gleam",
    "reads the character table's rows",
  ),
  #(
    "src/genesis_prime/link/character_select.gleam",
    "the client's pick and a delete, rename or play names a character by its number on the wire",
  ),
  #(
    "src/genesis_prime/character/world_entry.gleam",
    "the client's play request names the character by its number on the wire",
  ),
  #(
    "dev/load/load_walk.gleam",
    "a load run's character has a number it picked itself",
  ),
  #(
    "dev/load/load_fight.gleam",
    "a load run's character has a number it picked itself",
  ),
]

/// The feature modules that decide a message of the unit or the character, and the ids of
/// the messages each takes (`genesis_prime/link/routing`'s rows).
pub const unit_fact_features = [
  #("unit/movement/movement", [
    0x0637,
    0x063A,
    0x00D5,
    0x063B,
    0x00F2,
    0x00FB,
    0x00FC,
    0x0635,
  ]),
  #("unit/player/camp", [0x00BF, 0x00C0]),
  #("unit/cast/cast", [
    0x009A,
    0x04DB,
    0x0801,
    0x0805,
    0x0097,
    0x009D,
    0x00B3,
    0x0943,
  ]),
  #("unit/life/resurrection", [0x015A]),
  #("unit/movement/dash", [0x015C, 0x00DE]),
  #("unit/player/innate_choice", [0x016F]),
  #("character/chat/chat", [0x01C3, 0x01D4]),
  #("unit/spell/level_up", [0x07A5]),
  #("character/quest/quest", [0x035B, 0x0365, 0x035A, 0x0360, 0x0364, 0x035E]),
  #("character/quest/quest_turn_in", [0x035D]),
  #("character/interaction", [0x07EA, 0x0356]),
  #("character/item/inventory", [0x0182, 0x017D, 0x0149]),
  #("character/vendor/vendor_purchase", [0x00BE, 0x00BB]),
  #("character/vendor/vendor_sale", [0x0166, 0x0167]),
  #("character/ability/limited_action_set", [0x00B1]),
]

/// The types the map's message module must hold: the map's inbox (`Message`), what it
/// answers and sends (`Outgoing`, `Notice`, `NotJoined`, `NotSummoned`) and the payloads a
/// creature and a player tell through the map (`Payload`, `Delivered`, `Inbound`, `Landing`).
pub const map_message_types = [
  "Message", "Outgoing", "Notice", "NotJoined", "NotSummoned", "Payload",
  "Delivered", "Inbound", "Landing",
]

const map_message_path = "src/genesis_prime/map/message.gleam"

const unit_message_path = "src/genesis_prime/unit/message.gleam"

const source_path = "src/genesis_prime/"

/// The routing row of a message inside 0x038C.
fn placed(message_id message_id: Int) -> routing.Routed {
  let assert Ok(routed) =
    routing.placed(arrival: routing.InsideWorldMessage, message_id:)
    as "a message inside 0x038C has a row"
  routed
}

/// The ids of the messages the unit and the character take, which the feature modules
/// together cover.
pub fn messages_of_the_unit_and_the_character() -> List(Int) {
  [routing.OnItsOwn, routing.InsideWorldMessage]
  |> list.flat_map(fn(arrival) {
    list.filter(routing.message_ids(arrival:), fn(message_id) {
      result.map(routing.placed(arrival:, message_id:), fn(routed) {
        routed.owner != routing.Link
      })
      == Ok(True)
    })
  })
  |> list.sort(int.compare)
}

/// The path of each message module a level's contract lists.
fn contract_paths() -> List(String) {
  list.flat_map(all_levels(), contract)
  |> list.map(fn(module) { "src/" <> module <> ".gleam" })
}

/// Every row of the table, with the data the rows read from the repository.
pub fn rules() -> List(Rule) {
  let rows = parse_rows(source.read(list_path))
  list.flatten([
    [
      LevelTable(rows:),
      LevelImports(
        rows:,
        enforced:,
        allowed: parse_allowed(text: source.read(allowed_path)),
      ),
      RootImports(rows:),
      SharedFolder(rows:),
    ],
    list.map(contract_paths(), fn(path) {
      MessageModule(path:, types: case path == map_message_path {
        True -> map_message_types
        False -> []
      })
    }),
    [UnitRef, QuestLogImport(rows:)],
    [QuestViewBuilder, ServiceAskers, CharacterIdMakers],
    [
      SenderNamed(
        type_name: "CharacterMessage",
        field: "from",
        field_type: "CharacterAddress",
      ),
    ],
    list.map(unit_fact_features, fn(feature) {
      UnitFacts(
        feature: feature.0,
        rows: list.map(feature.1, fn(message_id) {
          let routed = placed(message_id:)
          #(routed.owner, routed.reads)
        }),
      )
    }),
    list.map(no_decode_enforced, fn(owner) {
      NoDecode(owner:, enforced: no_decode_enforced)
    }),
  ])
}

/// The files a row reads in the repository.
pub fn real_files(rule rule: Rule) -> List(SourceFile) {
  case rule {
    LevelTable(..)
    | LevelFolder
    | LevelImports(..)
    | RootImports(..)
    | SharedFolder(..) -> repository.sources(under: ["src"])
    MessageModule(path:, ..) -> [read_file(path)]
    UnitRef | ServiceAskers -> repository.sources(under: ["src"])
    QuestLogImport(..) -> repository.sources(under: ["src"])
    QuestViewBuilder -> repository.sources(under: ["src", "dev", "test"])
    CharacterIdMakers -> repository.sources(under: ["src", "dev"])
    SenderNamed(..) -> [read_file(unit_message_path)]
    UnitFacts(feature:, ..) -> [read_file(source_path <> feature <> ".gleam")]
    NoDecode(owner:, ..) -> list.map(no_decode_modules(owner:), read_file)
  }
}

fn read_file(path: String) -> SourceFile {
  SourceFile(path:, text: source.read(path))
}

/// The breaches of a row in its real files, but the places it allows.
pub fn real_breaches(rule rule: Rule) -> List(Breach) {
  breaches(rule:, files: real_files(rule:))
  |> list.filter(fn(breach) {
    case rule {
      CharacterIdMakers ->
        result.is_error(list.key_find(character_id_makers, breach.path))
      ServiceAskers -> !list.contains(askers, breach.path)
      _ -> True
    }
  })
}

/// Every place the files break the row: a row of the levels reads the files together,
/// every other row reads each file alone.
pub fn breaches(
  rule rule: Rule,
  files files: List(SourceFile),
) -> List(Breach) {
  case rule {
    LevelTable(rows:) -> table_breaches(files:, rows:)
    LevelFolder -> []
    LevelImports(rows:, enforced:, allowed:) ->
      import_breaches(files:, rows:, enforced:, allowed:)
    RootImports(rows:) -> root_breaches(files:, rows:)
    SharedFolder(rows:) -> shared_folder_breaches(files:, rows:)
    MessageModule(..)
    | UnitRef
    | QuestLogImport(..)
    | QuestViewBuilder
    | UnitFacts(..)
    | NoDecode(..)
    | ServiceAskers
    | CharacterIdMakers
    | SenderNamed(..) ->
      list.flat_map(files, fn(file) { file_breaches(rule:, file:) })
  }
}

/// Every place the file breaks a row of one file, in line order.
fn file_breaches(rule rule: Rule, file file: SourceFile) -> List(Breach) {
  case rule {
    LevelTable(..)
    | LevelFolder
    | LevelImports(..)
    | RootImports(..)
    | SharedFolder(..) -> breaches(rule:, files: [file])
    MessageModule(types:, ..) -> message_module_breaches(file:, types:)
    SenderNamed(type_name:, field:, field_type:) ->
      sender_breaches(file:, type_name:, field:, field_type:)
    UnitRef ->
      syntax.numbered_lines(file:)
      |> list.filter(fn(numbered) { string.contains(numbered.1, "UnitRef") })
      |> list.map(fn(numbered) {
        Breach(
          path: file.path,
          line: numbered.0,
          rule: "a quest remembers an object by its spawn, and a UnitRef is a unit of one run",
        )
      })
    QuestLogImport(rows:) -> log_import_breaches(files: [file], rows:)
    QuestViewBuilder -> view_builder_breaches(files: [file])
    UnitFacts(rows:, ..) -> unit_facts_breaches(file:, rows:)
    NoDecode(owner:, enforced:) -> decode_breaches(file:, owner:, enforced:)
    ServiceAskers ->
      list.map(asking_settings(file:), fn(line) {
        Breach(
          path: file.path,
          line:,
          rule: "a service is started without `directory: service.no_asks,`",
        )
      })
    CharacterIdMakers ->
      syntax.references_to(
        module: syntax.parse(file),
        from: ["genesis_prime/platform/store/store"],
        named: ["character_id"],
      )
      |> list.map(fn(reference) {
        Breach(
          path: file.path,
          line: syntax.line_of(
            text: file.text,
            byte_offset: syntax.location_of(reference).start,
          ),
          rule: "a character id is made outside the files the list names",
        )
      })
      |> list.sort(fn(first, second) { int.compare(first.line, second.line) })
  }
}

// ── The message module ──────────────────────────────────────────────────────

/// A breach for each function and each constant of the file, at its line, and for each
/// of the `types` that the file does not define, at line 1.
fn message_module_breaches(
  file file: SourceFile,
  types types: List(String),
) -> List(Breach) {
  let module = syntax.parse(file)
  let functions =
    module.functions
    |> list.map(fn(definition) {
      Breach(
        path: file.path,
        line: syntax.line_of(
          text: file.text,
          byte_offset: definition.definition.location.start,
        ),
        rule: "a message module holds no function, and "
          <> definition.definition.name
          <> " is one",
      )
    })
  let constants =
    module.constants
    |> list.map(fn(definition) {
      Breach(
        path: file.path,
        line: syntax.line_of(
          text: file.text,
          byte_offset: definition.definition.location.start,
        ),
        rule: "a message module holds no constant, and "
          <> definition.definition.name
          <> " is one",
      )
    })
  let missing =
    types
    |> list.filter(fn(name) {
      !list.any(module.custom_types, fn(definition) {
        definition.definition.name == name
      })
    })
    |> list.map(fn(name) {
      Breach(
        path: file.path,
        line: 1,
        rule: "the message module defines no type " <> name,
      )
    })
  list.append(
    missing,
    list.sort(list.append(functions, constants), fn(first, second) {
      int.compare(first.line, second.line)
    }),
  )
}

// ── The sender of a message ─────────────────────────────────────────────────

/// A breach at line 1 when the file defines no type `type_name`, and for each of its
/// constructors with no field labelled `field` of the type `field_type`, at the constructor's
/// line.
fn sender_breaches(
  file file: SourceFile,
  type_name type_name: String,
  field field: String,
  field_type field_type: String,
) -> List(Breach) {
  let module = syntax.parse(file)
  case
    list.find(module.custom_types, fn(definition) {
      definition.definition.name == type_name
    })
  {
    Error(Nil) -> [
      Breach(
        path: file.path,
        line: 1,
        rule: "the message module defines no type " <> type_name,
      ),
    ]
    Ok(definition) ->
      definition.definition.variants
      |> list.filter(fn(variant) {
        !list.any(variant.fields, fn(variant_field) {
          case variant_field {
            glance.LabelledVariantField(
              item: glance.NamedType(name:, ..),
              label:,
            ) -> label == field && name == field_type
            glance.LabelledVariantField(..)
            | glance.UnlabelledVariantField(..) -> False
          }
        })
      })
      |> list.map(fn(variant) {
        Breach(
          path: file.path,
          line: constructor_line(file:, name: variant.name),
          rule: variant.name
            <> " names no sender: a message of the character has `"
            <> field
            <> ": "
            <> field_type
            <> "`",
        )
      })
  }
}

/// The line, counted from 1, that starts the constructor `name`, or 1.
fn constructor_line(file file: SourceFile, name name: String) -> Int {
  syntax.numbered_lines(file:)
  |> list.find(fn(numbered) {
    string.starts_with(string.trim_start(numbered.1), name <> "(")
    || string.trim(numbered.1) == name
  })
  |> result.map(fn(numbered) { numbered.0 })
  |> result.unwrap(1)
}

// ── The quest view ──────────────────────────────────────────────────────────

/// The module that owns the log and builds its view.
pub const quest_log_module = "genesis_prime/character/quest/quest_log"

/// The module that holds the view.
pub const quest_view_module = "genesis_prime/shared/quest/quest_view"

/// The levels whose modules never import the quest log.
const reading_levels: List(Level) = [Unit, Map, Shared]

/// A breach, at its line, for each import of the quest log by a module whose row
/// says unit, map or shared.
fn log_import_breaches(
  files files: List(SourceFile),
  rows rows: List(Row),
) -> List(Breach) {
  import_breaches_by(files:, rows:, check: fn(file, from, found) {
    case list.contains(reading_levels, from), found.1 == quest_log_module {
      True, True ->
        Ok(Breach(
          path: file.path,
          line: found.0,
          rule: name(from)
            <> " module "
            <> syntax.module_name(file.path)
            <> " imports the quest log; it reads quests through a quest view",
        ))
      _, _ -> Error(Nil)
    }
  })
  |> list.map(fn(found) { found.2 })
}

/// A breach, at its line, for each call of the view's constructor `of` in a module
/// other than the quest log and the view's own.
fn view_builder_breaches(files files: List(SourceFile)) -> List(Breach) {
  list.flat_map(files, fn(file) {
    let module = syntax.module_name(file.path)
    case module == quest_log_module || module == quest_view_module {
      True -> []
      False ->
        syntax.references_to(
          module: syntax.parse(file),
          from: [quest_view_module],
          named: ["of"],
        )
        |> list.map(fn(reference) {
          let glance.Span(start:, ..) = syntax.location_of(reference)
          Breach(
            path: file.path,
            line: syntax.line_of(text: file.text, byte_offset: start),
            rule: "quest_view.of is called outside the quest log, which alone builds a view",
          )
        })
    }
  })
}

// ── The unit's facts ────────────────────────────────────────────────────────

/// A breach for each `take` of the file (a public function named `take` or starting with
/// `take_`) with a parameter labelled `picture`, `facts`, `life` or `place` whose fact no
/// row of `rows` taken after the unit names, at the function's line. A feature none of
/// whose rows is the character's reads the unit's own state or the link's, which is no
/// breach.
fn unit_facts_breaches(
  file file: SourceFile,
  rows rows: List(#(routing.Owner, List(routing.Fact))),
) -> List(Breach) {
  case list.any(rows, fn(row) { is_the_characters(row.0) }) {
    False -> []
    True -> {
      let named =
        rows
        |> list.filter(fn(row) { row.0 == routing.CharacterAfterUnit })
        |> list.flat_map(fn(row) { row.1 })
      syntax.parse(file).functions
      |> list.filter(fn(definition) {
        let function = definition.definition
        function.publicity == glance.Public && is_a_take(function.name)
      })
      |> list.flat_map(fn(definition) {
        let function = definition.definition
        facts_taken(function, body: body_of(file:, function:))
        |> list.filter(fn(fact) { !list.contains(named, fact.0) })
        |> list.map(fn(fact) {
          Breach(
            path: file.path,
            line: syntax.line_of(
              text: file.text,
              byte_offset: function.location.start,
            ),
            rule: function.name
              <> " reads the "
              <> fact.1
              <> ", and no row taken after the unit names it",
          )
        })
      })
    }
  }
}

fn is_the_characters(owner: routing.Owner) -> Bool {
  case owner {
    routing.Character | routing.CharacterAfterUnit -> True
    routing.Link | routing.Unit -> False
  }
}

fn is_a_take(name: String) -> Bool {
  name == "take" || string.starts_with(name, "take_")
}

/// The facts a function's parameters are labelled for, each with its name, and the life and
/// the place a function that takes `facts` reads from them (`facts.life`, `facts.place` in
/// its `body`, which ends at the first line that starts with a closing brace).
fn facts_taken(
  function: glance.Function,
  body body: String,
) -> List(#(routing.Fact, String)) {
  list.flat_map(function.parameters, fn(parameter) {
    case parameter.label {
      Some("picture") -> [#(routing.PictureFact, "picture")]
      Some("facts") ->
        list.flatten([
          [#(routing.PictureFact, "facts")],
          case string.contains(body, "facts.life") {
            True -> [#(routing.LifeFact, "life of the facts")]
            False -> []
          },
          case string.contains(body, "facts.place") {
            True -> [#(routing.PlaceFact, "place of the facts")]
            False -> []
          },
        ])
      Some("life") -> [#(routing.LifeFact, "life")]
      Some("place") -> [#(routing.PlaceFact, "place")]
      _ -> []
    }
  })
}

/// The text of a function from its start to the first line that is a closing brace.
fn body_of(
  file file: SourceFile,
  function function: glance.Function,
) -> String {
  let from = string.drop_start(file.text, function.location.start)
  case string.split_once(from, "\n}") {
    Ok(#(body, _)) -> body
    Error(Nil) -> from
  }
}

// ── No decode in a rule module ──────────────────────────────────────────────

/// The owners whose rule modules are checked: a part of the split of the connection's rule
/// adds its owner when its modules decode no more.
pub const no_decode_enforced: List(routing.Owner) = [
  routing.Link,
  routing.Unit,
  routing.Character,
  routing.CharacterAfterUnit,
]

/// The paths of the rule modules of an owner, which the rule reads: the features' rules and
/// the connection's glue that carries them.
pub fn no_decode_modules(owner owner: routing.Owner) -> List(String) {
  let names = case owner {
    routing.Link -> [
      "link/character_select", "link/dropped", "character/world_entry",
      "link/hello_reply", "connection/connection", "link/link",
      "connection/link_host", "connection/entry", "connection/dropped",
    ]
    routing.Character -> [
      "character/chat/chat", "character/quest/quest", "connection/chat",
      "connection/dev_command",
    ]
    routing.CharacterAfterUnit -> [
      "character/interaction", "character/quest/quest_turn_in",
      "character/vendor/vendor_purchase", "character/vendor/vendor_sale",
      "character/vendor/vendor_trade", "character/item/inventory",
      "character/ability/limited_action_set", "character/character_rule",
    ]
    routing.Unit -> [
      "unit/spell/level_up", "unit/spell/level_up_step",
      "unit/movement/movement", "unit/player/camp", "unit/movement/dash",
      "unit/cast/cast", "unit/cast/state", "unit/cast/frame",
      "unit/life/resurrection", "unit/player/innate_choice",
      "unit/movement/movement_step", "unit/spell/casting",
      "unit/movement/dash_step", "unit/life/life", "connection/world",
    ]
  }
  list.map(names, fn(name) { source_path <> name <> ".gleam" })
}

/// A breach for each place the file decodes a client message or names a decode error,
/// when the owner is among the `enforced`, at its line.
fn decode_breaches(
  file file: SourceFile,
  owner owner: routing.Owner,
  enforced enforced: List(routing.Owner),
) -> List(Breach) {
  case list.contains(enforced, owner) {
    False -> []
    True ->
      list.append(decode_references(file:), error_mentions(file:))
      |> list.sort(fn(first, second) { int.compare(first.line, second.line) })
  }
}

/// A reference to the `decode` of a message module, however the file imports it.
fn decode_references(file file: SourceFile) -> List(Breach) {
  let messages =
    list.filter(syntax.imported_modules(file), string.starts_with(
      _,
      "genesis_prime/data/message/",
    ))
  syntax.references_to(syntax.parse(file), from: messages, named: ["decode"])
  |> list.map(fn(reference) {
    Breach(
      path: file.path,
      line: syntax.line_of(
        text: file.text,
        byte_offset: syntax.location_of(reference).start,
      ),
      rule: "a rule module decodes a client message: its intent is read in genesis_prime/link/intent/link",
    )
  })
}

/// A line of code that names `DecodeError` or `describe_decode`.
fn error_mentions(file file: SourceFile) -> List(Breach) {
  syntax.numbered_lines(file:)
  |> list.filter_map(fn(numbered) {
    let #(number, line) = numbered
    let code = case string.split_once(line, "//") {
      Ok(#(before, _)) -> before
      Error(Nil) -> line
    }
    case
      string.contains(code, "DecodeError")
      || string.contains(code, "describe_decode")
    {
      True ->
        Ok(Breach(
          path: file.path,
          line: number,
          rule: "a rule module names a decode error: the intent module refuses a body the client's reader refuses",
        ))
      False -> Error(Nil)
    }
  })
}

// ── Services that ask ───────────────────────────────────────────────────────

/// The text of the call that opens at the start of `rest`, up to its closing parenthesis.
fn call_text(rest rest: String) -> String {
  call_text_loop(graphemes: string.to_graphemes(rest), depth: 1, text: "")
}

fn call_text_loop(
  graphemes graphemes: List(String),
  depth depth: Int,
  text text: String,
) -> String {
  case graphemes {
    [] -> text
    ["(", ..rest] ->
      call_text_loop(graphemes: rest, depth: depth + 1, text: text <> "(")
    [")", ..rest] ->
      case depth {
        1 -> text
        _ ->
          call_text_loop(graphemes: rest, depth: depth - 1, text: text <> ")")
      }
    [grapheme, ..rest] ->
      call_text_loop(graphemes: rest, depth:, text: text <> grapheme)
  }
}

fn has_no_asks(call call: String) -> Bool {
  string.contains(call_text(rest: call), "directory: service.no_asks,")
}

fn lines_in(text text: String) -> Int {
  list.length(string.split(text, "\n"))
}

/// The lines where the file builds `service_shell.Settings(` without
/// `directory: service.no_asks,`.
fn asking_settings(file file: SourceFile) -> List(Int) {
  let assert [first, ..calls] =
    string.split(file.text, "service_shell.Settings(")
    as "a split gives at least one part"
  let #(_line, found) =
    list.fold(calls, #(lines_in(text: first), []), fn(seen, call) {
      let #(line, found) = seen
      let found = case has_no_asks(call:) {
        True -> found
        False -> [line, ..found]
      }
      #(line + lines_in(text: call) - 1, found)
    })
  list.reverse(found)
}
