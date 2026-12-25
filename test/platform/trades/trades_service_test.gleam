//// The trades service as it runs (`server.trades`). The tests of its watches are watched and
//// told by two game connections (`support/trade_table_support`); those of the swap tell and ask
//// it as the two connections would, each a stand-in connection that takes what the service
//// sends, over the real store. What the rules decide is `character/trade`'s; these tests claim
//// what only the processes decide: the end of a watched connection reaches the service's rule,
//// the end of the service reaches each connection's, its settle timer runs, and a connection
//// that ends at any step of a swap leaves every item and coin with one player.
//// - `P2PTrading.P2PTradeResultCode`: 1 PlayerLogOut, 3 PlayerAcceptedInvite, 7 and 9 the
////   taking back of a commit, 13 DbFailed; and the end flag (`opcode.0x196`). [client]

import genesis_prime/data/message/trade_result
import genesis_prime/platform/service/service
import genesis_prime/platform/socket/exchange.{AskGame} as _
import genesis_prime/platform/socket/registry
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/platform/store/store
import genesis_prime/platform/trades/trades_rule.{
  type Command, type Delivery, type InviteRef, type Trader, InviteRef, Message,
}
import genesis_prime/root/server
import genesis_prime/unit/exchange
import gleam/erlang/process.{type Pid, type Subject}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/otp/static_supervisor as supervisor
import map/map_support
import platform/store/account_store_support.{type Store}
import root/ask_support
import support/driven_time
import support/login_support
import support/stand_in_support
import support/trade_store_support.{type Holding, type Who}
import support/trade_table_support.{type Table} as table
import tools/open_wait
import tools/owned_test

/// The result code and end flag of each 0x196 the connection was written.
fn results(seated: Table, number: Int) -> List(#(Int, Int)) {
  table.frames(
    seated,
    number:,
    id: trade_result.message_id,
    decode: trade_result.decode,
  )
  |> list.map(fn(sent) { #(sent.result, sent.ended) })
}

pub fn a_connection_that_crashes_ends_the_trade_for_the_partner_test() -> Nil {
  use <- owned_test.run(30_000)
  let seated =
    table.invited()
    |> table.crash(number: 1)
    |> table.until(what: "the end of the trade for player 2", done: fn(seated) {
      results(seated, 2) != []
    })
  assert results(seated, 2) == [#(1, 1)]
}

pub fn a_restart_of_the_service_ends_every_trade_on_both_sides_test() -> Nil {
  use <- owned_test.run(30_000)
  let seated =
    table.invited()
    |> table.send(number: 2, message_id: 0x018C, body: <<>>)
    |> table.until(what: "both sides told of the accept", done: fn(seated) {
      results(seated, 1) == [#(3, 0)] && results(seated, 2) == [#(3, 0)]
    })
  let assert Ok(service) = server.locate(table.settings(seated))(step.Trades)
    as "the trades service is running"

  process.kill(service)

  let seated =
    table.until(
      seated,
      what: "both sides to see the service end",
      done: fn(seated) {
        list.length(results(seated, 1)) == 2
        && list.length(results(seated, 2)) == 2
      },
    )
  assert results(seated, 1) == [#(3, 0), #(13, 1)]
  assert results(seated, 2) == [#(3, 0), #(13, 1)]
}

/// The running registry and trades service, on a clock the test moves, and the watch on the
/// service that was started, which a test of the swap never expects to end.
type Running {
  Running(
    settings: server.Settings,
    time: driven_time.Time,
    service: process.Monitor,
  )
}

fn running() -> Running {
  let time = driven_time.new()
  let settings = login_support.servers_settings_on(time:)
  let assert Ok(tree) =
    supervisor.new(supervisor.OneForOne)
    |> supervisor.add(registry.supervised(settings.registry))
    |> supervisor.add(server.trades(settings))
    |> supervisor.start
    as "the tree started"
  process.unlink(tree.pid)
  ask_support.guard(tree.pid)
  let assert Ok(service) = server.locate(settings)(step.Trades)
    as "the trades service is running"
  Running(settings:, time:, service: process.monitor(service))
}

/// The next message of the subject; the test stops if the service ends first.
fn received(running: Running, from: Subject(a), what: String) -> a {
  let selector =
    process.new_selector()
    |> process.select_map(from, Some)
    |> process.select_specific_monitor(running.service, fn(_) { None })
  case open_wait.selected(selector:, what:) {
    Some(found) -> found
    None -> panic as "the trades service ended"
  }
}

/// One side of a trade as the test plays it: its stand-in connection, what the service sends
/// it and what its login holds.
type Seat {
  Seat(
    number: Int,
    pid: Pid,
    deliveries: Subject(#(Int, Delivery)),
    held: Holding,
  )
}

fn seat(running: Running, number: Int, held: Holding) -> Seat {
  let deliveries = process.new_subject()
  let pid =
    stand_in_support.connect(
      registry: running.settings.registry,
      number:,
      deliveries:,
      kept: fn(message) {
        case message {
          exchange.SentByTrades(delivery:) -> Ok(delivery)
          _ -> Error(Nil)
        }
      },
    )
  Seat(number:, pid:, deliveries:, held:)
}

fn tell(running: Running, seat: Seat, command: Command) -> Nil {
  let assert Ok(holder) = server.locate(running.settings)(step.Trades)
    as "the trades service is running"
  server.tell_trades(
    holder:,
    name: running.settings.trades,
    request: AskGame(
      exchange.TellTrades(Message(ConnectionId(seat.number), command)),
    ),
  )
}

/// Takes what the seat was sent until `pick` finds what it looks for.
fn sent(
  running: Running,
  seat: Seat,
  what: String,
  pick: fn(Delivery) -> Option(a),
) -> a {
  let #(_, delivery) = received(running, seat.deliveries, what)
  case pick(delivery) {
    Some(found) -> found
    None -> sent(running, seat, what, pick)
  }
}

fn result(running: Running, seat: Seat, code: trades_rule.TradeResult) -> Nil {
  sent(running, seat, "a result", fn(delivery) {
    case delivery {
      trades_rule.Resulted(result:, ..) if result == code -> Some(Nil)
      _ -> None
    }
  })
}

/// Asks `Ready` as the seat's connection does, with 5,000 ms to wait; the reply comes to the
/// subject.
fn ready(
  running: Running,
  seat: Seat,
  invite: InviteRef,
  attempt: Int,
) -> Subject(Delivery) {
  let replies = process.new_subject()
  let trader: Trader =
    trades_rule.Trader(
      account_id: seat.held.who.account,
      character_id: seat.held.who.character_id,
      session_epoch: seat.held.epoch,
      credits: seat.held.credits,
      most_credits: 500_000,
      gives: seat.held.items,
      // Each gives its one stack, at index 0, and has these slots free.
      free: [0, 1, 2, 3],
    )
  let command =
    trades_rule.Ready(
      invite:,
      attempt:,
      trader:,
      answer_by_ms: driven_time.now(time: running.time).monotonic_ms + 5000,
    )
  let assert Ok(_) =
    service.call(
      running.settings.trades,
      Message(ConnectionId(seat.number), command),
      fn(delivery) { process.send(replies, delivery) },
    )
    as "the service is asked"
  replies
}

fn reply(
  running: Running,
  replies: Subject(Delivery),
) -> trades_rule.ReadyAnswer {
  let assert trades_rule.Answered(answer:) =
    received(running, replies, "the reply to a Ready")
    as "a Ready is answered with what became of it"
  answer
}

/// A trade in which the first gives its stack and 100 credits and the second its stack, both
/// committed: the invite and the attempt the `Settle` of each names.
fn settling(running: Running, first: Seat, second: Seat) -> #(InviteRef, Int) {
  let invite =
    InviteRef(inviter: map_support.address(number: first.number), number: 1)
  let assert [stack] = first.held.items
  let assert [other] = second.held.items
  tell(running, first, trades_rule.Inviting(invite))
  sent(running, first, "the invite held", fn(delivery) {
    case delivery {
      trades_rule.Registered(..) -> Some(Nil)
      _ -> None
    }
  })
  tell(
    running,
    second,
    trades_rule.Offer(
      invite:,
      invited: map_support.address(number: second.number),
      inviter_unit_id: table.unit_id(first.number),
    ),
  )
  tell(running, second, trades_rule.Accept(invite))
  result(running, first, trades_rule.PlayerAcceptedInvite)
  tell(running, first, trades_rule.OfferItem(invite, stack))
  tell(running, first, trades_rule.OfferCredits(invite, 100))
  tell(running, second, trades_rule.OfferItem(invite, other))
  tell(running, first, trades_rule.Commit(invite, seen: 3))
  tell(running, second, trades_rule.Commit(invite, seen: 3))
  let attempt = fn(seat) {
    sent(running, seat, "the Settle", fn(delivery) {
      case delivery {
        trades_rule.Settle(attempt:, ..) -> Some(attempt)
        _ -> None
      }
    })
  }
  let named = attempt(first)
  assert attempt(second) == named
  #(invite, named)
}

/// Two new traders with one stack each, seated on the connections of these numbers.
fn traders(
  running: Running,
  store: Store,
  first first: Int,
  second second: Int,
) -> #(Who, Who, Seat, Seat) {
  let name = fn(number: Int) {
    let assert [letter] =
      list.drop(
        [
          "Ab", "Cd", "Ef", "Gh", "Ij", "Kl", "Mn", "Op", "Qr", "St", "Uv", "Wx",
          "Yz", "Ba", "Dc", "Fe",
        ],
        number - 1,
      )
      |> list.take(1)
    letter <> " Trader"
  }
  let who = fn(number) {
    trade_store_support.character(store:, name: name(number), indexes: [0])
  }
  let #(a, b) = #(who(first), who(second))
  let seated = fn(number, who) {
    seat(running, number, trade_store_support.holding(store:, who:))
  }
  #(a, b, seated(first, a), seated(second, b))
}

pub fn a_side_that_is_not_ready_in_time_answers_the_other_and_un_commits_both_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(2)
  let running = running()
  let #(_, _, first, second) = traders(running, store, first: 1, second: 2)
  let #(invite, attempt) = settling(running, first, second)

  // Only the second asks, and the settle time of 1,000 ms passes.
  let replies = ready(running, second, invite, attempt)
  driven_time.advance(time: running.time, ms: 1000)

  assert reply(running, replies) == trades_rule.NotSwapped
  list.each([first, second], fn(seat) {
    result(running, seat, trades_rule.InitiatorUncommitted)
    result(running, seat, trades_rule.TargetUncommitted)
  })
  account_store_support.stop(store)
}

/// Where in a swap a connection ends.
type Step {
  BeforeEitherAsks
  AfterOneAsks
  AfterGo
  AfterTheStoreAsk
}

/// What the two hold in the store: the guids and credits of the first, then of the second.
fn stored(store: Store, a: Who, b: Who) -> #(List(Int), Int, List(Int), Int) {
  let of = fn(who) {
    let held = trade_store_support.holding(store:, who:)
    #(list.map(held.items, fn(item) { item.item_guid }), held.credits)
  }
  let #(#(items_a, credits_a), #(items_b, credits_b)) = #(of(a), of(b))
  #(items_a, credits_a, items_b, credits_b)
}

pub fn a_connection_killed_at_each_step_of_the_swap_loses_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(2)
  let running = running()
  let kills = {
    use step <- list.flat_map([
      BeforeEitherAsks,
      AfterOneAsks,
      AfterGo,
      AfterTheStoreAsk,
    ])
    use inviter_ends <- list.map([True, False])
    #(step, inviter_ends)
  }
  list.index_map(kills, fn(kill, row) {
    let #(step, inviter_ends) = kill
    let #(a, b, first, second) =
      traders(running, store, first: 2 * row + 1, second: 2 * row + 2)
    let assert [stack] = first.held.items
    let assert [other] = second.held.items
    let unmoved = #([stack.item_guid], 1000, [other.item_guid], 1000)
    let moved = #([other.item_guid], 900, [stack.item_guid], 1100)
    let ends = fn(at) {
      case at == step, inviter_ends {
        True, True -> process.kill(first.pid)
        True, False -> process.kill(second.pid)
        False, _ -> Nil
      }
      driven_time.wait_until_quiet(running.time)
    }
    let #(invite, attempt) = settling(running, first, second)
    ends(BeforeEitherAsks)
    // A connection that has ended asks nothing and tells nothing; the other goes on.
    let dead = fn(seat: Seat) { !process.is_alive(seat.pid) }
    let ask = fn(seat) {
      case dead(seat) {
        True -> None
        False -> Some(ready(running, seat, invite, attempt))
      }
    }
    let firsts = ask(first)
    ends(AfterOneAsks)
    let seconds = ask(second)
    let go = case firsts {
      Some(replies) ->
        case reply(running, replies) {
          trades_rule.Go(swap:, ..) -> Some(swap)
          trades_rule.NotSwapped -> None
          trades_rule.Swapped(..) | trades_rule.Unknown ->
            panic as "the inviter is answered Go or NotSwapped"
        }
      None -> None
    }
    ends(AfterGo)
    case go, dead(first) {
      Some(swap), False -> {
        let assert store.ForItems(store.ItemsSaved) =
          account_store_support.ask(
            store:,
            request: store.Items(store.SwapTrade(swap:)),
          )
        ends(AfterTheStoreAsk)
        case dead(first) {
          True -> Nil
          False ->
            tell(
              running,
              first,
              trades_rule.Done(
                invite:,
                attempt:,
                outcome: trades_rule.SwapSaved,
              ),
            )
        }
      }
      _, _ -> ends(AfterTheStoreAsk)
    }
    let held = stored(store, a, b)
    assert held == unmoved || held == moved as { "row " <> int.to_string(row) }
    // What the second is answered never contradicts the store.
    case seconds {
      Some(replies) ->
        case reply(running, replies) {
          trades_rule.Swapped(..) -> {
            assert held == moved
          }
          trades_rule.NotSwapped -> {
            assert held == unmoved
          }
          trades_rule.Unknown -> Nil
          trades_rule.Go(..) -> panic as "the invited is never answered Go"
        }
      None -> Nil
    }
  })
  account_store_support.stop(store)
}
