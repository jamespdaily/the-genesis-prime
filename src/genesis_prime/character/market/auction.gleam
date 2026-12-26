//// The player's item auctions: the client's post (0x06DC), bid or buyout (0x055E), cancel
//// (0x0094), search (0x07DC) and own-auction request (0x03ED) are checked, then the store is
//// asked, and its answers become the client's frames. A pure rule: the character's rule asks
//// the store and carries the effects out.
////
//// ```
//// 0x06DC ─▶ asked: the client's checks, the auctioneer's window, the item, the fee
////           ─▶ PostAuction ─▶ the item leaves, the credits, 0x06DD
//// 0x055E ─▶ BidOnAuction ─▶ the credits, 0x0560, then for a buyout 0x0564; each other's tell
//// 0x0094 ─▶ CancelAuction ─▶ 0x0565, the mail
//// 0x07DC ─▶ SearchAuctions ─▶ 0x0563
//// 0x03ED ─▶ SettleAuctions ─▶ 0x064D, then 0x0564 or 0x0561 for each that ran out
//// the end timer ─▶ SettleAuctions ─▶ 0x0564 or 0x0561; 0x064D when one the client lists is
////                  gone in a way it was not told
//// 0x0269 ─▶ 0x026A with no orders: the server holds no CREDD exchange
//// another player's bid ─▶ told: 0x055F, 0x0562 or 0x0564
//// ```
////
//// - **The auctioneer's window is needed to post and to bid**: the client sends a cancel, a
////   search and the own auctions from windows that need none.
//// - **A push is sent only when it changes what the client's list shows**: each is told by the
////   process that made it, so a bid may come after a higher one.

import genesis_prime/character/market/commodity.{
  type Effect, Chat, ListMail, Log, Send, Timer,
}
import genesis_prime/data/gap
import genesis_prime/data/message/auction_asked.{type AuctionAsked}
import genesis_prime/data/message/auction_filter.{type AuctionFilter}
import genesis_prime/data/message/auction_item.{type AuctionItem, AuctionItem}
import genesis_prime/data/message/auction_post_result.{type AuctionPostResult}
import genesis_prime/data/message/item_auction_bid.{type ItemAuctionBid}
import genesis_prime/data/message/item_auction_cancel.{type ItemAuctionCancel}
import genesis_prime/data/message/item_auction_post.{type ItemAuctionPost}
import genesis_prime/data/message/item_auction_search.{type ItemAuctionSearch}
import genesis_prime/data/table/game_formula.{type GameFormula}
import genesis_prime/data/table/id.{ClassId, Faction2Id, GameFormulaId, RaceId}
import genesis_prime/data/table/loader/formula_requirement
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{type LogLevel, LogError, LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/shared/chat/chat_tell
import genesis_prime/shared/deadline_timer
import genesis_prime/shared/item/reward_property
import gleam/dict.{type Dict}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set.{type Set}

/// The GameFormula row of the listing cost: datafloat0 of the item's sell price, at least
/// dataint0, for each item of the stack (`GameFormula.1049`).
const cost_formula = 1049

/// The GameFormula row whose datafloat0 is the days an auction lasts (`0x140761170`).
const lifetime_formula = 1074

/// The GameFormula row whose dataint0 is the seller's fee in percent (`0x140761170`).
const rake_formula = 1075

/// How long a settlement that got no answer waits for the next try. A guess of the server's.
const retry_ms = 60_000

/// The highest auction id the server can hold a lock on: the advisory lock's key is 32 bits.
const last_auction_id = 2_147_483_647

/// The most Item2 ids one search names, the most filters it holds and the highest sort
/// (`opcode.0x7dc`, `0x14075f140`).
const most_items = 10

const most_filters = 6

const last_sort = 3

/// The highest flags of a search: its three bits.
const last_flags = 7

/// The bit of a search's flags that turns its order around.
const reverse_flag = 1

/// The highest property a filter or a sort names, the highest quality, the highest rune type
/// and the most slots of one (`0x14075f140`).
const last_property = 196

const last_quality = 7

const last_rune_type = 17

const most_rune_slots = 8

/// A rune filter's types 7 to 13 name the slot types 1 to 7 the rune slot word holds
/// (`0x14040f320`).
const rune_type_offset = 6

const most_int4 = 2_147_483_647

const most_int8 = 9_223_372_036_854_775_807

/// What the character holds of the auction house.
pub type State {
  State(
    /// The monotonic moment its timer is set for: when an auction it sells or leads runs out,
    /// or when a settlement that got no answer is asked again.
    ends_ms: Option(Int),
    /// The current bid of each auction the client's lists show, by auction id, as the client
    /// was last told.
    shown: Dict(Int, Int),
    /// A settlement got no answer, so the client's lists may be wrong until they are sent whole.
    list_due: Bool,
  )
}

/// The auction house before the character has asked anything.
pub fn new() -> State {
  State(ends_ms: None, shown: dict.new(), list_due: False)
}

/// The start of the end timer of a player whose next end is known: when the claim is made
/// again.
pub fn timer_started(
  state _state: State,
  now_ms _now_ms: Int,
) -> List(deadline_timer.DeadlineTimer) {
  []
}

/// Why the store was asked.
pub type Asking {
  /// The item the client posts, at its prices.
  Posting(item: store.HeldItem, min_bid: Int, buyout: Int)
  Bidding(auction_id: Int, item_id: Int)
  Cancelling(auction_id: Int, item_id: Int)
  Searching(page: Int)
  /// The whole list of own auctions: the client asked for it, or a settlement got no answer.
  Listing
  /// The auctions the timer says ran out.
  SettlingDue
}

/// Whether the ask changes what is stored, so that a lost answer may hide a commit.
pub fn changes(asking _asking: Asking) -> Bool {
  False
}

/// What the rule reads of the player for one request. `auctioneer` is whether the
/// auctioneer's window is held with its unit in reach.
pub type Player {
  Player(
    character_id: store.CharacterId,
    account_id: store.AccountId,
    session_epoch: store.SessionEpoch,
    credits: Int,
    items: List(store.HeldItem),
    /// The guids of the stacks offered in an open trade, which no auction takes.
    offered: Set(Int),
    allowed: reward_property.ItemAllowances,
    /// The most auctions the character has listed, and the most it leads, at once.
    listing_limit: Int,
    bid_limit: Int,
    auctioneer: Bool,
  )
}

/// What the rule does with a request before it asks the store anything.
pub type Planned {
  Settled(effects: List(Effect))
  Ask(request: store.AuctionRequest, asking: Asking)
}

/// What an answer leaves of what the character holds.
pub type Held {
  Held(items: List(store.HeldItem), credits: Int)
}

/// What an answer leaves.
pub type Left {
  Left(state: State, held: Held, effects: List(Effect))
}

pub fn asked(
  asked _asked: AuctionAsked,
  player _player: Player,
  tables _tables: table_store.Tables,
) -> Planned {
  Settled(effects: [])
}

pub fn due(
  state state: State,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  tables _tables: table_store.Tables,
) -> #(State, store.AuctionRequest, Asking) {
  #(
    state,
    store.SettleAuctions(
      account_id:,
      character_id:,
      session_epoch:,
      rake_percent: 0,
    ),
    SettlingDue,
  )
}

pub fn listing_cost(
  tables _tables: table_store.Tables,
  item _item: store.HeldItem,
) -> Int {
  0
}

pub fn answered(
  asking _asking: Asking,
  character_id _character_id: store.CharacterId,
  state state: State,
  held held: Held,
  tables _tables: table_store.Tables,
  now_ms _now_ms: Int,
  answer _answer: store.AuctionAnswer,
) -> Result(Left, Nil) {
  Ok(Left(state:, held:, effects: []))
}

pub fn unanswered(
  asking _asking: Asking,
  state state: State,
  text _text: String,
  now_ms _now_ms: Int,
) -> #(State, List(Effect)) {
  #(state, [])
}

pub fn told(
  state state: State,
  push _push: chat_tell.AuctionPush,
  auction _auction: AuctionItem,
) -> #(State, List(Effect)) {
  #(state, [])
}

pub fn record(
  auction auction: store.ItemAuction,
  tables _tables: table_store.Tables,
) -> AuctionItem {
  AuctionItem(
    auction_id: auction.auction_id,
    seller_character_id: 0,
    min_bid: 0,
    buyout: 0,
    current_bid: 0,
    top_bidder_character_id: 0,
    seconds_left: 0,
    item_id: 0,
    stack_count: 0,
    budget_item_id: 0,
    stat_multipliers: [],
    random_stats: 0,
    rune_slots: 0,
    rune_value: 0,
    last_word: 0,
  )
}

fn formula(tables tables: table_store.Tables, id id: Int) -> GameFormula {
  case game_formula.get(tables:, id: GameFormulaId(id)) {
    Ok(row) -> row
    Error(Nil) ->
      panic as "requirements() fails the load without the auction house's GameFormula rows"
  }
}

/// What the tables must hold at load for the auction house.
pub fn requirements() -> List(table_store.Requirement) {
  list.map([cost_formula, lifetime_formula, rake_formula], fn(id) {
    formula_requirement.row_present(
      from_table: "the server's auction house",
      id:,
    )
  })
}

/// What the auction house does not do that the client offers, or does by the server's own
/// choice.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Auction house",
      missing: "the meaning of an auction record's rune value and of its last 32-bit word: both are sent 0, a guess",
    ),
    gap.Entry(
      area: "Auction house",
      missing: "the property filters and the property sort of a PvP item or a proxy item, whose properties the server does not read: it matches none",
    ),
    gap.Entry(
      area: "Auction house",
      missing: "an item's prerequisites in the equippable filter, and bits 2 and 4 of a search's flags: the server ignores them",
    ),
    gap.Entry(
      area: "Auction house",
      missing: "evidence for the letter numbers of an expired and a cancelled auction and for the sender shown: all are guesses",
    ),
    gap.Entry(
      area: "Auction house",
      missing: "proof that the server charges the listing cost the client shows, and that it keeps it after a cancel or an end with no bid: the server does both, a guess",
    ),
    gap.Entry(
      area: "Auction house",
      missing: "the CREDD exchange: its price is answered with no orders, and no order is taken",
    ),
  ]
}
