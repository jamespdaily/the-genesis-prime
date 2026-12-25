//// The send rule: who may send what to whom, and who may make a value others only read.
////
//// ```
//// Rule ──► breaches(rule, file) ──► every place the file breaks the row
//// Rule ──► real_breaches(rule)  ──► those places in the rule's files, but the allowed
//// ```
////
//// A map relays what creatures and players tell each other, so a viewer has one sender for
//// what concerns another unit: the map (genesis_prime/map/map `PlayerBroadcast`,
//// `Snapshot`, `Broadcast`, `Relay`, `TellCreature`). Each row of `Rule` is one place a
//// file may not do something; `real_files` says which files a row reads and `allowed` the
//// places of them that may.
////
//// - `RelayTable`: each variant of the relay's types has a doc-table row and an arm of its
////   own in its kind function, and an `Inbound` arm's source check is its row's.
//// - `Audience`: no file of `src` names an audience; the map's relation says who is told.
//// - `ConnectionTells`: a `Tell` to a `step.Connection(...)` or `step.Unit(...)` address
////   tells nothing but a move, a chat, friend, group or trade tell between characters (the told
////   character's connection holds its ignore list, which no map does) or the host's tell to its
////   own player's unit (`TellUnit`).
//// - `CreatureSends`, `CreatureWatch`: a creature's `Send` names a `Map(...)` and its one
////   `Watch` is the run's.
//// - `CreatureTold`, `RegistryTold`: a creature hears of a player from its map alone, and
////   the creature registry is told by the map's reach alone.
//// - `StandsAgain`, `LifeStamp`: a creature's next life is its map's; no tell names a life.
//// - `MoveTold`, `MoveImport`, `NewsMove`, `ConnectionMoves`: a move goes from its mover
////   to each viewer in its own copy, through no map.
//// - `UnitRemoval`, `GenerationMade`, `OwnerCopy`: one function ends a unit, one module
////   makes a generation, and the owner's copy of its viewers has its writers and readers.
//// - `MapRandom`, `SharedRandom`: the map draws no random value, and a shared file draws
////   none of its own.

import code_rule/repository
import code_rule/source.{type Breach, type SourceFile, Breach, SourceFile}
import code_rule/syntax
import genesis_prime/data/ascii
import genesis_prime/data/gap
import glance
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string

/// One row of the rule's table: what a file may not do.
pub type Rule {
  /// A relay variant with no row or arm, or a source check its row and arm disagree on;
  /// `types` is the file that declares the relay's types.
  RelayTable(types: SourceFile)
  /// A line that says `audience`, in any case.
  Audience
  /// A `Tell` to a connection or unit address of anything but a move, a chat, friend, group or
  /// trade tell or a `TellUnit`.
  ConnectionTells
  /// A creature's `Send` whose `to:` is no `Map(...)` address.
  CreatureSends
  /// A `Tell` that tells a creature, or a creature request to an address that is no map.
  CreatureTold
  /// A call of `creature_registry.tell`.
  RegistryTold
  /// A `Watch` effect of a creature's module.
  CreatureWatch
  /// A name of the creature's in-process respawn.
  StandsAgain
  /// A mention of the time a go struck a creature at.
  LifeStamp
  /// A reference to the request that tells a viewer a move.
  MoveTold
  /// An import of a move module in a file of the map, its messages or the shared folder.
  MoveImport
  /// A variant of the news type that holds a move's type or imports a move module.
  NewsMove
  /// A `Tell` of a move to a connection.
  ConnectionMoves
  /// A piece of a unit's removal named outside the one removal function.
  UnitRemoval
  /// An import of the random module or a draw of a value.
  MapRandom
  /// A draw of a value, which a shared file may not make (it may import the random module).
  SharedRandom
  /// A reference to a generation's maker.
  GenerationMade
  /// A touch of the owner's copy of its viewers outside the functions that may.
  OwnerCopy
}

/// Every row of the table, the relay's with its types read from the repository.
pub fn rules() -> List(Rule) {
  [
    RelayTable(types: SourceFile(
      path: message_path,
      text: source.read(message_path),
    )),
    Audience,
    ConnectionTells,
    CreatureSends,
    CreatureTold,
    RegistryTold,
    CreatureWatch,
    StandsAgain,
    LifeStamp,
    MoveTold,
    MoveImport,
    NewsMove,
    ConnectionMoves,
    UnitRemoval,
    MapRandom,
    SharedRandom,
    GenerationMade,
    OwnerCopy,
  ]
}

/// The name a row's breaches carry.
pub fn name(rule rule: Rule) -> String {
  case rule {
    RelayTable(..) -> "relay table"
    Audience -> "audience"
    ConnectionTells -> "connection tells"
    CreatureSends -> "creature sends"
    CreatureTold -> "creature told"
    RegistryTold -> "registry told"
    CreatureWatch -> "creature watch"
    StandsAgain -> "stands again"
    LifeStamp -> "life stamp"
    MoveTold -> "move told"
    MoveImport -> "move import"
    NewsMove -> "news move"
    ConnectionMoves -> "connection moves"
    UnitRemoval -> "unit removal"
    MapRandom -> "map random"
    SharedRandom -> "shared random"
    GenerationMade -> "generation made"
    OwnerCopy -> "owner copy"
  }
}

/// The text of a breach: the row's name, then what the file did when that says more.
pub fn text(rule rule: Rule, detail detail: String) -> String {
  case detail {
    "" -> name(rule)
    _ -> name(rule) <> ": " <> detail
  }
}

const game_directories = [
  "src/genesis_prime/character",
  "src/genesis_prime/connection",
  "src/genesis_prime/data/kind",
  "src/genesis_prime/data/world",
  "src/genesis_prime/link",
  "src/genesis_prime/unit",
]

const creature_directory = "src/genesis_prime/unit/creature"

const shared_directory = "src/genesis_prime/shared"

const world_map_directories = [
  "src/genesis_prime/data/kind",
  "src/genesis_prime/data/world",
  "src/genesis_prime/map",
  "src/genesis_prime/platform/address",
  creature_directory,
]

const relay_path = "src/genesis_prime/map/relay.gleam"

const message_path = "src/genesis_prime/map/message.gleam"

const unit_news = "src/genesis_prime/shared/unit/unit_news.gleam"

const viewers_module = "src/genesis_prime/unit/sight/viewers.gleam"

const server_path = "src/genesis_prime/root/server.gleam"

const creature_path = "src/genesis_prime/unit/creature/creature.gleam"

/// The files a row reads in the repository.
pub fn real_files(rule rule: Rule) -> List(SourceFile) {
  case rule {
    RelayTable(..) -> [
      SourceFile(path: relay_path, text: source.read(relay_path)),
    ]
    Audience -> repository.sources(under: ["src"])
    ConnectionTells | CreatureTold | OwnerCopy | ConnectionMoves ->
      list.filter(
        repository.sources(under: [shared_directory, ..game_directories]),
        fn(file) { !string.starts_with(file.path, creature_directory <> "/") },
      )
    CreatureSends | CreatureWatch -> syntax.creature_modules()
    RegistryTold | MoveTold | GenerationMade ->
      repository.sources(under: ["src", "dev"])
    StandsAgain -> repository.sources(under: world_map_directories)
    LifeStamp -> repository.sources(under: ["src", "dev"])
    MoveImport ->
      list.filter(
        repository.sources(under: [shared_directory, ..world_map_directories]),
        fn(file) { file.path != move_stamp_path },
      )
    NewsMove ->
      list.filter(repository.sources(under: [shared_directory]), fn(file) {
        file.path == unit_news
      })
    UnitRemoval -> [
      SourceFile(path: viewers_module, text: source.read(viewers_module)),
    ]
    MapRandom -> repository.sources(under: world_map_directories)
    SharedRandom -> repository.sources(under: [shared_directory])
  }
}

/// The places of a row's real files that may do what the row refuses: a file and the
/// function in it, `None` for any function of the file.
pub fn allowed(rule rule: Rule) -> List(#(String, Option(String))) {
  case rule {
    RegistryTold -> [#(server_path, Some("map_reach"))]
    CreatureWatch -> [#(creature_path, None)]
    GenerationMade -> [
      #("src/genesis_prime/map/map.gleam", None),
      #("src/genesis_prime/platform/address/generation.gleam", None),
    ]
    RelayTable(..)
    | MoveTold
    | ConnectionMoves
    | Audience
    | ConnectionTells
    | CreatureSends
    | CreatureTold
    | StandsAgain
    | LifeStamp
    | MoveImport
    | NewsMove
    | UnitRemoval
    | MapRandom
    | SharedRandom
    | OwnerCopy -> []
  }
}

/// The breaches of a row in its real files, but the allowed places.
pub fn real_breaches(rule rule: Rule) -> List(Breach) {
  let allowed = allowed(rule:)
  list.flat_map(real_files(rule:), fn(file) { breaches(rule:, file:) })
  |> list.filter(fn(breach) {
    !list.any(allowed, fn(place) {
      place.0 == breach.path
      && case place.1 {
        None -> True
        Some(function) -> string.ends_with(breach.rule, ": " <> function)
      }
    })
  })
}

/// Every place the file breaks the row, in line order.
pub fn breaches(rule rule: Rule, file file: SourceFile) -> List(Breach) {
  let found = case rule {
    RelayTable(types:) ->
      list.map(relay_breaches(file:, types:), fn(detail) { #(1, detail) })
    Audience ->
      list.map(lines_naming(file:, words: ["audience"]), fn(line) {
        #(line, "")
      })
    ConnectionTells -> connection_tells(file:)
    CreatureSends -> creature_sends(file:)
    CreatureTold -> creature_told(file:)
    RegistryTold ->
      references_in_functions(file:, from: registry_module, named: ["tell"])
    CreatureWatch -> watches(file:)
    StandsAgain -> list.map(stands_again_in(file:), fn(line) { #(line, "") })
    LifeStamp ->
      list.map(lines_naming_as_a_name(file:, words: ["struck_at_ms"]), fn(line) {
        #(line, "")
      })
    MoveTold ->
      references_in_functions(
        file:,
        from: "genesis_prime/unit/exchange",
        named: ["TellMove"],
      )
    MoveImport -> list.map(imports_a_move(file:), fn(module) { #(1, module) })
    NewsMove ->
      list.map(news_fields_of_a_move(file:), fn(variant) { #(1, variant) })
    ConnectionMoves ->
      list.filter(tells_to_a_connection(file:), fn(told) {
        told.1 == "TellMove"
      })
      |> list.map(fn(told) { #(told.0, told.2) })
    UnitRemoval -> pieces_outside(file:)
    MapRandom -> draws(file:)
    SharedRandom ->
      list.filter(draws(file:), fn(draw) {
        !string.ends_with(draw.1, "imports genesis_prime/platform/random")
      })
    GenerationMade ->
      references_in_functions(
        file:,
        from: "genesis_prime/platform/address/generation",
        named: ["first", "after"],
      )
    OwnerCopy -> owner_copy_breaches(file:)
  }
  list.sort(found, fn(first, second) { int.compare(first.0, second.0) })
  |> list.map(fn(entry) {
    Breach(path: file.path, line: entry.0, rule: text(rule, entry.1))
  })
}

// ── Lines of words ──────────────────────────────────────────────────────────

/// The lines of the file that say one of the words, in any case.
fn lines_naming(file file: SourceFile, words words: List(String)) -> List(Int) {
  syntax.numbered_lines(file:)
  |> list.filter(fn(numbered) {
    list.any(words, string.contains(string.lowercase(numbered.1), _))
  })
  |> list.map(fn(numbered) { numbered.0 })
}

/// The lines of the file that hold one of the words as a name: not as a part of a longer one.
fn lines_naming_as_a_name(
  file file: SourceFile,
  words words: List(String),
) -> List(Int) {
  syntax.numbered_lines(file:)
  |> list.filter(fn(numbered) {
    list.any(words, fn(word) { names_word(text: numbered.1, word:) })
  })
  |> list.map(fn(numbered) { numbered.0 })
}

/// The names of the creature's in-process respawn: the time it stood again at, the check of
/// a tell against it, the corpse timer's outcome, the fight's and the guard's inputs for it,
/// and the function that showed the creature again.
const stood_again_names = [
  "stood_again_ms", "struck_before_this_life", "StandsAgain", "StoodAgain",
  "Stands", "shown_again",
]

fn stands_again_in(file file: SourceFile) -> List(Int) {
  lines_naming_as_a_name(file:, words: stood_again_names)
}

/// The entries of a gap list that name an audience or a notice two senders speak of: the
/// cast's news reaches a viewer through the map, so no gap names a list of the told.
pub fn gap_entries_naming_an_audience(
  entries entries: List(gap.Entry),
) -> List(String) {
  list.filter(entries, fn(entry) {
    let text = string.lowercase(entry.missing)
    string.contains(text, "audience") || string.contains(text, "two senders")
  })
  |> list.map(fn(entry) { string.slice(entry.missing, 0, 60) })
}

/// Whether the text holds `word` as a name: not as a part of a longer one.
fn names_word(text text: String, word word: String) -> Bool {
  case string.split(text, word) {
    [] | [_] -> False
    [first, ..rest] -> follows_as_a_name(before: first, parts: rest)
  }
}

fn follows_as_a_name(before before: String, parts parts: List(String)) -> Bool {
  case parts {
    [] -> False
    [part, ..later] -> {
      let ends_a_name = case list.last(string.to_graphemes(before)) {
        Ok(character) -> ascii.is_identifier_character(character)
        Error(Nil) -> False
      }
      let starts_a_name = case string.to_graphemes(part) {
        [character, ..] -> ascii.is_identifier_character(character)
        [] -> False
      }
      case ends_a_name || starts_a_name {
        False -> True
        True -> follows_as_a_name(before: part, parts: later)
      }
    }
  }
}

// ── References, with the function they lie in ───────────────────────────────

const registry_module = "genesis_prime/unit/creature/creature_registry"

/// Each reference to one of the names of the module, however it is imported, at its
/// line, with the function it lies in as the detail.
fn references_in_functions(
  file file: SourceFile,
  from module_name: String,
  named names: List(String),
) -> List(#(Int, String)) {
  let module = syntax.parse(file)
  let starts = syntax.function_starts(module)
  syntax.references_to(module:, from: [module_name], named: names)
  |> list.map(fn(reference) {
    let at = syntax.location_of(reference).start
    #(
      syntax.line_of(text: file.text, byte_offset: at),
      syntax.enclosing(functions: starts, offset: at),
    )
  })
}

/// The functions of the file that call `creature_registry.tell`, as `path:function`.
pub fn registry_tellers(file file: SourceFile) -> List(String) {
  references_in_functions(file:, from: registry_module, named: ["tell"])
  |> list.map(fn(found) { file.path <> ":" <> found.1 })
  |> list.unique
}

/// The `Watch` effects the file builds, one entry for each, with the function it lies in.
fn watches(file file: SourceFile) -> List(#(Int, String)) {
  let starts = syntax.function_starts(syntax.parse(file))
  syntax.calls(syntax.parse(file))
  |> list.filter(syntax.is_step_effect(_, name: "Watch"))
  |> list.map(fn(call) {
    #(
      syntax.line_of(text: file.text, byte_offset: call.function.start),
      syntax.enclosing(functions: starts, offset: call.function.start),
    )
  })
}

// ── Effects and their addresses ─────────────────────────────────────────────

/// The name of the variant an expression calls, written `Name(...)` or `qualifier.Name(...)`,
/// or `""` for any other expression.
fn called_variant(expression expression: glance.Expression) -> String {
  case expression {
    glance.Call(function: glance.Variable(name:, ..), ..) -> name
    glance.Call(function: glance.FieldAccess(label:, ..), ..) -> label
    _ -> ""
  }
}

/// The request a `Tell` effect gives, without the platform's `AskGame` that wraps each of
/// the game's own asks.
fn game_ask(expression expression: glance.Expression) -> glance.Expression {
  case expression {
    glance.Call(arguments: [glance.UnlabelledField(item:)], ..)
    | glance.Call(
        arguments: [glance.LabelledField(label: "ask", item:, ..)],
        ..,
      ) ->
      case called_variant(expression:) {
        "AskGame" -> item
        _ -> expression
      }
    _ -> expression
  }
}

fn request_told(request request: Option(glance.Expression)) -> String {
  case request {
    Some(expression) -> called_variant(expression: game_ask(expression:))
    None -> ""
  }
}

/// Whether the call gives a `request:` of its own: the connection rule's `Tell` effect does,
/// the chat feature's effect of the same name gives a `tell:`.
fn gives_a_request(call call: syntax.Call) -> Bool {
  list.any(call.arguments, fn(argument) {
    case argument {
      glance.LabelledField(label: "request", ..)
      | glance.ShorthandField(label: "request", ..) -> True
      glance.LabelledField(..)
      | glance.ShorthandField(..)
      | glance.UnlabelledField(..) -> False
    }
  })
}

fn tells_a_connection(call call: syntax.Call) -> Bool {
  use <- bool.guard(
    when: !syntax.is_step_effect(call, name: "Tell") || !gives_a_request(call:),
    return: False,
  )
  case
    syntax.argument(
      arguments: call.arguments,
      label: "to",
      position: syntax.FirstArgument,
    )
  {
    Some(address) ->
      syntax.calls_variant(address, qualifier: "step", name: "Connection")
      || syntax.calls_variant(address, qualifier: "step", name: "Unit")
    None -> False
  }
}

/// The `Tell` effects of the file whose `to:` is a `step.Connection(...)` or `step.Unit(...)`
/// address: each with its line, the variant of its request and the function it lies in.
fn tells_to_a_connection(
  file file: SourceFile,
) -> List(#(Int, String, String)) {
  let starts = syntax.function_starts(syntax.parse(file))
  syntax.calls(syntax.parse(file))
  |> list.filter(tells_a_connection)
  |> list.map(fn(call) {
    #(
      syntax.line_of(text: file.text, byte_offset: call.function.start),
      request_told(request: syntax.argument(
        arguments: call.arguments,
        label: "request",
        position: syntax.LastArgument,
      )),
      syntax.enclosing(functions: starts, offset: call.function.start),
    )
  })
}

fn connection_tells(file file: SourceFile) -> List(#(Int, String)) {
  tells_to_a_connection(file:)
  |> list.filter(fn(told) {
    told.1 != "TellMove"
    && told.1 != "TellChat"
    && told.1 != "TellFriend"
    && told.1 != "TellGroupPeer"
    && told.1 != "TellGuildPeer"
    && told.1 != "TellTrader"
    && told.1 != "TellUnit"
  })
  |> list.map(fn(told) { #(told.0, "") })
}

fn creature_sends(file file: SourceFile) -> List(#(Int, String)) {
  syntax.calls(syntax.parse(file))
  |> list.filter_map(fn(call) {
    let line = syntax.line_of(text: file.text, byte_offset: call.function.start)
    case syntax.is_step_effect(call, name: "Send") {
      False -> Error(Nil)
      True ->
        case
          syntax.argument(
            arguments: call.arguments,
            label: "to",
            position: syntax.FirstArgument,
          )
        {
          Some(address) ->
            case syntax.calls_variant(address, qualifier: "step", name: "Map") {
              True -> Error(Nil)
              False -> Ok(#(line, ""))
            }
          None -> Ok(#(line, ""))
        }
    }
  })
}

/// Whether a request is the map's `TellMap` of a `TellCreature` (`map/message` `Told`): a
/// creature's tell is the map's tell, which the map relays to the creature.
fn tells_a_creature_through_the_map(
  request request: glance.Expression,
) -> Bool {
  case game_ask(expression: request) {
    glance.Call(arguments:, ..) as wrapper ->
      syntax.calls_variant(wrapper, qualifier: "exchange", name: "TellMap")
      && case
        syntax.argument(
          arguments:,
          label: "told",
          position: syntax.FirstArgument,
        )
      {
        Some(told) ->
          syntax.calls_variant(
            told,
            qualifier: "map_message",
            name: "TellCreature",
          )
        None -> False
      }
    _ -> False
  }
}

fn creature_told(file file: SourceFile) -> List(#(Int, String)) {
  syntax.calls(syntax.parse(file))
  |> list.filter_map(fn(call) {
    let is_tell = syntax.is_step_effect(call, name: "Tell")
    let to =
      syntax.argument(
        arguments: call.arguments,
        label: "to",
        position: syntax.FirstArgument,
      )
    let to_a_creature = case to {
      Some(address) ->
        syntax.calls_variant(address, qualifier: "step", name: "Creature")
      None -> False
    }
    let to_a_map = case to {
      Some(address) ->
        syntax.calls_variant(address, qualifier: "step", name: "Map")
      None -> False
    }
    let tells_the_creature = case
      syntax.argument(
        arguments: call.arguments,
        label: "request",
        position: syntax.LastArgument,
      )
    {
      Some(request) -> tells_a_creature_through_the_map(request:)
      None -> False
    }
    case is_tell && { to_a_creature || { tells_the_creature && !to_a_map } } {
      True ->
        Ok(#(
          syntax.line_of(text: file.text, byte_offset: call.function.start),
          "",
        ))
      False -> Error(Nil)
    }
  })
}

// ── Moves ───────────────────────────────────────────────────────────────────

const move_stamp_path = "src/genesis_prime/shared/unit/move_stamp.gleam"

const move_modules = [
  "genesis_prime/shared/unit/move_stamp",
  "genesis_prime/data/message/relayed_movement",
]

fn imports_a_move(file file: SourceFile) -> List(String) {
  syntax.imported_modules(file)
  |> list.filter(list.contains(move_modules, _))
  |> list.sort(string.compare)
}

/// The types a move is made of, by the names the client's reader and the relay give them.
const move_types = ["Move", "RelayedMovement", "UnitPositionCommand"]

/// The variants of the file's custom type `News` that hold, at any depth, a type a move is
/// made of.
fn news_fields_of_a_move(file file: SourceFile) -> List(String) {
  list.flat_map(syntax.parse(file).custom_types, fn(definition) {
    case definition.definition.name {
      "News" ->
        list.filter(definition.definition.variants, holds_a_move)
        |> list.map(fn(variant) { variant.name })
      _ -> []
    }
  })
}

fn holds_a_move(variant variant: glance.Variant) -> Bool {
  list.any(variant.fields, fn(field) {
    list.any(type_names(of: field.item), list.contains(move_types, _))
  })
}

fn type_names(of type_: glance.Type) -> List(String) {
  case type_ {
    glance.NamedType(name:, parameters:, ..) -> [
      name,
      ..list.flat_map(parameters, type_names)
    ]
    glance.TupleType(elements:, ..) -> list.flat_map(elements, type_names)
    glance.FunctionType(parameters:, return:, ..) ->
      list.flat_map([return, ..parameters], type_names)
    glance.VariableType(..) | glance.HoleType(..) -> []
  }
}

// ── The unit's removal ──────────────────────────────────────────────────────

const the_one_function = "unit_removed"

const removal_pieces = [
  "unit_forgotten", "cast_loses_unit", "finishes_of_forgotten_casts",
]

/// The lines where a function of the file other than the one removal function names a
/// piece of a removal; a piece of another module that has the same name is not one.
fn pieces_outside(file file: SourceFile) -> List(#(Int, String)) {
  let module = syntax.parse(file)
  module.functions
  |> list.flat_map(fn(definition) {
    case definition.definition.name == the_one_function {
      True -> []
      False ->
        glance.Module(..module, functions: [definition])
        |> syntax.references
        |> list.filter(fn(reference) {
          case reference {
            syntax.Unqualified(name:, ..) -> list.contains(removal_pieces, name)
            syntax.Qualified(..) -> False
          }
        })
        |> list.map(fn(reference) {
          #(
            syntax.line_of(
              text: file.text,
              byte_offset: syntax.location_of(reference).start,
            ),
            "",
          )
        })
    }
  })
}

// ── Random values ───────────────────────────────────────────────────────────

/// The functions a file must not call: `#(module, function)`.
const drawing_calls = [
  #("gleam/int", "random"),
  #("gleam/float", "random"),
  #("gleam/list", "shuffle"),
]

/// What the file draws: an import of `genesis_prime/platform/random` and a call or reference of
/// `int.random`, `float.random` or `list.shuffle` however the module is imported (aliased,
/// or the function imported unqualified, under another name too), each with its line and
/// the module's own name.
fn draws(file file: SourceFile) -> List(#(Int, String)) {
  let module = syntax.parse(file)
  let imports =
    list.filter_map(module.imports, fn(definition) {
      case definition.definition.module == "genesis_prime/platform/random" {
        True ->
          Ok(#(
            definition.definition.location.start,
            "imports genesis_prime/platform/random",
          ))
        False -> Error(Nil)
      }
    })
  let calls =
    list.flat_map(drawing_calls, fn(drawing) {
      let #(from, function) = drawing
      let written = case list.last(string.split(from, "/")) {
        Ok(last) -> last <> "." <> function
        Error(Nil) -> function
      }
      syntax.references_to(module:, from: [from], named: [function])
      |> list.map(fn(reference) {
        #(syntax.location_of(reference).start, "calls " <> written)
      })
    })
  list.append(imports, calls)
  |> list.map(fn(entry) {
    #(syntax.line_of(text: file.text, byte_offset: entry.0), entry.1)
  })
}

// ── The relay's table ───────────────────────────────────────────────────────

/// The types the relay table has a row for each variant of, with the function that gives
/// each variant's kind. `Landing` is what a player's connection lands on another through
/// the map.
const relay_tables = [
  #("Payload", "kind_of"),
  #("Inbound", "inbound_kind_of"),
  #("Landing", "landing_kind_of"),
]

fn tabled(file file: SourceFile) -> List(String) {
  list.map(syntax.table_rows(file:), fn(row) { row.0 })
}

fn clauses(file file: SourceFile) -> List(#(String, glance.Clause)) {
  syntax.parse(file).functions
  |> list.filter(fn(definition) {
    list.any(relay_tables, fn(table) { table.1 == definition.definition.name })
  })
  |> list.flat_map(fn(definition) {
    list.flat_map(definition.definition.body, fn(statement) {
      case statement {
        glance.Expression(glance.Case(clauses:, ..)) ->
          list.map(clauses, fn(clause) { #(definition.definition.name, clause) })
        glance.Expression(_)
        | glance.Use(..)
        | glance.Assignment(..)
        | glance.Assert(..) -> []
      }
    })
  })
}

fn named_by(clause clause: glance.Clause) -> List(String) {
  list.flatten(clause.patterns)
  |> list.filter_map(fn(pattern) {
    case pattern {
      glance.PatternVariant(constructor:, ..) -> Ok(constructor)
      glance.PatternInt(..)
      | glance.PatternFloat(..)
      | glance.PatternString(..)
      | glance.PatternDiscard(..)
      | glance.PatternVariable(..)
      | glance.PatternTuple(..)
      | glance.PatternList(..)
      | glance.PatternAssignment(..)
      | glance.PatternConcatenate(..)
      | glance.PatternBitString(..) -> Error(Nil)
    }
  })
}

/// Whether the source-check cell of each `Inbound` row of the doc table says there is
/// none (it starts "none"), by the variant's name.
fn tabled_without_sender_check(
  file file: SourceFile,
  types types: SourceFile,
) -> List(#(String, Bool)) {
  let inbound = syntax.variants_of(file: types, type_names: ["Inbound"])
  syntax.table_rows(file:)
  |> list.filter(fn(row) { list.contains(inbound, row.0) })
  |> list.map(fn(row) { #(row.0, string.starts_with(row.1, "none")) })
}

/// Whether each arm of `inbound_kind_of` gives `NoSourceCheck` as the `source:` of its
/// `InboundKind`, by the variant's name; an arm whose body is not an `InboundKind(...)`
/// call with a `source:` that is a bare variant is `Error(Nil)`, unread.
fn armed_without_sender_check(
  file file: SourceFile,
) -> List(#(String, Result(Bool, Nil))) {
  list.filter(clauses(file:), fn(entry) { entry.0 == "inbound_kind_of" })
  |> list.flat_map(fn(entry) {
    let checked = case entry.1.body {
      glance.Call(arguments:, ..) ->
        case
          syntax.argument(
            arguments:,
            label: "source",
            position: syntax.LastArgument,
          )
        {
          Some(glance.Variable(name:, ..)) -> Ok(name == "NoSourceCheck")
          Some(_) | None -> Error(Nil)
        }
      _ -> Error(Nil)
    }
    list.map(named_by(clause: entry.1), fn(name) { #(name, checked) })
  })
}

/// What the file breaks: a variant with no table row, a row for no variant, a variant that
/// has no arm of its own in its kind function, and a source check the row and arm differ on.
fn relay_breaches(
  file file: SourceFile,
  types types: SourceFile,
) -> List(String) {
  let named =
    syntax.variants_of(
      file: types,
      type_names: list.map(relay_tables, fn(table) { table.0 }),
    )
  let rows = tabled(file:)
  let arms = list.map(clauses(file:), fn(entry) { named_by(clause: entry.1) })
  list.flatten([
    list.filter(named, fn(name) { !list.contains(rows, name) })
      |> list.map(fn(name) { "no table row for " <> name }),
    list.filter(rows, fn(name) { !list.contains(named, name) })
      |> list.map(fn(name) { "a table row for no variant: " <> name }),
    list.filter(named, fn(name) { !list.contains(arms, [name]) })
      |> list.map(fn(name) {
        "no arm of its own in its kind function for " <> name
      }),
    list.filter_map(
      syntax.variants_of(file: types, type_names: ["Inbound"]),
      fn(name) {
        case list.key_find(armed_without_sender_check(file:), name) {
          Error(Nil) -> Error(Nil)
          Ok(Error(Nil)) ->
            Ok("the source check of " <> name <> " cannot be read from its arm")
          Ok(Ok(armed)) ->
            case
              list.key_find(tabled_without_sender_check(file:, types:), name)
            {
              Ok(tabled) if tabled != armed ->
                Ok(
                  "the source check of "
                  <> name
                  <> " differs between its row and its arm",
                )
              Ok(_) | Error(Nil) -> Error(Nil)
            }
        }
      },
    ),
  ])
}

// ── The owner's copy of its viewers ─────────────────────────────────────────

/// The functions that write the copy: the one function of the viewers' module, and the
/// unit's start, which starts it empty.
pub const copy_writers = [
  #(viewers_module, "viewers_changed"),
  #("src/genesis_prime/unit/state.gleam", "new"),
]

/// The functions that call the writer: the two notices.
const notice_takers = ["map_sent", "viewer_unseen"]

/// The functions that read the copy.
pub const copy_readers = [
  #(viewers_module, "map_sent"),
  #(viewers_module, "viewer_unseen"),
  #(viewers_module, "unit_departed"),
  #(viewers_module, "viewers_changed"),
  #("src/genesis_prime/unit/state.gleam", "sorted_viewers"),
  // The address of each player in sight, which a trade's invite is told to.
  #("src/genesis_prime/unit/state.gleam", "facts_of"),
  #("src/genesis_prime/unit/spell/casting.gleam", "caster_of"),
  #("src/genesis_prime/unit/spell/casting.gleam", "attacker_of"),
  #("src/genesis_prime/unit/life/landing.gleam", "changed"),
  #("src/genesis_prime/unit/life/landing.gleam", "events_told"),
]

/// What a file does with the copy at a place: it writes it, reads it or calls the writer.
type Touch {
  Writes
  Reads
  CallsTheWriter
}

type Touched {
  Touched(line: Int, function: String, touch: Touch)
}

fn sets_viewers(expression expression: glance.Expression) -> Bool {
  case expression {
    glance.RecordUpdate(constructor:, fields:, ..) ->
      constructor == "State"
      && list.any(fields, fn(field) { field.label == "viewers" })
    glance.Call(function:, arguments:, ..) ->
      constructs_entered(function:)
      && list.any(arguments, fn(argument) {
        case argument {
          glance.LabelledField(label: "viewers", ..) -> True
          glance.LabelledField(..)
          | glance.UnlabelledField(..)
          | glance.ShorthandField(..) -> False
        }
      })
    _ -> False
  }
}

fn constructs_entered(function function: glance.Expression) -> Bool {
  case function {
    glance.Variable(name: "State", ..) -> True
    glance.FieldAccess(label: "State", ..) -> True
    _ -> False
  }
}

fn touches(file file: SourceFile) -> List(Touched) {
  let module = syntax.parse(file)
  list.flat_map(module.functions, fn(definition) {
    let function = definition.definition
    let inside =
      syntax.expressions(glance.Module(..module, functions: [definition]))
    list.filter_map(inside, fn(expression) {
      let line = fn(span: glance.Span) {
        syntax.line_of(text: file.text, byte_offset: span.start)
      }
      case expression {
        glance.FieldAccess(label: "viewers", location:, ..) ->
          Ok(Touched(
            line: line(location),
            function: function.name,
            touch: Reads,
          ))
        glance.Call(
          function: glance.Variable(name: "viewers_changed", ..),
          location:,
          ..,
        ) ->
          Ok(Touched(
            line: line(location),
            function: function.name,
            touch: CallsTheWriter,
          ))
        _ ->
          case sets_viewers(expression:) {
            True ->
              Ok(Touched(
                line: line(syntax.span_of(expression)),
                function: function.name,
                touch: Writes,
              ))
            False -> Error(Nil)
          }
      }
    })
  })
}

/// The touches of the file that the rule does not allow, each with its line.
fn owner_copy_breaches(file file: SourceFile) -> List(#(Int, String)) {
  list.filter_map(touches(file:), fn(touched) {
    let allowed = case touched.touch {
      Writes -> list.contains(copy_writers, #(file.path, touched.function))
      Reads -> list.contains(copy_readers, #(file.path, touched.function))
      CallsTheWriter ->
        file.path == viewers_module
        && list.contains(notice_takers, touched.function)
    }
    case allowed {
      True -> Error(Nil)
      False ->
        Ok(#(
          touched.line,
          touched.function
            <> case touched.touch {
            Writes -> " writes the copy"
            Reads -> " reads the copy"
            CallsTheWriter -> " calls the writer"
          },
        ))
    }
  })
}

/// The functions of the file that touch the copy, for the check that the rule's lists name
/// real places.
pub fn touching_functions(file file: SourceFile) -> List(#(String, String)) {
  list.map(touches(file:), fn(touched) { #(file.path, touched.function) })
}
