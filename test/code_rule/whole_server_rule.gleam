//// The whole-server rule: the number of tests that start the server's listener or
//// application is exactly `ceiling`. A whole-server test runs real sockets and
//// processes, so it is the slowest and the most repeated kind; a new one raises
//// the ceiling in its pull request, with the reason, and a cut lowers it.
////
//// ```
//// test files ──► call graph: each function ──► the functions it refers to
////                  (through imports, aliases and unqualified imports)
//// starters ────► the functions that reach one, grown until no more join
////                  │
////                  ▼ public `_test` functions among them
////              count ──► equal to `ceiling`, else one breach
//// ```
////
//// - A starter is a function that starts the listener or the application: the
////   server's `start`, the application's three starts, the listener's
////   `supervised`, and the two functions of `serving_node` that start the
////   release in a fresh node by a module name given as a string, so no call
////   chain reaches the application from them. `missing_starters` refuses a
////   starter that is no public function of its module, so a rename cannot drop
////   tests from the count unseen.
//// - A function refers to another by a qualified name, an unqualified import or
////   a name of its own module, as a call, a `use` or a value passed on. A name
////   written in a comment or a string is no reference, and a local binding
////   named like a module or function hides it (`syntax.bound_names`).
////
//// - The graph is built over every file given (the repository's `src`, `test`
////   and `dev`), so a test that starts the server through a function of `src` or
////   `dev` is found; only the tests of files under `test/` are counted.
////
//// What the rule does not catch: a test that starts a listener through a
//// function the graph cannot follow (a module name given as a string other than
//// the two node starters, a start in an Erlang file, a function passed by a
//// shorthand label `f(helper:)`, or a function held in a module constant); and a
//// local binding that shadows a function name in one function is read as the
//// local.

import code_rule/source.{type Breach, type SourceFile, Breach}
import code_rule/syntax
import glance
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/order
import gleam/result
import gleam/set.{type Set}
import gleam/string

/// The most whole-server tests the repository holds: those that start the
/// listener or the application, directly or through a support function. 188 since two tests
/// of the unit as a process start a listener for what they prove: the connection shell's
/// hooks (a connection shell exists only under a listener; the ordinal its first input
/// carries is checked in it), and the replay harness's wait while the link is between its
/// clock call and its dispatch. 194 with six of the unit's recording, each for an order or a
/// start only a listener holds: the connection shell gives its asks one writer and ends on a unit's
/// failure notice, and marks a send that fails after the rule's stop (two, under a listener), a game connection's file holds the link's lines
/// and the unit's in the writer's order, a second stay of one connection writes through the
/// same writer, and a server that records nothing starts none (three, under the server's
/// tree), and the replay gives each shell of a player the lines recorded for it (one, under
/// the replay's listener). 195 with the one that shows a shell's writer is held before the outcome
/// of its ask is written, which only a listener's connection can show. 196 with the sitting's
/// second account, which saves through one connection and logs in again, here and not as a
/// replay row: a recording a bot made is not client evidence and its bytes would drift with every
/// change to login or the character list, and a row replays only, while this test also proves
/// that a live sitting writes the fixture of two accounts that its own replay accepts. 197 with
/// the recipe item, a new item flow no whole-server test walked: the press's one store request
/// that spends the item and saves the recipe, the 0x085F, and the refusal of a second copy over
/// a real connection and a real database. 198 with the replay of a session recorded with no
/// world content (the one `session.sh` records), the case the replay's legacy path stands on:
/// it replays through the server tree, which only a replay of a whole copy can show. 199 with
/// the loot drop of a kill, a new item flow: the character's pick, its store request and the
/// 0x111 with the loot reason over a real connection and a real database. 200 with a creature that walks a
/// route, a new unit flow: the 0x638 with the route's kind 5 to two viewers of one clock, the stop of a strike and
/// a late viewer's picture, which need the map, the creature and the connections together under a listener. 201
/// with a player who walks up to a patroller: the map's gate, the creature's distance rule and the connection's frames
/// in a new order (the notice at the walked place, the chase, the leash and the walk home), which need all three under a listener. 202
/// with a creature a player strikes first, tagged for the other players: the 0x93e to a second connection, the tag in a
/// third's create tail and the clear at the leash, which need the map, the creature and three connections under a listener. 203
/// with the Contracts window's reward tracks at a play: the 0x7D3 and 0x252 after the quest log, read from a character's stored rows, which need the store and the connection together under a listener. 204
/// with the out-of-combat sprint at an entry: the cast and the speed property the client reads at a play, which need the connection, the unit and the cast flow together under a listener. 205
/// with the sprint's end at a creature's first strike: the 0x7FE and the speed property back at 1.0 read by the player the creature hit, which need the map, the creature and the connection under a listener. 205 with the three copies of the committed session that the replay's compare reads (a recorded frame left out, a frame the server does not write, a required field changed): each replays the whole server tree over a copy, which only a replay of a whole copy can show. 209 with the entry of two players in a world with a creature, the second
/// unit taking its `Begin` before the map's notice of sight: the helper that enters two players must end in that order, which
/// needs the map, the creature, two units and two connections under a listener, and no layer below shows the helper's own wait.
/// 210 with the bind at a Transmat Terminal, a new cast and store flow: the 0x0098, the client's Yes in the 0x805, the one store request that saves the bind point and the 0x016D, and the 0x025E of the next entry, which need the connection, the unit, the character and the store together under a listener. 211 with the recall from the Stuck window, a new cast and move flow: the 0x0831, the 10 s cast and the player's leave and join at the bind place, which need the connection, the unit, the cast, the character and the map together under a listener, and the bind that the recall starts from is `game_wire_bind_support`, shared with the bind test, so the bind test is not counted twice. 212 with the recall from the Recall frame, a new press form on the cast road: the 0x04DB or the 0x009A of the bag index the entry's 0x0111 gave the Recall Ability item, the 10 s cast and the leave and join, which need the connection, the unit, the cast, the character and the map together under a listener, and the bind it starts from is `game_wire_bind_support` again.
/// 213 with the real node started with a record directory, a new start flow: `run` fills the health setting in and the private `start` installs the logger handler after the server's two primary filters, which only a whole node reaches, and the first report's `log` shows the coverage rule holds over those filters.
/// 214 with the rejoin in both orders of the second's sprint, a new entry and rejoin flow: the first player's reads after the second camps out and plays again, with the map's notice of sight held until the rejoined unit has begun and not held, which need the map, the second connection and the first connection under a listener, since the order is between those three and no layer below holds it.
/// 215 with a trainer click and a learn from its window, a new message in and a new order across the connection, the character and the store: the 0x07EA of kind 43 opens no frame, the 0x0857 writes the 0x0860 once the store has saved the row, the client's end of the interaction closes the window, and a level 9 character or a Hostile trainer is refused, over a real socket and a real database. 216 with the learns held in one buffered input, which the link's unsettled intent, the client connection's `asking` check and the shell's selective wait make, and no layer below shows; it runs on the harness of the 215th.
/// 217 with the path log at an entry, a new message order across the connection, the unit and the character: the 0x6B4, 0x6B5 and 0x6BF written straight after the 0x6BC, which the client ignores unless its path exists, read from a character's stored zone under a listener.
/// 218 with a second entry on one connection, a new entry and camp flow: the camp's leave, the character select and the second play write the 0x6B4 and the episode's 0x6B5 again, which need the connection, the unit, the character and the store under a listener, and no layer below holds two entries of one connection.
/// 224 with a server stop while a store worker holds a character's save, a new stop flow across the supervisor's exit, the connection's wait, the character and the store: the place the client last sent is saved when the stop came during an end save, a camp save, a periodic save or a turn-in's write, the loss is logged as persistence unknown at the stop's bound, and the connection shell notes the stop whatever its wait ended with; these need the listener, the connection, the character and the store together under the supervisor's exit with a lock held on the store, and no layer below shows the exit taken while the connection waits.
/// 225 with the end a server stop makes after a periodic save passed its bound, a new stop flow across the supervisor's exit, the connection's wait, the character and the store: the connection logs that the save's persistence is unknown and its end then says it made no save, not that the place was not saved, which need the listener, the connection, the character and the store under the supervisor's exit with a lock held past the bound, and no layer below shows the line of the wait and the line of the end of the same stop together.
/// 230 with the character info request (0x597), five tests that need the connection, the character, the store and the registry under a listener:
/// the answers to four lookups (own, online, offline and unknown character) read from a bot's socket; the registry, not the stored row, deciding online and offline
/// as the other player leaves; the lookup's ask deadline passing on the node's time against a read held by a database lock, with nothing written to the client
/// but the notice of the end; a close behind a hundred-lookup backlog ending after the lookup in flight; and a server stop during a lookup, which saves the place.
/// No layer below holds the socket's arming, the lock's wait or the registry's removal after a close.
/// 232 with a bot's ignore and rival entries over a real socket, two flows that need the cipher, the 0x038C wrapper, the connection, the character and the store together under a listener:
/// an add by name told by the 0x03B5 and found again in the 0x03BE of the next login after a real drop, and a removal by identity and by name told by the 0x03C3 and gone from the list of the login after.
/// No layer below holds the drop, the login and the entry burst with the friends list together.
/// 233 with the House recall from the Stuck window of a residence owner: the 0x0831 of action 2, the 10 s cast, the leave and the join at the Skyplot's entry place with the housing messages after it. No layer below holds the Stuck press, the driven 10 s cast, the leave and the Skyplot entry burst together under a listener.
/// 234 with the path unlock: the 0x06BD, the one store request that debits the Service Tokens and saves the unlocked paths together, and the 0x0967 and 0x06BE written in that order, with a refusal that carries the mask the unlock saved. No layer below holds the unit's forwarded combat fact, the store's commit and the frames' order together under a listener.
/// 235 with the House press on the recall bar of a residence owner: the House item the owner's entry burst sends after the Recall Ability item, the 0x04DB press at its bag index, the driven 10 s cast, the leave and the join at the Skyplot's entry place with the housing messages after it. No layer below holds the entry burst's item index, the press at that index, the driven 10 s cast, the leave and the Skyplot entry burst together under a listener.
/// 236 with a sitting bot shown a creature by the server over a real socket: the server's own 0x0262 of a Megatech Battlebot reaches the bot's log through the bot's read loop, before the line a player says after the server has settled. No layer below holds the server's picture of the creature, the socket and the bot's read loop together.
/// 237 with the path change: the 0x06B2, the one store request that writes the path and its time (and debits the fee inside the cooldown), and the 0x06B3, 0x0967 and 0x06BC written in that order with the path log after them. No layer below holds the unit's forwarded combat fact, the store's commit and the frames' order together under a listener.
/// 238 with a sitting bot at a place that stands: a standing bot's connection sends no 0x0637 while a circling one sends one every 125 ms, so the server's relay of a unit's movement to a player in sight shows the difference only over a real socket. No layer below holds the bot's walk, the socket and the server's relay together.
/// 239 with a sitting bot that ends: the bot's report of the four casts checks comes when its time is up, when the node gets SIGTERM and when the server ends its connection, each only over a real socket and the server's own close. No layer below holds the bot's read loop, its three ends and the server's close together.
/// 240 with the owned titles: the 0x018B of the entry burst holding a stored title, the 0x018A a development grant writes, and the 0x018B of the next login holding both after a real drop. No layer below holds the grant's store save, the drop and the entry burst's list together under a listener.
/// 241 with a login the server refuses: the scripted client's STS login raises a typed refusal for an unknown name at LoginStart and for a wrong password at KeyData. No layer below runs the scripted client's STS flow against the real server, so none shows the refusal raised at the request the server refused.
/// 242 with the weapons toggle seen by a viewer and a new stay: the first player's 0x0177 and the second player's entry burst ending with the first's 0x0262 holding the stat 15 the toggle stored, then the first player's re-entry after a camp, whose own 0x0262 and the second player's second 0x0262 of the first hold stat 15 at 1. No layer below holds the unit's stored state, the camp, the leave, the new unit's create and the viewer's creates together under a listener.
/// 243 with the client's auto-attack press (0xE3), a new message and a new cast flow: a Medic that holds a target and is sent the 14 presses of the recording 2026-11-07-001217 with their recorded gaps is answered with the class's attack casts and no 0x7fd. No layer below holds the target the 0x0185 sets, the class's attack the 0xE3 chooses and the cast frames the socket reads together under a listener.
/// 244 with the take of a held loot: the 0x014F of the player who killed a Beast whose list holds one item, answered with the bag's 0x0111 of reason 15 and the 0x08A5 that names the corpse and the loot, in that order. No layer below holds the kill's holder, the take's store ask and the frames' order together under a listener.
/// 245 with a hunting bot: a Medic bot that draws its weapons, targets a creature, presses the auto-attack until the creature dies, clears its target and sheathes, with the target, auto-attack, stop and kill lines each judged by what the server writes to the bot's socket. No layer below holds the bot's sends, the server's cast and death frames, and the bot's reading of them together under a listener.
/// 246 with a looting bot: a Medic bot that kills two creatures planted with a one-item drop list, takes the first kill's drop with its 0x014F, vacuums the second's with its 0x01AD, and prints the notice, pickup, take, vacuum and bag-message lines, each judged by what the server writes to the bot's socket. No layer below holds the bot's walk and sends, the server's holder and its 0x0111 and 0x08A5 frames, and the bot's reading of them together under a listener.
/// 247 with the stop's arrival under a node clock that lags: the shell counts a stop's deadline back by the real milliseconds between taking the exit and reading the node's time, so the three rows (lag 0, 5 and 50 ms) each stop a listener's connection with an ask in its wait, which only a listener's connection holds. The test of the stop that ends the wait stays beside it, and the stop-arrival check moved out of it.
/// 248 with a rotation test: a level 50 character's play sends the day's rotation essence 0x07CA after the Good contracts, and seven requests of types 0 to 6 sent together are answered with one more, which only a real connection shows in order after the play's own frames, on the hop from the connection to the character and out to the socket.
/// 249 with the daily login claim: a player who enters the world is sent the 0x096E state, claims with the empty 0x078F, and is answered with the first day's item in the 0x0111, the new 0x096E and the 0x0970 result in that order, then enters again and is sent the saved claim. No layer below holds the real socket, the store's claim transaction and the next entry's burst together.
/// 259 with the spell sweep: ten tests of the six classes' bots, each reading one sweep of the 168 abilities (the sweep runs once per process) for a different claim of the bot's answers: seats, rows, caster answers, targeted answers, cast times, second presses, the two factions, the ground spells and the gate part. Each claim is about what the server writes to a bot's socket on a real connection, which no layer below holds.
/// 265 with the vendor sweep: six tests of a bot beside the seven vendors, each on a real connection: the 21-item stock of Supplier Ingavak bought and sold at the prices the client's formula gives, a character with no credits refused each buy, a Dominion character at a vendor of its own faction, a Dominion character refused the window of an Exile vendor, the Buyback list the sales leave, and the gate part that holds the 150 stock rows to the baseline.
/// 264 with the cut of the real-node test of a stuck bot's report: the report's words are a pure function (`root/unreached_report`) tested on its own, so no real node is needed to prove them.
/// 265 with a dye used on the client's unlock request: a player holding Item2 29004 sends the 0x0400 for it and is answered with the 0x0148 of the used-up dye, the 0x0982 with the set's entry and the 0x0985 result 1 in that order, and finds the entry in the 0x0981 of the next login after a real drop. No layer below holds the socket, the store's commit of the item's removal with the account's entry and the next entry's burst together.
/// 266 with the refund of a bought item: one test on a real connection (`a_bought_item_is_refunded_inside_its_window_and_sold_plain_after_it_test`) buys a stack, sells it inside its refund window for the refund price, and after the window for the plain sell price; no layer below holds the vendor's 0x111 buy, the refund entry the item record carries and the 0x919 sale together.
/// 267 with the cut of three vendor-sweep wire tests: the sweep's three other first tests (Supplier Ingavak's 21 items, a Dominion character at a Dominion vendor, a sale's Buyback entry) are runs of the gate part now, which holds each of the 150 stock rows' buy, refund inside the window and plain sale after it (reached by the driven clock) to the client's prices, with a Dominion character at each of the four Dominion vendors and the Buyback list each vendor's sales leave; the part keeps the no-credits and the refused-window tests beside it, and `game_wire_item_test` already walks a buy, a sale inside the window, a sale after it and the Buyback list.
/// 268 with the pins of the supervisors Ranch and the server tree start: a listener's four Ranch supervisors and its connection supervisor are started only by `listener.supervised` under a real listener, which no layer below holds, so one test pins their flags, and one reads every supervisor of the whole started tree, including the three listeners', the pool's and the two applications' (`ranch_sup`, `pgo_sup`), against the pinned table.
/// 269 with the shown title: a player owns titles 2 and 3 and chooses each with the 0x078E, is told its own unit's title by a 0x0189, a second player in sight is told the same by a 0x0189 and one that arrives later reads it in the first's 0x0262, and the next login's own 0x0262 holds the saved choice. No layer below holds the character's store save, the unit's copy and its two writes, the map's relay to a viewer and the next login's create together under a listener.
/// 270 with a taken crafting material: the one drop of Omni-Plasm is taken on a real connection, the client's 0x0199 is the only frame the satchel's part sends (no 0x017F, no 0x0111), and the 0x0361 of the collect quest 9077 counts it. No layer below holds the socket, the store's commit of the count and the quest's objective frame together.
/// 268 with the moves of crafting material between the bags and the supply satchel: a player holding a stack of Omni-Plasm sends the client's 0x012A to move part of it into the satchel and the 0x0184 to move some out onto the stack, is answered with the 0x017F of the stack and the 0x0199 of the satchel, each after the save, and finds the count in the 0x025E of the next login. No layer below holds the socket, the store's one statement for the items and the count, and the relog together.
/// 269 with the socket shell's end kind: a rule that watches a process is given the end as the DOWN reason says (a stop is `Stopped`, a kill, a crash and an unheld target are `Crashed`), and the socket shell exists only under a listener's connection, which no layer below holds.
/// 275 with the item sweep: five tests and the check part's test, each of a bot that gives itself items with `!item` and uses them (0x943) on a real connection: one item's reply read and the bag empty after, a whole run that never fills the bag, a refusal that names its result, the sample line of each answer kind, and the whole run's answers held to the client's rows; the sixth is the check part's run of every item against its baseline. No layer below holds the socket, the development command's grant, the server's reply frames and the bag the next grant needs.
/// Then 276 and 277 with the saves before an end: two tests on a real connection. A client that floods after a kill is ended by the rate limit, and the kill's experience and quest rows are in the store after the process ended (`a_client_that_floods_after_a_kill_leaves_its_experience_and_quest_rows_in_the_store_test`); a character that ends while the store is unreachable is saved when the driven retry timer fires, after the store is back (`a_character_ending_while_the_store_is_unavailable_saves_when_the_driven_retry_timer_fires_test`). No layer below holds the game listener's limit, the connection's end, the store's pool and its reconnection together.
/// 278 with the bot measure's two halves: the one test of twelve bots is two tests of six, the Exile rows and the Dominion rows, so each runs in a leg of its own and the wall time of the measure is the longer half. The bots play on real connections to a server of their own, which no layer below holds.
/// 279 with the age limit of a test's wait for a node's output: a node that prints nothing more by its age limit is killed and what it printed is kept, which only a real node shows.
/// 280 with the opened loot bag: a player holding a bag of Item2 49996 sends the client's 0x015E for it and is answered, after the store saved, with the 0x0148 of the bag and the 0x0111 of the recorded item, both of the reason Salvage, and the store holds the item and not the bag. No layer below holds the socket, the roll's entropy, the store's one commit of the bag's removal with the item and the frames together.
/// 281 with the item sweep's gave line: a bot that uses an item whose spell is cast at no one (a Proxy item and a recipe item) and prints the buff or recipe the use gave, each judged by the 0x07ff child cast or the 0x085F the server writes to the bot's socket, which no layer below holds together with the sweep's own grant and use.
/// 282 with the guardian fight (one Medic against one Crystal Guardian on a server of its own). The bot plays on a real connection to a server of its own, which no layer below holds.
/// 283 and 284 with the spell sweep's Caster-kind lines: one test holds the 22 abilities that found no unit at the baseline's first form to the answer cast or effect, one holds every line that still answers no target to a reason from the client's rows. Each reads the run of the six classes' bots on a real connection to the ring's creature, which no layer below holds.
/// 285 with the chat channels: two bots on a real connection are each joined to every channel the server serves, and a Trade line of one reaches the other, which no layer below holds.
/// 286 with the challenge: a bot on a real connection enters a zone with a challenge, starts it with the client's 0xC5 and kills its target, and the server writes the log, the active record, the tier results and the reward track entry in the order the client reads them. No layer below holds the kill's credit from the unit to the character and the frames written to the socket together.
/// 287 with the friend invite: two bots in the world, one invites the other by name, the other is shown the invite and accepts it, both are shown their entry and the sender's note reaches its next login, over real sockets, both connections and the store, which no layer below holds together.
/// 288 with plain mail: three bots on a real connection each, one sends a plain mail to a character in the world and to one that is away, the first is told by a 0x05A3 and the second finds the mail in its login's, and each opens and deletes it. No layer below holds the sockets, the registry's watch that tells the recipient in the world, and the store's rows kept across the recipient's login together.
/// 289 with the soak bot's entry: the tool logs in on a real login server, creates the row's character and reads its entry (0x01BC, 0x035C), and refuses an account that already holds a character. No layer below holds the tool's login, character creation and entry together on a real login server.
/// 290 with a craft at a station: a player clicks a Crafting Station, presses the client's 0x0852 for a plain recipe and is answered with the 0x07FD, then at the end of the 2500 ms cast the bags and the satchel hold what the store saved and the 0x0853 comes last, over a real socket, the connection, the unit's cast, the character and the store together, which no layer below holds.
pub const ceiling = 290

/// A function that starts the server's listener or application.
pub type Starter {
  Starter(module: String, function: String)
}

/// The starters: each is a public function of its module.
pub const starters = [
  Starter("genesis_prime/root/server", "start"),
  Starter("genesis_prime/root/application", "start"),
  Starter("genesis_prime/root/application", "start_server"),
  Starter("genesis_prime/root/application", "start_server_unless_stopping"),
  Starter("genesis_prime/platform/socket/listener", "supervised"),
  Starter("root/serving_node", "start"),
  Starter("root/serving_node", "start_node"),
]

/// A whole-server test and where it is written.
pub type Found {
  Found(path: String, line: Int, name: String)
}

/// A function as its module's name and its own.
type Key =
  #(String, String)

const rule_path = "test/code_rule/whole_server_rule.gleam"

/// Each public function ending in `_test` that reaches a starter, in file and
/// line order.
pub fn whole_server_tests(files files: List(SourceFile)) -> List(Found) {
  let graph =
    list.fold(files, dict.new(), fn(graph, file) {
      let name = module_of(file.path)
      let module = syntax.parse(file)
      list.fold(module.functions, graph, fn(graph, definition) {
        dict.insert(
          graph,
          #(name, definition.definition.name),
          referred(name, module, definition.definition),
        )
      })
    })
  let seeds =
    starters
    |> list.map(fn(starter) { #(starter.module, starter.function) })
    |> set.from_list
  let whole = grow(graph, seeds)
  files
  |> list.filter(fn(file) { string.starts_with(file.path, "test/") })
  |> list.flat_map(fn(file) {
    let name = module_of(file.path)
    syntax.parse(file).functions
    |> list.filter(fn(definition) {
      let function = definition.definition
      function.publicity == glance.Public
      && string.ends_with(function.name, "_test")
      && set.contains(whole, #(name, function.name))
    })
    |> list.map(fn(definition) {
      Found(
        path: file.path,
        line: syntax.line_of(file.text, definition.definition.location.start),
        name: definition.definition.name,
      )
    })
  })
  |> list.sort(fn(a, b) {
    string.compare(a.path, b.path)
    |> order.break_tie(int.compare(a.line, b.line))
  })
}

/// The Gleam module a file holds: its path less the source folder (`src`,
/// `test` or `dev`) and the extension.
fn module_of(path: String) -> String {
  syntax.module_name(string.remove_prefix(path, "dev/"))
}

/// The functions one function refers to, as module and name: through the
/// module's imports (its alias or last segment, or an unqualified import under
/// its alias) and its own functions.
fn referred(
  module_name: String,
  module: glance.Module,
  function: glance.Function,
) -> List(Key) {
  let alone =
    glance.Module(..module, functions: [glance.Definition([], function)])
  let hidden = syntax.bound_names(function)
  let imports =
    list.map(module.imports, fn(definition) { definition.definition })
  let own =
    list.map(module.functions, fn(definition) { definition.definition.name })
  list.filter_map(syntax.references(alone), fn(reference) {
    case reference {
      syntax.Qualified(qualifier:, name:, ..) ->
        qualified_key(qualifier:, name:, hidden:, imports:)
      syntax.Unqualified(name:, ..) ->
        unqualified_key(name:, hidden:, imports:, own:, module_name:)
    }
  })
}

/// The function `qualifier.name` names, unless a local binding hides the
/// qualifier.
fn qualified_key(
  qualifier qualifier: String,
  name name: String,
  hidden hidden: List(String),
  imports imports: List(glance.Import),
) -> Result(Key, Nil) {
  use <- bool.guard(list.contains(hidden, qualifier), Error(Nil))
  list.find(imports, fn(import_) {
    syntax.import_name(import_) == Some(qualifier)
  })
  |> result.map(fn(import_) { #(import_.module, name) })
}

/// The function a bare `name` names: an unqualified import first, else a
/// function of the module itself, unless a local binding hides the name.
fn unqualified_key(
  name name: String,
  hidden hidden: List(String),
  imports imports: List(glance.Import),
  own own: List(String),
  module_name module_name: String,
) -> Result(Key, Nil) {
  use <- bool.guard(list.contains(hidden, name), Error(Nil))
  case list.find_map(imports, unqualified_import(_, name)) {
    Ok(key) -> Ok(key)
    Error(Nil) ->
      case list.contains(own, name) {
        True -> Ok(#(module_name, name))
        False -> Error(Nil)
      }
  }
}

/// The function an import brings in unqualified under the name, if it does.
fn unqualified_import(
  import_: glance.Import,
  name: String,
) -> Result(Key, Nil) {
  list.find(import_.unqualified_values, fn(value) {
    option.unwrap(value.alias, value.name) == name
  })
  |> result.map(fn(value) { #(import_.module, value.name) })
}

/// The functions that reach a seed: the seeds, then every function that refers
/// to one, until no function joins.
fn grow(graph: Dict(Key, List(Key)), whole: Set(Key)) -> Set(Key) {
  let next =
    dict.fold(graph, whole, fn(joined, key, referred) {
      case list.any(referred, set.contains(whole, _)) {
        True -> set.insert(joined, key)
        False -> joined
      }
    })
  case set.size(next) == set.size(whole) {
    True -> whole
    False -> grow(graph, next)
  }
}

/// One breach when the count differs from the ceiling, saying whether to raise
/// it or lower it.
pub fn breaches(
  files files: List(SourceFile),
  ceiling ceiling: Int,
) -> List(Breach) {
  let count = list.length(whole_server_tests(files:))
  let held = int.to_string(count) <> " whole-server tests, the ceiling is "
  case int.compare(count, ceiling) {
    order.Eq -> []
    order.Gt -> [
      Breach(
        path: rule_path,
        line: 1,
        rule: held
          <> int.to_string(ceiling)
          <> ": a new one raises the ceiling in its pull request, with the reason",
      ),
    ]
    order.Lt -> [
      Breach(
        path: rule_path,
        line: 1,
        rule: held
          <> int.to_string(ceiling)
          <> ": a cut lowers the ceiling to the count",
      ),
    ]
  }
}

/// One breach for each starter that is no public function of its module in the
/// files, so a rename cannot drop tests from the count unseen.
pub fn missing_starters(files files: List(SourceFile)) -> List(Breach) {
  list.filter_map(starters, fn(starter) {
    let holds =
      list.any(files, fn(file) {
        syntax.module_name(file.path) == starter.module
        && list.any(syntax.parse(file).functions, fn(definition) {
          definition.definition.name == starter.function
          && definition.definition.publicity == glance.Public
        })
      })
    case holds {
      True -> Error(Nil)
      False ->
        Ok(Breach(
          path: rule_path,
          line: 1,
          rule: "the starter "
            <> starter.module
            <> "."
            <> starter.function
            <> " is no public function of its module",
        ))
    }
  })
}
