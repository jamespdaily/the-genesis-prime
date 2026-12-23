//// Two game connections of the tests' own, against the running trades service (`server.trades`
//// with the server's connection registry). Each connection is the game connection's rule
//// (`genesis_prime/connection/connection`) stepped by the test, with its unit beside it, and the
//// test carries out what the shells would for a trade: it watches the service where the server
//// finds it (`server.locate`), tells it through that process (`server.tell_trades`), hands a
//// tell of a player's unit to that player's unit, and feeds a connection each delivery its
//// stand-in was sent and the end of the watched service. Player 1 is "Ab Cd" (character 42) and
//// player 2 "Cd Ef" (43), each on the connection of its number, with unit id `100 + number`, and
//// each sees the other where it stands. Every wait is for a message.

import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/bit_stream
import genesis_prime/map/message as map_message
import genesis_prime/platform/socket/exchange.{AskGame, FromGame} as _
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/socket/registry
import genesis_prime/platform/step/step.{
  type ConnectionEvent, type ConnectionStep, type Event, ConnectionId, OwnEffect,
  OwnEvent, Unwatch, Watch, WatchEnded, WatchId, Woken,
}
import genesis_prime/platform/store/store
import genesis_prime/platform/trades/trades_rule
import genesis_prime/root/server
import genesis_prime/unit/exchange.{
  type Answer, type Message, type Request, FromMap,
}
import genesis_prime/unit/movement/movement
import genesis_prime/unit/sight/player_address
import genesis_prime/unit/sight/player_state
import genesis_prime/unit/sight/shown
import genesis_prime/unit/state as unit_state
import gleam/bool
import gleam/dict.{type Dict}
import gleam/erlang/process.{type Pid, type Subject}
import gleam/list
import gleam/option.{Some}
import gleam/otp/static_supervisor as supervisor
import map/map_support
import root/ask_support
import support/connection_rule_support as rule_support
import support/driven_time
import support/game_connection_support as support
import support/login_support
import support/player_state_support
import support/unit_driver
import tools/open_wait

type Player {
  Player(
    state: game_connection.State,
    /// The frames the connection has written, in order.
    written: List(Frame),
  )
}

pub opaque type Table {
  Table(
    settings: server.Settings,
    deliveries: Subject(#(Int, trades_rule.Delivery)),
    players: Dict(Int, Player),
    stand_ins: Dict(Int, Pid),
    watches: Dict(#(Int, Int), process.Monitor),
  )
}

type Arrived {
  Delivered(number: Int, delivery: trades_rule.Delivery)
  Ended(number: Int, watch: Int)
}

/// The unit id of player `number`.
pub fn unit_id(number: Int) -> Int {
  100 + number
}

fn character_of(number: Int) -> store.Character {
  let first = support.world_character()
  case number {
    1 -> first
    _ ->
      store.Character(
        ..first,
        character_id: store.character_id(43),
        name: "Cd Ef",
      )
  }
}

fn selecting(number: Int) -> game_connection.State {
  // `accepted` also gives the unit its settings, which the hand-made accept needs.
  let #(first, _) = support.accepted(support.settings())
  case number {
    1 -> support.in_select_from(first)
    _ -> {
      let #(fresh, _) =
        support.feed(
          state: game_connection.new(support.settings()),
          event: OwnEvent(step.Accepted(
            ConnectionId(number),
            rule_support.peer,
            rule_support.seed(1),
            1,
          )),
        )
      support.in_select_from(fresh)
    }
  }
}

/// Players 1 and 2 in the world, seeing each other, with the registry and the trades supervisor
/// running until the test ends.
pub fn seated() -> Table {
  let settings = login_support.servers_settings_on(time: driven_time.new())
  let assert Ok(tree) =
    supervisor.new(supervisor.OneForOne)
    |> supervisor.add(registry.supervised(settings.registry))
    |> supervisor.add(server.trades(settings))
    |> supervisor.start
    as "the tree started"
  process.unlink(tree.pid)
  ask_support.guard(tree.pid)
  Table(
    settings:,
    deliveries: process.new_subject(),
    players: dict.new(),
    stand_ins: dict.new(),
    watches: dict.new(),
  )
  |> entered(1)
  |> entered(2)
  |> sees(1, other: 2)
  |> sees(2, other: 1)
}

/// The settings the running tree was started with.
pub fn settings(table: Table) -> server.Settings {
  table.settings
}

fn entered(table: Table, number: Int) -> Table {
  let ready = process.new_subject()
  let registry = table.settings.registry
  let deliveries = table.deliveries
  let pid =
    process.spawn_unlinked(fn() {
      registry.join(registry:, connection: ConnectionId(number))
      process.send(ready, Nil)
      pass_on(registry:, number:, deliveries:)
    })
  open_wait.received(
    from: ready,
    what: "the stand-in connection to join the registry",
  )
  let #(state, taken) = in_world(number)
  Table(
    ..table,
    players: dict.insert(table.players, number, Player(state:, written: [])),
    stand_ins: dict.insert(table.stand_ins, number, pid),
  )
  |> carry(number:, taken:)
}

/// The connection of this number in the world. The tests' map gives every connection's player
/// the same unit address, so player 2's join is answered with one of its own.
fn in_world(number: Int) -> #(game_connection.State, ConnectionStep(Request)) {
  let character = character_of(number)
  case number {
    1 ->
      support.entered_from(in_character_select: selecting(number), character:)
    _ -> {
      let #(state, taken) =
        support.joining_from(in_character_select: selecting(number), character:)
      let assert map_message.Joined(
        unit:,
        loadout:,
        incarnation:,
        clock_origin_ms:,
        ..,
      ) = support.map_answer(taken)
        as "the map takes the player"
      support.answer(
        state:,
        taken:,
        outcome: step.Answer(
          FromGame(
            FromMap(map_message.Joined(
              unit:,
              loadout:,
              address: map_support.address(number:),
              incarnation:,
              clock_origin_ms:,
            )),
          ),
        ),
      )
    }
  }
}

/// The unit beside the state of player `number`.
fn unit_of(table: Table, number: Int) -> unit_state.State {
  let assert Some(unit) =
    unit_driver.unit_of(state: the_player(table, number).state)
    as "the player has a unit"
  unit
}

fn pass_on(
  registry registry: registry.Registry(Message),
  number number: Int,
  deliveries deliveries: Subject(#(Int, trades_rule.Delivery)),
) -> Nil {
  let selector =
    registry.select_delivered(
      registry:,
      selector: process.new_selector(),
      mapping: fn(message) { message },
    )
  case process.selector_receive_forever(selector) {
    exchange.SentByTrades(delivery:) ->
      process.send(deliveries, #(number, delivery))
    _ -> Nil
  }
  pass_on(registry:, number:, deliveries:)
}

/// The unit of player `number` with the unit id `100 + number`, and player `other` in its
/// picture and among its viewers, at the place it stands itself.
fn sees(table: Table, number: Int, other other: Int) -> Table {
  let player = the_player(table, number)
  let address = unit_of(table, other).address
  let state =
    unit_driver.with_unit(state: player.state, change: fn(unit) {
      let place = movement.place(state: unit.movement)
      unit_state.State(
        ..unit,
        unit_id: unit_id(number),
        shown: dict.insert(
          unit.shown,
          unit_id(other),
          shown.ShownPlayer(
            player_state_support.a_player()
            |> at_place(place),
          ),
        ),
        viewers: dict.insert(
          unit.viewers,
          address,
          player_address.Viewer(
            unit_id: unit_id(other),
            generation: support.viewer_sight(other),
          ),
        ),
      )
    })
  Table(
    ..table,
    players: dict.insert(table.players, number, Player(..player, state:)),
  )
}

fn at_place(state, place) {
  player_state.PlayerState(..state, place: Some(place))
}

fn carry(
  table table: Table,
  number number: Int,
  taken taken: ConnectionStep(Request),
) -> Table {
  let table =
    changed(table:, number:, change: fn(player) {
      Player(
        ..player,
        written: list.append(player.written, support.written(taken:)),
      )
    })
  list.fold(rule_support.effects_of(taken), table, fn(table, effect) {
    case effect {
      Watch(watch: WatchId(watch), target: step.Trades) ->
        watch_service(table:, number:, watch:)
      Unwatch(watch: WatchId(watch)) -> unwatched(table:, number:, watch:)
      OwnEffect(step.TellWatched(watch: WatchId(watch), request:)) ->
        case dict.has_key(table.watches, #(number, watch)) {
          True -> {
            let assert Ok(pid) = server.locate(table.settings)(step.Trades)
              as "the trades service is running"
            server.tell_trades(
              holder: pid,
              name: table.settings.trades,
              request:,
            )
            table
          }
          False -> table
        }
      OwnEffect(step.Tell(to: step.Unit(address), request:)) ->
        tell_unit(table:, address:, request:)
      _ -> table
    }
  })
}

fn watch_service(table table: Table, number number: Int, watch watch: Int) {
  let assert Ok(pid) = server.locate(table.settings)(step.Trades)
    as "the trades service is running"
  Table(
    ..table,
    watches: dict.insert(table.watches, #(number, watch), process.monitor(pid)),
  )
}

fn unwatched(
  table table: Table,
  number number: Int,
  watch watch: Int,
) -> Table {
  case dict.get(table.watches, #(number, watch)) {
    Ok(monitor) -> process.demonitor_process(monitor)
    Error(Nil) -> Nil
  }
  Table(..table, watches: dict.delete(table.watches, #(number, watch)))
}

/// Hands the unit at `address`, one of the players the others see, what another connection told
/// it of a trade.
fn tell_unit(table table: Table, address address, request request: Request) {
  let assert AskGame(exchange.TellTrader(tell:)) = request
    as "a connection tells another player's unit a trade tell"
  let assert Ok(number) =
    list.find(dict.keys(table.players), fn(number) {
      unit_of(table, number).address == address
    })
    as "the address is a player's"
  feed(
    table:,
    number:,
    event: unit_driver.event(unit_driver.Sent(
      address:,
      sent: exchange.SentByTrader(tell:),
    )),
  )
}

fn the_player(table: Table, number: Int) -> Player {
  let assert Ok(player) = dict.get(table.players, number)
    as "the player has entered"
  player
}

fn changed(
  table table: Table,
  number number: Int,
  change change: fn(Player) -> Player,
) -> Table {
  let player = the_player(table, number)
  Table(..table, players: dict.insert(table.players, number, change(player)))
}

fn feed(
  table table: Table,
  number number: Int,
  event event: Event(ConnectionEvent(Message, Answer)),
) -> Table {
  let #(state, taken) =
    support.feed(state: the_player(table, number).state, event:)
  table
  |> changed(number:, change: fn(player) { Player(..player, state:) })
  |> carry(number:, taken:)
}

/// A message of the client's, read by the connection of this number.
pub fn send(
  table: Table,
  number number: Int,
  message_id message_id: Int,
  body body: BitArray,
) -> Table {
  let #(state, taken) =
    support.read(
      state: the_player(table, number).state,
      bytes: support.keyed_world_message(message_id:, body:),
    )
  table
  |> changed(number:, change: fn(player) { Player(..player, state:) })
  |> carry(number:, taken:)
}

/// Ends the stand-in connection of this number, as a crash of the connection does.
pub fn crash(table: Table, number number: Int) -> Table {
  let assert Ok(pid) = dict.get(table.stand_ins, number)
    as "the player has a stand-in"
  process.kill(pid)
  table
}

/// The frames of this id the connection has written, decoded.
pub fn frames(
  table: Table,
  number number: Int,
  id id: Int,
  decode decode: fn(BitArray) -> Result(a, bit_stream.DecodeError),
) -> List(a) {
  support.decoded(the_player(table, number).written, id, decode)
}

/// Takes what arrives until `done` holds; `what` names what is waited for.
pub fn until(
  table: Table,
  what what: String,
  done done: fn(Table) -> Bool,
) -> Table {
  use <- bool.guard(done(table), table)
  until(arrived(table, what:), what:, done:)
}

fn arrived(table: Table, what what: String) -> Table {
  let selector =
    process.new_selector()
    |> process.select_map(table.deliveries, fn(row) {
      Delivered(number: row.0, delivery: row.1)
    })
  let selector =
    dict.fold(table.watches, selector, fn(selector, key, monitor) {
      process.select_specific_monitor(selector, monitor, fn(_down) {
        Ended(number: key.0, watch: key.1)
      })
    })
  case open_wait.selected(selector:, what:) {
    Delivered(number:, delivery:) ->
      feed(
        table:,
        number:,
        event: OwnEvent(Woken(exchange.SentByTrades(delivery:))),
      )
    Ended(number:, watch:) -> {
      let table = unwatched(table:, number:, watch:)
      feed(table:, number:, event: WatchEnded(WatchId(watch), step.Crashed))
    }
  }
}
