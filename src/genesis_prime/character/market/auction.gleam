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
//// a join from inside the world ─▶ the end timer at once ─▶ as 0x03ED
//// 0x0269 ─▶ 0x026A with no orders: the server holds no CREDD exchange
//// another player's bid ─▶ told: 0x055F, 0x0562 or 0x0564
//// ```
////
//// - **The auctioneer's window is needed to post and to bid**: the client sends a cancel, a
////   search and the own auctions from windows that need none.
//// - **A push is sent only when it changes what the client's list shows**: each is told by the
////   process that made it, so a bid may come after a higher one.
//// - **A settlement that finds an auction gone in a way the client was not told lists the
////   mail**, which holds its letter.

import genesis_prime/character/character_state
import genesis_prime/character/item/giving
import genesis_prime/character/item/inventory
import genesis_prime/character/mail/mail
import genesis_prime/character/market/commodity.{
  type Effect, type ListDue, Chat, JoinedFromAWorld, ListMail, Log, NothingDue,
  Send, SettlementUnanswered,
}
import genesis_prime/character/vendor/item_price
import genesis_prime/data/gap
import genesis_prime/data/message/auction_asked.{type AuctionAsked}
import genesis_prime/data/message/auction_filter.{type AuctionFilter}
import genesis_prime/data/message/auction_item.{type AuctionItem, AuctionItem}
import genesis_prime/data/message/auction_post_result.{type AuctionPostResult}
import genesis_prime/data/message/credd_exchange_info
import genesis_prime/data/message/float32
import genesis_prime/data/message/item_auction_bid.{type ItemAuctionBid}
import genesis_prime/data/message/item_auction_bid_posted
import genesis_prime/data/message/item_auction_bid_result
import genesis_prime/data/message/item_auction_cancel.{type ItemAuctionCancel}
import genesis_prime/data/message/item_auction_cancel_result
import genesis_prime/data/message/item_auction_expired
import genesis_prime/data/message/item_auction_outbid
import genesis_prime/data/message/item_auction_post.{type ItemAuctionPost}
import genesis_prime/data/message/item_auction_post_result
import genesis_prime/data/message/item_auction_search.{type ItemAuctionSearch}
import genesis_prime/data/message/item_auction_search_results
import genesis_prime/data/message/item_auction_won
import genesis_prime/data/message/owned_item_auctions
import genesis_prime/data/table/class
import genesis_prime/data/table/faction2
import genesis_prime/data/table/id.{ClassId, Faction2Id, RaceId}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/formula_requirement
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/race
import genesis_prime/platform/market/auction as terms
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type LogLevel, LogError, LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/shared/chat/chat_tell
import genesis_prime/shared/deadline_timer
import genesis_prime/shared/item/item_expiry
import genesis_prime/shared/item/item_frame
import genesis_prime/shared/item/item_property
import genesis_prime/shared/item/reward_property
import genesis_prime/shared/item/sent_words
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}

/// The GameFormula row of the listing cost: datafloat0 of the item's sell price, at least
/// dataint0, for each item of the stack (`GameFormula.1049`).
const cost_formula = 1049

/// The GameFormula row whose datafloat0 is the days an auction lasts (`0x140761170`).
const lifetime_formula = 1074

/// The GameFormula row whose dataint0 is the seller's fee in percent (`0x140761170`).
const rake_formula = 1075

/// The highest auction id the server can hold a lock on: the advisory lock's key is 32 bits.
const last_auction_id = 2_147_483_647

/// The highest minimum bid, buyout or bid, 2^53 - 1: the largest whole number the client's
/// Lua, whose numbers are doubles, holds exactly. The limit is this server's choice.
const most_price = 9_007_199_254_740_991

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
    /// when a settlement that got no answer is asked again, or the join that owes the whole
    /// list.
    ends_ms: Option(Int),
    /// The current bid of each auction the client's lists show, by auction id, as the client
    /// was last told.
    shown: Dict(Int, Int),
    list_due: ListDue,
  )
}

/// The auction house before the character has asked anything.
pub fn new() -> State {
  State(ends_ms: None, shown: dict.new(), list_due: NothingDue)
}

/// The auction house of a stay that began from inside the world. The client asks for its own
/// auctions after a play from character select only, so the whole list is due at once.
pub fn joined_from_a_world(now_ms now_ms: Int) -> State {
  State(ends_ms: Some(now_ms), shown: dict.new(), list_due: JoinedFromAWorld)
}

/// The start of the end timer of a player whose next end is known: when the claim is made
/// again.
pub fn timer_started(
  state state: State,
  now_ms now_ms: Int,
) -> List(deadline_timer.DeadlineTimer) {
  deadline_timer.moved(before: None, after: state.ends_ms, now_ms:)
}

/// Why the store was asked.
pub type Asking {
  /// The item the client posts, at its prices.
  Posting(item: store.HeldItem, min_bid: Int, buyout: Int)
  Bidding(auction_id: Int, item_id: Int)
  Cancelling(auction_id: Int, item_id: Int)
  Searching(page: Int)
  /// The whole list of own auctions: the client asked for it, or it was due
  /// (`commodity.ListDue`).
  Listing
  /// The auctions the timer says ran out.
  SettlingDue
}

/// Whether the ask changes what is stored, so that a lost answer may hide a commit.
pub fn changes(asking asking: Asking) -> Bool {
  case asking {
    Posting(..) | Bidding(..) | Cancelling(..) -> True
    Searching(..) | Listing | SettlingDue -> False
  }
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

/// The client's request judged against the player.
pub fn asked(
  asked asked: AuctionAsked,
  player player: Player,
  tables tables: table_store.Tables,
) -> Planned {
  case asked {
    auction_asked.ItemAuctionPost(message:) ->
      post(sent: message, player:, tables:)
    auction_asked.ItemAuctionBid(message:) ->
      bid(sent: message, player:, tables:)
    auction_asked.ItemAuctionCancel(message:) -> cancel(sent: message, player:)
    auction_asked.ItemAuctionSearch(message:) -> search(sent: message, tables:)
    auction_asked.OwnAuctionsRequest(..) ->
      Ask(
        request: settlement(
          account_id: player.account_id,
          character_id: player.character_id,
          session_epoch: player.session_epoch,
          tables:,
        ),
        asking: Listing,
      )
    auction_asked.CreddExchangeRequest(..) ->
      Settled(effects: [Send(no_credd_orders())])
  }
}

/// The ask the end timer makes, and the state without the timer that rang: the auctions that
/// ran out, or the whole list when it is due.
pub fn due(
  state state: State,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  tables tables: table_store.Tables,
) -> #(State, store.AuctionRequest, Asking) {
  let asking = case state.list_due {
    JoinedFromAWorld | SettlementUnanswered -> Listing
    NothingDue -> SettlingDue
  }
  #(
    State(..state, ends_ms: None),
    settlement(account_id:, character_id:, session_epoch:, tables:),
    asking,
  )
}

fn settlement(
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  tables tables: table_store.Tables,
) -> store.AuctionRequest {
  store.SettleAuctions(
    account_id:,
    character_id:,
    session_epoch:,
    rake_percent: commodity.formula(tables:, id: rake_formula).dataint0,
  )
}

/// A post: what the client would not send, then what it would refuse itself; the store counts
/// the listings under its lock.
fn post(
  sent sent: ItemAuctionPost,
  player player: Player,
  tables tables: table_store.Tables,
) -> Planned {
  let found =
    list.find(player.items, fn(item) {
      item.item_guid == sent.item_guid && item.location == inventory.in_bags
    })
  let answer = fn(result) {
    post_result(
      result:,
      auction: unmade(
        min_bid: sent.min_bid,
        buyout: sent.buyout,
        item: option.from_result(found),
      ),
    )
  }
  let refuse = fn(result) { Settled(effects: [answer(result)]) }
  use <- bool.guard(
    when: sent.min_bid < 1 || { sent.buyout != 0 && sent.buyout < sent.min_bid },
    return: Settled(effects: [
      Log(
        level: LogWarning,
        text: "0x06DC carries no minimum bid or a buyout below it, which the client does not send",
      ),
      answer(auction_post_result.DbFailure),
    ]),
  )
  use <- bool.guard(
    when: !player.auctioneer,
    return: refuse(auction_post_result.NotReady),
  )
  case found {
    Error(Nil) -> refuse(auction_post_result.ItemBadId)
    Ok(item) -> {
      use <- bool.guard(
        when: !auctionable(item:, player:, tables:),
        return: refuse(auction_post_result.ItemBadId),
      )
      use <- bool.guard(
        when: sent.min_bid > most_price || sent.buyout > most_price,
        return: refuse(auction_post_result.BidTooHigh),
      )
      let fee = listing_cost(tables:, item:)
      use <- bool.guard(
        when: fee > player.credits,
        return: refuse(auction_post_result.NotEnoughCash),
      )
      case facts(tables:, item:) {
        // The client's rows lack one the item needs, so no search could find it.
        Error(Nil) -> refuse(auction_post_result.ItemBadId)
        Ok(facts) ->
          Ask(
            request: store.PostAuction(
              account_id: player.account_id,
              character_id: player.character_id,
              session_epoch: player.session_epoch,
              listing: store.NewAuction(
                item:,
                min_bid: sent.min_bid,
                buyout: sent.buyout,
                fee:,
                credits_held: player.credits,
                listing_limit: player.listing_limit,
                lifetime_seconds: lifetime_seconds(tables:),
                facts:,
              ),
            ),
            asking: Posting(item:, min_bid: sent.min_bid, buyout: sent.buyout),
          )
      }
    }
  }
}

/// Whether the client lets the held stack be auctioned: a stack it may give away, whose row
/// the auction house takes, with no time limit (`0x14041cc50`) and no durability lost
/// (`0x140569f10`).
fn auctionable(
  item item: store.HeldItem,
  player player: Player,
  tables tables: table_store.Tables,
) -> Bool {
  !set.contains(player.offered, item.item_guid)
  && giving.may_give(
    tables:,
    allowed: player.allowed,
    item2_id: item.item2_id,
    item_flags: item.words.item_flags,
    worn_bag: False,
    same_account: False,
  )
  == Ok(True)
  && item_property.is_auctionable(tables:, item2_id: item.item2_id.value)
  && item.words.expires_at_unix_ms == None
  && item.words.durability_lost == 0
}

/// What listing the stack costs, as the client shows it (`GameFormula.1049`): for each item, a
/// part of the first amount it sells to a vendor for, at least the row's copper.
pub fn listing_cost(
  tables tables: table_store.Tables,
  item item: store.HeldItem,
) -> Int {
  let sells =
    item_property.sellable(tables:, item2_id: item.item2_id.value) == Ok(True)
  let amount = case
    item_price.sell_amounts(
      tables:,
      item2_id: item.item2_id,
      crafted: item.words.crafted,
    )
  {
    Ok(#(first, _)) if sells -> first.amount
    _ -> 0
  }
  commodity.least_share(
    row: commodity.formula(tables:, id: cost_formula),
    amount:,
  )
  * int.max(1, item.stack_count)
}

fn lifetime_seconds(tables tables: table_store.Tables) -> Int {
  let days = commodity.formula(tables:, id: lifetime_formula).datafloat0
  float.round(days *. 86_400.0)
}

/// What a search reads of the posted item, held with its auction so that no table is read for
/// a search.
fn facts(
  tables tables: table_store.Tables,
  item item: store.HeldItem,
) -> Result(store.AuctionFacts, Nil) {
  let store.HeldItem(item_guid:, item2_id:, words:, ..) = item
  use row <- result.try(item2.get(tables:, id: item2_id))
  use source <- result.try(
    item_property.level_row(tables:, item: row, crafted: words.crafted)
    |> result.replace_error(Nil),
  )
  use required <- result.map(
    item_property.equip_requirements(tables:, item2_id: item2_id.value)
    |> result.replace_error(Nil),
  )
  let required_level = item_property.required_level_of(source)
  let sent = sent_words.of(tables:, item2_id:, item_guid:, words:)
  // A PvP item or a proxy item, whose properties the server does not read (`gaps`), has
  // none.
  let properties =
    item_property.of_item(
      tables:,
      item2_id: item2_id.value,
      random_stats: words.random_stats,
      crafted: words.crafted,
      // A guess: the properties a search reads are those at the required level.
      level: required_level,
    )
    |> result.map(fn(properties) { item_property.by_property_id(properties:) })
    |> result.unwrap([])
  store.AuctionFacts(
    family: row.item2_family_id,
    category: row.item2_category_id,
    item_type: row.item2_type_id,
    quality: row.item_quality_id,
    // A guess: a search's level filter compares the item's power level.
    item_level: source.power_level,
    race_mask: required.race_mask,
    class_mask: required.class_mask,
    faction_id: required.faction_id,
    required_level:,
    proficiency_mask: required.proficiency_mask,
    rune_types: sent_words.rune_types(word: sent.rune_slots),
    properties:,
  )
}

/// A bid or a buyout; the store judges it against the auction under its lock.
fn bid(
  sent sent: ItemAuctionBid,
  player player: Player,
  tables tables: table_store.Tables,
) -> Planned {
  let answer = fn(result) {
    bid_result(
      result:,
      auction: unread(auction_id: sent.auction_id, item_id: sent.item_id),
    )
  }
  let refuse = fn(result) { Settled(effects: [answer(result)]) }
  use <- bool.guard(
    when: sent.auction_id > last_auction_id,
    return: refuse(auction_post_result.NotFound),
  )
  use <- bool.guard(
    when: sent.bid < 1,
    return: Settled(effects: [
      Log(
        level: LogWarning,
        text: "0x055E bids nothing, which the client does not send",
      ),
      answer(auction_post_result.DbFailure),
    ]),
  )
  use <- bool.guard(
    when: !player.auctioneer,
    return: refuse(auction_post_result.NotReady),
  )
  use <- bool.guard(
    when: sent.bid > most_price,
    return: refuse(auction_post_result.BidTooHigh),
  )
  Ask(
    request: store.BidOnAuction(
      account_id: player.account_id,
      character_id: player.character_id,
      session_epoch: player.session_epoch,
      auction_id: sent.auction_id,
      bid: sent.bid,
      credits_held: player.credits,
      bid_limit: player.bid_limit,
      rake_percent: commodity.formula(tables:, id: rake_formula).dataint0,
    ),
    asking: Bidding(auction_id: sent.auction_id, item_id: sent.item_id),
  )
}

fn cancel(sent sent: ItemAuctionCancel, player player: Player) -> Planned {
  use <- bool.guard(
    when: sent.auction_id > last_auction_id,
    return: Settled(effects: [
      cancel_result(
        result: auction_post_result.NotFound,
        auction: unread(auction_id: sent.auction_id, item_id: sent.item_id),
      ),
    ]),
  )
  Ask(
    request: store.CancelAuction(
      account_id: player.account_id,
      character_id: player.character_id,
      session_epoch: player.session_epoch,
      auction_id: sent.auction_id,
    ),
    asking: Cancelling(auction_id: sent.auction_id, item_id: sent.item_id),
  )
}

/// What a search holds that the client's window does not build.
type Unsendable {
  Unsendable(what: String)
}

/// A search the client can build, or an empty answer and why.
fn search(
  sent sent: ItemAuctionSearch,
  tables tables: table_store.Tables,
) -> Planned {
  case searched(sent:, tables:) {
    Ok(search) ->
      Ask(
        request: store.SearchAuctions(search:),
        asking: Searching(page: sent.page),
      )
    Error(Unsendable(what:)) ->
      Settled(effects: [
        Log(
          level: LogWarning,
          text: "0x07DC " <> what <> ", which the client does not send",
        ),
        Send(found(total: 0, page: sent.page, auctions: [])),
      ])
  }
}

fn searched(
  sent sent: ItemAuctionSearch,
  tables tables: table_store.Tables,
) -> Result(store.AuctionSearch, Unsendable) {
  let selected = case
    sent.family_id,
    sent.category_id,
    sent.type_id,
    sent.item_ids
  {
    family, 0, 0, [] if family != 0 -> Ok(store.ByFamily(family:))
    0, category, 0, [] if category != 0 -> Ok(store.ByCategory(category:))
    0, 0, item_type, [] if item_type != 0 -> Ok(store.ByType(item_type:))
    0, 0, 0, [_, ..] as item2_ids -> Ok(store.ByItems(item2_ids:))
    _, _, _, _ ->
      Error(Unsendable("selects by none or more than one of its four ways"))
  }
  use select <- result.try(selected)
  use <- bool.guard(
    when: list.length(sent.item_ids) > most_items
      || list.length(sent.filters) > most_filters
      || sent.flags > last_flags
      || sent.sort > last_sort
      || { sent.sort == last_sort && sent.sort_property > last_property },
    return: Error(Unsendable("has a count or a sort over the client's limit")),
  )
  let order = case sent.sort {
    0 -> store.ByMinBid
    1 -> store.ByBuyout
    2 -> store.ByTimeLeft
    _ -> store.ByProperty(property_id: sent.sort_property)
  }
  let plain =
    store.AuctionSearch(
      select:,
      property_least: [],
      property_most: [],
      level_min: 0,
      level_max: most_int4,
      quality_min: 0,
      quality_max: last_quality,
      rune_slots: [],
      buyout_max: 0,
      wearable: store.Wearable(
        race_id: 0,
        class_id: 0,
        faction_id: 0,
        level: 0,
        proficiencies: 0,
      ),
      order:,
      reverse: int.bitwise_and(sent.flags, reverse_flag) != 0,
      page: sent.page,
    )
  list.try_fold(sent.filters, plain, fn(search, filter) {
    filtered(search:, filter:, tables:)
    |> result.replace_error(Unsendable(
      "holds a filter the client does not build",
    ))
  })
}

/// The search narrowed by one more filter.
fn filtered(
  search search: store.AuctionSearch,
  filter filter: AuctionFilter,
  tables tables: table_store.Tables,
) -> Result(store.AuctionSearch, Nil) {
  case filter {
    auction_filter.PropertyMin(filter) -> {
      use value <- result.map(bound(filter.property_id, filter.value))
      store.AuctionSearch(..search, property_least: [
        #(filter.property_id, value),
        ..search.property_least
      ])
    }
    auction_filter.PropertyMax(filter) -> {
      use value <- result.map(bound(filter.property_id, filter.value))
      store.AuctionSearch(..search, property_most: [
        #(filter.property_id, value),
        ..search.property_most
      ])
    }
    auction_filter.Level(filter) -> {
      use <- bool.guard(filter.minimum > filter.maximum, Error(Nil))
      Ok(
        store.AuctionSearch(
          ..search,
          level_min: int.max(search.level_min, held_to_int4(filter.minimum)),
          level_max: int.min(search.level_max, held_to_int4(filter.maximum)),
        ),
      )
    }
    auction_filter.Quality(filter) -> {
      use <- bool.guard(
        filter.minimum > filter.maximum || filter.maximum > last_quality,
        Error(Nil),
      )
      Ok(
        store.AuctionSearch(
          ..search,
          quality_min: int.max(search.quality_min, filter.minimum),
          quality_max: int.min(search.quality_max, filter.maximum),
        ),
      )
    }
    auction_filter.RuneSlot(filter) -> {
      use <- bool.guard(
        filter.rune_type > last_rune_type || filter.count > most_rune_slots,
        Error(Nil),
      )
      Ok(
        store.AuctionSearch(..search, rune_slots: [
          #(filter.rune_type - rune_type_offset, filter.count),
          ..search.rune_slots
        ]),
      )
    }
    auction_filter.BuyoutMax(filter) -> {
      use <- bool.guard(filter.price < 1, Error(Nil))
      let price = int.min(filter.price, most_int8)
      let buyout_max = case search.buyout_max {
        0 -> price
        held -> int.min(held, price)
      }
      Ok(store.AuctionSearch(..search, buyout_max:))
    }
    auction_filter.Equippable(filter) -> {
      use proficiencies <- result.map(wearer(
        race_id: filter.race_id,
        class_id: filter.class_id,
        faction_id: filter.faction_id,
        tables:,
      ))
      store.AuctionSearch(
        ..search,
        wearable: store.Wearable(
          race_id: filter.race_id,
          class_id: filter.class_id,
          faction_id: filter.faction_id,
          level: held_to_int4(filter.level),
          proficiencies:,
        ),
      )
    }
  }
}

fn held_to_int4(number: Int) -> Int {
  int.min(number, most_int4)
}

/// A property filter's value: a property the client names and a finite float.
fn bound(property_id: Int, value: Int) -> Result(Float, Nil) {
  use <- bool.guard(property_id > last_property, Error(Nil))
  float32.bits(number: value) |> result.try(float32.value)
}

/// The proficiencies of the class a wearable filter names, 0 for none; a race, class or
/// faction that is not 0 and has no row is refused.
fn wearer(
  race_id race_id: Int,
  class_id class_id: Int,
  faction_id faction_id: Int,
  tables tables: table_store.Tables,
) -> Result(Int, Nil) {
  use <- bool.guard(
    race_id != 0
      && result.is_error(race.get(tables:, id: RaceId(race_id)))
      || class_id != 0
      && result.is_error(class.get(tables:, id: ClassId(class_id)))
      || faction_id != 0
      && result.is_error(faction2.get(tables:, id: Faction2Id(faction_id))),
    Error(Nil),
  )
  case class_id {
    0 -> Ok(0)
    _ ->
      Ok(character_state.item_proficiencies(
        tables:,
        class_id: ClassId(class_id),
      ))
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
  answer answer: store.AuctionAnswer,
) -> Result(Left, Nil) {
  let me = store.character_id_number(character_id)
  // `house` is the state with what the answer changed; its timer is set from the answer here.
  let left = fn(house: State, held, next, effects) {
    let after = option.map(next, fn(in_ms) { now_ms + in_ms })
    // A list that is due is not pushed later by another answer's next end.
    let after = case house.list_due {
      JoinedFromAWorld | SettlementUnanswered ->
        item_expiry.earlier(first: state.ends_ms, second: after)
      NothingDue -> after
    }
    Ok(Left(
      state: State(..house, ends_ms: after),
      held:,
      effects: list.append(
        effects,
        commodity.moved(before: state.ends_ms, after:, now_ms:),
      ),
    ))
  }
  case answer, asking {
    store.AuctionPosted(auction:, credits:, next_end_in_ms:), Posting(item:, ..)
    -> {
      let stack =
        store.SoldStack(
          item_guid: item.item_guid,
          location: inventory.in_bags,
          held_count: item.stack_count,
          sold_count: item.stack_count,
        )
      left(
        showing(state:, auctions: [auction]),
        Held(
          items: inventory.lowered(items: held.items, taken: [stack]),
          credits:,
        ),
        next_end_in_ms,
        list.flatten([
          [Send(inventory.lowered_frame(stack:, reason: item_frame.auction))],
          commodity.credits_effects(before: held.credits, after: credits),
          [
            post_result(
              result: auction_post_result.PostOk,
              auction: record(auction:, tables:),
            ),
          ],
        ]),
      )
    }
    store.AuctionBidTaken(auction:, credits:, bought:, outbid:, next_end_in_ms:),
      Bidding(..)
    -> {
      let sent = record(auction:, tables:)
      let sent = case bought {
        True -> AuctionItem(..sent, top_bidder_character_id: me)
        False -> sent
      }
      let outbid =
        option.map(outbid, told_by_mail(_, chat_tell.Outbid, sent))
        |> option.unwrap([])
      let seller = case auction.seller, bought {
        None, _ -> []
        Some(seller), True -> told_by_mail(seller, chat_tell.Won, sent)
        Some(seller), False ->
          arrival(seller, [chat_tell.Auctioned(chat_tell.BidPosted, sent)])
      }
      let #(house, won) = case bought {
        True -> #(hiding(state:, auction_ids: [auction.auction_id]), [
          Send(won(sent)),
          ListMail,
        ])
        False -> #(showing(state:, auctions: [auction]), [])
      }
      left(
        house,
        Held(..held, credits:),
        next_end_in_ms,
        list.flatten([
          commodity.credits_effects(before: held.credits, after: credits),
          [bid_result(result: auction_post_result.PostOk, auction: sent)],
          won,
          seller,
          outbid,
        ]),
      )
    }
    store.AuctionCancelled(auction:, next_end_in_ms:), Cancelling(..) ->
      left(
        hiding(state:, auction_ids: [auction.auction_id]),
        held,
        next_end_in_ms,
        [
          cancel_result(
            result: auction_post_result.PostOk,
            auction: record(auction:, tables:),
          ),
          ListMail,
        ],
      )
    store.AuctionsSettled(ended:, auctions:, next_end_in_ms:), Listing -> {
      // A settlement that got no answer may have committed and left letters.
      let mail = case
        ended,
        state.list_due == SettlementUnanswered
        || gone(state:, ended:, auctions:)
      {
        [], False -> []
        _, _ -> [ListMail]
      }
      left(
        State(..showing(state: new(), auctions:), ends_ms: state.ends_ms),
        held,
        next_end_in_ms,
        list.flatten([
          [Send(own_list(auctions:, tables:))],
          ends(ended:, me:, tables:),
          mail,
        ]),
      )
    }
    store.AuctionsSettled(ended:, auctions:, next_end_in_ms:), SettlingDue -> {
      let gone = gone(state:, ended:, auctions:)
      let #(house, list_again) = case gone {
        True -> #(showing(state: new(), auctions:), [
          Send(own_list(auctions:, tables:)),
        ])
        False -> #(
          hiding(
            state:,
            auction_ids: list.map(ended, fn(auction) { auction.auction_id }),
          ),
          [],
        )
      }
      let mail = case ended, gone {
        [], False -> []
        _, _ -> [ListMail]
      }
      left(
        house,
        held,
        next_end_in_ms,
        list.flatten([ends(ended:, me:, tables:), list_again, mail]),
      )
    }
    store.AuctionsFound(total:, auctions:), Searching(page:) ->
      Ok(
        Left(state:, held:, effects: [
          Send(found(
            total:,
            page:,
            auctions: list.map(auctions, record(auction: _, tables:)),
          )),
        ]),
      )
    store.AuctionRefused(refusal:, auction:), Posting(item:, min_bid:, buyout:)
    -> {
      let sent =
        option.map(auction, record(auction: _, tables:))
        |> option.lazy_unwrap(fn() {
          unmade(min_bid:, buyout:, item: Some(item))
        })
      Ok(
        Left(state:, held:, effects: [
          post_result(result: code(refusal:), auction: sent),
        ]),
      )
    }
    store.AuctionRefused(refusal:, auction:), Bidding(auction_id:, item_id:) ->
      Ok(
        Left(state:, held:, effects: [
          bid_result(
            result: code(refusal:),
            auction: refused(auction:, auction_id:, item_id:, tables:),
          ),
        ]),
      )
    store.AuctionRefused(refusal:, auction:), Cancelling(auction_id:, item_id:)
    ->
      Ok(
        Left(state:, held:, effects: [
          cancel_result(
            result: code(refusal:),
            auction: refused(auction:, auction_id:, item_id:, tables:),
          ),
        ]),
      )
    // A later login is an expected case; a broken constraint is not.
    store.AuctionNotHeld, _ ->
      failed(
        asking:,
        state:,
        held:,
        level: LogWarning,
        why: "found another state stored",
      )
    store.AuctionConstraintRefused(constraint:), _ ->
      failed(
        asking:,
        state:,
        held:,
        level: LogError,
        why: "broke " <> constraint,
      )
    store.AuctionPosted(..), _
    | store.AuctionBidTaken(..), _
    | store.AuctionCancelled(..), _
    | store.AuctionsSettled(..), _
    | store.AuctionsFound(..), _
    | store.AuctionRefused(..), _
    -> Error(Nil)
  }
}

/// Whether an auction the client lists is in neither list of a settlement's answer: another
/// player bought, outbid or settled it, and the client has not been told.
fn gone(
  state state: State,
  ended ended: List(store.ItemAuction),
  auctions auctions: List(store.ItemAuction),
) -> Bool {
  let named =
    list.append(ended, auctions)
    |> list.map(fn(auction) { auction.auction_id })
  list.any(dict.keys(state.shown), fn(id) { !list.contains(named, id) })
}

/// A write the store did not make, logged at `level` and answered as failed. A search is
/// refused no write.
fn failed(
  asking asking: Asking,
  state state: State,
  held held: Held,
  level level: LogLevel,
  why why: String,
) -> Result(Left, Nil) {
  let log = Log(level:, text: "the auction house " <> why)
  let left = fn(effects) { Ok(Left(state:, held:, effects:)) }
  let result = auction_post_result.DbFailure
  case asking {
    Posting(item:, min_bid:, buyout:) ->
      left([
        log,
        post_result(
          result:,
          auction: unmade(min_bid:, buyout:, item: Some(item)),
        ),
      ])
    Bidding(auction_id:, item_id:) ->
      left([
        log,
        bid_result(result:, auction: unread(auction_id:, item_id:)),
      ])
    Cancelling(auction_id:, item_id:) ->
      left([
        log,
        cancel_result(result:, auction: unread(auction_id:, item_id:)),
      ])
    Listing | SettlingDue -> left([log])
    Searching(..) -> Error(Nil)
  }
}

/// A read or a settlement that got no answer: the player plays on, the timer asks a
/// settlement again and a search is answered with nothing found.
pub fn unanswered(
  asking asking: Asking,
  state state: State,
  text text: String,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let log = Log(level: LogWarning, text: "the auction house: " <> text)
  case asking {
    Listing | SettlingDue -> {
      let #(after, timer) = commodity.retried(before: state.ends_ms, now_ms:)
      let state = State(..state, ends_ms: after, list_due: SettlementUnanswered)
      #(state, [log, ..timer])
    }
    Searching(page:) -> #(state, [
      log,
      Send(found(total: 0, page:, auctions: [])),
    ])
    Posting(..) | Bidding(..) | Cancelling(..) -> #(state, [log])
  }
}

/// What another player's bid or buyout tells this one. A bid is sent only when it raises what
/// the client's list shows: after a leader's deletion the seller is told of no bid at or below
/// the old one until its list is asked again.
pub fn told(
  state state: State,
  push push: chat_tell.AuctionPush,
  auction auction: AuctionItem,
) -> #(State, List(Effect)) {
  let gone = fn() { hiding(state:, auction_ids: [auction.auction_id]) }
  case push {
    chat_tell.BidPosted ->
      case dict.get(state.shown, auction.auction_id) {
        Ok(bid) if auction.current_bid > bid -> #(
          State(
            ..state,
            shown: dict.insert(
              state.shown,
              auction.auction_id,
              auction.current_bid,
            ),
          ),
          [Send(bid_posted(auction))],
        )
        _ -> #(state, [])
      }
    chat_tell.Outbid -> #(gone(), [Send(outbid(auction))])
    chat_tell.Won -> #(gone(), [Send(won(auction))])
  }
}

/// The state after the client was sent these auctions.
fn showing(
  state state: State,
  auctions auctions: List(store.ItemAuction),
) -> State {
  let shown =
    list.fold(auctions, state.shown, fn(shown, auction) {
      dict.insert(shown, auction.auction_id, auction.current_bid)
    })
  State(..state, shown:)
}

/// The state after the client's lists stopped showing these auctions.
fn hiding(state state: State, auction_ids auction_ids: List(Int)) -> State {
  State(..state, shown: dict.drop(state.shown, auction_ids))
}

/// What each auction that ran out tells: this player, and the other party of a sale.
fn ends(
  ended ended: List(store.ItemAuction),
  me me: Int,
  tables tables: table_store.Tables,
) -> List(Effect) {
  use auction <- list.flat_map(ended)
  let sent = record(auction:, tables:)
  use <- bool.guard(when: auction.current_bid == 0, return: [
    Send(expired(sent)),
  ])
  let others =
    [auction.seller, auction.bidder]
    |> option.values
    |> list.filter(fn(party) {
      store.character_id_number(party.character_id) != me
    })
    |> list.flat_map(told_by_mail(_, chat_tell.Won, sent))
  [Send(won(sent)), ..others]
}

/// The push to another character, and that mail came.
fn told_by_mail(
  party: store.Party,
  push: chat_tell.AuctionPush,
  auction: AuctionItem,
) -> List(Effect) {
  arrival(party, [chat_tell.Auctioned(push, auction), chat_tell.MailWaiting])
}

fn arrival(party: store.Party, tells: List(chat_tell.Tell)) -> List(Effect) {
  mail.arrival_effects(name: party.name, tells:) |> list.map(Chat)
}

/// The auction as the client's messages carry it.
pub fn record(
  auction auction: store.ItemAuction,
  tables tables: table_store.Tables,
) -> AuctionItem {
  let store.ItemAuction(item:, seller:, bidder:, ..) = auction
  let sent =
    sent_words.of(
      tables:,
      item2_id: item.item2_id,
      item_guid: item.item_guid,
      words: item.words,
    )
  AuctionItem(
    auction_id: auction.auction_id,
    seller_character_id: store.party_number(seller),
    min_bid: auction.min_bid,
    buyout: auction.buyout,
    current_bid: auction.current_bid,
    top_bidder_character_id: store.party_number(bidder),
    seconds_left: int.max(0, auction.ends_in_ms / 1000),
    item_id: item.item2_id.value,
    stack_count: item.stack_count,
    budget_item_id: sent.core_item2_id,
    stat_multipliers: sent.multipliers,
    random_stats: sent.random_stats,
    rune_slots: sent.rune_slots,
    // Not settled by the client's reader (`gaps`).
    rune_value: 0,
    last_word: 0,
  )
}

/// The record of an auction the server read no row of: the ids the client sent, and 0.
fn unread(auction_id auction_id: Int, item_id item_id: Int) -> AuctionItem {
  AuctionItem(
    auction_id:,
    seller_character_id: 0,
    min_bid: 0,
    buyout: 0,
    current_bid: 0,
    top_bidder_character_id: 0,
    seconds_left: 0,
    item_id:,
    stack_count: 0,
    budget_item_id: 0,
    stat_multipliers: [],
    random_stats: 0,
    rune_slots: 0,
    rune_value: 0,
    last_word: 0,
  )
}

/// The record of a post that made no auction: its prices and its item.
fn unmade(
  min_bid min_bid: Int,
  buyout buyout: Int,
  item item: Option(store.HeldItem),
) -> AuctionItem {
  let item2_id = option.map(item, fn(item) { item.item2_id.value })
  AuctionItem(
    ..unread(auction_id: 0, item_id: option.unwrap(item2_id, 0)),
    min_bid:,
    buyout:,
  )
}

fn refused(
  auction auction: Option(store.ItemAuction),
  auction_id auction_id: Int,
  item_id item_id: Int,
  tables tables: table_store.Tables,
) -> AuctionItem {
  case auction {
    Some(auction) -> record(auction:, tables:)
    None -> unread(auction_id:, item_id:)
  }
}

/// The client's code for what only the store decides.
fn code(refusal refusal: terms.Refusal) -> AuctionPostResult {
  case refusal {
    terms.NotFound -> auction_post_result.NotFound
    terms.OwnAuction -> auction_post_result.OwnItem
    terms.AlreadyHasBid -> auction_post_result.AlreadyHasBid
    terms.BidTooHigh -> auction_post_result.BidTooHigh
    terms.BidTooLow -> auction_post_result.BidTooLow
    terms.TooManyBids -> auction_post_result.TooManyBids
    terms.TooManyListings -> auction_post_result.TooManyOrders
    terms.NotEnoughCash -> auction_post_result.NotEnoughCash
  }
}

fn post_result(
  result result: AuctionPostResult,
  auction auction: AuctionItem,
) -> Effect {
  Send(frame.of(
    message_id: item_auction_post_result.message_id,
    message: item_auction_post_result.ItemAuctionPostResult(result:, auction:),
    encode: item_auction_post_result.encode,
  ))
}

fn bid_result(
  result result: AuctionPostResult,
  auction auction: AuctionItem,
) -> Effect {
  Send(frame.of(
    message_id: item_auction_bid_result.message_id,
    message: item_auction_bid_result.ItemAuctionBidResult(result:, auction:),
    encode: item_auction_bid_result.encode,
  ))
}

fn cancel_result(
  result result: AuctionPostResult,
  auction auction: AuctionItem,
) -> Effect {
  Send(frame.of(
    message_id: item_auction_cancel_result.message_id,
    message: item_auction_cancel_result.ItemAuctionCancelResult(
      auction:,
      result:,
    ),
    encode: item_auction_cancel_result.encode,
  ))
}

fn bid_posted(auction: AuctionItem) -> Frame {
  frame.of(
    message_id: item_auction_bid_posted.message_id,
    message: item_auction_bid_posted.ItemAuctionBidPosted(auction:),
    encode: item_auction_bid_posted.encode,
  )
}

fn outbid(auction: AuctionItem) -> Frame {
  frame.of(
    message_id: item_auction_outbid.message_id,
    message: item_auction_outbid.ItemAuctionOutbid(auction:),
    encode: item_auction_outbid.encode,
  )
}

fn won(auction: AuctionItem) -> Frame {
  frame.of(
    message_id: item_auction_won.message_id,
    message: item_auction_won.ItemAuctionWon(auction:),
    encode: item_auction_won.encode,
  )
}

fn expired(auction: AuctionItem) -> Frame {
  frame.of(
    message_id: item_auction_expired.message_id,
    message: item_auction_expired.ItemAuctionExpired(auction:),
    encode: item_auction_expired.encode,
  )
}

fn own_list(
  auctions auctions: List(store.ItemAuction),
  tables tables: table_store.Tables,
) -> Frame {
  frame.of(
    message_id: owned_item_auctions.message_id,
    message: owned_item_auctions.OwnedItemAuctions(
      auctions: list.map(auctions, record(auction: _, tables:)),
    ),
    encode: owned_item_auctions.encode,
  )
}

fn found(
  total total: Int,
  page page: Int,
  auctions auctions: List(AuctionItem),
) -> Frame {
  frame.of(
    message_id: item_auction_search_results.message_id,
    message: item_auction_search_results.ItemAuctionSearchResults(
      total:,
      page:,
      auctions:,
    ),
    encode: item_auction_search_results.encode,
  )
}

/// The 0x026A of a CREDD exchange with no orders, which the client asks of on opening the
/// auction house.
fn no_credd_orders() -> Frame {
  frame.of(
    message_id: credd_exchange_info.message_id,
    message: credd_exchange_info.CreddExchangeInfo(
      buy_order_count: 0,
      buy_price_top_1: 0,
      buy_price_top_10: 0,
      buy_price_top_50: 0,
      sell_order_count: 0,
      sell_price_top_1: 0,
      sell_price_top_10: 0,
      sell_price_top_50: 0,
    ),
    encode: credd_exchange_info.encode,
  )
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
      missing: "evidence for the level a search's level filter compares and the level a searched item's properties are taken at: the server takes the item's power level and its required level, both guesses",
    ),
    gap.Entry(
      area: "Auction house",
      missing: "evidence for a search's order: the minimum bid sorted as the larger of the minimum and the current bid, no buyout last in both directions, equal ones by id and a missing property as 0 are all guesses",
    ),
    gap.Entry(
      area: "Auction house",
      missing: "evidence for the highest price and for how the seller's fee is rounded: the server refuses a price over 2^53 - 1 and rounds the fee down, both its own choice",
    ),
    gap.Entry(
      area: "Auction house",
      missing: "the CREDD exchange: its price is answered with no orders, and no order is taken",
    ),
  ]
}
