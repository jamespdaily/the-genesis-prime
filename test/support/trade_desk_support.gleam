//// Players and the trades service, stepped by a test with no process: each player's trade
//// feature (`character/trade/trade`), the service's rule (`platform/trades/trades_rule`) and the
//// messages between them, delivered in the order they were sent unless a test holds back those
//// for one player, or one player's tells to the service. Player `n` is on the connection `n`, is
//// the character `n` of the account `n`, has the unit at the address of number `n` and unit id
//// `100 + n`, and sees every other player at the place it stands.
//// Players 1, 2 and 3 are Ann, Bo and Cy, 1 m apart, alive and out of combat, of one faction,
//// each with 1,000 credits; Ann and Bo hold two items in their bags, Ann's with the guids 11
//// and 12 and Bo's with 21 and 22.
////
//// ```
//// ask / tell / delivery ─▶ trade feature ─▶ frames (kept as `Written`)
////                                        └▶ TellTrades ─▶ mail ─▶ trades rule ─▶ Send ─▶ mail
////                                        └▶ TellPartner ─▶ mail ─▶ the partner's feature
////                                        └▶ AskReady ─▶ mail ─▶ trades rule ─▶ Reply ─▶ mail
////                                        └▶ AskSwap ─▶ kept until `store_answers`
//// ```
////
//// A player with an ask out takes nothing else until it is answered, as its connection does. A
//// player whose connection ends takes nothing more, and the service sees its watch end.

import genesis_prime/character/item/currency
import genesis_prime/character/trade/trade
import genesis_prime/data/message/currency_changed
import genesis_prime/data/message/currency_gained
import genesis_prime/data/message/item_action_failed
import genesis_prime/data/message/item_added
import genesis_prime/data/message/item_removed
import genesis_prime/data/message/trade_accept.{TradeAccept}
import genesis_prime/data/message/trade_asked.{type TradeAsked} as asked
import genesis_prime/data/message/trade_invite.{TradeInvite}
import genesis_prime/data/message/trade_invited
import genesis_prime/data/message/trade_item_added
import genesis_prime/data/message/trade_item_removed
import genesis_prime/data/message/trade_money_changed
import genesis_prime/data/message/trade_result
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{
  type Now, type TimerId, type WatchId, CallerId, ConnectionId, Now, OwnEffect,
}
import genesis_prime/platform/store/store.{
  type HeldItem, type TradeSwap, AccountId,
}
import genesis_prime/platform/trades/trades_rule.{
  type Delivery, type InviteRef, type ReadyAnswer,
}
import genesis_prime/shared/trade/trade_tell
import genesis_prime/shared/unit/unit_facts.{type Facts}
import gleam/dict.{type Dict}
import gleam/list
import gleam/option.{Some}
import gleam/set.{type Set}
import map/map_support
import support/bank_support
import support/connection_rule_support as rule_support
import support/facts_support
import support/fixture_tables
import support/game_connection_support
import support/place_support
import support/worn_item_support

pub const ann = 1

pub const bo = 2

pub const cy = 3

/// Item2 20791, rations, which may be given away.
pub const stacking = 20_791

/// Item2 1139, which may be given away while its own soulbound flag is clear.
pub const tradable = 1139

/// The bits of 1.0 as a 32-bit float.
const float_one = 0x3F800000

/// How long a `Ready` asked at the desk waits for its answer, as a connection's ask does.
const ready_wait_ms = 5000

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
    faction_id: Int,
    items: List(HeldItem),
    credits: Int,
  )
}

/// A frame a player's client was written: 0x193, 0x196, 0x18e, 0x195, 0x198, 0x148, 0x111,
/// 0x56a or 0x919.
pub type Written {
  Shown(inviter_unit_id: Int)
  Result(code: Int, ended: Int)
  Added(
    entry_id: Int,
    owner_unit_id: Int,
    item_id: Int,
    item_guid: Int,
    quantity: Int,
    random_stats: Int,
  )
  /// A 0x18e of a crafted item: it names its core and the multipliers of its stats.
  CraftedAdded(core_item2_id: Int, multipliers: List(Int), random_stats: Int)
  Removed(item_guid: Int)
  Money(unit_id: Int, amount: Int)
  Gone(item_guid: Int, reason: Int)
  Came(item_guid: Int, reason: Int)
  Refused(guid: Int, code: Int)
  Purse(total: Int)
  /// 0x00DD.
  Gained(amount: Int)
}

/// The store ask a player's connection has out.
pub type StoreAsk {
  StoreAsk(invite: InviteRef, attempt: Int, swap: TradeSwap, by_ms: Int)
}

type Mail {
  ToService(message: trades_rule.Message)
  ToPartner(to: Int, tell: trade_tell.Tell)
  ToPlayer(to: Int, delivery: Delivery)
  /// A `Ready`, asked.
  Asking(from: Int, message: trades_rule.Message)
  /// The connection of this player ends.
  Ending(number: Int)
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
    now_ms: Int,
    /// The players with a `Ready` out.
    asking: Set(Int),
    /// Every reply the service gave a `Ready`, by the player that asked, newest last.
    replies: List(#(Int, ReadyAnswer)),
    store_asks: Dict(Int, StoreAsk),
    /// The players whose connections ended.
    gone: Set(Int),
  )
}

/// Three players who have asked nothing, and a service that holds nothing.
pub fn desk() -> Desk {
  let person = fn(east: Float, guids: List(Int)) {
    Person(
      place: place_support.east_of_live(east),
      dead: False,
      in_combat: False,
      riding: False,
      ignored: [],
      faction_id: 166,
      items: list.index_map(guids, fn(guid, index) {
        let item2_id = case index {
          0 -> stacking
          _ -> tradable
        }
        worn_item_support.held(
          item2_id:,
          item_guid: guid,
          location: 1,
          bag_index: index,
        )
      }),
      credits: 1000,
    )
  }
  Desk(
    people: dict.from_list([
      #(ann, person(0.0, [11, 12])),
      #(bo, person(1.0, [21, 22])),
      #(cy, person(2.0, [])),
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
    now_ms: 0,
    asking: set.new(),
    replies: [],
    store_asks: dict.new(),
    gone: set.new(),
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
          faction_id: seen.faction_id,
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

pub fn person(desk: Desk, number number: Int) -> Person {
  let assert Ok(person) = dict.get(desk.people, number)
    as "the player is on the desk"
  person
}

fn holdings_of(desk: Desk, number: Int) -> trade.Holdings {
  let held = person(desk, number:)
  let assert Ok(session_epoch) = store.session_epoch(number: 1)
  trade.Holdings(
    account_id: AccountId(number),
    character_id: store.character_id(number:),
    session_epoch:,
    items: held.items,
    credits: held.credits,
    tables: fixture_tables.shared(),
    allowed: bank_support.allowed(bag_slots: 0),
  )
}

fn now(desk: Desk) -> Now {
  Now(monotonic_ms: desk.now_ms, filetime: 0)
}

fn player_of(desk: Desk, number: Int) -> trade.Player {
  let person = person(desk, number:)
  trade.Player(
    connection: ConnectionId(number),
    unit: map_support.address(number:),
    character_id: number,
    facts: facts_of(desk, number),
    riding: person.riding,
    hit_radius: place_support.player_hit_radius,
    ignored: person.ignored,
    faction_id: person.faction_id,
  )
}

fn trade_of(desk: Desk, number: Int) -> trade.State {
  let assert Ok(held) = dict.get(desk.trades, number)
    as "the player is on the desk"
  held
}

/// The player's client sends the trade message `asked`.
pub fn ask(desk: Desk, number number: Int, asked asked: TradeAsked) -> Desk {
  apply(
    desk,
    number,
    trade.asked(
      trade: trade_of(desk, number),
      player: player_of(desk, number),
      holdings: holdings_of(desk, number),
      asked:,
      now: now(desk),
    ),
  )
}

/// Another flow of player `number` changes what it holds.
pub fn changes(
  desk: Desk,
  number number: Int,
  change change: fn(Person) -> Person,
) -> Desk {
  let desk = with_person(desk, number:, change:)
  apply(
    desk,
    number,
    trade.changed(
      trade: trade_of(desk, number),
      holdings: holdings_of(desk, number),
    ),
  )
}

/// The time passes on the connections' clock; no timer fires.
pub fn after(desk: Desk, ms ms: Int) -> Desk {
  Desk(..desk, now_ms: desk.now_ms + ms)
}

/// The guids player `number` has offered.
pub fn offered(desk: Desk, number number: Int) -> Set(Int) {
  trade.offered(trade_of(desk, number), items: person(desk, number:).items)
}

/// The store ask player `number` has out.
pub fn store_ask(desk: Desk, number number: Int) -> Result(StoreAsk, Nil) {
  dict.get(desk.store_asks, number)
}

/// The store ask of player `number` ends with `outcome`.
pub fn store_answers(
  desk: Desk,
  number number: Int,
  outcome outcome: trades_rule.Outcome,
) -> Desk {
  let assert Ok(StoreAsk(invite:, attempt:, swap:, ..)) =
    dict.get(desk.store_asks, number)
    as "the player has a store ask out"
  let desk = Desk(..desk, store_asks: dict.delete(desk.store_asks, number))
  apply(
    desk,
    number,
    trade.swap_stored(
      trade: trade_of(desk, number),
      holdings: holdings_of(desk, number),
      invite:,
      attempt:,
      swap:,
      outcome:,
      now: now(desk),
    ),
  )
}

/// The connection of player `number` ends, whatever it has out.
pub fn connection_ends(desk: Desk, number number: Int) -> Desk {
  posted(desk, Ending(number))
}

/// Whether the connection of player `number` has ended.
pub fn gone(desk: Desk, number number: Int) -> Bool {
  set.contains(desk.gone, number)
}

/// Whether player `number` waits for the answer to its `Ready`.
pub fn asking(desk: Desk, number number: Int) -> Bool {
  set.contains(desk.asking, number)
}

/// Every answer the service gave player `number` to a `Ready`.
pub fn replies(desk: Desk, number number: Int) -> List(ReadyAnswer) {
  list.filter_map(desk.replies, fn(reply) {
    case reply.0 == number {
      True -> Ok(reply.1)
      False -> Error(Nil)
    }
  })
}

/// The player `from` invites the player `to` (0x192).
pub fn invite(desk: Desk, from from: Int, to to: Int) -> Desk {
  ask(
    desk,
    number: from,
    asked: asked.TradeInvite(TradeInvite(partner_unit_id: unit_id(to))),
  )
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
      trade.AskReady(invite:, attempt:, trader:, ..) -> {
        let command =
          trades_rule.Ready(
            invite:,
            attempt:,
            trader:,
            answer_by_ms: desk.now_ms + ready_wait_ms,
          )
        posted(
          Desk(..desk, asking: set.insert(desk.asking, number)),
          Asking(number, trades_rule.Message(ConnectionId(number), command)),
        )
      }
      trade.AskSwap(invite:, attempt:, swap:, by_ms:) ->
        Desk(
          ..desk,
          store_asks: dict.insert(
            desk.store_asks,
            number,
            StoreAsk(invite:, attempt:, swap:, by_ms:),
          ),
        )
      trade.Holds(items:, credits:) ->
        with_person(desk, number:, change: fn(held) {
          Person(..held, items:, credits:)
        })
      trade.Ends(..) -> connection_ends(desk, number:)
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
    ToService(..) | Asking(..) | Ending(..) -> desk.posted_for
  }
  Desk(..desk, mail: list.append(desk.mail, [mail]), posted_for:)
}

fn wrote(desk: Desk, number: Int, frame: Frame) -> Desk {
  let written = written_of(frame)
  Desk(
    ..desk,
    written: dict.upsert(desk.written, number, fn(held) {
      list.append(option.unwrap(held, []), [written])
    }),
  )
}

fn written_of(frame: Frame) -> Written {
  let found = [
    read(frame, trade_invited.message_id, trade_invited.decode, fn(shown) {
      Shown(shown.inviter_unit_id)
    }),
    read(frame, trade_result.message_id, trade_result.decode, fn(result) {
      Result(code: result.result, ended: result.ended)
    }),
    read(frame, trade_item_added.message_id, trade_item_added.decode, fn(added) {
      let multipliers = [
        added.stat_multiplier_1,
        added.stat_multiplier_2,
        added.stat_multiplier_3,
        added.stat_multiplier_4,
        added.stat_multiplier_5,
      ]
      case added.budget_item_id {
        0 -> {
          // Five multipliers of the item's stats, which leave them as they are.
          assert multipliers == list.repeat(float_one, 5)
          Added(
            entry_id: added.entry_id,
            owner_unit_id: added.owner_unit_id,
            item_id: added.item_id,
            item_guid: added.item_guid,
            quantity: added.quantity,
            random_stats: added.random_stats,
          )
        }
        core_item2_id ->
          CraftedAdded(
            core_item2_id:,
            multipliers:,
            random_stats: added.random_stats,
          )
      }
    }),
    read(
      frame,
      trade_item_removed.message_id,
      trade_item_removed.decode,
      fn(removed) { Removed(removed.item_guid) },
    ),
    read(
      frame,
      trade_money_changed.message_id,
      trade_money_changed.decode,
      fn(money) { Money(unit_id: money.unit_id, amount: money.amount) },
    ),
    read(frame, item_removed.message_id, item_removed.decode, fn(gone) {
      Gone(item_guid: gone.item_guid, reason: gone.reason)
    }),
    read(frame, item_added.message_id, item_added.decode, fn(came) {
      Came(
        item_guid: came.held_item.item.item_guid,
        reason: came.held_item.reason,
      )
    }),
    read(
      frame,
      item_action_failed.message_id,
      item_action_failed.decode,
      fn(failed) { Refused(guid: failed.unread_1, code: failed.code) },
    ),
    read(frame, currency_changed.message_id, currency_changed.decode, fn(purse) {
      assert purse.kind == currency.credits_type - 1
      Purse(purse.total)
    }),
    read(frame, currency_gained.message_id, currency_gained.decode, fn(gain) {
      Gained(gain.amount)
    }),
  ]
  let assert [written] = list.filter_map(found, fn(one) { one })
    as "the feature writes a frame of the trade or of what it moved"
  written
}

/// The frame as the test reads it, when it is of this message.
fn read(
  frame: Frame,
  message_id: Int,
  decode: fn(BitArray) -> Result(message, error),
  as_written: fn(message) -> Written,
) -> Result(Written, Nil) {
  case game_connection_support.decoded([frame], message_id, decode) {
    [message] -> Ok(as_written(message))
    _ -> Error(Nil)
  }
}

/// The service's step on `event`, carried out.
fn serve(
  desk: Desk,
  event: step.Event(step.ServiceEvent(trades_rule.Message, step.NoAnswer)),
) -> Desk {
  let #(service, done) =
    trades_rule.take(
      desk.service,
      rule_support.input_at_ms(ms: desk.now_ms, event:),
    )
  list.fold(
    rule_support.effects_of(done),
    Desk(..desk, service:),
    fn(desk, effect) {
      case effect {
        OwnEffect(step.Send(to: step.Connection(ConnectionId(to)), message:)) ->
          posted(desk, ToPlayer(to, message))
        OwnEffect(step.Reply(caller: CallerId(to), answer:)) -> {
          let assert trades_rule.Answered(answer: ready) = answer
            as "a Ready is answered with what became of it"
          posted(
            Desk(..desk, replies: list.append(desk.replies, [#(to, ready)])),
            ToPlayer(to, answer),
          )
        }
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
    Asking(from:, message:) ->
      serve(desk, step.OwnEvent(step.Asked(caller: CallerId(from), message:)))
    Ending(number:) -> ends(desk, number)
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
    ToPlayer(to:, delivery:) -> {
      let desk = case delivery {
        trades_rule.Answered(..) ->
          Desk(..desk, asking: set.delete(desk.asking, to))
        _ -> desk
      }
      apply(
        desk,
        to,
        trade.delivered(
          trade: trade_of(desk, to),
          unit: map_support.address(number: to),
          holdings: holdings_of(desk, to),
          delivery:,
          now: now(desk),
        ),
      )
    }
  }
}

/// The connection of player `number` ends: what waits for it is dropped, and the service
/// sees each watch on it end.
fn ends(desk: Desk, number: Int) -> Desk {
  let mail =
    list.filter(desk.mail, fn(mail) {
      case mail {
        ToPartner(to:, ..) | ToPlayer(to:, ..) -> to != number
        ToService(..) | Asking(..) | Ending(..) -> True
      }
    })
  let desk =
    Desk(
      ..desk,
      mail:,
      gone: set.insert(desk.gone, number),
      asking: set.delete(desk.asking, number),
      store_asks: dict.delete(desk.store_asks, number),
      watching: dict.delete(desk.watching, number),
    )
  list.fold(dict.to_list(desk.watched), desk, fn(desk, entry) {
    let #(watch, watched) = entry
    case watched == number {
      True ->
        serve(
          Desk(..desk, watched: dict.delete(desk.watched, watch)),
          step.WatchEnded(watch:, end: step.Crashed),
        )
      False -> desk
    }
  })
}

/// Whether the mail waits for a player that has an ask out, or is for one that has gone.
fn blocked(desk: Desk, mail: Mail) -> Bool {
  case mail {
    ToPartner(to:, ..) -> set.contains(desk.asking, to)
    ToPlayer(to:, delivery: trades_rule.Answered(..)) ->
      set.contains(desk.gone, to)
    ToPlayer(to:, ..) ->
      set.contains(desk.asking, to) || set.contains(desk.gone, to)
    ToService(..) | Asking(..) | Ending(..) -> False
  }
}

/// Delivers every message until none waits that its receiver takes.
pub fn deliver(desk: Desk) -> Desk {
  deliver_unless(desk, fn(_) { False })
}

/// Delivers every message except those for the player `held`, which wait, in order, until none
/// other is left.
pub fn deliver_except(desk: Desk, held held: Int) -> Desk {
  deliver_unless(desk, fn(mail) {
    case mail {
      ToPartner(to:, ..) | ToPlayer(to:, ..) -> to == held
      ToService(..) | Asking(..) | Ending(..) -> False
    }
  })
}

/// Delivers every message except what the player `from` tells the service, which waits, in
/// order, until none other is left.
pub fn deliver_except_tells(desk: Desk, from from: Int) -> Desk {
  deliver_unless(desk, fn(mail) {
    case mail {
      ToService(trades_rule.Message(connection:, ..))
      | Asking(message: trades_rule.Message(connection:, ..), ..) ->
        connection == ConnectionId(from)
      ToPartner(..) | ToPlayer(..) | Ending(..) -> False
    }
  })
}

fn deliver_unless(desk: Desk, waits: fn(Mail) -> Bool) -> Desk {
  let held_back = fn(mail) { waits(mail) || blocked(desk, mail) }
  case list.split_while(desk.mail, held_back) {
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
        ToService(..) | Asking(..) -> False
        ToPartner(..) | ToPlayer(..) | Ending(..) -> True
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

/// Ann and Bo in a trade Bo accepted, with what was written forgotten.
pub fn opened() -> Desk {
  desk()
  |> invite(from: ann, to: bo)
  |> deliver
  |> ask(number: bo, asked: asked.TradeAccept(TradeAccept))
  |> deliver
  |> forget
}

/// The player's client sends `asked`, and every message is delivered.
pub fn does(played: Desk, number: Int, asked: TradeAsked) -> Desk {
  played |> ask(number:, asked:) |> deliver
}

/// What Ann's client and Bo's client were written since the last `forget`.
pub fn both(played: Desk) -> #(List(Written), List(Written)) {
  #(written(played, ann), written(played, bo))
}
