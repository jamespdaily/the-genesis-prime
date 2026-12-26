//// The item auction's rules: whether a bid, a buyout or a cancel stands, what a sale leaves
//// the seller, and the letters that carry the goods and the money. A pure rule: the store
//// reads the auction's row under its lock, calls it and writes what it gives
//// (genesis_prime/platform/store/auction_requests). It sits in `platform` because the store
//// may not import `shared`.
////
//// ```
//// bid ─▶ gone or ended? own? over the buyout? leading already? too low? too many led?
////        no credits? ─▶ the cost, whether it buys, who is outbid
//// an auction ended or bought ─▶ won (the item) and sold (price less the rake)
//// no bid at its end ─▶ expired (the item); cancelled ─▶ cancelled (the item)
//// ```
////
//// - **A letter's body** is numbers divided by `:`, the first unread: won `auction:item:bid`,
////   sold `auction:item:bid:rake`, outbid `auction:item:old:new`, expired and cancelled
////   `auction:item:minimum:buyout` (`0x1406b1300`).
//// - **0 stands for no one**: a seller or a leader who was deleted, or no leader yet.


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
/// hold it.
pub fn bid(
  standing _standing: Standing,
  bidder _bidder: Int,
  amount _amount: Int,
  credits _credits: Int,
  led _led: Int,
  led_limit _led_limit: Int,
) -> Result(Accepted, Refusal) {
  Error(NotFound)
}

/// Whether `owner` may cancel the auction: its own, with time left and no bid.
pub fn cancel(
  standing _standing: Standing,
  owner _owner: Int,
) -> Result(Nil, Refusal) {
  Error(NotFound)
}

/// Whether a character with `listed` auctions may post one more.
pub fn post(listed _listed: Int, limit limit: Int) -> Result(Nil, Refusal) {
  Error(TooManyListings)
}

/// The broker's cut of a sale at `price`, a whole number of copper rounded down.
pub fn rake(price _price: Int, percent percent: Int) -> Int {
  0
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
pub fn sold(sale _sale: Sale, percent percent: Int) -> List(Letter) {
  []
}

/// The letters of an auction whose time is over: a sale when it holds a bid, else the item
/// back to its seller.
pub fn ended(sale _sale: Sale, percent percent: Int) -> List(Letter) {
  []
}

/// The seller's letter that brings the item back, cancelled or expired.
pub fn returned(sale _sale: Sale, kind kind: LetterKind) -> List(Letter) {
  []
}

/// The letter that gives the outbid leader its bid back, `new` the bid that outbid it.
pub fn outbid(sale _sale: Sale, new new: Int) -> List(Letter) {
  []
}
