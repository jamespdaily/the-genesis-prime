//// The player's commodity exchange: the client's post (0x06DA), cancel (0x0093), price request
//// (0x03E6) and own-order request (0x03EC) are checked, then the store is asked, and its
//// answers become the client's frames. A pure rule: the character's rule asks the store and
//// carries the effects out.

import genesis_prime/character/chat/chat
import genesis_prime/data/message/commodity_order.{type CommodityOrder}
import genesis_prime/data/message/market_asked.{type MarketAsked}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type LogLevel}
import genesis_prime/platform/store/store
import genesis_prime/shared/chat/chat_tell
import genesis_prime/shared/deadline_timer
import genesis_prime/shared/item/reward_property
import gleam/option.{type Option, None}
import gleam/set.{type Set}

/// What the character holds of the exchange: the monotonic moment its timer is set for, when an
/// order of its own runs out.
pub type State {
  State(expiry_ms: Option(Int))
}

/// The exchange before the character has asked anything.
pub fn new() -> State {
  State(expiry_ms: None)
}

/// The state once its timer has fired, so the next deadline starts a timer again.
pub fn fired(state state: State) -> State {
  let _ = state
  State(expiry_ms: None)
}

/// The start of the expiry timer of a player whose next expiry is known: when the claim is made
/// again.
pub fn timer_started(
  state state: State,
  now_ms now_ms: Int,
) -> List(deadline_timer.DeadlineTimer) {
  deadline_timer.moved(before: None, after: state.expiry_ms, now_ms:)
}

/// Whether the ask changes what is stored, so that a lost answer may hide a commit.
pub fn changes(asking asking: Asking) -> Bool {
  case asking {
    Posting(..) | Cancelling -> True
    ReadingPrices(..) | SettlingAsked | SettlingDue -> False
  }
}

/// What the rule reads of the player for one request. `broker` is whether the broker's window
/// is held with its unit in reach.
pub type Player {
  Player(
    character_id: store.CharacterId,
    account_id: store.AccountId,
    session_epoch: store.SessionEpoch,
    credits: Int,
    items: List(store.HeldItem),
    materials: List(store.HeldMaterial),
    /// The guids of the stacks offered in an open trade, which no order takes.
    offered: Set(Int),
    allowed: reward_property.ItemAllowances,
    /// The most orders of one side the character holds.
    order_limit: Int,
    broker: Bool,
  )
}

/// Why the store was asked.
pub type Asking {
  /// The order the client sent, with what leaves the bags and the satchel.
  Posting(
    sent: CommodityOrder,
    taken: List(store.SoldStack),
    satchel: List(store.MaterialChange),
  )
  Cancelling
  ReadingPrices(item_id: Int)
  /// The own orders the client asked for.
  SettlingAsked
  /// The orders the timer says ran out.
  SettlingDue
}

/// What the rule carries out, in order.
pub type Effect {
  Send(frame: Frame)
  Log(level: LogLevel, text: String)
  Chat(effect: chat.Effect)
  Timer(move: deadline_timer.DeadlineTimer)
  /// Letters for this player were made: its mail is listed again.
  ListMail
}

/// What the rule does with a request before it asks the store anything.
pub type Planned {
  Settled(effects: List(Effect))
  Ask(request: store.MarketRequest, asking: Asking)
}

/// What an answer leaves of what the character holds.
pub type Held {
  Held(
    items: List(store.HeldItem),
    materials: List(store.HeldMaterial),
    credits: Int,
  )
}

/// What an answer leaves.
pub type Left {
  Left(state: State, held: Held, effects: List(Effect))
}

/// The client's request judged against the player.
pub fn asked(
  asked asked: MarketAsked,
  player player: Player,
  tables tables: table_store.Tables,
) -> Planned {
  let _ = #(asked, player, tables)
  Settled(effects: [])
}

/// The ask the expiry timer makes.
pub fn due(
  player player: Player,
  tables tables: table_store.Tables,
) -> Planned {
  let _ = #(player, tables)
  Settled(effects: [])
}

/// The store's answer to the ask made for `asking`. `Error(Nil)` for an answer that ask has
/// none of.
pub fn answered(
  asking asking: Asking,
  state state: State,
  held held: Held,
  tables tables: table_store.Tables,
  now_ms now_ms: Int,
  answer answer: store.MarketAnswer,
) -> Result(Left, Nil) {
  let _ = #(asking, tables, now_ms, answer)
  Ok(Left(state:, held:, effects: []))
}

/// A read or a settlement that got no answer: the player plays on, and the timer asks again.
pub fn unanswered(
  asking asking: Asking,
  state state: State,
  text text: String,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let _ = #(asking, text, now_ms)
  #(state, [])
}

/// What another player's post tells the owner of a waiting order it traded with.
pub fn told(tell tell: chat_tell.Tell) -> List(Effect) {
  let _ = tell
  []
}

/// The tax of a buy order (`0x1403e0290`).
pub fn tax(
  tables tables: table_store.Tables,
  count count: Int,
  price price: Int,
) -> Int {
  let _ = #(tables, count, price)
  0
}
