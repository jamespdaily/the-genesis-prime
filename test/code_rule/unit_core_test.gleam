//// The unit's core, read as code (the Design, 4.1 and 4.2): each input the unit takes has
//// one row where it is taken, and the unit never asks. Expected values: the variants of the
//// unit's own types (`unit/message`, `unit/intent/unit`) and the unit's folder (the unit
//// level's modules) are the second source; the source of the unit's modules is read as text.

import code_rule/planted
import code_rule/repository
import code_rule/source
import code_rule/syntax
import genesis_prime/data/ascii
import gleam/int
import gleam/list
import gleam/string
import tools/owned_test

/// The text of a function of a source file: from its `fn name(` to the first closing brace that
/// starts a line.
fn body_of(text text: String, function name: String) -> String {
  let assert Ok(#(_, from)) = string.split_once(text, "fn " <> name <> "(")
    as { "the function " <> name <> " is in the file" }
  let assert Ok(#(body, _)) = string.split_once(from, "\n}\n")
    as { "the function " <> name <> " ends at a closing brace" }
  body
}

/// How many times `needle` is written in `text` at the start of a name: not as a prefix of a
/// longer name.
fn written(text text: String, needle needle: String) -> Int {
  string.split(text, needle)
  |> list.drop(1)
  |> list.filter(fn(rest) {
    case string.first(rest) {
      Ok(letter) -> !ascii.is_identifier_character(letter)
      Error(Nil) -> True
    }
  })
  |> list.length
}

/// Every constructor of the unit's inputs has one arm in the function that takes it, and none of
/// those functions has a catch-all arm: a kind added to a type is a compile error until the taker
/// (genesis_prime/unit/take) takes it, and the arm is the one place that says who takes it. The
/// nine kinds of a send keep their rows in `unit_sent.taken`.
pub fn each_unit_input_has_one_row_test() -> Nil {
  use <- owned_test.run(20_000)
  let read = fn(path) { source.SourceFile(path:, text: source.read(path)) }
  let variants = fn(path, type_names) {
    let found = syntax.variants_of(file: read(path), type_names:)
    assert found != [] as { "the types of " <> path <> " have variants" }
    found
  }
  let message = "src/genesis_prime/unit/message.gleam"
  let input = "src/genesis_prime/unit/input.gleam"
  let take = "src/genesis_prime/unit/take.gleam"
  let rows = [
    // #(file, function, prefix, the variants it takes); `take` hands an input to `decided` and
    // turns what a leaf ends into the unit's last message
    #(take, "decided", "unit_input.", variants(input, ["Input"])),
    #(take, "decided", "unit_message.", variants(message, ["LinkMessage"])),
    #(
      take,
      "from_character",
      "unit_message.",
      variants(message, ["CharacterMessage"]),
    ),
    #(
      take,
      "intended",
      "intent_unit.",
      variants("src/genesis_prime/unit/intent/unit.gleam", ["Intent"]),
    ),
    // a message of a unit feature the schema names is one arm of `intended`
    // (`Asked`), which hands it to its feature here
    #(
      take,
      "asked",
      "client_request.",
      variants("src/genesis_prime/data/message/client_request.gleam", [
        "ForUnit",
      ]),
    ),
    #(
      "src/genesis_prime/unit/unit_timer.gleam",
      "fired",
      "input.",
      variants(input, ["Timer"]),
    ),
    #(
      "src/genesis_prime/unit/sight/unit_sent.gleam",
      "taken",
      "exchange.",
      variants("src/genesis_prime/unit/exchange.gleam", ["StaySent"]),
    ),
    // the process: an input of the service shell, then the mail the shell took
    #(
      "src/genesis_prime/unit/process.gleam",
      "step",
      "step.",
      list.filter(
        variants("src/genesis_prime/platform/step/step.gleam", [
          "Event",
          "ServiceEvent",
        ]),
        fn(variant) { variant != "OwnEvent" },
      ),
    ),
    // a mail from the host is taken by the kind of what it carries (`HostTold`)
    #(
      "src/genesis_prime/unit/process.gleam",
      "input_of",
      "mail.",
      list.filter(
        variants("src/genesis_prime/unit/mail.gleam", ["Mail"]),
        fn(variant) { variant != "FromHost" },
      ),
    ),
    #(
      "src/genesis_prime/unit/process.gleam",
      "input_of",
      "unit_message.",
      variants(message, ["HostTold"]),
    ),
  ]
  let breaches =
    list.flat_map(rows, fn(row) {
      let #(path, function, prefix, variants) = row
      let body = body_of(text: source.read(path), function:)
      let counted =
        list.filter_map(variants, fn(variant) {
          case written(text: body, needle: prefix <> variant) {
            1 -> Error(Nil)
            count ->
              Ok(
                function
                <> ": "
                <> variant
                <> " has "
                <> int.to_string(count)
                <> " arms, not one",
              )
          }
        })
      case
        string.contains(body, "\n    _ ->") || string.contains(body, "_ if ")
      {
        True -> [function <> " has a catch-all arm", ..counted]
        False -> counted
      }
    })
  assert breaches == []
}

/// What a unit module may not say: an ask of another process, the character's host (which asks
/// for it), or a wait.
const asks = [
  "exchange.Asking", "step.Ask(", "AskStore", "AskMap",
  "genesis_prime/connection/character", "Waiting(holder", "Asked(character",
]

/// The unit never asks (the Design, 4.1): its messages and outs have no ask or wait
/// variant, and no module of the unit level names an ask, the character's host or a wait. The
/// unit tells the map and the character and goes on.
pub fn the_unit_never_asks_test() -> Nil {
  use <- owned_test.run(20_000)
  let kinds =
    list.flatten([
      syntax.variants_of(
        file: source.SourceFile(
          path: "src/genesis_prime/unit/out.gleam",
          text: source.read("src/genesis_prime/unit/out.gleam"),
        ),
        type_names: ["Out"],
      ),
      syntax.variants_of(
        file: source.SourceFile(
          path: "src/genesis_prime/unit/message.gleam",
          text: source.read("src/genesis_prime/unit/message.gleam"),
        ),
        type_names: ["LinkMessage", "CharacterMessage"],
      ),
      syntax.variants_of(
        file: source.SourceFile(
          path: "src/genesis_prime/unit/input.gleam",
          text: source.read("src/genesis_prime/unit/input.gleam"),
        ),
        type_names: ["Input", "Timer"],
      ),
    ])
  assert kinds != [] as "the unit's types have variants"
  let asking_kinds =
    list.filter(kinds, fn(kind) {
      string.contains(kind, "Ask") || string.contains(kind, "Wait")
    })
  assert asking_kinds == []
    as "no variant of the unit's messages or outs asks or waits"
  let unit_modules =
    repository.sources(under: ["src/genesis_prime/unit"])
    |> list.map(fn(file) { syntax.module_name(file.path) })
  assert unit_modules != [] as "the unit's folder has modules"
  let breaches =
    list.flat_map(unit_modules, fn(module) {
      let text = source.read("src/" <> module <> ".gleam")
      list.filter_map(asks, fn(ask) {
        // The unit's exchange defines the connection's asks of the map, `AskMap` and
        // `AskMapRun`; it holds no other ask.
        let defined = module == "genesis_prime/unit/exchange" && ask == "AskMap"
        // `unit/tell` names the asks of the requests it turns away from the map's tells
        // (`told_to_the_map`, whose match lists each other request so a new one is a compile
        // error): it asks nothing.
        let refused =
          module == "genesis_prime/unit/tell"
          && { ask == "AskStore" || ask == "AskMap" }
        case string.contains(text, ask) && !defined && !refused {
          True -> Ok(module <> " says " <> ask)
          False -> Error(Nil)
        }
      })
    })
  assert breaches == []
}

/// Whether the code of a module (its comment lines left out) says anything about a seed: the
/// unit's draws come from its start's seed (`UnitStart.seed`), never from the seed of the
/// script its shell takes, so the shell and the rule of the unit hold no seed at all.
fn names_a_seed(text text: String) -> Bool {
  string.split(text, "\n")
  |> list.any(fn(line) {
    !string.starts_with(string.trim(line), "//")
    && string.contains(line, "seed")
  })
}

pub fn the_unit_shell_and_rule_read_no_script_seed_test() -> Nil {
  use <- owned_test.run(20_000)
  // The rule sees a seed where the code says one, and not in a comment.
  assert names_a_seed(text: "let draws = random.new(seed: script.seed)")
  assert !names_a_seed(text: "//// the seed comes from the start")
  // The shell every service runs, the unit's rule and the supervisor that gives the unit its
  // script (`script_time` takes the clock, the timers and the hooks of a script, no seed).
  let breaches =
    list.filter(
      [
        "src/genesis_prime/platform/service/shell.gleam",
        "src/genesis_prime/unit/process.gleam",
        "src/genesis_prime/unit/supervisor.gleam",
      ],
      fn(path) { names_a_seed(text: source.read(path)) },
    )
  assert breaches == []
    as "a draw of the unit comes from the seed of its start whichever script its shell takes"
}

/// The map's asks (`map/message` `Message`), which a unit never builds: it tells its map.
const map_asks = ["Join", "Leave", "Summon", "Look"]

/// The tells only a creature makes (`map/message` `Told`): a creature's snapshot, its news, its
/// tell to a player and its end. The unit of a player builds none of them.
const creature_tells = ["Snapshot", "Broadcast", "Relay", "Expired"]

/// The built constructors of `map/message` that `files` write, each as "path builds Name", for the
/// names in `named`.
fn builds_of(
  files files: List(source.SourceFile),
  named named: List(String),
) -> List(String) {
  list.flat_map(files, fn(file) {
    syntax.references_to(
      module: syntax.parse(file),
      from: ["genesis_prime/map/message"],
      named:,
    )
    |> list.map(fn(reference) {
      let name = case reference {
        syntax.Qualified(name:, ..) -> name
        syntax.Unqualified(name:, ..) -> name
      }
      file.path <> " builds " <> name
    })
  })
}

/// The breaches of the unit level's modules: one that builds a map ask, and one outside the
/// creature's folder that builds a tell only a creature makes.
fn map_builds_by_the_unit(
  files files: List(source.SourceFile),
) -> List(String) {
  let unit_files =
    list.filter(files, fn(file) {
      string.starts_with(file.path, "src/genesis_prime/unit/")
    })
  let player_files =
    list.filter(unit_files, fn(file) {
      !string.starts_with(file.path, "src/genesis_prime/unit/creature/")
    })
  list.append(
    builds_of(files: unit_files, named: map_asks),
    builds_of(files: player_files, named: creature_tells),
  )
}

/// A unit tells its map and never asks it: no module of the unit level builds a join, a leave, a
/// summon or a look, and none outside the creature's folder builds a snapshot, a broadcast, a
/// relay or an expiry, the tells a creature alone makes.
pub fn no_unit_module_builds_a_map_ask_test() -> Nil {
  use <- owned_test.run(20_000)
  let planted_files = [
    planted.file("src/genesis_prime/unit/planted.gleam", [
      "import genesis_prime/map/message as map_message",
      "fn a() { map_message.Leave(unit: x) }",
      "fn b() { map_message.Look(unit: x) }",
      "fn c() { map_message.Expired(unit_id: 1, life: 1) }",
    ]),
    planted.file("src/genesis_prime/unit/creature/planted.gleam", [
      "import genesis_prime/map/message as map_message",
      "fn a() { map_message.Expired(unit_id: 1, life: 1) }",
      "fn b() { map_message.Summon(unit: x) }",
    ]),
    planted.file("src/genesis_prime/connection/planted.gleam", [
      "import genesis_prime/map/message as map_message",
      "fn a() { map_message.Leave(unit: x) }",
    ]),
  ]
  assert map_builds_by_the_unit(files: planted_files)
    == [
      "src/genesis_prime/unit/planted.gleam builds Look",
      "src/genesis_prime/unit/planted.gleam builds Leave",
      "src/genesis_prime/unit/creature/planted.gleam builds Summon",
      "src/genesis_prime/unit/planted.gleam builds Expired",
    ]
    as "the planted unit modules break the rule, the creature's own expiry and the connection's leave do not"
  assert map_builds_by_the_unit(files: repository.sources(under: ["src"])) == []
    as "a unit tells its map through genesis_prime/unit/tell and builds no ask of it"
}

/// The requests of the game a connection or a unit hands the platform
/// (`unit/exchange` `GameAsk`), by name: a request to the map is one variant, `TellMap`, so a
/// new tell of the map is a variant of the map's `Told`, never a new one here. A question to a
/// dungeon's copy, whichever its run, is `AskRunning`. The groups
/// service is no map and holds no connection's state, so its tell and the group tell between
/// two connections are variants of their own, as the guild invite's tell is. So are the tells of the guilds and the trades
/// service and of the channels service, the trade tell to another player's unit, the tell of the who index, the read of
/// the who table and the ask for friends' rows of it (`AskFriends`): none goes to a map.
const game_asks = [
  "AskMap", "AskMapRun", "AskRunning", "AskPresence", "AskFriends", "AskTrades",
  "AskGuilds", "TellMap", "TellMove", "TellChat", "TellFriend", "TellUnit",
  "TellGroups", "TellGroupPeer", "TellTrades", "TellTrader", "TellWhoIndex",
  "ReadWho", "TellGuilds", "TellGuildPeer", "TellChannels",
]

/// The variants of `GameAsk` that are not in the fixed list, and those of it that are missing.
fn game_asks_off_the_list(file file: source.SourceFile) -> List(String) {
  let found = syntax.variants_of(file:, type_names: ["GameAsk"])
  list.append(
    list.filter(found, fn(name) { !list.contains(game_asks, name) }),
    list.filter(game_asks, fn(name) { !list.contains(found, name) }),
  )
}

pub fn the_exchange_variants_equal_the_fixed_list_test() -> Nil {
  use <- owned_test.run(20_000)
  let planted_file =
    planted.file("src/genesis_prime/unit/exchange.gleam", [
      "pub type GameAsk {",
      "  AskMap(map: Int)",
      "  TellMap(told: Int)",
      "  TellBroadcast(unit: Int)",
      "}",
    ])
  assert game_asks_off_the_list(file: planted_file)
    == [
      "TellBroadcast", "AskMapRun", "AskRunning", "AskPresence", "AskFriends",
      "AskTrades", "AskGuilds", "TellMove", "TellChat", "TellFriend", "TellUnit",
      "TellGroups", "TellGroupPeer", "TellTrades", "TellTrader", "TellWhoIndex",
      "ReadWho", "TellGuilds", "TellGuildPeer", "TellChannels",
    ]
    as "a request built like a map tell is off the list, and each missing one is reported"
  let exchange =
    source.SourceFile(
      path: "src/genesis_prime/unit/exchange.gleam",
      text: source.read("src/genesis_prime/unit/exchange.gleam"),
    )
  assert game_asks_off_the_list(file: exchange) == []
    as "GameAsk holds the asks of a map, its run and the registry, the tell of a map, the chat, friend, unit, move, group, guild, channel and trade tells, and the who list's tell, its read and the ask for friends' rows"
}
