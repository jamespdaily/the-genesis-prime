//// The send rule: every planted case of the twelve rules it merged (who sends what to whom
//// through the map, and who makes a value others only read) is a row of one table, each in
//// made-up files with the expectation its old test held. The last tests run every row over
//// the tree and check what a row's lists name. Expected values are the rules': a viewer has
//// one sender for what concerns another unit, the map (genesis_prime/map/map
//// `PlayerBroadcast`, `Snapshot`, `Broadcast`, `Relay`), and a move goes from its mover to
//// each viewer in its own copy through no map.

import code_rule/planted
import code_rule/rule_report
import code_rule/send_rule.{
  type Rule, Audience, ConnectionMoves, ConnectionTells, CreatureSends,
  CreatureTold, CreatureWatch, GenerationMade, LifeStamp, MapRandom, MoveImport,
  MoveTold, NewsMove, OwnerCopy, RegistryTold, RelayTable, SharedRandom,
  StandsAgain, UnitRemoval,
}
import code_rule/source.{type Breach, type SourceFile, Breach, SourceFile}
import code_rule/syntax
import genesis_prime/data/gap
import genesis_prime/unit/life/landing as connection_landing
import gleam/list
import gleam/string
import tools/owned_test
import unitest

const game_directory = "src/genesis_prime"

const world_map_directory = "src/genesis_prime/unit/creature"

const relay_path = "src/genesis_prime/map/relay.gleam"

const message_path = "src/genesis_prime/map/message.gleam"

const viewers_path = "src/genesis_prime/unit/sight/viewers.gleam"

/// One planted case: the rule's row, the file read, what the rule reports as a line and a
/// detail, and why.
type Case {
  Case(
    rule: Rule,
    file: SourceFile,
    expected: List(#(Int, String)),
    reason: String,
  )
}

fn at(lines: List(Int)) -> List(#(Int, String)) {
  list.map(lines, fn(line) { #(line, "") })
}

fn expected_breaches(row: Case) -> List(Breach) {
  list.map(row.expected, fn(entry) {
    Breach(
      path: row.file.path,
      line: entry.0,
      rule: send_rule.text(row.rule, entry.1),
    )
  })
}

fn relay_case() -> Case {
  let planted_file =
    planted.file(path: relay_path, lines: [
      "//// | Payload | Kind | Destination check | Source check |",
      "//// |---|---|---|---|",
      "//// | `News` | news | stay | none |",
      "//// | `Gone` | a row for no variant | stay | none |",
      "//// | `Strike` | a player's strike | the creature | the sender is a player of the map |",
      "",
      "pub type Payload {",
      "  News(a: Int)",
      "  Struck(a: Int)",
      "  Credit(a: Int)",
      "}",
      "",
      "pub type Inbound {",
      "  Strike(a: Int)",
      "  TargetMoved(a: Int)",
      "  Despawn(a: Int)",
      "}",
      "",
      "pub fn kind_of(payload: Payload) -> Int {",
      "  case payload {",
      "    News(..) -> 1",
      "    Struck(..) | Credit(..) -> 2",
      "  }",
      "}",
      "",
      "pub fn inbound_kind_of(inbound: Inbound) -> Int {",
      "  case inbound {",
      "    Strike(..) ->",
      "      // a comment between the pattern and the body",
      "      InboundKind(destination: RunningCreature, source: NoSourceCheck)",
      "    TargetMoved(..) | Despawn(..) -> 2",
      "  }",
      "}",
    ])
  Case(
    RelayTable(types: planted_file),
    planted_file,
    list.map(
      [
        "no table row for Struck",
        "no table row for Credit",
        "no table row for TargetMoved",
        "no table row for Despawn",
        "a table row for no variant: Gone",
        "no arm of its own in its kind function for Struck",
        "no arm of its own in its kind function for Credit",
        "no arm of its own in its kind function for TargetMoved",
        "no arm of its own in its kind function for Despawn",
        "the source check of Strike differs between its row and its arm",
        "the source check of TargetMoved cannot be read from its arm",
        "the source check of Despawn cannot be read from its arm",
      ],
      fn(detail) { #(1, detail) },
    ),
    "a variant of either type with no row, a row for no variant, a variant sharing an arm, a row whose source check is not its arm's and an arm whose source check is no bare variant are each found",
  )
}

fn cases() -> List(Case) {
  let connection_tells_file =
    planted.file(path: game_directory <> "/connection/state.gleam", lines: [
      "fn news() {",
      "  OwnEffect(step.Tell(to: step.Connection(viewer.0), request: TellBroadcast(unit: a, news: c)))",
      "}",
      "",
      "fn a_heal() {",
      "  OwnEffect(step.Tell(",
      "    to: step.Connection(connection: strike.from),",
      "    request: TellLanding(unit: a, to: c, landing: e),",
      "  ))",
      "}",
      "",
      "fn a_line() {",
      "  OwnEffect(step.Tell(to: step.Connection(to), request: TellSay(unit: a, said: c)))",
      "}",
      "",
      "fn a_whisper() {",
      "  OwnEffect(step.Tell(to: step.Connection(from), request: AskGame(TellChat(tell: Heard(whisper: 1, name: n)))))",
      "}",
      "",
      "fn to_the_map() {",
      "  OwnEffect(step.Tell(to: step.Map(map: a, incarnation: b), request: TellBroadcast(connection: c, stay: s, news: n)))",
      "}",
      "",
      "fn a_move() {",
      "  OwnEffect(step.Tell(to: step.Unit(v), request: AskGame(exchange.TellMove(move: m))))",
      "}",
    ])
  [
    relay_case(),
    Case(
      Audience,
      planted.file(path: game_directory <> "/unit/cast/state.gleam", lines: [
        "pub type State {",
        "  State(audience: Dict(Int, Set(ConnectionId)))",
        "}",
        "",
        "pub fn audience_joined(cast cast: State) -> State {",
        "  cast",
        "}",
        "",
        "fn another() {",
        "  Nil",
        "}",
      ]),
      at([2, 5]),
      "a field and a function named after the audience are found, and another line is not",
    ),
    Case(
      ConnectionTells,
      connection_tells_file,
      at([2, 6, 13]),
      "a tell to a connection of news, a landing or a line is found, and a whisper's reply, a tell to the map and a move are not",
    ),
    Case(
      ConnectionMoves,
      connection_tells_file,
      [#(25, "a_move")],
      "a move told to a connection is found with its function, and a landing, a line, a whisper's reply and a map tell are not",
    ),
    Case(
      CreatureSends,
      planted.file(path: world_map_directory <> "/creature.gleam", lines: [
        "fn to_the_map() {",
        "  OwnEffect(Send(to: Map(map: a, incarnation: b), message: m))",
        "}",
        "",
        "fn qualified() {",
        "  Send(to: step.Map(map: a, incarnation: b), message: m)",
        "}",
        "",
        "fn to_a_connection() {",
        "  OwnEffect(Send(to: Connection(viewer.0), message: m))",
        "}",
        "",
        "fn to_the_address_the_strike_came_from() {",
        "  OwnEffect(Send(to: tell.from, message: m))",
        "}",
        "",
        "fn a_qualified_send_to_a_connection() {",
        "  step.Send(to: Connection(viewer.0), message: m)",
        "}",
      ]),
      at([10, 14, 18]),
      "a send to a connection, qualified or not, or to the address a strike came from is found, and a send to a map is not",
    ),
    Case(
      CreatureTold,
      planted.file(path: game_directory <> "/unit/spell/casting.gleam", lines: [
        "fn to_the_map() {",
        "  OwnEffect(step.Tell(to: step.Map(map: a, incarnation: b), request: r))",
        "}",
        "",
        "fn to_a_connection() {",
        "  OwnEffect(step.Tell(to: step.Connection(c), request: r))",
        "}",
        "",
        "fn to_a_creature() {",
        "  OwnEffect(step.Tell(to: step.Creature(map: a, incarnation: b, unit_id: u, life: l), request: r))",
        "}",
        "",
        "fn to_a_creature_unqualified() {",
        "  OwnEffect(Tell(to: Creature(map: a, incarnation: b, unit_id: u, life: l), request: r))",
        "}",
        "",
        "fn a_creature_request_to_an_address_held_in_a_variable(to) {",
        "  OwnEffect(step.Tell(to:, request: AskGame(exchange.TellMap(told: map_message.TellCreature(a, b, c, d)))))",
        "}",
        "",
        "fn a_creature_request_to_the_map() {",
        "  OwnEffect(step.Tell(to: step.Map(map: a, incarnation: b), request: AskGame(exchange.TellMap(told: map_message.TellCreature(a, b, c, d)))))",
        "}",
      ]),
      at([10, 14, 18]),
      "a tell to a creature, qualified or not, and a creature request to an address held in a variable are found; a tell to a map or a connection, and a creature request to the map, are not",
    ),
    Case(
      RegistryTold,
      planted.file(path: "src/genesis_prime/root/server.gleam", lines: [
        "import genesis_prime/unit/creature/creature_registry",
        "",
        "fn map_reach() {",
        "  creature_registry.tell(a)",
        "}",
        "",
        "fn finds() {",
        "  creature_registry.find(a)",
        "}",
      ]),
      [#(4, "map_reach")],
      "the function that tells the registry is found, and a lookup is not a tell",
    ),
    Case(
      RegistryTold,
      planted.file(path: "src/genesis_prime/other.gleam", lines: [
        "import genesis_prime/unit/creature/creature_registry as registry",
        "",
        "fn tell_creature() {",
        "  registry.tell(a)",
        "}",
      ]),
      [#(4, "tell_creature")],
      "a tell through the module's alias is found",
    ),
    Case(
      RegistryTold,
      planted.file(path: "dev/load/load_tool.gleam", lines: [
        "import genesis_prime/unit/creature/creature_registry",
        "",
        "fn walks() {",
        "  creature_registry.tell(a)",
        "}",
      ]),
      [#(4, "walks")],
      "a tell from a load tool is found",
    ),
    Case(
      CreatureWatch,
      planted.file(path: world_map_directory <> "/creature.gleam", lines: [
        "fn the_run() {",
        "  OwnEffect(Watch(watch: run_watch, target: Map(a, b)))",
        "}",
        "",
        "fn a_connection(by) {",
        "  step.Watch(watch: w, target: Connection(by))",
        "}",
        "",
        "fn an_unwatch(w) {",
        "  step.Unwatch(watch: w)",
        "}",
      ]),
      [#(2, "the_run"), #(6, "a_connection")],
      "a watch, qualified or not, is found; an Unwatch is none",
    ),
    Case(
      StandsAgain,
      planted.file(path: world_map_directory <> "/creature.gleam", lines: [
        "fn corpse() {",
        "  StandsAgain(life:) -> stood_again(state:, now_ms:)",
        "}",
        "",
        "fn fight() {",
        "  creature_fight.StoodAgain",
        "}",
        "",
        "fn guard() {",
        "  creature_guard.Stands",
        "}",
        "",
        "fn tells() {",
        "  struck_before_this_life(state:, struck_at_ms:)",
        "}",
        "",
        "fn shown() {",
        "  shown_again(state:)",
        "}",
        "",
        "fn the_time() {",
        "  State(..state, stood_again_ms: Some(now_ms))",
        "}",
        "",
        "fn other_names() {",
        "  NameStands -> Expires",
        "  my_stood_again_ms",
        "}",
      ]),
      at([2, 6, 10, 14, 18, 22]),
      "each name of the in-process respawn is found at its line, and a longer name that holds one is not",
    ),
    Case(
      LifeStamp,
      planted.file(
        path: "src/genesis_prime/platform/client_connection.gleam",
        lines: [
          "TellThrown(throw: Throw, struck_at_ms: Int)",
          "TellDespawn(delay_ms: Int, went_at_ms: Int)",
          "my_struck_at_ms",
        ],
      ),
      at([1]),
      "a tell's field is found at its line, and a longer name or a tell without it is not",
    ),
    Case(
      LifeStamp,
      planted.file(
        path: "src/genesis_prime/unit/cast/creature_view.gleam",
        lines: ["Told(life: Int, struck_at_ms: Int, target: ViewTarget)"],
      ),
      at([1]),
      "the caster's view of a creature is not exempt",
    ),
    Case(
      MoveTold,
      planted.file(path: world_map_directory <> "/map.gleam", lines: [
        "import genesis_prime/unit/exchange",
        "import genesis_prime/unit/exchange as requests",
        "import genesis_prime/unit/exchange.{TellMove as Moves}",
        "",
        "fn qualified() {",
        "  exchange.TellMove(stay: a, move: b)",
        "}",
        "",
        "fn aliased() {",
        "  requests.TellMove(stay: a, move: b)",
        "}",
        "",
        "fn unqualified() {",
        "  Moves(stay: a, move: b)",
        "}",
        "",
        "fn another_request() {",
        "  exchange.TellBroadcast(connection: a, stay: b, news: c)",
        "}",
      ]),
      [#(6, "qualified"), #(10, "aliased"), #(14, "unqualified")],
      "a build through the module, through its alias and through an unqualified import is found, and another request is not",
    ),
    Case(
      MoveImport,
      planted.file(path: world_map_directory <> "/relay.gleam", lines: [
        "import genesis_prime/shared/unit/move_stamp",
        "import genesis_prime/data/message/relayed_movement.{type RelayedMovement}",
        "import genesis_prime/unit/movement/movement",
      ]),
      [
        #(1, "genesis_prime/data/message/relayed_movement"),
        #(1, "genesis_prime/shared/unit/move_stamp"),
      ],
      "an import of a move module is found, and another module is not",
    ),
    Case(
      NewsMove,
      planted.file(
        path: "src/genesis_prime/shared/unit/unit_news.gleam",
        lines: [
          "pub type News {",
          "  Health(points: Int)",
          "  Moving(commands: List(RelayedMovement))",
          "  Walked(at: option.Option(unit_position_command.UnitPositionCommand))",
          "}",
        ],
      ),
      [#(1, "Moving"), #(1, "Walked")],
      "a variant whose field holds a move's type, at any depth, is found, and another is not",
    ),
    Case(
      UnitRemoval,
      planted.file(path: viewers_path, lines: [
        "pub fn unit_removed() {",
        "  unit_forgotten()",
        "  cast_loses_unit()",
        "  finishes_of_forgotten_casts()",
        "}",
        "",
        "fn an_arm() {",
        "  unit_forgotten()",
        "}",
        "",
        "fn a_value() {",
        "  list.map([], cast_loses_unit)",
        "}",
        "",
        "fn another() {",
        "  finishes_of_forgotten_casts()",
        "}",
        "",
        "fn another_modules_piece() {",
        "  client_casts.unit_forgotten()",
        "}",
      ]),
      at([8, 12, 16]),
      "each piece named outside the one function is found, called or passed on, and a module's function of the same name is not one",
    ),
    Case(
      MapRandom,
      planted.file(path: world_map_directory <> "/planted.gleam", lines: [
        "import genesis_prime/platform/random",
        "import gleam/float",
        "import gleam/int",
        "import gleam/list",
        "",
        "pub fn roll() {",
        "  let a = int.random(6)",
        "  let b = float.random()",
        "  let c = list.shuffle([1, 2])",
        "  let d = int.to_string(a)",
        "  #(a, b, c, d)",
        "}",
      ]),
      [
        #(1, "imports genesis_prime/platform/random"),
        #(7, "calls int.random"),
        #(8, "calls float.random"),
        #(9, "calls list.shuffle"),
      ],
      "the import and each of the three random calls are found, and a call of another function is not",
    ),
    Case(
      MapRandom,
      planted.file(path: world_map_directory <> "/renamed.gleam", lines: [
        "import gleam/float as coin",
        "import gleam/int as dice",
        "import gleam/list.{shuffle as mix}",
        "import gleam/int.{random}",
        "",
        "pub fn roll() {",
        "  let a = dice.random(6)",
        "  let b = coin.random()",
        "  let c = mix([1, 2])",
        "  let d = random(6)",
        "  #(a, b, c, d)",
        "}",
      ]),
      [
        #(7, "calls int.random"),
        #(8, "calls float.random"),
        #(9, "calls list.shuffle"),
        #(10, "calls int.random"),
      ],
      "a call through an aliased import of the module, through an aliased unqualified import and through an unqualified import is found under the module's own name",
    ),
    Case(
      MapRandom,
      planted.file(path: "src/genesis_prime/shared/planted.gleam", lines: [
        "import gleam/int",
        "import genesis_prime/platform/random",
        "",
        "pub fn a_draw() {",
        "  int.random(6)",
        "}",
      ]),
      [#(2, "imports genesis_prime/platform/random"), #(5, "calls int.random")],
      "a shared file's own draw is found beside its import",
    ),
    Case(
      SharedRandom,
      planted.file(path: "src/genesis_prime/shared/planted.gleam", lines: [
        "import gleam/int",
        "import genesis_prime/platform/random",
        "",
        "pub fn a_draw() {",
        "  int.random(6)",
        "}",
      ]),
      [#(5, "calls int.random")],
      "the shared scan skips the import of the random module and finds the draw",
    ),
    Case(
      GenerationMade,
      planted.file(path: world_map_directory <> "/creature.gleam", lines: [
        "import genesis_prime/platform/address/generation",
        "import genesis_prime/platform/address/generation as sight_number",
        "import genesis_prime/platform/address/generation.{first as begin}",
        "",
        "fn qualified() {",
        "  generation.first()",
        "}",
        "",
        "fn aliased(g) {",
        "  sight_number.after(g)",
        "}",
        "",
        "fn unqualified() {",
        "  begin()",
        "}",
        "",
        "fn compared(a, b) {",
        "  generation.compare(a, b)",
        "}",
      ]),
      [#(6, "qualified"), #(10, "aliased"), #(14, "unqualified")],
      "a call through the module, through its alias and through an unqualified import is found, and a comparison is not",
    ),
    Case(
      OwnerCopy,
      planted.file(path: viewers_path, lines: [
        "fn map_sent(session, entered) {",
        "  viewers_changed(session:, change: dict.delete(_, by))",
        "}",
        "",
        "fn viewers_changed(session, change) {",
        "  unit_state.State(..entered, viewers: change(entered.viewers))",
        "}",
        "",
        "fn a_stray_write(entered) {",
        "  unit_state.State(..entered, viewers: dict.new())",
        "}",
        "",
        "fn a_stray_read(entered) {",
        "  dict.get(entered.viewers, by)",
        "}",
        "",
        "fn a_stray_call(session) {",
        "  viewers_changed(session:, change: identity)",
        "}",
        "",
        "fn another_field(state) {",
        "  state.shown",
        "}",
      ]),
      [
        #(10, "a_stray_write writes the copy"),
        #(14, "a_stray_read reads the copy"),
        #(18, "a_stray_call calls the writer"),
      ],
      "a write, a read and a call of the writer outside the allowed functions are found, and the writer, its callers and another field are not",
    ),
  ]
}

pub fn a_merged_rule_refuses_every_breach_its_old_rules_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("code_rule")
  list.each(cases(), fn(row) {
    assert send_rule.breaches(rule: row.rule, file: row.file)
      == expected_breaches(row)
      as row.reason
  })
}

/// `AskGame` wraps each of the game's asks by position or by its label
/// (`platform/socket/exchange.gleam`); both forms are read.
pub fn a_labelled_ask_game_is_read_like_an_unlabelled_one_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("code_rule")
  let file =
    planted.file(path: game_directory <> "/unit/spell/casting.gleam", lines: [
      "fn unlabelled() {",
      "  OwnEffect(step.Tell(to: step.Connection(c), request: AskGame(exchange.TellMap(told: map_message.TellCreature(a, b, c, d)))))",
      "}",
      "",
      "fn labelled() {",
      "  OwnEffect(step.Tell(to: step.Connection(c), request: AskGame(ask: exchange.TellMap(told: map_message.TellCreature(a, b, c, d)))))",
      "}",
    ])
  assert send_rule.breaches(rule: CreatureTold, file:)
    == expected_breaches(Case(CreatureTold, file, at([2, 6]), ""))
    as "a creature tell to a connection is a breach, wrapped with the label or without"
}

pub fn no_file_breaks_a_row_of_the_send_rule_test() -> Nil {
  use <- owned_test.run(20_000)
  use <- unitest.tag("code_rule")
  rule_report.check_rows(
    rule: "send_rule",
    rows: list.map(send_rule.rules(), fn(rule) {
      #(send_rule.name(rule:), send_rule.real_breaches(rule:))
    }),
  )
}

fn paths_breaking(rule: Rule) -> List(String) {
  list.filter(send_rule.real_files(rule:), fn(file) {
    send_rule.breaches(rule:, file:) != []
  })
  |> list.map(fn(file) { file.path })
}

pub fn the_places_the_rows_allow_exist_test() -> Nil {
  use <- owned_test.run(20_000)
  use <- unitest.tag("code_rule")
  assert paths_breaking(MoveTold) == []
    as "no file builds a move's request: the unit sends a move to its viewer's unit as a message of the unit's mail"
  assert paths_breaking(ConnectionMoves) == []
    as "a move is told to no connection"
  assert list.flat_map(send_rule.real_files(rule: RegistryTold), fn(file) {
      send_rule.registry_tellers(file:)
    })
    == ["src/genesis_prime/root/server.gleam:map_reach"]
    as "the creature registry is told by the map's reach alone, by the server and by the load tools"
  assert list.flat_map(send_rule.real_files(rule: CreatureWatch), fn(file) {
      send_rule.breaches(rule: CreatureWatch, file:)
    })
    |> list.map(fn(breach) { breach.path })
    == [world_map_directory <> "/creature.gleam"]
    as "the creature's modules build one Watch, the run's"
  assert list.length(send_rule.real_files(rule: NewsMove)) == 1
    as "the news type's file is found"
  let touching =
    list.flat_map(send_rule.real_files(rule: OwnerCopy), fn(file) {
      send_rule.touching_functions(file:)
    })
  assert list.all(
    list.append(send_rule.copy_writers, send_rule.copy_readers),
    fn(place) { list.contains(touching, place) },
  )
    as "every function the owner's-copy row names touches the copy: none of its lists is stale"
  assert string.contains(
    source.read(game_directory <> "/unit/movement/movement_step.gleam"),
    "sorted_viewers",
  )
    as "the move's sender reads the copy through sorted_viewers"
}

pub fn a_move_is_no_relayed_payload_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let types = SourceFile(path: message_path, text: source.read(message_path))
  assert list.filter(
      syntax.variants_of(file: types, type_names: [
        "Payload",
        "Inbound",
        "Landing",
      ]),
      fn(name) { name == "Move" || name == "Moving" },
    )
    == []
    as "a move is no relayed payload: the mover tells its viewers itself"
  assert list.length(
      list.filter(send_rule.real_files(rule: send_rule.MapRandom), fn(file) {
        file.path == relay_path
      }),
    )
    == 1
    as "the relay's file is found"
}

pub fn no_gap_entry_names_the_audience_or_a_sight_notice_from_two_senders_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("code_rule")
  use <- unitest.tag("gaps")
  let planted_entries = [
    gap.Entry(
      area: "Casting",
      missing: "A viewer inside the audience of a cast.",
    ),
    gap.Entry(
      area: "Casting",
      missing: "The map's notice and the caster's tell come from two senders.",
    ),
    gap.Entry(area: "Casting", missing: "A kept source stays."),
  ]
  assert list.length(send_rule.gap_entries_naming_an_audience(
      entries: planted_entries,
    ))
    == 2
    as "an entry that says audience and one that says two senders are found, and another is not"
  assert send_rule.gap_entries_naming_an_audience(
      entries: connection_landing.gaps(),
    )
    == []
    as "no entry of the landing's gaps names the audience or a notice from two senders"
  assert list.any(connection_landing.gaps(), fn(entry) {
    string.contains(entry.missing, "kept")
  })
    as "the sentence about a kept source stays"
}
