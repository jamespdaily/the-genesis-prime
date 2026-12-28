//// The import and build rule: who may import or build what. Its one table is `Rule`. Four
//// rows read the levels matrix below: the folder of every module (`LevelFolder`), the imports
//// the matrix forbids (`LevelImports`), the root modules only a root module imports
//// (`RootImports`) and the quest log (`QuestLogImport`). The others are one row for each
//// other place a file may not import, build or hold: a message module with a function
//// (`MessageModule`), a `UnitRef`, a quest view built outside the log (`QuestViewBuilder`),
//// a unit fact read that no routing row names (`UnitFacts`), a client message decoded in a
//// rule module (`NoDecode`), a service that asks (`ServiceAskers`), a character id made
//// outside its makers (`CharacterIdMakers`), a message of the character with no sender
//// (`SenderNamed`) and a type of the message modules that copies another one for one
//// (`Rewrap`).
//// Each row's evidence is in its type's doc comment; `real_breaches` reads it over the tree.
////
//// The levels rule: a module's level is its first folder under `genesis_prime/`, and a module of
//// an enforced level imports only what its level allows. A module's level says which part of
//// the server it belongs to, so a module of one process's state cannot reach into another's.
//// `src/genesis_prime.gleam`, the entry, is root. A module loose under
//// `genesis_prime/`, under a folder that names no level, or outside `genesis_prime/` is a
//// breach at its first line; a generated module is read like any other.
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
//// - shared: pure vocabulary and rules read by more than one level.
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

import code_rule/list_file
import code_rule/repository
import code_rule/source.{type Breach, type SourceFile, Breach, SourceFile}
import code_rule/syntax
import genesis_prime/data/message/client_route
import genesis_prime/link/routing
import glance
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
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

/// The level a module takes from its first folder under `genesis_prime/`; the entry
/// `genesis_prime` is root. A module loose under `genesis_prime/`, under a folder that
/// names no level, or outside `genesis_prime/` has none.
pub fn folder_level(module module: String) -> Result(Level, Nil) {
  case string.split(module, "/") {
    ["genesis_prime"] -> Ok(Root)
    ["genesis_prime", folder, _, ..] -> from_name(folder)
    _ -> Error(Nil)
  }
}

fn from_name(word: String) -> Result(Level, Nil) {
  list.find(all_levels(), fn(level) { name(level) == word })
}

/// A breach, at the first line, for each module that sits in no level folder: loose under
/// `genesis_prime/`, under a folder that names no level, or outside `genesis_prime/`.
pub fn folder_breaches(files files: List(SourceFile)) -> List(Breach) {
  list.filter_map(files, fn(file) {
    let module = module_of(file)
    case folder_level(module:) {
      Error(Nil) ->
        Ok(Breach(
          path: file.path,
          line: 1,
          rule: module
            <> " is in no level folder: its first folder under genesis_prime/ is one of "
            <> string.join(list.map(all_levels(), name), ", "),
        ))
      Ok(_) -> Error(Nil)
    }
  })
}

/// The levels whose imports are checked. Every other level is read from its folder
/// but its imports are not checked.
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

/// The level's word in its folder name and in the diagram.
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

fn module_of(file: SourceFile) -> String {
  syntax.module_name(file.path)
}

/// A breach, at its line, for each import of a module of an enforced level
/// that the matrix forbids and the list does not allow: a module of a level
/// the importer's level may not import, unless it is a message module of a
/// level the importer talks to. An allowed import that
/// the matrix permits or that is gone is a breach at its row of the list, and
/// so is a row out of order or repeated.
pub fn import_breaches(
  files files: List(SourceFile),
  enforced enforced: List(Level),
  allowed allowed: List(Allowed),
) -> List(Breach) {
  let forbidden = forbidden_imports(files:, enforced:)
  let against_list =
    list_file.against_found(
      found: forbidden,
      rows: allowed,
      matches: fn(each, found) {
        each.importer == found.0 && each.imported == found.1
      },
      unlisted: fn(found) { found.2 },
      gone: fn(each) {
        Breach(
          path: allowed_path,
          line: each.line,
          rule: each.importer
            <> " does not import "
            <> each.imported
            <> " against the matrix, so its row is gone from the list",
        )
      },
    )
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
  list.append(against_list, disordered)
}

/// The shared per-file import scan: for each file that sits in a level folder, each import
/// `check` turns into a breach. `check` gets the importer's file and level and the import
/// (its line and module); a file in no level folder has none (`folder_breaches` reports it). Gives the importer's module, the imported module and the breach.
pub fn import_breaches_by(
  files files: List(SourceFile),
  check check: fn(SourceFile, Level, #(Int, String)) -> Result(Breach, Nil),
) -> List(#(String, String, Breach)) {
  list.flat_map(files, fn(file) {
    case folder_level(module: module_of(file)) {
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
  enforced enforced: List(Level),
) -> List(#(String, String, Breach)) {
  import_breaches_by(files:, check: fn(file, from, found) {
    case list.contains(enforced, from) {
      True -> breach_of_import(file:, from:, found:)
      False -> Error(Nil)
    }
  })
}

/// A breach, at its line, for each import of a root module by a module of
/// another level, whether or not that level is enforced.
pub fn root_breaches(files files: List(SourceFile)) -> List(Breach) {
  import_breaches_by(files:, check: fn(file, from, found) {
    case from {
      Root -> Error(Nil)
      _ -> root_import_breach(file:, from:, found:)
    }
  })
  |> list.map(fn(found) { found.2 })
}

/// The breach of one import `found` (its line and module) of a file of level
/// `from`, when the imported module is a root module.
fn root_import_breach(
  file file: SourceFile,
  from from: Level,
  found found: #(Int, String),
) -> Result(Breach, Nil) {
  let #(line, imported) = found
  use level <- result.try(folder_level(module: imported))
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
/// `from`, when the imported module is in a level folder and the matrix forbids it.
fn breach_of_import(
  file file: SourceFile,
  from from: Level,
  found found: #(Int, String),
) -> Result(Breach, Nil) {
  let #(line, imported) = found
  use level <- result.try(folder_level(module: imported))
  case may_import(from:, to: level, module: imported) {
    True -> Error(Nil)
    False ->
      Ok(Breach(
        path: file.path,
        line:,
        rule: name(from)
          <> " module "
          <> module_of(file)
          <> " imports the "
          <> name(level)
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

// ── The rows of the build rule ──────────────────────────────────────────────

/// One row of the rule's table: what a file may not import, build or hold.
pub type Rule {
  /// A module of `src` sits in a folder under `genesis_prime/` that names a level
  /// (`folder_level`).
  LevelFolder
  /// A module of an enforced level imports no level the matrix forbids, except the imports
  /// `allowed` lists, which can only shrink.
  LevelImports(enforced: List(Level), allowed: List(Allowed))
  /// A module of another level imports no root module, enforced level or not.
  RootImports
  /// The message module at `path` holds types and no function; `types` are the ones it must
  /// define.
  MessageModule(path: String, types: List(String))
  /// No file names `UnitRef`: a quest remembers an object by its spawn, because a unit of a
  /// map run names an object only until the map restarts.
  UnitRef
  /// A module of the unit, map or shared level imports the quest log.
  QuestLogImport
  /// A call of `quest_view.of` outside the quest log and the view's own module.
  QuestViewBuilder
  /// A character feature's `take` reads a unit fact no row taken after the unit names;
  /// `rows` are the owner and `reads` of each routing row the feature's messages have.
  UnitFacts(
    feature: String,
    rows: List(#(routing.Owner, List(client_route.Fact))),
  )
  /// The rule module of an owner decodes no client message and names no decode error.
  NoDecode(owner: routing.Owner, enforced: List(routing.Owner))
  /// A service started without `directory: service.no_asks,`, whose module is no asker.
  ServiceAskers
  /// A reference to `store.character_id`, which makes a character id from an Int.
  CharacterIdMakers
  /// Each constructor of the type `type_name` in the unit's message module has a field
  /// `field` of the type `field_type`: a message of the character names its sender, so the unit
  /// takes it only from the character it is attached to (the Design, 4.2a).
  SenderNamed(type_name: String, field: String, field_type: String)
  /// No two types of the message modules (`scope`: the ten contract modules and the
  /// connection's `tell_route`) have a variant each with the same labelled fields of the same
  /// types, since a type that re-wraps another process's message type one for one is a copy
  /// to carry instead. A variant with fewer than two fields and none of a non-primitive type is
  /// skipped, a doc line `Not a re-wrap: <reason>` directly above a variant exempts it, and a
  /// generated codec module is not read. `pairs` are the stated temporary exceptions: one row
  /// for each pair of variants, so a new copy between two types that already have a row is a
  /// breach too (a guess: the design listed one row for each pair of types). Each row is
  /// removed by the step that cuts its relay (`rewrap_pairs_path` says when the list may
  /// grow), and a row whose variants do not mirror is a breach, as is a row out of order or
  /// repeated. Missing: a
  /// variant that wraps another type's fields and adds fields of its own (an address, a stamp)
  /// is a different shape, and a copy whose labels are renamed is another; this row reads
  /// neither.
  Rewrap(scope: List(String), pairs: List(Mirrored))
}

/// A pair of variants the list of mirrored variants names, `module.Type.Variant` each, the
/// first sorting before the second, and the line of its row (from 1).
pub type Mirrored {
  Mirrored(first: String, second: String, line: Int)
}

/// The list of the pairs of message variants that mirror each other. It shrinks as relays are
/// cut. It grows only by a new feature's tells on the existing ask (`unit/exchange.GameAsk`),
/// request kind (`connection/tell_route.RequestKind`) and delivered message route, each with
/// its reason in the change that raises `rewrap_pairs_length`; any other growth is refused.
pub const rewrap_pairs_path = "test/code_rule/rewrap_pairs.txt"

/// The length of the list of mirrored pairs: a step that cuts a relay lowers it with the row it
/// removes, and a new feature's tells raise it.
pub const rewrap_pairs_length = 74

const tell_route_path = "src/genesis_prime/connection/tell_route.gleam"

/// The rows of the list of mirrored pairs as its file writes them: `module.Type.Variant
/// module.Type.Variant` on each line, the first sorting before the second. Any other row
/// panics.
pub fn parse_mirrored(text text: String) -> List(Mirrored) {
  list_file.pairs(
    text:,
    what: "is not two variants, `module.Type.Variant module.Type.Variant`",
  )
  |> list.map(fn(entry) {
    let #(first, second, line) = entry
    assert string.compare(first, second) == order.Lt
      as list_file.bad_row(line:, what: "names its types out of order or twice")
    Mirrored(first:, second:, line:)
  })
}

/// The row over the message modules and the list.
pub fn rewrap_rule() -> Rule {
  Rewrap(
    scope: list.append(contract_paths(), [tell_route_path]),
    pairs: parse_mirrored(text: source.read(rewrap_pairs_path)),
  )
}

/// The name a row's breaches carry.
pub fn rule_name(rule rule: Rule) -> String {
  case rule {
    LevelFolder -> "level folder"
    LevelImports(..) -> "level imports"
    RootImports -> "root imports"
    MessageModule(..) -> "message module"
    UnitRef -> "unit ref"
    QuestLogImport -> "quest log import"
    QuestViewBuilder -> "quest view builder"
    UnitFacts(..) -> "unit facts"
    NoDecode(..) -> "no decode in rules"
    ServiceAskers -> "service askers"
    CharacterIdMakers -> "character id makers"
    SenderNamed(..) -> "sender named"
    Rewrap(..) -> "rewrap"
  }
}

/// The modules, by path, whose service rule may ask: the guilds service's and the channels
/// service's ask the store.
const askers: List(String) = [
  "src/genesis_prime/platform/guilds/guilds_service.gleam",
  "src/genesis_prime/platform/channels/channels_service.gleam",
]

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
    "src/genesis_prime/platform/store/guild_requests.gleam",
    "reads a guild's member rows",
  ),
  #(
    "src/genesis_prime/platform/store/market_requests.gleam",
    "reads the owners of the order rows",
  ),
  #(
    "src/genesis_prime/platform/store/auction_requests.gleam",
    "reads the sellers and bidders of the auction rows",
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
    "src/genesis_prime/character/friendship/friendship_step.gleam",
    "an invite's sender and a neighbour the character holds are kept by number, and the store is asked with the id",
  ),
  #(
    "src/genesis_prime/character/guild/guild_step.gleam",
    "a group's member names the character by its number on the wire",
  ),
  #(
    "src/genesis_prime/character/info/info_step.gleam",
    "the client's character info request names the character by its number on the wire",
  ),
  #(
    "src/genesis_prime/character/friendship/friendship.gleam",
    "the client's add by identity names the character by its number on the wire",
  ),
  #(
    "src/genesis_prime/character/friendship/friend_status.gleam",
    "the card of a friend in the world takes its number from the who table's row, which the server wrote",
  ),
  #(
    "src/genesis_prime/character/residence/visit.gleam",
    "the client's visit or neighbour invite by identity names the home's owner by its number on the wire",
  ),
  #(
    "src/genesis_prime/character/support/report.gleam",
    "a report about a player names the reported character by its number on the wire",
  ),
  #(
    "dev/load/load_channels.gleam",
    "a load run seeds its characters and reads their numbers back",
  ),
  #(
    "dev/load/load_walk.gleam",
    "a load run's character has a number it picked itself",
  ),
  #(
    "dev/load/load_fight.gleam",
    "a load run's character has a number it picked itself",
  ),
  #(
    "dev/load/load_guilds.gleam",
    "a load run tells the guilds service kills of the characters it entered",
  ),
  #(
    "dev/load/load_guild_kills.gleam",
    "a load run seeds its characters and reads their numbers back",
  ),
]

/// The feature modules that decide a message of the unit or the character, and the ids of
/// the messages each takes (`genesis_prime/link/routing`'s rows).
pub const unit_fact_features = [
  #("unit/movement/movement", [
    0x0637,
    0x063A,
    0x00D5,
    0x0248,
    0x0249,
    0x063B,
    0x00F2,
    0x00FB,
    0x00FC,
    0x0635,
  ]),
  #("unit/movement/portal", [0x0163, 0x00D2, 0x0153]),
  #("unit/player/camp", [0x00BF, 0x00C0]),
  #("unit/cast/cast", [
    0x009A,
    0x009B,
    0x04DB,
    0x00E3,
    0x0801,
    0x0802,
    0x0805,
    0x0097,
    0x0098,
    0x0831,
    0x0852,
    0x0850,
    0x084F,
    0x0141,
    0x009D,
    0x00B3,
    0x0943,
    0x0096,
    0x01AF,
  ]),
  #("unit/summon/drive", [0x0073, 0x068A, 0x068E]),
  #("unit/life/resurrection", [0x015A]),
  #("unit/movement/dash", [0x015C, 0x00DE]),
  #("unit/spell/sprint_step", [0x017E]),
  #("unit/player/weapons", [0x0177]),
  #("unit/player/innate_choice", [0x016F]),
  #("unit/sight/held_target", [0x0185]),
  #("character/chat/chat", [0x01C3, 0x01D4]),
  #("unit/spell/level_up", [0x07A5]),
  #("character/quest/quest", [0x035B, 0x0365, 0x035A, 0x0360, 0x0364, 0x035E]),
  #("character/quest/quest_turn_in", [0x035D]),
  #("character/interaction", [0x07EA, 0x0356]),
  #("character/item/inventory", [0x0182, 0x017D, 0x0149, 0x00B6]),
  #("character/item/satchel_move", [0x012A, 0x0184]),
  #("character/item/conversion", [0x00D7]),
  #("character/vendor/vendor_purchase", [0x00BE, 0x00BB]),
  #("character/vendor/vendor_sale", [0x0166, 0x0167]),
  #("character/vendor/vendor_repair", [0x014C]),
  #("character/loot_take", [0x014F, 0x01AD]),
  #("character/tradeskill/tradeskill_trainer", [0x0857]),
  #("character/tradeskill/talents", [0x084E, 0x0858]),
  #("character/tradeskill/grid_craft", [0x0851, 0x084A, 0x084D]),
  #("character/item/rune_edit", [0x0859, 0x085A, 0x085C]),
  #("character/item/rune_install", [0x085B]),
  #("character/ability/limited_action_set", [0x00B1, 0x0174]),
  #("character/ability/amp_reset", [0x0151]),
  #("character/info/info", [0x0597]),
  #("character/friendship/friendship", [
    0x03B3, 0x03B4, 0x03BC, 0x03BD, 0x03C1, 0x03C2, 0x03C7,
  ]),
  #("character/group/group", [
    0x0416, 0x0422, 0x041A, 0x042B, 0x0428, 0x0446, 0x0453,
  ]),
  #("character/guild/guild", [
    0x0477, 0x0481, 0x0490, 0x04A8, 0x04B1, 0x04B2, 0x04B3,
  ]),
  #("character/guild/guild_items", [0x0471, 0x0473]),
  #("character/mail/mail", [
    0x0168, 0x0122, 0x011E, 0x0123, 0x0124, 0x0125, 0x0126, 0x0127,
  ]),
  #("character/support/report", [0x0830, 0x0833, 0x06C5]),
  #("character/keys/keys", [0x0570, 0x056F, 0x0571]),
  #("character/path_window", [0x06BD, 0x06B2]),
  #("character/path_mission", [0x00F3]),
  #("character/daily_login", [0x078F]),
  #("character/title_grant", [0x078E]),
  #("character/reward/reward_rotation", [0x07CC]),
  #("character/reward/contract_track", [0x07CE]),
  #("character/roll/roll", [0x071B]),
  #("character/seat", [0x014E, 0x037E]),
  #("character/flight_purchase", [0x00FF]),
  #("character/generic_unlock", [0x0400]),
  #("character/loot_bag", [0x015E]),
  #("character/challenge/challenge", [0x00C5]),
  #("character/account_inventory", [0x0839]),
  #("character/who_list", [0x0959]),
  #("character/chat/custom_channels", [
    0x01BA, 0x01BD, 0x01BE, 0x01CD, 0x01CE, 0x01CF, 0x01D0, 0x01D2,
  ]),
]

/// `unit_fact_features` and the features whose messages name them in the message schema, each
/// with the ids of its messages.
pub fn feature_messages() -> List(#(String, List(Int))) {
  let messages_of = fn(feature) {
    list.filter(client_route.after_unit, fn(route) { route.feature == feature })
    |> list.map(fn(route) { route.message_id })
  }
  list.append(unit_fact_features, [
    #("character/trade/trade", messages_of(client_route.Trade)),
    #("character/instance", messages_of(client_route.Instance)),
    #("character/item_store/item_store", messages_of(client_route.ItemStore)),
    #("character/residence/decor", messages_of(client_route.HousingDecor)),
    #("character/residence/house", messages_of(client_route.HousingPlug)),
    #("character/residence/visit", messages_of(client_route.HousingVisit)),
    #("character/market/commodity", messages_of(client_route.Market)),
    #("character/market/auction", messages_of(client_route.Auction)),
    #(
      "character/friendship/friend_status",
      messages_of(client_route.FriendWindow),
    ),
    #("character/group/finder", messages_of(client_route.Finder)),
  ])
}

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
  list.flatten([
    [
      LevelFolder,
      LevelImports(
        enforced:,
        allowed: parse_allowed(text: source.read(allowed_path)),
      ),
      RootImports,
    ],
    list.map(contract_paths(), fn(path) {
      MessageModule(path:, types: case path == map_message_path {
        True -> map_message_types
        False -> []
      })
    }),
    [UnitRef, QuestLogImport],
    [QuestViewBuilder, ServiceAskers, CharacterIdMakers],
    [
      SenderNamed(
        type_name: "CharacterMessage",
        field: "from",
        field_type: "CharacterAddress",
      ),
    ],
    [rewrap_rule()],
    list.map(feature_messages(), fn(feature) {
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
    LevelFolder | LevelImports(..) | RootImports | QuestLogImport ->
      repository.sources(under: ["src"])
    MessageModule(path:, ..) -> [read_file(path)]
    UnitRef | ServiceAskers -> repository.sources(under: ["src"])
    QuestViewBuilder -> repository.sources(under: ["src", "dev", "test"])
    CharacterIdMakers -> repository.sources(under: ["src", "dev"])
    SenderNamed(..) -> [read_file(unit_message_path)]
    Rewrap(scope:, ..) -> list.map(scope, read_file)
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

/// Every place the files break the row: the rows of the levels and of the mirrored types read
/// the files together, every other row reads each file alone.
pub fn breaches(
  rule rule: Rule,
  files files: List(SourceFile),
) -> List(Breach) {
  case rule {
    LevelFolder -> folder_breaches(files:)
    LevelImports(enforced:, allowed:) ->
      import_breaches(files:, enforced:, allowed:)
    RootImports -> root_breaches(files:)
    Rewrap(scope:, pairs:) -> rewrap_breaches(files:, scope:, pairs:)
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
    LevelFolder | LevelImports(..) | RootImports | Rewrap(..) ->
      breaches(rule:, files: [file])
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
    QuestLogImport -> log_import_breaches(files: [file])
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
  variant_line(lines: syntax.numbered_lines(file:), from: 1, name:)
}

// ── The quest view ──────────────────────────────────────────────────────────

/// The module that owns the log and builds its view.
pub const quest_log_module = "genesis_prime/character/quest/quest_log"

/// The module that holds the view.
pub const quest_view_module = "genesis_prime/shared/quest/quest_view"

/// The levels whose modules never import the quest log.
const reading_levels: List(Level) = [Unit, Map, Shared]

/// A breach, at its line, for each import of the quest log by a module of the unit, map or
/// shared level.
fn log_import_breaches(files files: List(SourceFile)) -> List(Breach) {
  import_breaches_by(files:, check: fn(file, from, found) {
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
  rows rows: List(#(routing.Owner, List(client_route.Fact))),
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
) -> List(#(client_route.Fact, String)) {
  list.flat_map(function.parameters, fn(parameter) {
    case parameter.label {
      Some("picture") -> [#(client_route.PictureFact, "picture")]
      Some("facts") ->
        list.flatten([
          [#(client_route.PictureFact, "facts")],
          case string.contains(body, "facts.life") {
            True -> [#(client_route.LifeFact, "life of the facts")]
            False -> []
          },
          case string.contains(body, "facts.place") {
            True -> [#(client_route.PlaceFact, "place of the facts")]
            False -> []
          },
          case string.contains(body, "facts.control") {
            True -> [#(client_route.ControlFact, "control of the facts")]
            False -> []
          },
        ])
      Some("life") -> [#(client_route.LifeFact, "life")]
      Some("place") -> [#(client_route.PlaceFact, "place")]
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
/// the connection's glue that carries them. The character's row after the unit takes every
/// step module under `character/`, so a new one needs no edit here.
pub fn no_decode_modules(owner owner: routing.Owner) -> List(String) {
  let names = case owner {
    routing.Link -> [
      "link/character_select", "link/dropped", "character/world_entry",
      "link/hello_reply", "connection/connection", "link/link",
      "connection/link_host", "connection/entry", "connection/dropped",
    ]
    routing.Character -> [
      "character/chat/chat", "character/quest/quest",
      "character/tradeskill/tradeskill_trainer", "connection/chat",
      "connection/dev_command",
    ]
    routing.CharacterAfterUnit -> [
      "character/interaction", "character/quest/quest_turn_in",
      "character/vendor/vendor_purchase", "character/vendor/vendor_sale",
      "character/vendor/vendor_trade", "character/item/inventory",
      "character/ability/limited_action_set", "character/loot_take",
      "character/seat", "character/character_rule",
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
  let steps = case owner {
    routing.CharacterAfterUnit -> character_steps()
    routing.Link | routing.Character | routing.Unit -> []
  }
  list.append(
    list.map(names, fn(name) { source_path <> name <> ".gleam" }),
    steps,
  )
}

fn character_steps() -> List(String) {
  repository.sources(under: [source_path <> "character"])
  |> list.filter(fn(file) { string.ends_with(file.path, "_step.gleam") })
  |> list.map(fn(file) { file.path })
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

// ── Types that re-wrap another type one for one ─────────────────────────────

/// The types a variant's field may have and the variant still be a coincidence of one number.
const primitive_types = ["Int", "String", "Bool", "Float", "BitArray", "Nil"]

/// A generated codec module holds this text: its types are the codec's, not the server's.
const generated_header = "Generated from `schema.toml`"

/// The words a doc line starts with to state that a variant is no copy, and a reason follows.
const no_rewrap_marker = "Not a re-wrap:"

/// One variant of a type in the message modules, read for the row: the type as
/// `module.Type`, the variant's line, and its fields as text with each type resolved to its
/// module.
type Shape {
  Shape(
    path: String,
    type_name: String,
    variant: String,
    line: Int,
    fields: String,
  )
}

/// A breach, at the variant that sorts later, for each pair of variants of two types that
/// `pairs` does not list, one at its row of the list for each listed pair that does not
/// mirror, and one at each row that is out of order or repeated.
fn rewrap_breaches(
  files files: List(SourceFile),
  scope scope: List(String),
  pairs pairs: List(Mirrored),
) -> List(Breach) {
  let against_list =
    list_file.against_found(
      found: mirrors(files:, scope:),
      rows: pairs,
      matches: fn(each, mirror) {
        each.first == variant_key(mirror.0)
        && each.second == variant_key(mirror.1)
      },
      unlisted: fn(mirror) {
        let #(earlier, later) = mirror
        Breach(
          path: later.path,
          line: later.line,
          rule: variant_key(later)
            <> " copies "
            <> variant_key(earlier)
            <> " one for one (they hold the same fields): carry the one message type, state `/// "
            <> no_rewrap_marker
            <> " <reason>` above a variant, or list the pair in "
            <> rewrap_pairs_path,
        )
      },
      gone: fn(each) {
        Breach(
          path: rewrap_pairs_path,
          line: each.line,
          rule: each.first
            <> " and "
            <> each.second
            <> " do not mirror each other, so their row is gone from the list",
        )
      },
    )
  let disordered =
    list_file.disordered(
      rows: pairs,
      compare: fn(before, each) {
        string.compare(
          before.first <> " " <> before.second,
          each.first <> " " <> each.second,
        )
      },
      path: rewrap_pairs_path,
      line: fn(each) { each.line },
      name: fn(each) { each.first <> " " <> each.second },
      what: "is out of order or repeated in the list of mirrored pairs",
    )
  list.append(against_list, disordered)
}

/// The variant as `module.Type.Variant`.
fn variant_key(shape: Shape) -> String {
  shape.type_name <> "." <> shape.variant
}

/// For each pair of variants of two different types of the files in scope that hold the same
/// fields, the variant that sorts first and the one that sorts later, in the order of the later
/// one's place.
fn mirrors(
  files files: List(SourceFile),
  scope scope: List(String),
) -> List(#(Shape, Shape)) {
  files
  |> list.filter(fn(file) {
    list.contains(scope, file.path) && !generated(file)
  })
  |> list.flat_map(shapes_of)
  |> list.group(fn(shape) { shape.fields })
  |> dict.values
  |> list.flat_map(fn(same) {
    list.flat_map(same, fn(earlier) {
      list.filter_map(same, fn(later) {
        case
          earlier.type_name != later.type_name
          && string.compare(variant_key(earlier), variant_key(later))
          == order.Lt
        {
          True -> Ok(#(earlier, later))
          False -> Error(Nil)
        }
      })
    })
  })
  |> list.sort(fn(first, second) {
    string.compare(first.1.path, second.1.path)
    |> order.lazy_break_tie(fn() { int.compare(first.1.line, second.1.line) })
    |> order.lazy_break_tie(fn() { string.compare(first.0.path, second.0.path) })
    |> order.lazy_break_tie(fn() { int.compare(first.0.line, second.0.line) })
  })
}

/// Whether the file's header, the module doc lines that open it, holds the generated marker.
fn generated(file: SourceFile) -> Bool {
  string.split(file.text, "\n")
  |> list.take_while(fn(line) { string.starts_with(line, "////") })
  |> list.any(string.contains(_, generated_header))
}

/// What a file's types are resolved against: its own module name, its imports and the names
/// of the types it defines.
type Reading {
  Reading(module: String, imports: List(glance.Import), local: List(String))
}

/// The variants of the file that the row reads: those with two fields or more, or a field of a
/// type that is not a primitive, and no doc line that states a reason they are no copy.
fn shapes_of(file: SourceFile) -> List(Shape) {
  let module = syntax.parse(file)
  let reading =
    Reading(
      module: syntax.module_name(file.path),
      imports: list.map(module.imports, fn(each) { each.definition }),
      local: list.map(module.custom_types, fn(each) { each.definition.name }),
    )
  let lines = syntax.numbered_lines(file:)
  list.flat_map(module.custom_types, fn(definition) {
    let custom = definition.definition
    let from =
      syntax.line_of(text: file.text, byte_offset: custom.location.start)
    list.filter_map(custom.variants, fn(variant) {
      let line = variant_line(lines:, from:, name: variant.name)
      case
        is_a_shape(variant.fields)
        && !states_no_rewrap(lines:, variant_line: line)
      {
        False -> Error(Nil)
        True ->
          Ok(Shape(
            path: file.path,
            type_name: reading.module <> "." <> custom.name,
            variant: variant.name,
            line:,
            fields: string.join(
              list.map(variant.fields, field_text(_, reading:)),
              ",",
            ),
          ))
      }
    })
  })
}

/// The line, from 1, of the first line at or after `from` that starts the variant `name`; the
/// line `from` when none does.
fn variant_line(
  lines lines: List(#(Int, String)),
  from from: Int,
  name name: String,
) -> Int {
  lines
  |> list.drop(from - 1)
  |> list.find(fn(numbered) {
    string.starts_with(string.trim_start(numbered.1), name <> "(")
    || string.trim(numbered.1) == name
  })
  |> result.map(fn(numbered) { numbered.0 })
  |> result.unwrap(from)
}

/// Whether a doc line in the run of doc lines directly above the variant starts with the
/// marker and gives a reason after it.
fn states_no_rewrap(
  lines lines: List(#(Int, String)),
  variant_line variant_line: Int,
) -> Bool {
  lines
  |> list.take(variant_line - 1)
  |> list.reverse
  |> list.take_while(fn(numbered) {
    string.starts_with(string.trim_start(numbered.1), "///")
  })
  |> list.any(fn(numbered) {
    let doc = string.trim(string.drop_start(string.trim_start(numbered.1), 3))
    case string.starts_with(doc, no_rewrap_marker) {
      True ->
        string.trim(string.drop_start(doc, string.length(no_rewrap_marker)))
        != ""
      False -> False
    }
  })
}

fn is_a_shape(fields: List(glance.VariantField)) -> Bool {
  list.length(fields) >= 2
  || list.any(fields, fn(field) { !is_primitive(field_type(field)) })
}

fn field_type(field: glance.VariantField) -> glance.Type {
  case field {
    glance.LabelledVariantField(item:, ..)
    | glance.UnlabelledVariantField(item:) -> item
  }
}

fn is_primitive(type_: glance.Type) -> Bool {
  case type_ {
    glance.NamedType(name:, module: None, parameters: [], ..) ->
      list.contains(primitive_types, name)
    _ -> False
  }
}

fn field_text(field: glance.VariantField, reading reading: Reading) -> String {
  case field {
    glance.LabelledVariantField(item:, label:) ->
      label <> ":" <> type_text(item, reading:)
    glance.UnlabelledVariantField(item:) -> type_text(item, reading:)
  }
}

/// The type as text with each named type resolved to the module that defines it, so two
/// types of one name in two modules read apart and one type read by an alias reads the same.
fn type_text(type_: glance.Type, reading reading: Reading) -> String {
  case type_ {
    glance.NamedType(name:, module:, parameters:, ..) -> {
      let #(from, name) = defined_in(name:, qualifier: module, reading:)
      let arguments = case parameters {
        [] -> ""
        _ ->
          "("
          <> string.join(list.map(parameters, type_text(_, reading:)), ",")
          <> ")"
      }
      from <> "." <> name <> arguments
    }
    glance.TupleType(elements:, ..) ->
      "#("
      <> string.join(list.map(elements, type_text(_, reading:)), ",")
      <> ")"
    glance.FunctionType(parameters:, return:, ..) ->
      "fn("
      <> string.join(list.map(parameters, type_text(_, reading:)), ",")
      <> ")->"
      <> type_text(return, reading:)
    glance.VariableType(name:, ..) -> name
    glance.HoleType(name:, ..) -> "_" <> name
  }
}

/// The module that defines a named type and its name there: the import a qualifier names, the
/// import that lists the type, the file's own module when it defines the type, or the
/// prelude.
fn defined_in(
  name name: String,
  qualifier qualifier: Option(String),
  reading reading: Reading,
) -> #(String, String) {
  case qualifier {
    Some(qualifier) ->
      case syntax.module_imported_as(imports: reading.imports, qualifier:) {
        Ok(module) -> #(module, name)
        Error(Nil) -> #(qualifier, name)
      }
    None ->
      case
        list.find_map(reading.imports, fn(each) {
          list.find(each.unqualified_types, fn(listed) {
            option.unwrap(listed.alias, listed.name) == name
          })
          |> result.map(fn(listed) { #(each.module, listed.name) })
        })
      {
        Ok(found) -> found
        Error(Nil) ->
          case list.contains(reading.local, name) {
            True -> #(reading.module, name)
            False -> #("gleam", name)
          }
      }
  }
}
