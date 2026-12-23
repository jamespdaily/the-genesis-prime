//// Players and the trades service, stepped by a test with no process: each player's trade
//// feature (`character/trade/trade`), the service's rule (`platform/trades/trades_rule`) and the
//// messages between them, delivered in the order they were sent unless a test holds back those
//// for one player, or one player's tells to the service. Player `n` is on the connection `n`, is
//// the character `n`, has the unit at the address of number `n` and unit id `100 + n`, and sees
//// every other player at the place it stands.
//// Players 1, 2 and 3 are Ann, Bo and Cy, 1 m apart, alive and out of combat.
////
//// ```
//// ask / tell / delivery ─▶ trade feature ─▶ 0x193, 0x196 (kept as `Written`)
////                                        └▶ TellTrades ─▶ mail ─▶ trades rule ─▶ Send ─▶ mail
////                                        └▶ TellPartner ─▶ mail ─▶ the partner's feature
//// ```

import genesis_prime/character/trade/trade
import genesis_prime/data/message/trade_invited
import genesis_prime/data/message/trade_result
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{
  type TimerId, type WatchId, ConnectionId, OwnEffect,
}
import genesis_prime/platform/trades/trades_rule.{type Delivery}
import genesis_prime/shared/trade/trade_tell
import genesis_prime/shared/unit/unit_facts.{type Facts}
import gleam/dict.{type Dict}
import gleam/list
import gleam/option.{Some}
import map/map_support
import support/connection_rule_support as rule_support
import support/facts_support
import support/game_connection_support
import support/place_support

pub const ann = 1

pub const bo = 2

pub const cy = 3

/// The unit id of player `n`: what the client's 0x192 names and its 0x193 shows.
pub fn unit_id(n: Int) -> Int {
  100 + n
}

/// What a test can change of a player.
pub type Person {
  Person(
    place: Place,
    dead: Bool,
    in_combat: Bool,
    riding: Bool,
    ignored: List(Int),
  )
}

/// A frame a player's client was written: 0x193 or 0x196.
pub type Written {
  Shown(inviter_unit_id: Int)
  Result(code: Int, ended: Int)
}

type Mail {
  ToService(message: trades_rule.Message)
  ToPartner(to: Int, tell: trade_tell.Tell)
  ToPlayer(to: Int, delivery: Delivery)
}

pub opaque type Desk {
  Desk(
    people: Dict(Int, Person),
    trades: Dict(Int, trade.State),
    service: trades_rule.State,
    mail: List(Mail),
    written: Dict(Int, List(Written)),
    timers: Dict(TimerId, Int),
    watched: Dict(WatchId, Int),
    /// The watch each player's feature holds on the service.
    watching: Dict(Int, WatchId),
    /// The player of every message ever posted to one.
    posted_for: List(Int),
  )
}

/// Three players who have asked nothing, and a service that holds nothing.
pub fn desk() -> Desk {
  let person = fn(east: Float) {
    Person(
      place: place_support.east_of_live(east),
      dead: False,
      in_combat: False,
      riding: False,
      ignored: [],
    )
  }
  Desk(
    people: dict.from_list([
      #(ann, person(0.0)),
      #(bo, person(1.0)),
      #(cy, person(2.0)),
    ]),
    trades: dict.from_list([
      #(ann, trade.new()),
      #(bo, trade.new()),
      #(cy, trade.new()),
    ]),
    service: trades_rule.new(trades_rule.rule().settings),
    mail: [],
    written: dict.new(),
    timers: dict.new(),
    watched: dict.new(),
    watching: dict.new(),
    posted_for: [],
  )
}

pub fn with_person(
  desk: Desk,
  number number: Int,
  change change: fn(Person) -> Person,
) -> Desk {
  let assert Ok(person) = dict.get(desk.people, number)
    as "the player is on the desk"
  Desk(..desk, people: dict.insert(desk.people, number, change(person)))
}

/// The facts the unit of player `number` reads: every other player at its place.
fn facts_of(desk: Desk, number: Int) -> Facts {
  let assert Ok(person) = dict.get(desk.people, number)
    as "the player is on the desk"
  let facts = facts_support.at(dict.new(), now_ms: 0)
  let units =
    dict.to_list(desk.people)
    |> list.filter(fn(entry) { entry.0 != number })
    |> list.map(fn(entry) {
      let #(other, seen) = entry
      #(
        unit_id(other),
        unit_facts.AnotherPlayer(
          address: Some(map_support.address(number: other)),
          place: Some(seen.place),
          hit_radius: place_support.player_hit_radius,
        ),
      )
    })
    |> dict.from_list
  unit_facts.Facts(
    ..facts,
    units:,
    life: unit_facts.OwnLife(
      ..facts.life,
      dead: person.dead,
      in_combat: person.in_combat,
    ),
    place: person.place,
    own_unit_id: unit_id(number),
  )
}

fn player_of(desk: Desk, number: Int) -> trade.Player {
  let assert Ok(person) = dict.get(desk.people, number)
    as "the player is on the desk"
  trade.Player(
    connection: ConnectionId(number),
    unit: map_support.address(number:),
    character_id: number,
    facts: facts_of(desk, number),
    riding: person.riding,
    hit_radius: place_support.player_hit_radius,
    ignored: person.ignored,
  )
}

fn trade_of(desk: Desk, number: Int) -> trade.State {
  let assert Ok(held) = dict.get(desk.trades, number)
    as "the player is on the desk"
  held
}

/// The player's client sends the trade message `asked`.
pub fn ask(desk: Desk, number number: Int, asked asked: trade.Asked) -> Desk {
  apply(
    desk,
    number,
    trade.asked(
      trade: trade_of(desk, number),
      player: player_of(desk, number),
      asked:,
    ),
  )
}

/// The player `from` invites the player `to` (0x192).
pub fn invite(desk: Desk, from from: Int, to to: Int) -> Desk {
  ask(desk, number: from, asked: trade.Invites(partner_unit_id: unit_id(to)))
}

/// The character of player `number` leaves the world: a camp, a map change or a lost map.
pub fn leaves_world(desk: Desk, number number: Int) -> Desk {
  apply(desk, number, trade.left(trade: trade_of(desk, number)))
}

/// The character of player `number` enters the world again, where its trade feature starts new.
pub fn enters_world(desk: Desk, number number: Int) -> Desk {
  Desk(..desk, trades: dict.insert(desk.trades, number, trade.new()))
}

fn apply(
  desk: Desk,
  number: Int,
  decided: #(trade.State, List(trade.Effect)),
) -> Desk {
  let #(held, effects) = decided
  let desk = Desk(..desk, trades: dict.insert(desk.trades, number, held))
  list.fold(effects, desk, fn(desk, effect) {
    case effect {
      trade.Send(frame:) -> wrote(desk, number, frame)
      trade.Shell(effect: trade.TellTrades(message:, ..)) ->
        posted(desk, ToService(message))
      trade.Shell(effect: trade.TellPartner(to:, tell:)) ->
        posted(desk, ToPartner(player_at(to), tell))
      trade.Shell(effect: trade.Watch(watch:, ..)) ->
        Desk(..desk, watching: dict.insert(desk.watching, number, watch))
      trade.Shell(effect: trade.Unwatch(..)) ->
        Desk(..desk, watching: dict.delete(desk.watching, number))
      trade.Log(..) -> desk
    }
  })
}

fn player_at(address: UnitAddress) -> Int {
  let assert Ok(found) =
    list.find([ann, bo, cy], fn(number) {
      map_support.address(number:) == address
    })
    as "the address is a player's on the desk"
  found
}

fn posted(desk: Desk, mail: Mail) -> Desk {
  let posted_for = case mail {
    ToPartner(to:, ..) | ToPlayer(to:, ..) -> [to, ..desk.posted_for]
    ToService(..) -> desk.posted_for
  }
  Desk(..desk, mail: list.append(desk.mail, [mail]), posted_for:)
}

fn wrote(desk: Desk, number: Int, frame: Frame) -> Desk {
  let written = case
    game_connection_support.decoded(
      [frame],
      trade_invited.message_id,
      trade_invited.decode,
    ),
    game_connection_support.decoded(
      [frame],
      trade_result.message_id,
      trade_result.decode,
    )
  {
    [shown], [] -> Shown(shown.inviter_unit_id)
    [], [result] -> Result(code: result.result, ended: result.ended)
    _, _ -> panic as "the feature writes a 0x193 or a 0x196"
  }
  Desk(
    ..desk,
    written: dict.upsert(desk.written, number, fn(held) {
      list.append(option.unwrap(held, []), [written])
    }),
  )
}

/// The service's step on `event`, carried out.
fn serve(
  desk: Desk,
  event: step.Event(step.ServiceEvent(trades_rule.Message, step.NoAnswer)),
) -> Desk {
  let #(service, done) =
    trades_rule.take(desk.service, rule_support.input(event))
  list.fold(
    rule_support.effects_of(done),
    Desk(..desk, service:),
    fn(desk, effect) {
      case effect {
        OwnEffect(step.Send(to: step.Connection(ConnectionId(to)), message:)) ->
          posted(desk, ToPlayer(to, message))
        OwnEffect(step.StartServiceTimer(timer:, after_ms:)) ->
          Desk(..desk, timers: dict.insert(desk.timers, timer, after_ms))
        OwnEffect(step.CancelServiceTimer(timer:)) ->
          Desk(..desk, timers: dict.delete(desk.timers, timer))
        step.Watch(watch:, target: step.Connection(ConnectionId(number))) ->
          Desk(..desk, watched: dict.insert(desk.watched, watch, number))
        step.Unwatch(watch:) ->
          Desk(..desk, watched: dict.delete(desk.watched, watch))
        step.Log(..) -> desk
        _ -> panic as "the service sends, watches and times connections only"
      }
    },
  )
}

fn delivered(desk: Desk, mail: Mail) -> Desk {
  case mail {
    ToService(message:) -> serve(desk, step.OwnEvent(step.Told(message:)))
    ToPartner(to:, tell:) ->
      apply(
        desk,
        to,
        trade.told(
          trade: trade_of(desk, to),
          player: player_of(desk, to),
          tell:,
        ),
      )
    ToPlayer(to:, delivery:) ->
      apply(
        desk,
        to,
        trade.delivered(
          trade: trade_of(desk, to),
          unit: map_support.address(number: to),
          delivery:,
        ),
      )
  }
}

/// Delivers every message until none waits.
pub fn deliver(desk: Desk) -> Desk {
  case desk.mail {
    [] -> desk
    [first, ..rest] -> deliver(delivered(Desk(..desk, mail: rest), first))
  }
}

/// Delivers every message except those for the player `held`, which wait, in order, until none
/// other is left.
pub fn deliver_except(desk: Desk, held held: Int) -> Desk {
  deliver_unless(desk, fn(mail) {
    case mail {
      ToPartner(to:, ..) | ToPlayer(to:, ..) -> to == held
      ToService(..) -> False
    }
  })
}

/// Delivers every message except what the player `from` tells the service, which waits, in
/// order, until none other is left.
pub fn deliver_except_tells(desk: Desk, from from: Int) -> Desk {
  deliver_unless(desk, fn(mail) {
    case mail {
      ToService(trades_rule.Message(connection:, ..)) ->
        connection == ConnectionId(from)
      ToPartner(..) | ToPlayer(..) -> False
    }
  })
}

fn deliver_unless(desk: Desk, waits: fn(Mail) -> Bool) -> Desk {
  case list.split_while(desk.mail, waits) {
    #(_, []) -> desk
    #(waiting, [next, ..rest]) ->
      deliver_unless(
        delivered(Desk(..desk, mail: list.append(waiting, rest)), next),
        waits,
      )
  }
}

/// The service ends, with what waits for it and all it holds, and a new one starts: each player
/// who watched it sees the watch end.
pub fn service_restarts(desk: Desk) -> Desk {
  let kept =
    list.filter(desk.mail, fn(mail) {
      case mail {
        ToService(..) -> False
        ToPartner(..) | ToPlayer(..) -> True
      }
    })
  let restarted =
    Desk(
      ..desk,
      service: trades_rule.new(trades_rule.rule().settings),
      mail: kept,
      timers: dict.new(),
      watched: dict.new(),
      watching: dict.new(),
    )
  list.fold(dict.to_list(desk.watching), restarted, fn(desk, entry) {
    let #(number, watch) = entry
    let assert Ok(decided) =
      trade.watch_ended(trade: trade_of(desk, number), watch:)
      as "the watch is the feature's"
    apply(desk, number, decided)
  })
}

/// Whether any message was ever posted to player `number`: another player's tell or a delivery
/// of the service.
pub fn posted_to(desk: Desk, number number: Int) -> Bool {
  list.contains(desk.posted_for, number)
}

/// Fires every timer the service holds, then delivers nothing.
pub fn time_passes(desk: Desk) -> Desk {
  list.fold(dict.keys(desk.timers), desk, fn(desk, timer) {
    let desk = Desk(..desk, timers: dict.delete(desk.timers, timer))
    serve(desk, step.OwnEvent(step.ServiceTimerFired(timer)))
  })
}

/// How long each timer the service holds was started for.
pub fn timer_lengths(desk: Desk) -> List(Int) {
  dict.values(desk.timers)
}

/// The frames player `number` was written since the last `forget`.
pub fn written(desk: Desk, number number: Int) -> List(Written) {
  case dict.get(desk.written, number) {
    Ok(written) -> written
    Error(Nil) -> []
  }
}

/// Every player's frames, Ann's, Bo's and Cy's.
pub fn everyone(desk: Desk) -> #(List(Written), List(Written), List(Written)) {
  #(written(desk, ann), written(desk, bo), written(desk, cy))
}

pub fn forget(desk: Desk) -> Desk {
  Desk(..desk, written: dict.new())
}

/// Whether nothing waits to be delivered.
pub fn quiet(desk: Desk) -> Bool {
  desk.mail == []
}
