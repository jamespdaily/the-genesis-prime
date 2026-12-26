//// Game connections of the tests' own, against the running groups service
//// (`support/groups_service_support`). Each connection is the game connection's rule
//// (`genesis_prime/connection/connection`) stepped by the test, which carries out what the
//// connection shell would for the groups service: it watches the service where the server
//// finds it (`server.locate`), tells it through that process (`server.tell_groups`), carries a
//// tell to the connection it names, and feeds a connection each delivery its stand-in was
//// sent and the end of each watched service. Player 1 is "Ab Cd" (character 42) and player 2
//// "Cd Ef" (43), each on the connection of its number. Every wait is for a message.

import genesis_prime/character/character_name
import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/group_invited
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/map_id.{type MapId}
import genesis_prime/platform/groups/groups_rule.{type Addressed}
import genesis_prime/platform/socket/exchange.{AskGame, FromGame} as _
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{
  type ConnectionEvent, type ConnectionStep, type Event, type TimerId,
  ConnectionId, OwnEffect, OwnEvent, TimerFired, Unwatch, Watch, WatchEnded,
  WatchId, Woken,
}
import genesis_prime/platform/store/store
import genesis_prime/root/server
import genesis_prime/unit/exchange.{type Answer, type Message, type Request}
import gleam/bool
import gleam/dict.{type Dict}
import gleam/erlang/process
import gleam/list
import gleam/option.{Some}
import shared/player/departures_support
import support/connection_rule_support as rule_support
import support/game_connection_support as support
import support/groups_service_support.{type Groups} as service
import support/message_support
import support/place_support
import tools/open_wait

pub type Player {
  Player(
    state: game_connection.State,
    name: String,
    /// The frames the connection has written since the last `forget`, in order.
    written: List(Frame),
    /// The timers the connection started as it took the end of a watch.
    retries: List(TimerId),
  )
}

type Watched {
  Service(pid: process.Pid, monitor: process.Monitor)
  Peer(number: Int)
}

pub opaque type Desk {
  Desk(
    groups: Groups,
    players: Dict(Int, Player),
    watches: Dict(#(Int, Int), Watched),
  )
}

type Arrived {
  Delivered(number: Int, addressed: Addressed)
  Ended(number: Int, watch: Int)
}

pub fn open(groups: Groups) -> Desk {
  Desk(groups:, players: dict.new(), watches: dict.new())
}

/// Player 1, the tests' character, or player 2, "Cd Ef" (43).
pub fn character_of(number: Int) -> store.Character {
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

/// The connection of this number, accepted and in character select.
pub fn selecting(number: Int) -> game_connection.State {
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

/// Starts the player's stand-in connection and takes it into the world.
pub fn enter(desk desk: Desk, number number: Int) -> Desk {
  let character = character_of(number)
  let entered =
    support.entered_from(in_character_select: selecting(number), character:)
  seat(desk:, number:, name: character.name, entered:)
}

/// `enter` for a player saved at `level`.
pub fn enter_at_level(
  desk desk: Desk,
  number number: Int,
  level level: Int,
) -> Desk {
  let character = store.Character(..character_of(number), level:)
  let entered =
    support.entered_from(in_character_select: selecting(number), character:)
  seat(desk:, number:, name: character.name, entered:)
}

/// `enter` for a player saved in the world of `map`, which that map takes.
pub fn enter_in(desk desk: Desk, number number: Int, map map: MapId) -> Desk {
  let character = placed_in(number:, map:)
  let #(state, joining) =
    support.joining_from(in_character_select: selecting(number), character:)
  let entered = departures_support.joined_in_map(state:, joining:, map:)
  seat(desk:, number:, name: character.name, entered:)
}

/// The player of this number, saved in the world of `map`.
fn placed_in(number number: Int, map map: MapId) -> store.Character {
  store.Character(
    ..character_of(number),
    place: Some(place_support.at(
      world_id: map.world_id,
      world_zone_id: 0,
      x: 0.0,
      y: 0.0,
      z: 0.0,
    )),
  )
}

fn seat(
  desk desk: Desk,
  number number: Int,
  name name: String,
  entered entered: #(game_connection.State, ConnectionStep(Request)),
) -> Desk {
  let _stand_in = service.connect(groups: desk.groups, connection: number)
  let #(state, taken) = entered
  let player = Player(state:, name:, written: [], retries: [])
  Desk(..desk, players: dict.insert(desk.players, number, player))
  |> carry(number:, taken:)
}

/// What the connection of this number writes and does, as its shell would.
fn carry(
  desk desk: Desk,
  number number: Int,
  taken taken: ConnectionStep(Request),
) -> Desk {
  let desk =
    changed(desk:, number:, change: fn(player) {
      Player(
        ..player,
        written: list.append(player.written, support.written(taken:)),
      )
    })
  list.fold(rule_support.effects_of(taken), desk, fn(desk, effect) {
    case effect {
      Watch(watch: WatchId(watch), target: step.Groups) ->
        watch_service(desk:, number:, watch:)
      Watch(watch: WatchId(watch), target: step.CharacterNamed(folded_name:)) ->
        watch_player(desk:, number:, watch:, folded_name:)
      Unwatch(watch: WatchId(watch)) -> unwatched(desk:, number:, watch:)
      OwnEffect(step.TellWatched(watch: WatchId(watch), request:)) ->
        case dict.get(desk.watches, #(number, watch)) {
          Ok(Service(pid:, ..)) -> {
            server.tell_groups(
              holder: pid,
              name: desk.groups.settings.groups,
              request:,
            )
            desk
          }
          Ok(Peer(number: other)) -> tell_peer(desk:, number: other, request:)
          Error(Nil) -> desk
        }
      OwnEffect(step.Tell(to: step.Connection(ConnectionId(other)), request:)) ->
        tell_peer(desk:, number: other, request:)
      _ -> desk
    }
  })
}

fn changed(
  desk desk: Desk,
  number number: Int,
  change change: fn(Player) -> Player,
) -> Desk {
  let player = the_player(desk:, number:)
  Desk(..desk, players: dict.insert(desk.players, number, change(player)))
}

fn the_player(desk desk: Desk, number number: Int) -> Player {
  let assert Ok(player) = dict.get(desk.players, number)
    as "the player has entered"
  player
}

fn watch_service(
  desk desk: Desk,
  number number: Int,
  watch watch: Int,
) -> Desk {
  case server.locate(desk.groups.settings)(step.Groups) {
    Ok(pid) -> {
      let watched = Service(pid:, monitor: process.monitor(pid))
      Desk(
        ..desk,
        watches: dict.insert(desk.watches, #(number, watch), watched),
      )
    }
    Error(Nil) -> ended(desk:, number:, watch:)
  }
}

fn watch_player(
  desk desk: Desk,
  number number: Int,
  watch watch: Int,
  folded_name folded_name: String,
) -> Desk {
  let found =
    list.find(dict.to_list(desk.players), fn(entry) {
      character_name.fold(name: { entry.1 }.name) == folded_name
    })
  case found {
    Ok(#(other, _)) ->
      Desk(
        ..desk,
        watches: dict.insert(desk.watches, #(number, watch), Peer(other)),
      )
    Error(Nil) -> ended(desk:, number:, watch:)
  }
}

fn unwatched(desk desk: Desk, number number: Int, watch watch: Int) -> Desk {
  case dict.get(desk.watches, #(number, watch)) {
    Ok(Service(monitor:, ..)) -> process.demonitor_process(monitor)
    Ok(Peer(..)) | Error(Nil) -> Nil
  }
  Desk(..desk, watches: dict.delete(desk.watches, #(number, watch)))
}

fn tell_peer(
  desk desk: Desk,
  number number: Int,
  request request: Request,
) -> Desk {
  case request {
    AskGame(exchange.TellGroupPeer(tell:)) ->
      feed(
        desk:,
        number:,
        event: OwnEvent(Woken(exchange.SentByGroupPeer(tell:))),
      )
    _ -> desk
  }
}

fn feed(
  desk desk: Desk,
  number number: Int,
  event event: Event(ConnectionEvent(Message, Answer)),
) -> Desk {
  let #(state, taken) =
    support.feed(state: the_player(desk:, number:).state, event:)
  desk
  |> changed(number:, change: fn(player) { Player(..player, state:) })
  |> carry(number:, taken:)
}

/// The end of the watch `watch`, as a crash of what it watched gives it.
fn ended(desk desk: Desk, number number: Int, watch watch: Int) -> Desk {
  let desk = unwatched(desk:, number:, watch:)
  let #(state, taken) =
    support.feed(
      state: the_player(desk:, number:).state,
      event: WatchEnded(WatchId(watch), step.Crashed),
    )
  let started =
    list.filter_map(rule_support.effects_of(taken), fn(effect) {
      case effect {
        OwnEffect(step.StartTimer(timer:, ..)) -> Ok(timer)
        _ -> Error(Nil)
      }
    })
  desk
  |> changed(number:, change: fn(player) {
    Player(..player, state:, retries: list.append(player.retries, started))
  })
  |> carry(number:, taken:)
}

/// The timers the connection started when a watch ended, not yet fired.
pub fn retries(desk desk: Desk, number number: Int) -> List(TimerId) {
  the_player(desk:, number:).retries
}

/// Fires the timers the connection started when a watch ended.
pub fn retry(desk desk: Desk, number number: Int) -> Desk {
  let timers = the_player(desk:, number:).retries
  let desk =
    changed(desk:, number:, change: fn(player) { Player(..player, retries: []) })
  list.fold(timers, desk, fn(desk, timer) {
    feed(desk:, number:, event: OwnEvent(TimerFired(timer)))
  })
}

/// A frame of the client's, read by the connection of this number.
pub fn send(
  desk desk: Desk,
  number number: Int,
  message_id message_id: Int,
  body body: BitArray,
) -> Desk {
  let #(state, taken) =
    support.read(
      state: the_player(desk:, number:).state,
      bytes: support.keyed_world_message(message_id:, body:),
    )
  desk
  |> changed(number:, change: fn(player) { Player(..player, state:) })
  |> carry(number:, taken:)
}

/// The player `from` invites the player `to` by name (0x416, `/invite name`).
pub fn invite(desk desk: Desk, from from: Int, to to: Int) -> Desk {
  let text = fn(text: String) {
    message_support.wide_text_bits(units: message_support.basic_units(text))
  }
  send(
    desk:,
    number: from,
    message_id: 0x0416,
    body: message_support.packed(
      list.flatten([text(character_of(to).name), text("")]),
    ),
  )
}

/// The player accepts the invite its connection was last shown (0x41a).
pub fn accept(desk desk: Desk, number number: Int) -> Desk {
  let assert Ok(shown) =
    list.last(frames(
      desk:,
      number:,
      id: group_invited.message_id,
      decode: group_invited.decode,
    ))
    as "the player has been shown an invite"
  send(
    desk:,
    number:,
    message_id: 0x041A,
    body: message_support.packed([#(64, shown.invite_id), #(1, 1), #(32, 0)]),
  )
}

/// The player camps to character select.
pub fn camp(desk desk: Desk, number number: Int) -> Desk {
  let #(state, steps) =
    support.camp_steps(state: the_player(desk:, number:).state)
  let desk =
    changed(desk:, number:, change: fn(player) { Player(..player, state:) })
  list.fold(steps, desk, fn(desk, taken) { carry(desk:, number:, taken:) })
}

/// The camped player enters the world again.
pub fn reenter(desk desk: Desk, number number: Int) -> Desk {
  let #(state, taken) =
    support.entered_again_from(
      in_character_select: the_player(desk:, number:).state,
      character: character_of(number),
    )
  desk
  |> changed(number:, change: fn(player) { Player(..player, state:) })
  |> carry(number:, taken:)
}

/// `reenter` for a player saved in the dungeon copy `map`, which is in use and takes it.
pub fn reenter_copy(
  desk desk: Desk,
  number number: Int,
  map map: MapId,
) -> Desk {
  let #(state, loaded) =
    support.joining_in_copy(
      in_character_select: the_player(desk:, number:).state,
      character: placed_in(number:, map:),
      copy: Some(map.instance),
    )
  // The login asks whether its saved copy is in use before it asks a map.
  let assert AskGame(exchange.AskRunning(..)) = support.ask_request(loaded)
    as "the login asks about its saved copy"
  let #(state, joining) =
    support.answer(
      state:,
      taken: loaded,
      outcome: step.Answer(
        FromGame(exchange.FromMap(map_message.CopyUse(in_use: True))),
      ),
    )
  let #(state, taken) = departures_support.joined_in_map(state:, joining:, map:)
  desk
  |> changed(number:, change: fn(player) { Player(..player, state:) })
  |> carry(number:, taken:)
}

/// Player 1 and player 2 in the world with the service of `groups`, player 1's invite accepted
/// by player 2 and every frame it gives taken.
pub fn grouped(groups: Groups) -> Desk {
  open(groups)
  |> enter(number: 1)
  |> enter(number: 2)
  |> group_up
}

/// Player 1 invites player 2, who accepts; every frame it gives is taken.
pub fn group_up(desk: Desk) -> Desk {
  desk
  |> invite(from: 1, to: 2)
  |> until(what: "the invite to player 2", done: fn(desk) {
    group_ids(desk:, number: 2) == [0x041F]
  })
  |> accept(number: 2)
  |> until(what: "both players joined", done: fn(desk) {
    list.length(group_ids(desk:, number: 1)) >= 3
    && list.length(group_ids(desk:, number: 2)) >= 2
  })
}

/// The frames of this id the connection has written since the last `forget`, decoded.
pub fn frames(
  desk desk: Desk,
  number number: Int,
  id id: Int,
  decode decode: fn(BitArray) -> Result(a, bit_stream.DecodeError),
) -> List(a) {
  support.decoded(the_player(desk:, number:).written, id, decode)
}

/// The message ids of the group frames the connection has written since the last `forget`, in
/// order.
pub fn group_ids(desk desk: Desk, number number: Int) -> List(Int) {
  let ids = [
    0x0405, 0x041D, 0x041F, 0x0424, 0x0427, 0x042D, 0x0437, 0x0443, 0x0447,
    0x0450, 0x0456,
  ]
  written_among(desk:, number:, ids:)
}

/// The message ids among `ids` of the frames the connection has written since the last
/// `forget`, in order.
pub fn written_among(
  desk desk: Desk,
  number number: Int,
  ids ids: List(Int),
) -> List(Int) {
  list.map(the_player(desk:, number:).written, fn(frame) { frame.message_id })
  |> list.filter(fn(id) { list.contains(ids, id) })
}

/// Forgets every frame written so far.
pub fn forget(desk: Desk) -> Desk {
  Desk(
    ..desk,
    players: dict.map_values(desk.players, fn(_number, player) {
      Player(..player, written: [])
    }),
  )
}

/// Takes what arrives until `done` holds; `what` names what is waited for.
pub fn until(
  desk desk: Desk,
  what what: String,
  done done: fn(Desk) -> Bool,
) -> Desk {
  use <- bool.guard(done(desk), desk)
  until(desk: arrived(desk:, what:), what:, done:)
}

fn arrived(desk desk: Desk, what what: String) -> Desk {
  let selector =
    process.new_selector()
    |> process.select_map(desk.groups.deliveries, fn(row) {
      Delivered(number: row.0, addressed: row.1)
    })
  let selector =
    dict.fold(desk.watches, selector, fn(selector, key, watched) {
      case watched {
        Service(monitor:, ..) ->
          process.select_specific_monitor(selector, monitor, fn(_down) {
            Ended(number: key.0, watch: key.1)
          })
        Peer(..) -> selector
      }
    })
  case open_wait.selected(selector:, what:) {
    Delivered(number:, addressed:) ->
      feed(
        desk:,
        number:,
        event: OwnEvent(Woken(exchange.SentByGroups(addressed:))),
      )
    Ended(number:, watch:) -> ended(desk:, number:, watch:)
  }
}
