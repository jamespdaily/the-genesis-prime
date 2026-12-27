//// The player's commodity exchange: the client's post (0x06DA), cancel (0x0093), price request
//// (0x03E6) and own-order request (0x03EC) are checked, then the store is asked, and its
//// answers become the client's frames. A pure rule: the character's rule asks the store and
//// carries the effects out.
////
//// ```
//// 0x06DA ─▶ asked: the client's checks, the broker's window, the goods ─▶ PostOrder ─▶ 0x06DB,
////           the goods and credits that left, 0x024A/0x024B for own fills, each owner's tell
//// 0x0093 ─▶ CancelOrder ─▶ 0x024B, or the own orders (0x064C) when it names none
//// 0x03E6 ─▶ ReadPrices ─▶ 0x024C
//// 0x03EC, the expiry timer ─▶ SettleOrders ─▶ 0x064C, or 0x024B for each order that ran out
////           no answer ─▶ the timer asks again, answered with 0x064C
//// a join from inside the world ─▶ the timer at once ─▶ 0x064C
//// another player's post ─▶ told: 0x024A or 0x024B
//// ```
////
//// - **The broker's window is needed to post only**: the client sends a cancel, the prices and
////   the own orders from windows that need no broker.
//// - **Only plain stacks are sold** (a server choice): not soulbound, not crafted, full
////   charges, no random stats and no time limit, so an order keeps no item words. The bags give
////   first, in slot order, then the supply satchel.
//// - **A trade is sent only when it lowers what the client's own list shows**: each is told by
////   the process that made it, so one may come after a later trade, a cancel or a list, and
////   the client's `MarketplaceListings.lua` `OnCommodityAuctionUpdated` adds an order it does
////   not hold.
//// - **A settlement that finds a trade the client was not told of lists the mail**, which
////   holds the trade's letter.

import genesis_prime/character/character_frame
import genesis_prime/character/chat/chat
import genesis_prime/character/item/currency
import genesis_prime/character/item/giving
import genesis_prime/character/item/inventory
import genesis_prime/character/item/supply_satchel
import genesis_prime/character/mail/mail
import genesis_prime/data/gap
import genesis_prime/data/message/auction_event_type.{type AuctionEventType}
import genesis_prime/data/message/auction_post_result.{type AuctionPostResult}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/commodity_info
import genesis_prime/data/message/commodity_order.{
  type CommodityOrder, CommodityOrder,
}
import genesis_prime/data/message/commodity_order_filled
import genesis_prime/data/message/commodity_order_removed
import genesis_prime/data/message/commodity_order_result
import genesis_prime/data/message/float32
import genesis_prime/data/message/market_asked.{type MarketAsked}
import genesis_prime/data/message/own_commodity_orders
import genesis_prime/data/table/game_formula.{type GameFormula}
import genesis_prime/data/table/id.{GameFormulaId, Item2Id}
import genesis_prime/data/table/loader/formula_requirement
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/market/order_book
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{type LogLevel, LogError, LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/shared/chat/chat_tell
import genesis_prime/shared/deadline_timer
import genesis_prime/shared/item/item_expiry
import genesis_prime/shared/item/item_frame
import genesis_prime/shared/item/item_property
import genesis_prime/shared/item/reward_property
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}

/// The GameFormula row whose datafloat01 is the days an order lasts (`0x140761170`).
const lifetime_formula = 1074

/// The GameFormula row whose dataint01 is the seller's fee in percent (`0x140761170`).
const fee_formula = 1075

/// The GameFormula row whose dataint02 is the most units of one order (`0x140761170`).
const units_formula = 1081

/// The GameFormula row of the buy order's tax: datafloat0 of the order's total, at least
/// dataint0 (`0x1403e0290`).
const tax_formula = 1130

/// The most one unit is priced at: 2^53 / 200, so that the total of the largest order stays
/// exact in the client, which reads money as a double. A server choice.
const price_limit = 45_035_996_273_704

/// How long a settlement that got no answer waits for the next try. A guess of the server's.
const retry_ms = 60_000

/// The FILETIME of unix time 0 in milliseconds, and the FILETIME units of a millisecond.
const unix_epoch_filetime_ms = 11_644_473_600_000

const filetime_per_ms = 10_000

/// Why a market's whole list is due with its next settlement.
pub type ListDue {
  /// Not due: the client's list is as it was last told.
  NothingDue
  /// The stay began from inside the world, where the client asks for no list.
  JoinedFromAWorld
  /// A settlement got no answer, so the client's list may be wrong, and it may have committed
  /// and left letters.
  SettlementUnanswered
}

/// What the character holds of the exchange.
pub type State {
  State(
    /// The monotonic moment its timer is set for: when an order of its own runs out, when a
    /// settlement that got no answer is asked again, or the join that owes the whole list.
    expiry_ms: Option(Int),
    /// The count left of each own order the client's list shows, by order id, as the client was
    /// last told.
    shown: Dict(Int, Int),
    list_due: ListDue,
  )
}

/// The exchange before the character has asked anything.
pub fn new() -> State {
  State(expiry_ms: None, shown: dict.new(), list_due: NothingDue)
}

/// The exchange of a stay that began from inside the world. The client asks for its own orders
/// after a play from character select only, so the whole list is due at once.
pub fn joined_from_a_world(now_ms now_ms: Int) -> State {
  State(expiry_ms: Some(now_ms), shown: dict.new(), list_due: JoinedFromAWorld)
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
  /// The whole list of own orders: the client asked for it, or it was due (`ListDue`).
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
  case asked {
    market_asked.CommodityOrderPost(message:) ->
      post(sent: message.order, player:, tables:)
    market_asked.CommodityOrderCancel(message:) ->
      Ask(
        request: store.CancelOrder(
          account_id: player.account_id,
          character_id: player.character_id,
          session_epoch: player.session_epoch,
          order_id: message.order_id,
          item2_id: Item2Id(message.item_id),
          side: side(is_buy: message.is_buy),
        ),
        asking: Cancelling,
      )
    market_asked.CommodityInfoRequest(message:) ->
      case item_property.is_commodity(tables:, item2_id: message.item_id) {
        True ->
          Ask(
            request: store.ReadPrices(item2_id: Item2Id(message.item_id)),
            asking: ReadingPrices(item_id: message.item_id),
          )
        False ->
          Settled(effects: [
            Log(
              level: LogWarning,
              text: "0x03E6 asks the prices of Item2 "
                <> int.to_string(message.item_id)
                <> ", which is no commodity: nothing is answered",
            ),
          ])
      }
    market_asked.OwnCommodityOrdersRequest(..) ->
      Ask(
        request: store.SettleOrders(
          account_id: player.account_id,
          character_id: player.character_id,
          session_epoch: player.session_epoch,
        ),
        asking: SettlingAsked,
      )
  }
}

/// The ask the expiry timer makes, and the state without the timer that rang: the orders that
/// ran out, or the whole list when it is due.
pub fn due(
  state state: State,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
) -> #(State, store.MarketRequest, Asking) {
  let asking = case state.list_due {
    JoinedFromAWorld | SettlementUnanswered -> SettlingAsked
    NothingDue -> SettlingDue
  }
  #(
    State(..state, expiry_ms: None),
    store.SettleOrders(account_id:, character_id:, session_epoch:),
    asking,
  )
}

fn side(is_buy is_buy: Int) -> order_book.Side {
  case is_buy {
    1 -> order_book.Buy
    _ -> order_book.Sell
  }
}

/// A post: what the client would not send, then what it would refuse itself, then what only
/// the server holds; the book decides the rest under its lock.
fn post(
  sent sent: CommodityOrder,
  player player: Player,
  tables tables: table_store.Tables,
) -> Planned {
  let refuse = fn(result) { Settled(effects: [refused(result:, sent:)]) }
  let unsendable = fn(why) {
    Settled(effects: [
      Log(
        level: LogWarning,
        text: "0x06DA " <> why <> ", which the client does not send",
      ),
      refused(result: auction_post_result.DbFailure, sent:),
    ])
  }
  use <- bool.guard(
    when: sent.order_id != 0
      || sent.count < 1
      || sent.price_per_unit < 1
      || sent.price_per_unit != sent.price_per_unit_again
      || sent.list_time != 0
      || sent.expiration_time != 0,
    return: unsendable(
      "carries an order id, no count, no price, two prices or a time",
    ),
  )
  use <- bool.guard(
    when: !item_property.is_commodity(tables:, item2_id: sent.item_id),
    return: refuse(auction_post_result.ItemBadId),
  )
  use <- bool.guard(
    when: !player.broker,
    return: refuse(auction_post_result.NotReady),
  )
  use <- bool.guard(
    when: sent.count > formula(tables:, id: units_formula).dataint02,
    return: refuse(auction_post_result.OrderTooBig),
  )
  use <- bool.guard(
    when: sent.price_per_unit > price_limit,
    return: unsendable("has a price over the server's limit"),
  )
  let side = side(is_buy: sent.is_buy)
  let goods = case side {
    order_book.Buy -> Ok(#([], []))
    order_book.Sell -> goods(sent:, player:, tables:)
  }
  case goods, limits(tables:, item2_id: sent.item_id) {
    Error(Nil), _ | _, Error(Nil) -> refuse(auction_post_result.ItemBadId)
    Ok(#(taken, satchel)), Ok(limits) -> {
      let at_once = sent.force_immediate == 1
      let charged = charged(tables:, sent:)
      Ask(
        request: store.PostOrder(
          account_id: player.account_id,
          character_id: player.character_id,
          session_epoch: player.session_epoch,
          order: store.NewOrder(
            taker: order_book.Taker(
              owner: store.character_id_number(player.character_id),
              side:,
              item2_id: sent.item_id,
              count: sent.count,
              price: sent.price_per_unit,
              at_once:,
            ),
            credits_held: player.credits,
            tax: charged,
            order_limit: player.order_limit,
            taken:,
            satchel:,
            limits:,
            lifetime_seconds: float.round(
              formula(tables:, id: lifetime_formula).datafloat01 *. 86_400.0,
            ),
          ),
        ),
        asking: Posting(sent:, taken:, satchel:),
      )
    }
  }
}

/// The charges of a full stack of the item, `Error(Nil)` for an item with no row.
fn max_charges(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
) -> Result(Int, Nil) {
  item_property.max_charges(tables:, item2_id:) |> result.replace_error(Nil)
}

/// What the letters of an item's trades are limited by, `Error(Nil)` for an item with no row.
fn limits(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
) -> Result(order_book.Limits, Nil) {
  use stack <- result.try(
    item_property.stack_limit(tables:, item2_id:) |> result.replace_error(Nil),
  )
  use charges <- result.map(max_charges(tables:, item2_id:))
  order_book.Limits(
    stack_size: option.unwrap(stack, 1),
    charges:,
    fee_percent: formula(tables:, id: fee_formula).dataint01,
    credits_cap: currency.credits_cap(tables:),
  )
}

/// The stacks and the satchel's row a sell takes, `Error(Nil)` when the plain stacks of the bags
/// and the satchel together hold fewer than the order's count.
fn goods(
  sent sent: CommodityOrder,
  player player: Player,
  tables tables: table_store.Tables,
) -> Result(#(List(store.SoldStack), List(store.MaterialChange)), Nil) {
  let item2_id = Item2Id(sent.item_id)
  let may = fn(item_flags) {
    giving.may_give(
      tables:,
      allowed: player.allowed,
      item2_id:,
      item_flags:,
      worn_bag: False,
      same_account: False,
    )
    == Ok(True)
  }
  use charges <- result.try(max_charges(tables:, item2_id: sent.item_id))
  let #(taken, wanted) =
    player.items
    |> list.filter(fn(item) {
      item.location == inventory.in_bags
      && item.item2_id == item2_id
      && !set.contains(player.offered, item.item_guid)
      && may(item.words.item_flags)
      && item.words.random_stats == 0
      && item.words.crafted == None
      && item.words.charges == charges
      && item.words.expires_at_unix_ms == None
    })
    |> inventory.drawn(wanted: sent.count)
  case wanted {
    0 -> Ok(#(taken, []))
    _ -> {
      use material_id <- result.try(supply_satchel.material_of(
        tables:,
        item2_id:,
      ))
      let held = supply_satchel.held_of(held: player.materials, material_id:)
      use after <- result.try(supply_satchel.take(held:, count: wanted))
      use <- bool.guard(when: !may(0), return: Error(Nil))
      Ok(#(taken, [store.MaterialChange(material_id:, held:, after:)]))
    }
  }
}

/// The store's answer to the ask `character_id` made for `asking`. `Error(Nil)` for an answer
/// that ask has none of.
pub fn answered(
  asking asking: Asking,
  character_id character_id: store.CharacterId,
  state state: State,
  held held: Held,
  tables tables: table_store.Tables,
  now_ms now_ms: Int,
  answer answer: store.MarketAnswer,
) -> Result(Left, Nil) {
  let same = fn(effects) { Ok(Left(state:, held:, effects:)) }
  // `market` is the state with what the answer changed; its timer is set from the answer here.
  let left = fn(market: State, held, next, effects) {
    let after = option.map(next, fn(in_ms) { now_ms + in_ms })
    // A list that is due is not pushed later by another answer's next expiry.
    let after = case market.list_due {
      JoinedFromAWorld | SettlementUnanswered ->
        item_expiry.earlier(first: state.expiry_ms, second: after)
      NothingDue -> after
    }
    Ok(Left(
      state: State(..market, expiry_ms: after),
      held:,
      effects: list.append(
        effects,
        moved(before: state.expiry_ms, after:, now_ms:),
      ),
    ))
  }
  case answer {
    store.Posted(credits:, order:, fills:, next_expiry_in_ms:) ->
      case asking {
        Posting(sent:, taken:, satchel:) -> {
          let waiting = case order {
            Some(order) ->
              dict.insert(state.shown, order.order_id, order.count_left)
            None -> state.shown
          }
          let #(market, traded) =
            fill_effects(
              state: State(..state, shown: waiting),
              fills:,
              character_id:,
            )
          left(
            market,
            Held(
              items: inventory.lowered(items: held.items, taken:),
              materials: supply_satchel.after(
                held: held.materials,
                changes: satchel,
              ),
              credits:,
            ),
            next_expiry_in_ms,
            list.flatten([
              list.map(taken, fn(stack) {
                Send(inventory.lowered_frame(stack:, reason: item_frame.auction))
              }),
              list.map(
                character_frame.supply_satchel_frames(changes: satchel),
                Send,
              ),
              credits_effects(before: held.credits, after: credits),
              [posted_result(sent:, order:, tables:)],
              traded,
            ]),
          )
        }
        Cancelling | ReadingPrices(..) | SettlingAsked | SettlingDue ->
          Error(Nil)
      }
    store.PostRefused(refusal:) ->
      case asking {
        Posting(sent:, ..) -> same([refused(result: code(refusal:), sent:)])
        Cancelling | ReadingPrices(..) | SettlingAsked | SettlingDue ->
          Error(Nil)
      }
    store.Cancelled(order:, next_expiry_in_ms:) ->
      case asking {
        Cancelling ->
          left(without(state:, orders: [order]), held, next_expiry_in_ms, [
            Send(removed(
              order: record(order:),
              event_type: auction_event_type.Cancelled,
            )),
            ListMail,
          ])
        Posting(..) | ReadingPrices(..) | SettlingAsked | SettlingDue ->
          Error(Nil)
      }
    store.NoSuchOrder(orders:, next_expiry_in_ms:) ->
      case asking {
        Cancelling -> {
          // The order may be gone by a trade the client was not told of, which left a letter.
          let mail = case traded_unseen(state:, expired: [], orders:) {
            [] -> []
            _ -> [ListMail]
          }
          left(showing(state:, orders:), held, next_expiry_in_ms, [
            Send(own_list(orders:)),
            ..mail
          ])
        }
        Posting(..) | ReadingPrices(..) | SettlingAsked | SettlingDue ->
          Error(Nil)
      }
    store.PricesRead(buys:, sells:) ->
      case asking {
        ReadingPrices(item_id:) -> same([Send(prices(item_id:, buys:, sells:))])
        Posting(..) | Cancelling | SettlingAsked | SettlingDue -> Error(Nil)
      }
    store.OrdersSettled(expired:, orders:, next_expiry_in_ms:) -> {
      use #(market, effects) <- result.try(settled(
        asking:,
        state:,
        expired:,
        orders:,
      ))
      left(market, held, next_expiry_in_ms, effects)
    }
    // A later login is an expected case; a broken constraint is not.
    store.MarketNotHeld ->
      failed(
        asking:,
        state:,
        held:,
        level: LogWarning,
        why: "found another state stored",
      )
    store.MarketRefused(constraint:) ->
      failed(
        asking:,
        state:,
        held:,
        level: LogError,
        why: "broke " <> constraint,
      )
  }
}

/// What a settlement's answer leaves of the exchange and has carried out: the whole list and
/// what is left of it for an ask for the list, and for the timer's, the orders that ran out.
/// `Error(Nil)` for an ask no settlement answers.
fn settled(
  asking asking: Asking,
  state state: State,
  expired expired: List(store.MarketOrder),
  orders orders: List(store.MarketOrder),
) -> Result(#(State, List(Effect)), Nil) {
  let unseen = traded_unseen(state:, expired:, orders:)
  // A trade the client was not told of left a letter.
  let mail = case unseen {
    [] -> listed(expired:)
    _ -> [ListMail]
  }
  case asking {
    SettlingAsked -> {
      // A settlement that got no answer may have committed and left letters.
      let mail = case state.list_due {
        SettlementUnanswered -> [ListMail]
        NothingDue | JoinedFromAWorld -> mail
      }
      let market = State(..showing(state:, orders:), list_due: NothingDue)
      Ok(#(market, [Send(own_list(orders:)), ..mail]))
    }
    SettlingDue -> {
      // An order traded whole leaves the client's list only when the list is sent.
      let #(market, list_again) = case list.contains(unseen, 0) {
        True -> #(showing(state:, orders:), [Send(own_list(orders:))])
        False -> #(without(state:, orders: expired), [])
      }
      let ran_out =
        list.map(expired, fn(order) {
          Send(removed(
            order: record(order:),
            event_type: auction_event_type.Expired,
          ))
        })
      Ok(#(market, list.flatten([ran_out, list_again, mail])))
    }
    Posting(..) | Cancelling | ReadingPrices(..) -> Error(Nil)
  }
}

/// A write the store did not make, logged at `level`: a post is answered as failed, any other
/// is only logged, and a read of prices is refused no write.
fn failed(
  asking asking: Asking,
  state state: State,
  held held: Held,
  level level: LogLevel,
  why why: String,
) -> Result(Left, Nil) {
  let log = Log(level:, text: "the commodity exchange " <> why)
  let left = fn(effects) { Ok(Left(state:, held:, effects:)) }
  case asking {
    Posting(sent:, ..) ->
      left([log, refused(result: auction_post_result.DbFailure, sent:)])
    Cancelling | SettlingAsked | SettlingDue -> left([log])
    ReadingPrices(..) -> Error(Nil)
  }
}

/// The state after the client was sent `orders` as its whole list.
fn showing(
  state state: State,
  orders orders: List(store.MarketOrder),
) -> State {
  let shown =
    orders
    |> list.map(fn(order) { #(order.order_id, order.count_left) })
    |> dict.from_list
  State(..state, shown:)
}

/// The state after the client was told that `orders` left its list.
fn without(
  state state: State,
  orders orders: List(store.MarketOrder),
) -> State {
  let ids = list.map(orders, fn(order) { order.order_id })
  State(..state, shown: dict.drop(state.shown, ids))
}

/// The count left of each order the client lists that a settlement's answer holds fewer of,
/// 0 for one it no longer holds, without naming it as run out: another player traded with it,
/// and the client has not been told.
fn traded_unseen(
  state state: State,
  expired expired: List(store.MarketOrder),
  orders orders: List(store.MarketOrder),
) -> List(Int) {
  let held = showing(state:, orders:).shown
  use #(order_id, count) <- list.filter_map(dict.to_list(
    without(state:, orders: expired).shown,
  ))
  let left = dict.get(held, order_id) |> result.unwrap(0)
  case left < count {
    True -> Ok(left)
    False -> Error(Nil)
  }
}

/// The purse's new total, when the post changed it.
pub fn credits_effects(before before: Int, after after: Int) -> List(Effect) {
  use <- bool.guard(when: before == after, return: [])
  [
    Send(currency.changed_frame(
      currency_type_id: currency.credits_type,
      total: after,
    )),
  ]
}

/// The tax a post is charged: a buy order's that waits, and none for an at-once one.
fn charged(
  tables tables: table_store.Tables,
  sent sent: CommodityOrder,
) -> Int {
  case side(is_buy: sent.is_buy), sent.force_immediate {
    order_book.Buy, 0 ->
      tax(tables:, count: sent.count, price: sent.price_per_unit)
    order_book.Buy, _ | order_book.Sell, _ -> 0
  }
}

/// The 0x06DB of a post that stood: the order that waits with its id, or, when all traded, the
/// order as sent, whose id of 0 the client does not count against its limit. The cost is what
/// the post itself cost: the tax.
fn posted_result(
  sent sent: CommodityOrder,
  order order: Option(store.MarketOrder),
  tables tables: table_store.Tables,
) -> Effect {
  result_frame(
    result: auction_post_result.PostOk,
    order: option.map(order, record) |> option.unwrap(sent),
    cost: charged(tables:, sent:),
  )
}

fn refused(
  result result: AuctionPostResult,
  sent sent: CommodityOrder,
) -> Effect {
  result_frame(result:, order: sent, cost: 0)
}

fn result_frame(
  result result: AuctionPostResult,
  order order: CommodityOrder,
  cost cost: Int,
) -> Effect {
  Send(Frame(
    message_id: commodity_order_result.message_id,
    body: bit_stream.must(
      commodity_order_result.CommodityOrderResult(result:, order:, cost:),
      commodity_order_result.encode,
    ),
  ))
}

/// The client's code for what only the locked book decides.
fn code(refusal refusal: order_book.Refusal) -> AuctionPostResult {
  case refusal {
    order_book.NothingOnOffer -> auction_post_result.CannotFillOrder
    order_book.PartOnly -> auction_post_result.NotEnoughToFillQuantity
    order_book.OrderLimitReached -> auction_post_result.TooManyOrders
    order_book.NotEnoughCredits -> auction_post_result.NotEnoughCash
  }
}

/// What the trades of a post tell: the poster's own orders to its client, each other owner's
/// orders to the owner's process, then that mail came, and the poster's mail is listed again.
fn fill_effects(
  state state: State,
  fills fills: List(store.OrderFill),
  character_id character_id: store.CharacterId,
) -> #(State, List(Effect)) {
  use <- bool.guard(when: list.is_empty(fills), return: #(state, []))
  let #(own, others) =
    list.partition(fills, fn(fill) { fill.owner == character_id })
  let #(state, own_told) =
    list.map_fold(own, state, fn(state, fill) {
      told(state:, order: record(order: fill.order), filled: fill.filled)
    })
  let others_told =
    others
    |> list.map(fn(fill) { #(fill.owner, fill.owner_name) })
    |> list.unique
    |> list.flat_map(fn(other) {
      let #(owner, name) = other
      let tells =
        others
        |> list.filter(fn(fill) { fill.owner == owner })
        |> list.map(fn(fill) { tell_of(fill:) })
      mail.arrival_effects(
        name:,
        tells: list.append(tells, [chat_tell.MailWaiting]),
      )
      |> list.map(Chat)
    })
  #(state, list.flatten([list.flatten(own_told), others_told, [ListMail]]))
}

/// What a fill tells the owner of the waiting order.
fn tell_of(fill fill: store.OrderFill) -> chat_tell.Tell {
  chat_tell.OrderFilled(order: record(order: fill.order), filled: fill.filled)
}

/// The order as the client's messages carry it.
fn record(order order: store.MarketOrder) -> CommodityOrder {
  let filetime = fn(unix_ms) {
    { unix_ms + unix_epoch_filetime_ms } * filetime_per_ms
  }
  CommodityOrder(
    order_id: order.order_id,
    item_id: order.item2_id.value,
    count: order.count_left,
    price_per_unit: order.price_per_unit,
    price_per_unit_again: order.price_per_unit,
    is_buy: case order.side {
      order_book.Buy -> 1
      order_book.Sell -> 0
    },
    force_immediate: 0,
    list_time: filetime(order.listed_at_unix_ms),
    expiration_time: filetime(order.expires_at_unix_ms),
  )
}

/// The 0x024B that takes an order out of the client's list.
fn removed(
  order order: CommodityOrder,
  event_type event_type: AuctionEventType,
) -> Frame {
  Frame(
    message_id: commodity_order_removed.message_id,
    body: bit_stream.must(
      commodity_order_removed.CommodityOrderRemoved(order:, event_type:),
      commodity_order_removed.encode,
    ),
  )
}

/// The 0x064C of the player's own orders.
fn own_list(orders orders: List(store.MarketOrder)) -> Frame {
  Frame(
    message_id: own_commodity_orders.message_id,
    body: bit_stream.must(
      own_commodity_orders.OwnCommodityOrders(orders: list.map(orders, record)),
      own_commodity_orders.encode,
    ),
  )
}

/// The 0x024C of one commodity. Its order list is sent empty: the client's window reads the
/// counts and the prices only.
fn prices(
  item_id item_id: Int,
  buys buys: store.MarketSide,
  sells sells: store.MarketSide,
) -> Frame {
  Frame(
    message_id: commodity_info.message_id,
    body: bit_stream.must(
      commodity_info.CommodityInfo(
        item_id:,
        buy_order_count: buys.orders,
        buy_price_top_1: buys.prices.0,
        buy_price_top_10: buys.prices.1,
        buy_price_top_50: buys.prices.2,
        sell_order_count: sells.orders,
        sell_price_top_1: sells.prices.0,
        sell_price_top_10: sells.prices.1,
        sell_price_top_50: sells.prices.2,
        orders: [],
      ),
      commodity_info.encode,
    ),
  )
}

/// The letters of the orders that ran out are listed.
fn listed(expired expired: List(store.MarketOrder)) -> List(Effect) {
  case expired {
    [] -> []
    _ -> [ListMail]
  }
}

/// The move of a market's deadline timer, as its effect.
pub fn moved(
  before before: Option(Int),
  after after: Option(Int),
  now_ms now_ms: Int,
) -> List(Effect) {
  deadline_timer.moved(before:, after:, now_ms:) |> list.map(Timer)
}

/// A read or a settlement that got no answer: the player plays on, and the timer asks a
/// settlement again.
pub fn unanswered(
  asking asking: Asking,
  state state: State,
  text text: String,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let log = Log(level: LogWarning, text: "the commodity exchange: " <> text)
  case asking {
    SettlingAsked | SettlingDue -> {
      let #(after, timer) = retried(before: state.expiry_ms, now_ms:)
      let state =
        State(..state, expiry_ms: after, list_due: SettlementUnanswered)
      #(state, [log, ..timer])
    }
    ReadingPrices(..) | Posting(..) | Cancelling -> #(state, [log])
  }
}

/// When a settlement that got no answer is asked again, no later than the deadline held
/// before it, and the move of the timer to it.
pub fn retried(
  before before: Option(Int),
  now_ms now_ms: Int,
) -> #(Option(Int), List(Effect)) {
  let after =
    item_expiry.earlier(first: before, second: Some(now_ms + retry_ms))
  #(after, moved(before:, after:, now_ms:))
}

/// What a trade tells the owner of the waiting order: `order` as it stands after, its count 0
/// when the trade took it whole, and `filled` the items traded. One taken whole leaves the list
/// (0x024B, with the count traded); one taken in part stays (0x024A). Nothing is sent of an
/// order the client's list does not show, or of a count no lower than the one it shows.
pub fn told(
  state state: State,
  order order: CommodityOrder,
  filled filled: Int,
) -> #(State, List(Effect)) {
  let lowers = case dict.get(state.shown, order.order_id) {
    Ok(count) -> order.count < count
    Error(Nil) -> False
  }
  use <- bool.guard(when: !lowers, return: #(state, []))
  case order.count {
    0 -> #(State(..state, shown: dict.delete(state.shown, order.order_id)), [
      Send(removed(
        order: CommodityOrder(..order, count: filled),
        event_type: auction_event_type.Filled,
      )),
    ])
    count -> #(
      State(..state, shown: dict.insert(state.shown, order.order_id, count)),
      [
        Send(Frame(
          message_id: commodity_order_filled.message_id,
          body: bit_stream.must(
            commodity_order_filled.CommodityOrderFilled(
              order:,
              filled_count: filled,
            ),
            commodity_order_filled.encode,
          ),
        )),
      ],
    )
  }
}

/// The tax of a buy order (`0x1403e0290`): the order's total as a 32-bit float times the rate,
/// cut to a whole number, and at least the least tax.
pub fn tax(
  tables tables: table_store.Tables,
  count count: Int,
  price price: Int,
) -> Int {
  least_share(row: formula(tables:, id: tax_formula), amount: count * price)
}

/// The part of `amount` a GameFormula row takes: the amount as a 32-bit float times the row's
/// datafloat0, cut to a whole number, and at least its dataint0.
pub fn least_share(row row: GameFormula, amount amount: Int) -> Int {
  float32.product(
    left: float32.rounded(value: int.to_float(amount)),
    right: float32.rounded(value: row.datafloat0),
  )
  |> float.truncate
  |> int.max(row.dataint0, _)
}

/// A GameFormula row that a market's `requirements` holds the load to.
pub fn formula(tables tables: table_store.Tables, id id: Int) -> GameFormula {
  case game_formula.get(tables:, id: GameFormulaId(id)) {
    Ok(row) -> row
    Error(Nil) ->
      panic as "requirements() fails the load without the market's GameFormula rows"
  }
}

/// What the tables must hold at load for the exchange.
pub fn requirements() -> List(table_store.Requirement) {
  list.map([lifetime_formula, fee_formula, units_formula, tax_formula], fn(id) {
    formula_requirement.row_present(
      from_table: "the server's commodity exchange",
      id:,
    )
  })
}

/// What the exchange does not do that the client offers, or does by the server's own choice.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Commodity exchange",
      missing: "the order list of the price answer (0x024C): it is sent empty, since the stock window reads the counts and the prices only",
    ),
    gap.Entry(
      area: "Commodity exchange",
      missing: "an at-once order of more than 50 units at the window's own price: it can be refused as not enough to fill (19), since the window's dearest price averages over 50 units",
    ),
    gap.Entry(
      area: "Commodity exchange",
      missing: "a result of the client's own for a sell of more than the player holds: it is answered ItemBadId, the server's choice",
    ),
    gap.Entry(
      area: "Commodity exchange",
      missing: "the sale of a stack that is soulbound, has used charges, random stats or a time limit: only plain stacks are sold, a choice of the server's",
    ),
    gap.Entry(
      area: "Commodity exchange",
      missing: "evidence for which of a letter's numbers is cancelled and which expired, and for the sender shown: both are guesses",
    ),
  ]
}
