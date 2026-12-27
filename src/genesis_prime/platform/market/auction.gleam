//// The item auction's rules: whether a bid, a buyout or a cancel stands, what a sale leaves
//// the seller, and the letters that carry the goods and the money. A pure rule: the store
//// reads the auction's row under its lock, calls it and writes what it gives
//// (genesis_prime/platform/store/auction_requests). It sits in `platform` because the store
//// may not import `shared`.
////
//// ```
//// bid ─▶ gone, ended or no seller? own? over the buyout? leading already? too low? too many led?
////        no credits? ─▶ the cost, whether it buys, who is outbid
//// an auction ended or bought ─▶ won (the item) and sold (price less the rake)
//// no bid at its end ─▶ expired (the item); cancelled ─▶ cancelled (the item)
//// ```
////
//// - **A letter's body** is numbers divided by `:`, the first unread: won `auction:item:bid`,
////   sold `auction:item:bid:rake`, outbid `auction:item:old:new`, expired and cancelled
////   `auction:item:minimum:buyout` (`0x1406b1300`).
//// - **0 stands for no one**: a seller or a leader who was deleted, or no leader yet.

import gleam/bool
import gleam/int
import gleam/list
import gleam/string

/// An auction as its rules read it. `buyout` is 0 for none, `ends_in_ms` 0 or less for one
/// that ran out.
pub type Standing {
  Standing(
    seller: Int,
    bidder: Int,
    min_bid: Int,
    buyout: Int,
    current_bid: Int,
    ends_in_ms: Int,
  )
}

/// Why a request changes nothing.
pub type Refusal {
  /// The auction is not there, or its time is over, or it is not the asker's to cancel.
  NotFound
  OwnAuction
  /// The asker leads it already, or it has a bid and cannot be cancelled.
  AlreadyHasBid
  BidTooHigh
  BidTooLow
  TooManyBids
  TooManyListings
  NotEnoughCash
}

/// A bid that stands: whether it buys, the credits it takes from the bidder and the bid money
/// the outbid leader gets back (0 when none is outbid).
pub type Accepted {
  Accepted(buys: Bool, cost: Int, returned: Int)
}

/// Whether `bidder` may bid `amount` on the auction, holding `credits`, while it leads `led`
/// other auctions of at most `led_limit`. A buyout leaves no led bid, so the limit does not
/// hold it. An auction whose seller was deleted takes no bid and no buyout, and its leader
/// keeps it. A leader who buys pays the price less its bid (bezgelor's rule).
pub fn bid(
  standing standing: Standing,
  bidder bidder: Int,
  amount amount: Int,
  credits credits: Int,
  led led: Int,
  led_limit led_limit: Int,
) -> Result(Accepted, Refusal) {
  let buys = standing.buyout > 0 && amount == standing.buyout
  let leads = standing.bidder == bidder
  use <- bool.guard(
    standing.ends_in_ms <= 0 || standing.seller == 0,
    Error(NotFound),
  )
  use <- bool.guard(standing.seller == bidder, Error(OwnAuction))
  use <- bool.guard(
    standing.buyout > 0 && amount > standing.buyout,
    Error(BidTooHigh),
  )
  use <- bool.guard(leads && !buys, Error(AlreadyHasBid))
  use <- bool.guard(
    !buys && { amount < standing.min_bid || amount <= standing.current_bid },
    Error(BidTooLow),
  )
  use <- bool.guard(!buys && led >= led_limit, Error(TooManyBids))
  let cost = case leads {
    True -> amount - standing.current_bid
    False -> amount
  }
  use <- bool.guard(cost > credits, Error(NotEnoughCash))
  let returned = case leads || standing.bidder == 0 {
    True -> 0
    False -> standing.current_bid
  }
  Ok(Accepted(buys:, cost:, returned:))
}

/// Whether `owner` may cancel the auction: its own, with time left and no bid.
pub fn cancel(
  standing standing: Standing,
  owner owner: Int,
) -> Result(Nil, Refusal) {
  use <- bool.guard(
    standing.seller != owner || standing.ends_in_ms <= 0,
    Error(NotFound),
  )
  use <- bool.guard(standing.current_bid > 0, Error(AlreadyHasBid))
  Ok(Nil)
}

/// Whether a character with `listed` auctions may post one more.
pub fn post(listed listed: Int, limit limit: Int) -> Result(Nil, Refusal) {
  case listed < limit {
    True -> Ok(Nil)
    False -> Error(TooManyListings)
  }
}

/// The broker's cut of a sale at `price`, a whole number of copper. Rounding it down is a
/// guess.
pub fn rake(price price: Int, percent percent: Int) -> Int {
  price * percent / 100
}

/// What a letter of the auction house is for.
pub type LetterKind {
  Sold
  Won
  Outbid
  Expired
  Cancelled
}

/// A letter to be made for the character `recipient`: its body, the credits in it and whether
/// the auction's item goes with it.
pub type Letter {
  Letter(
    recipient: Int,
    kind: LetterKind,
    body: String,
    credits: Int,
    item: Bool,
  )
}

/// An auction as its letters name it.
pub type Sale {
  Sale(auction_id: Int, item2_id: Int, standing: Standing)
}

/// The letters of a sale to `standing.bidder` at `standing.current_bid`: the winner's, with the
/// item, then the seller's, with the price less the rake. A deleted winner's item is lost, and
/// a deleted seller's money.
pub fn sold(sale sale: Sale, percent percent: Int) -> List(Letter) {
  let Sale(auction_id:, item2_id:, standing:) = sale
  let price = standing.current_bid
  let cut = rake(price:, percent:)
  list.flatten([
    to(standing.bidder, fn(recipient) {
      Letter(
        recipient:,
        kind: Won,
        body: body([auction_id, item2_id, price]),
        credits: 0,
        item: True,
      )
    }),
    to(standing.seller, fn(recipient) {
      Letter(
        recipient:,
        kind: Sold,
        body: body([auction_id, item2_id, price, cut]),
        credits: price - cut,
        item: False,
      )
    }),
  ])
}

/// The letters of an auction whose time is over: a sale when it holds a bid, else the item
/// back to its seller.
pub fn ended(sale sale: Sale, percent percent: Int) -> List(Letter) {
  case sale.standing.current_bid {
    0 -> returned(sale:, kind: Expired)
    _ -> sold(sale:, percent:)
  }
}

/// The seller's letter that brings the item back, cancelled or expired.
pub fn returned(sale sale: Sale, kind kind: LetterKind) -> List(Letter) {
  let Sale(auction_id:, item2_id:, standing:) = sale
  to(standing.seller, fn(recipient) {
    Letter(
      recipient:,
      kind:,
      body: body([auction_id, item2_id, standing.min_bid, standing.buyout]),
      credits: 0,
      item: True,
    )
  })
}

/// The letter that gives the outbid leader its bid back, `new` the bid that outbid it. That
/// the money goes back by mail is bezgelor's rule.
pub fn outbid(sale sale: Sale, new new: Int) -> List(Letter) {
  let Sale(auction_id:, item2_id:, standing:) = sale
  to(standing.bidder, fn(recipient) {
    Letter(
      recipient:,
      kind: Outbid,
      body: body([auction_id, item2_id, standing.current_bid, new]),
      credits: standing.current_bid,
      item: False,
    )
  })
}

fn to(recipient: Int, letter: fn(Int) -> Letter) -> List(Letter) {
  case recipient {
    0 -> []
    _ -> [letter(recipient)]
  }
}

fn body(numbers: List(Int)) -> String {
  numbers |> list.map(int.to_string) |> string.join(":")
}
