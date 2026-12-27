//// The item auction's money and goods over any run of requests
//// (`genesis_prime/platform/market/auction`). The market of the test moves what the rules say
//// as the store does: a bid's cost leaves the bidder, a letter brings credits or the item, and
//// an auction that is over is gone. Expected values come from these places.
//// - GameFormula 1075 `dataint0`: the seller's fee is 12 percent of the price, rounded down.
//// - The design: nothing is made or lost but the seller's fee and the listing cost, and each
////   item has one holder.

import genesis_prime/platform/market/auction as terms
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option
import gleam/result
import qcheck
import tools/owned_test

const rake_percent = 12

const listing_fee = 100

const listing_limit = 3

const led_limit = 2

const start_credits = 1000

const players = [1, 2, 3]

type Holder {
  Bag(player: Int)
  Listed(auction_id: Int)
  Mail(player: Int)
}

type Market {
  Market(
    credits: Dict(Int, Int),
    mailed: Dict(Int, Int),
    /// Each live auction by id, with the item it holds.
    auctions: Dict(Int, #(terms.Standing, Int)),
    items: Dict(Int, Holder),
    /// The listing costs and the seller's fees taken.
    taken: Int,
    next_id: Int,
  )
}

/// A request: what, by whom, on which of the live auctions or items, and for how much.
type Request {
  Request(what: Int, player: Int, pick: Int, amount: Int)
}

fn market() -> Market {
  Market(
    credits: dict.from_list(list.map(players, fn(p) { #(p, start_credits) })),
    mailed: dict.from_list(list.map(players, fn(p) { #(p, 0) })),
    auctions: dict.new(),
    items: dict.from_list(
      list.map([1, 2, 3, 4, 5, 6], fn(item) {
        #(item, Bag({ item - 1 } % 3 + 1))
      }),
    ),
    taken: 0,
    next_id: 1,
  )
}

fn credits_of(market: Market, player: Int) -> Int {
  let assert Ok(credits) = dict.get(market.credits, player)
    as "the player is one of the market's"
  credits
}

fn paid(market: Market, player: Int, cost: Int) -> Market {
  Market(
    ..market,
    credits: dict.insert(
      market.credits,
      player,
      credits_of(market, player) - cost,
    ),
  )
}

/// The item of the auction goes with a letter that carries it, and its credits to the mail.
fn delivered(
  market: Market,
  auction_id: Int,
  letters: List(terms.Letter),
) -> Market {
  use market, letter <- list.fold(letters, market)
  let mailed =
    dict.upsert(market.mailed, letter.recipient, fn(held) {
      case held {
        option.Some(held) -> held + letter.credits
        option.None -> letter.credits
      }
    })
  let items = case letter.item, dict.get(market.auctions, auction_id) {
    True, Ok(#(_, item)) ->
      dict.insert(market.items, item, Mail(letter.recipient))
    _, _ -> market.items
  }
  Market(..market, mailed:, items:)
}

/// An auction that is over: its letters, its fee, and it is gone.
fn closed(
  market: Market,
  auction_id: Int,
  standing: terms.Standing,
  letters: List(terms.Letter),
  sold: Bool,
) -> Market {
  let taken = case sold {
    True -> terms.rake(price: standing.current_bid, percent: rake_percent)
    False -> 0
  }
  let market = delivered(market, auction_id, letters)
  Market(
    ..market,
    auctions: dict.delete(market.auctions, auction_id),
    taken: market.taken + taken,
  )
}

/// The `pick`th of the values, counting round.
fn picked(values: List(a), pick: Int) -> Result(a, Nil) {
  case list.length(values) {
    0 -> Error(Nil)
    count -> list.drop(values, pick % count) |> list.first
  }
}

fn auction_of(market: Market, pick: Int) {
  dict.to_list(market.auctions)
  |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
  |> picked(pick)
}

fn post(market: Market, request: Request) -> Market {
  let Request(player:, pick:, amount:, ..) = request
  let in_bag =
    dict.to_list(market.items)
    |> list.filter(fn(held) { held.1 == Bag(player) })
    |> list.map(fn(held) { held.0 })
    |> list.sort(int.compare)
  let listed =
    dict.values(market.auctions)
    |> list.count(fn(auction) { { auction.0 }.seller == player })
  let can_pay = credits_of(market, player) >= listing_fee
  case
    picked(in_bag, pick),
    terms.post(listed:, limit: listing_limit),
    can_pay
  {
    Ok(item), Ok(Nil), True -> {
      let buyout = case pick % 2 {
        0 -> 0
        _ -> amount * 2
      }
      let standing =
        terms.Standing(
          seller: player,
          bidder: 0,
          min_bid: amount,
          buyout:,
          current_bid: 0,
          ends_in_ms: 1000,
        )
      let market = paid(market, player, listing_fee)
      Market(
        ..market,
        auctions: dict.insert(market.auctions, market.next_id, #(standing, item)),
        items: dict.insert(market.items, item, Listed(market.next_id)),
        taken: market.taken + listing_fee,
        next_id: market.next_id + 1,
      )
    }
    _, _, _ -> market
  }
}

fn bid(market: Market, request: Request, buyout: Bool) -> Market {
  let Request(player:, pick:, amount:, ..) = request
  case auction_of(market, pick) {
    Error(Nil) -> market
    Ok(#(auction_id, #(standing, item))) -> {
      let amount = case buyout && standing.buyout > 0 {
        True -> standing.buyout
        False -> amount
      }
      let led =
        dict.to_list(market.auctions)
        |> list.count(fn(other) {
          other.0 != auction_id && { other.1.0 }.bidder == player
        })
      let sale = terms.Sale(auction_id:, item2_id: item, standing:)
      terms.bid(
        standing:,
        bidder: player,
        amount:,
        credits: credits_of(market, player),
        led:,
        led_limit:,
      )
      |> result.map(fn(accepted) {
        let market = paid(market, player, accepted.cost)
        let market = case accepted.returned {
          0 -> market
          _ -> delivered(market, auction_id, terms.outbid(sale:, new: amount))
        }
        let standing =
          terms.Standing(..standing, bidder: player, current_bid: amount)
        case accepted.buys {
          True ->
            closed(
              market,
              auction_id,
              standing,
              terms.sold(
                sale: terms.Sale(..sale, standing:),
                percent: rake_percent,
              ),
              True,
            )
          False ->
            Market(
              ..market,
              auctions: dict.insert(market.auctions, auction_id, #(
                standing,
                item,
              )),
            )
        }
      })
      |> result.unwrap(market)
    }
  }
}

fn cancel(market: Market, request: Request) -> Market {
  case auction_of(market, request.pick) {
    Error(Nil) -> market
    Ok(#(auction_id, #(standing, item))) ->
      terms.cancel(standing:, owner: request.player)
      |> result.map(fn(_) {
        closed(
          market,
          auction_id,
          standing,
          terms.returned(
            sale: terms.Sale(auction_id:, item2_id: item, standing:),
            kind: terms.Cancelled,
          ),
          False,
        )
      })
      |> result.unwrap(market)
  }
}

fn ran_out(market: Market, request: Request) -> Market {
  case auction_of(market, request.pick) {
    Error(Nil) -> market
    Ok(#(auction_id, #(standing, item))) ->
      closed(
        market,
        auction_id,
        standing,
        terms.ended(
          sale: terms.Sale(auction_id:, item2_id: item, standing:),
          percent: rake_percent,
        ),
        standing.current_bid > 0,
      )
  }
}

/// The player takes its mail: the credits and the items.
fn took_mail(market: Market, player: Int) -> Market {
  let mail = dict.get(market.mailed, player) |> result.unwrap(0)
  let market = paid(market, player, 0 - mail)
  Market(
    ..market,
    mailed: dict.insert(market.mailed, player, 0),
    items: dict.map_values(market.items, fn(_, holder) {
      case holder == Mail(player) {
        True -> Bag(player)
        False -> holder
      }
    }),
  )
}

fn applied(market: Market, request: Request) -> Market {
  case request.what {
    0 -> post(market, request)
    1 -> bid(market, request, False)
    2 -> bid(market, request, True)
    3 -> cancel(market, request)
    4 -> ran_out(market, request)
    _ -> took_mail(market, request.player)
  }
}

/// The credits held anywhere: in purses, in the mail, behind a leading bid and taken.
fn all_credits(market: Market) -> Int {
  let escrowed =
    dict.values(market.auctions)
    |> list.map(fn(auction) { { auction.0 }.current_bid })
    |> int.sum
  int.sum(dict.values(market.credits))
  + int.sum(dict.values(market.mailed))
  + escrowed
  + market.taken
}

/// Each item is in one place, and a listed one is in a live auction that holds it.
fn each_item_has_one_holder(market: Market) -> Bool {
  dict.size(market.items) == 6
  && list.all(dict.to_list(market.items), fn(held) {
    case held.1 {
      Listed(auction_id) ->
        case dict.get(market.auctions, auction_id) {
          Ok(#(_, item)) -> item == held.0
          Error(Nil) -> False
        }
      _ -> True
    }
  })
  && list.all(dict.to_list(market.auctions), fn(auction) {
    dict.get(market.items, auction.1.1) == Ok(Listed(auction.0))
  })
}

fn a_request() -> qcheck.Generator(Request) {
  qcheck.map4(
    qcheck.bounded_int(from: 0, to: 5),
    qcheck.bounded_int(from: 1, to: 3),
    qcheck.bounded_int(from: 0, to: 5),
    qcheck.bounded_int(from: 1, to: 600),
    Request,
  )
}

pub fn auction_credits_and_items_are_conserved_property_test() -> Nil {
  use <- owned_test.run(60_000)
  // Player 1 lists item 1 from 101 to 202, 2 bids and 3 buys it: the price less 12 percent
  // goes to 1, the bid back to 2 and the item to 3.
  let sale =
    list.fold(
      [
        Request(what: 0, player: 1, pick: 1, amount: 101),
        Request(what: 1, player: 2, pick: 0, amount: 150),
        Request(what: 2, player: 3, pick: 0, amount: 0),
      ],
      market(),
      applied,
    )
  assert dict.get(sale.mailed, 1) == Ok(202 - 24)
  assert dict.get(sale.mailed, 2) == Ok(150)
  assert dict.values(sale.items) |> list.count(fn(at) { at == Mail(3) }) == 1
  assert dict.size(sale.auctions) == 0
  assert sale.taken == 124
  let requests =
    qcheck.generic_list(a_request(), qcheck.bounded_int(from: 1, to: 60))
  use requests <- qcheck.given(requests)
  let _end =
    list.fold(requests, market(), fn(market, request) {
      let after = applied(market, request)
      assert all_credits(after) == start_credits * 3
      assert each_item_has_one_holder(after)
      after
    })
  Nil
}
