//// A character's side of player trade (genesis_prime/platform/trades/trades_rule): the invite of
//// the record its client holds, the checks each side makes, and every 0x193 and 0x196 written.
////
//// ```
//// 0x192 ──▶ checks ──▶ refused: 0x196 with the end flag
////                  └─▶ asking; tell trades Inviting
//// Registered of the asked invite ──▶ held; tell the partner's unit Invite
//// Invite from a peer ──▶ checks ──▶ tell trades Refuse or Offer
//// Show ──▶ held; 0x193
//// 0x18c, 0x191 ──▶ tell trades for the record's invite; with none, nothing
//// 0x18f ──▶ the same; while asking also held, so the partner is never told
//// Result of the record's invite ──▶ 0x196; its end flag frees the record
//// camp, map change, map lost ──▶ 0x196 PlayerLoggedOut to itself, tell trades Leave ──▶ left
//// left: 0x192 ──▶ 0x196 PlayerLoggedOut; all else ──▶ nothing
//// the watch on trades ends Crashed ──▶ 0x196 DbFailed
////
//// open:    0x18d ──▶ checks ──▶ refused: 0x196 ErrorAddingItem
////                           └─▶ the stack is locked; tell trades OfferItem
////          0x194, 0x197 ──▶ tell trades WithdrawItem, OfferCredits
////          Changed ──▶ 0x196 for each side in `taken_back`, then 0x18e, 0x195 or 0x198
////          0x190 ──▶ too soon after a change: 0x196 with this side's un-commit, to itself only
////                └─▶ tell trades Commit with the version last written
////          an offered stack or the purse changed by another flow ──▶ WithdrawItem, OfferCredits
////
//// swap:    Settle ──▶ ask trades Ready ─┬─▶ NotSwapped ──▶ nothing: its results follow as tells
////                                       ├─▶ Go, the inviter ──▶ ask the store SwapTrade, once
////                                       │     ├─▶ ItemsSaved ────▶ tell Done(SwapSaved), then as Swapped
////                                       │     ├─▶ ItemsNotSaved, SaveRefused ──▶ tell Done(SwapNotSaved)
////                                       │     └─▶ no answer ─────▶ tell Done(SwapUnknown), then ends
////                                       ├─▶ Swapped, the invited ──▶ items and purse as stored,
////                                       │     then 0x148, 0x111, 0x919 (0xDD), 0x196
////                                       └─▶ Unknown, no answer ──▶ ends
//// ```
////
//// - **The offered stack is locked** from the tell that offers it until this side takes it back or
////   the record ends: every flow that moves, splits, deletes, sells, banks or uses a stack asks
////   `offered` first. A flow that takes or adds items by count (a craft, a turn-in, a stack that
////   joins) does not ask, and the stack it changed is taken back from the offer. The lock is for
////   the player. What keeps the swap right is that `Ready` and the store both name the stack as
////   held.
//// - **Settle** is taken only by a character in the world whose record is the trade's; any other
////   lets the service's time run out.
//// - **Ends** closes the connection and saves no item and no purse, which only their own
////   transactions write, so the next login loads what the swap left. An ending connection asks
////   nothing again.
//// - **The record.** The client makes one as it sends 0x192 and as it takes 0x193, over any it
////   holds, and frees it only at a 0x196 with the end flag. `record` names its invite, and a
////   result of any other invite is not written.
//// - **Asking.** The partner is told of the client's own invite only at the service's
////   `Registered`, so the service holds the invite when the partner's answer reaches it.
////   Whatever replaces or frees the record first takes the waiting tell with it.
//// - **The watch on the service** is opened before the first tell and kept until the character
////   leaves the world or the watch ends.
//// - **Left.** A character that left the world still takes messages until its unit has ended.
////   It watches, tells and records nothing, and writes only the end of the record the client
////   made as it sent a 0x192. The next stay starts new.
//// - **The checks** are the client's own before it sends 0x192 (`0x1403ada10`), made again
////   here by the side whose state each reads: the inviter the partner in sight and the range,
////   each side its own life, fight and ride. The client names no result for a failed range or
////   an own state, so those end with ErrorInitiating, and an invited player that may not trade
////   with TargetNotAllowedToTrade (both guesses).

import genesis_prime/character/item/currency
import genesis_prime/character/item/giving
import genesis_prime/character/item/inventory
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/float32
import genesis_prime/data/message/trade_invited.{TradeInvited}
import genesis_prime/data/message/trade_item_added.{TradeItemAdded}
import genesis_prime/data/message/trade_item_removed.{TradeItemRemoved}
import genesis_prime/data/message/trade_money_changed.{TradeMoneyChanged}
import genesis_prime/data/message/trade_result.{TradeResult as ResultMessage}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{
  type ConnectionId, type LogLevel, type Now, type WatchId, LogError, LogWarning,
  WatchId,
}
import genesis_prime/platform/store/store.{
  type AccountId, type CharacterId, type HeldItem, type SessionEpoch,
  type TradeSwap, HeldItem,
}
import genesis_prime/platform/trades/trades_rule.{
  type Command, type Delivery, type InviteRef, type TradeResult, type Trader,
  Accept, Answered, BagsFull, Cancel, Changed, Commit, CreditsOffered, DbFailed,
  Decline, Done, ErrorAddingItem, ErrorInitiating, ErrorRemovingItem,
  FinishedSuccess, Go, InviteRef, Inviting, ItemOffered, ItemWithdrawn, Leave,
  Message, MissingPlayer, NotSwapped, Offer, OfferCredits, OfferItem,
  PlayerAcceptedInvite, PlayerLoggedOut, Refuse, Registered, Resulted, Settle,
  Show, SwapNotSaved, SwapSaved, SwapUnknown, Swapped, TargetNotAllowedToTrade,
  Unknown, WithdrawItem,
}
import genesis_prime/shared/item/item_frame
import genesis_prime/shared/item/reward_property.{type ItemAllowances}
import genesis_prime/shared/item/sent_words
import genesis_prime/shared/spell/activate
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/trade/trade_tell.{Invite}
import genesis_prime/shared/unit/unit_facts.{type Facts, AnotherPlayer}
import gleam/bool
import gleam/dict
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set.{type Set}

/// How far apart two players may be, edge to edge, to trade (`0x1403ada10`, the float at
/// 0x140b7a00c). No height of its own is tested.
const trade_limits = spell_plan.Limits(min: 0.0, max: 6.0, vertical: -1.0)

/// How long the client's commit is refused after it was written a change by the partner, or one
/// that took this side's own commit back (a marked guess).
const commit_wait_ms = 1000

/// The one watch the feature holds on the trades service. The other watch ids of a connection
/// are below it (chat, mail) or from 500,000,000 (groups and friend invites).
const trades_watch = WatchId(250_000_000)

/// The feature through one stay of the character, and after the character left the world.
pub opaque type State {
  InWorld(trade: Trade)
  Left
}

/// The connection the service is watched under, the client's record of an invite, the number
/// of the character's next invite, the player's own unit id, as the last message of its client
/// read it, and the offered stacks the unit was last given with its items.
type Trade {
  Trade(
    watched: Option(ConnectionId),
    record: Option(Record),
    next_number: Int,
    own_unit_id: Int,
    copied: Set(Int),
  )
}

/// The record the client holds of an invite: the partner's unit id, the tell the partner's
/// unit gets once the service holds the client's own invite, and, once the trade is open, this
/// side of it.
type Record {
  Record(
    invite: InviteRef,
    partner_unit_id: Int,
    waiting: Option(#(UnitAddress, trade_tell.Tell)),
    deal: Option(Deal),
  )
}

/// This side of the open trade: the stacks it offered, as they were then, its credits, the
/// version of the last change written, when a change that its commit waits out was written,
/// and the attempt it last asked `Ready` for.
type Deal {
  Deal(
    offered: List(HeldItem),
    credits: Int,
    version: Int,
    changed_at_ms: Option(Int),
    attempt: Int,
  )
}

/// What the client asked of a trade.
pub type Asked {
  /// 0x192.
  Invites(partner_unit_id: Int)
  /// 0x18c.
  Accepts
  /// 0x191.
  Declines
  /// 0x18f.
  Cancels
  /// 0x18d.
  AddsItem(item_guid: Int)
  /// 0x194.
  RemovesItem(item_guid: Int)
  /// 0x197: the credits this side offers in all.
  SetsMoney(amount: Int)
  /// 0x190, which commits or takes the commit back.
  Commits
}

/// What the feature reads of the character, its connection and its unit: `facts` as the unit
/// read them for the message, `riding` whether the player rides a taxi or a vehicle, and
/// `ignored` the ids of the characters of this realm it ignores.
pub type Player {
  Player(
    connection: ConnectionId,
    unit: UnitAddress,
    character_id: Int,
    facts: Facts,
    riding: Bool,
    hit_radius: Float,
    ignored: List(Int),
    faction_id: Int,
  )
}

/// What the character holds, as its trade reads it: `credits` the whole purse, and `allowed`
/// what the values the client was sent in 0x92C allow.
pub type Holdings {
  Holdings(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    items: List(HeldItem),
    credits: Int,
    tables: table_store.Tables,
    allowed: ItemAllowances,
  )
}

/// What the connection carries out for the feature.
pub type ShellEffect {
  Watch(watch: WatchId, target: step.Address)
  Unwatch(watch: WatchId)
  /// Tell the trades service, through the watch on it.
  TellTrades(watch: WatchId, message: trades_rule.Message)
  /// Tell the unit of another player, which hands it to that player's connection.
  TellPartner(to: UnitAddress, tell: trade_tell.Tell)
}

/// What one step of the feature decided, in order.
pub type Effect {
  Log(level: LogLevel, text: String)
  Send(frame: Frame)
  Shell(effect: ShellEffect)
  /// Ask the service `Ready` for the attempt on the connection `connection`, and take nothing
  /// more until it is answered.
  AskReady(
    connection: ConnectionId,
    invite: InviteRef,
    attempt: Int,
    trader: Trader,
  )
  /// Ask the store for the swap, by the monotonic time `by_ms`.
  AskSwap(invite: InviteRef, attempt: Int, swap: TradeSwap, by_ms: Int)
  /// The character holds these from here; the frames before this say what changed.
  Holds(items: List(HeldItem), credits: Int)
  /// The connection ends: what a swap left is not known.
  Ends(level: LogLevel, text: String)
}

/// A stay's start: no record, and nothing watched.
pub fn new() -> State {
  InWorld(Trade(
    watched: None,
    record: None,
    next_number: 1,
    own_unit_id: 0,
    copied: set.new(),
  ))
}

/// One of the client's trade messages, taken at `now`.
pub fn asked(
  trade state: State,
  player player: Player,
  holdings holdings: Holdings,
  asked asked: Asked,
  now now: Now,
) -> #(State, List(Effect)) {
  case state {
    InWorld(..) ->
      in_world(state, fn(trade) {
        let own_unit_id = player.facts.own_unit_id
        let trade = Trade(..trade, own_unit_id:)
        asked_in_world(trade, player, holdings, asked, now)
      })
    Left ->
      case asked {
        // The client made a record as it sent this, and only the end flag frees it.
        Invites(..) -> #(Left, [result_frame(PlayerLoggedOut)])
        Accepts
        | Declines
        | Cancels
        | AddsItem(..)
        | RemovesItem(..)
        | SetsMoney(..)
        | Commits -> #(Left, [])
      }
  }
}

/// What `decide` makes of the stay's trade; a character that left the world decides nothing.
fn in_world(
  state: State,
  decide: fn(Trade) -> #(Trade, List(Effect)),
) -> #(State, List(Effect)) {
  case state {
    InWorld(trade:) -> {
      let #(trade, effects) = decide(trade)
      #(InWorld(trade), effects)
    }
    Left -> #(Left, [])
  }
}

fn asked_in_world(
  trade: Trade,
  player: Player,
  holdings: Holdings,
  asked: Asked,
  now: Now,
) -> #(Trade, List(Effect)) {
  let connection = player.connection
  case asked {
    Invites(partner_unit_id:) -> invites(trade, player, partner_unit_id)
    Accepts -> told_of_held(trade, player, Accept)
    Declines -> told_of_held(trade, player, Decline)
    Cancels -> {
      let #(trade, told) = told_of_held(trade, player, Cancel)
      let record =
        option.map(trade.record, fn(record) { Record(..record, waiting: None) })
      #(Trade(..trade, record:), told)
    }
    AddsItem(item_guid:) ->
      on_deal(trade, fn(_, invite, deal) {
        use <- bool.guard(
          !beside_partner(trade, player),
          #(deal, [result_frame(ErrorAddingItem)]),
        )
        adds(connection, holdings, invite, deal, item_guid)
      })
    RemovesItem(item_guid:) ->
      on_deal(trade, fn(_, invite, deal) {
        removes(connection, invite, deal, item_guid)
      })
    SetsMoney(amount:) ->
      on_deal(trade, fn(_, invite, deal) {
        use <- bool.guard(
          amount > holdings.credits || !beside_partner(trade, player),
          #(deal, [result_frame(ErrorAddingItem)]),
        )
        #(Deal(..deal, credits: amount), [
          tell_trades(connection, OfferCredits(invite:, amount:)),
        ])
      })
    Commits ->
      on_deal(trade, fn(_, invite, deal) {
        let waits = case deal.changed_at_ms {
          Some(at) -> now.monotonic_ms - at < commit_wait_ms
          None -> False
        }
        case waits || !beside_partner(trade, player) {
          True -> #(deal, [
            result_frame(
              trades_rule.uncommitted_code(party: party(invite, player.unit)),
            ),
          ])
          False -> #(deal, [
            tell_trades(connection, Commit(invite:, seen: deal.version)),
          ])
        }
      })
  }
}

/// What `decide` makes of this side of the open trade, given the connection the service is
/// watched under; with no trade open, nothing.
fn on_deal(
  trade: Trade,
  decide: fn(ConnectionId, InviteRef, Deal) -> #(Deal, List(Effect)),
) -> #(Trade, List(Effect)) {
  case trade.record, trade.watched {
    Some(Record(deal: Some(deal), ..) as record), Some(connection) -> {
      let #(deal, effects) = decide(connection, record.invite, deal)
      let record = Some(Record(..record, deal: Some(deal)))
      #(Trade(..trade, record:), effects)
    }
    _, _ -> #(trade, [])
  }
}

/// The side the player at `unit` is of the invite.
fn party(invite: InviteRef, unit: UnitAddress) -> trades_rule.Party {
  case invite.inviter == unit {
    True -> trades_rule.Inviter
    False -> trades_rule.Invited
  }
}

/// The client's own checks before it sends 0x18d (`0x1403adc30`), made again: the stack in the
/// bags, which may be given to another account, not offered yet and at most eight.
fn adds(
  connection: ConnectionId,
  holdings: Holdings,
  invite: InviteRef,
  deal: Deal,
  item_guid: Int,
) -> #(Deal, List(Effect)) {
  let refused = #(deal, [result_frame(ErrorAddingItem)])
  let found =
    list.find(holdings.items, fn(item) {
      item.item_guid == item_guid && item.location == inventory.in_bags
    })
  case found {
    Ok(item) -> {
      use <- bool.guard(
        !trades_rule.may_add(offered: deal.offered, item_guid:),
        refused,
      )
      case
        giving.may_give(
          tables: holdings.tables,
          allowed: holdings.allowed,
          item2_id: item.item2_id,
          item_flags: item.words.item_flags,
          worn_bag: False,
          same_account: False,
        )
      {
        Ok(True) -> {
          let offered = list.append(deal.offered, [item])
          #(Deal(..deal, offered:), [
            tell_trades(connection, OfferItem(invite:, item:)),
          ])
        }
        Ok(False) -> refused
        Error(Nil) -> #(deal, [
          Log(LogError, "an offered item has no row in the tables"),
          result_frame(ErrorAddingItem),
        ])
      }
    }
    Error(Nil) -> refused
  }
}

fn removes(
  connection: ConnectionId,
  invite: InviteRef,
  deal: Deal,
  item_guid: Int,
) -> #(Deal, List(Effect)) {
  let left = list.filter(deal.offered, fn(item) { item.item_guid != item_guid })
  use <- bool.guard(
    left == deal.offered,
    #(deal, [result_frame(ErrorRemovingItem)]),
  )
  #(Deal(..deal, offered: left), [
    tell_trades(connection, WithdrawItem(invite:, item_guid:)),
  ])
}

/// Tells the service `command` of the invite of the client's record; with none, nothing: the
/// client sends a cancel as its window loads and every frame its partner is out of reach.
/// 0x18c, 0x191 and 0x18f name no invite, so one sent for an invite that has just ended is
/// taken for one shown meanwhile, and the client gives nothing to tell them apart.
fn told_of_held(
  trade: Trade,
  player: Player,
  command: fn(InviteRef) -> Command,
) -> #(Trade, List(Effect)) {
  case trade.record, trade.watched {
    Some(record), Some(_) -> #(trade, [
      tell_trades(player.connection, command(record.invite)),
    ])
    _, _ -> #(trade, [])
  }
}

fn invites(
  trade: Trade,
  player: Player,
  partner_unit_id: Int,
) -> #(Trade, List(Effect)) {
  use <- bool.guard(
    option.is_some(trade.record),
    #(trade, [
      Log(
        LogWarning,
        "an invite while the client holds a trade record was dropped",
      ),
    ]),
  )
  let number = trade.next_number
  let ref = InviteRef(inviter: player.unit, number:)
  let refused = fn(result) { #(trade, [result_frame(result)]) }
  use <- bool.lazy_guard(barred(player), fn() { refused(ErrorInitiating) })
  case dict.get(player.facts.units, partner_unit_id) {
    Ok(AnotherPlayer(
      address: Some(address),
      place: Some(place),
      hit_radius:,
      faction_id:,
    )) -> {
      use <- bool.lazy_guard(
        !giving.goods_may_pass(
          from_faction_id: player.faction_id,
          to_faction_id: faction_id,
        ),
        fn() { refused(TargetNotAllowedToTrade) },
      )
      use <- bool.lazy_guard(!in_range(player, place, hit_radius), fn() {
        refused(ErrorInitiating)
      })
      let #(trade, watch) = watching(trade, player.connection)
      let tell =
        Invite(
          invite: ref,
          inviter_unit_id: player.facts.own_unit_id,
          inviter_character_id: player.character_id,
        )
      let record =
        Some(Record(
          invite: ref,
          partner_unit_id:,
          waiting: Some(#(address, tell)),
          deal: None,
        ))
      #(
        Trade(..trade, record:, next_number: number + 1),
        list.append(watch, [tell_trades(player.connection, Inviting(ref))]),
      )
    }
    Ok(_) | Error(Nil) -> refused(MissingPlayer)
  }
}

/// Whether the player's own state bars a trade.
fn barred(player: Player) -> Bool {
  player.facts.life.dead || player.facts.life.in_combat || player.riding
}

fn in_range(player: Player, place: Place, hit_radius: Float) -> Bool {
  activate.range_of(
    limits: trade_limits,
    caster: activate.Body(place: player.facts.place, radius: player.hit_radius),
    target: activate.Body(place:, radius: hit_radius),
  )
  == activate.Within
}

/// Whether the checks of the invite still hold with the trade open. The client makes them again
/// itself and cancels the trade when one fails, so only a client that does not is refused here.
fn beside_partner(trade: Trade, player: Player) -> Bool {
  let partner =
    option.map(trade.record, fn(record) {
      dict.get(player.facts.units, record.partner_unit_id)
    })
  case partner {
    Some(Ok(AnotherPlayer(place: Some(place), hit_radius:, ..))) ->
      !barred(player) && in_range(player, place, hit_radius)
    Some(Ok(_)) | Some(Error(Nil)) | None -> False
  }
}

/// Another player's connection invited this one.
pub fn told(
  trade state: State,
  player player: Player,
  tell tell: trade_tell.Tell,
) -> #(State, List(Effect)) {
  in_world(state, told_in_world(_, player, tell))
}

fn told_in_world(
  trade: Trade,
  player: Player,
  tell: trade_tell.Tell,
) -> #(Trade, List(Effect)) {
  let Invite(invite:, inviter_unit_id:, inviter_character_id:) = tell
  let answered = fn(command) {
    let #(trade, watch) = watching(trade, player.connection)
    #(trade, list.append(watch, [tell_trades(player.connection, command)]))
  }
  let refused = fn(result) { answered(Refuse(invite:, result:)) }
  // The unit id is one of this player's map, so the unit at it has to be the inviter's.
  use <- bool.lazy_guard(
    !sees(player.facts, inviter_unit_id, invite.inviter),
    fn() { refused(MissingPlayer) },
  )
  use <- bool.lazy_guard(
    list.contains(player.ignored, inviter_character_id) || barred(player),
    fn() { refused(TargetNotAllowedToTrade) },
  )
  answered(Offer(invite:, invited: player.unit, inviter_unit_id:))
}

fn sees(facts: Facts, unit_id: Int, address: UnitAddress) -> Bool {
  case dict.get(facts.units, unit_id) {
    Ok(AnotherPlayer(address: Some(held), ..)) -> held == address
    Ok(_) | Error(Nil) -> False
  }
}

/// The service sent a delivery to the connection that plays the unit `unit`, or answered
/// its `Ready`.
pub fn delivered(
  trade state: State,
  unit unit: UnitAddress,
  holdings holdings: Holdings,
  delivery delivery: Delivery,
  now now: Now,
) -> #(State, List(Effect)) {
  in_world(state, delivered_in_world(_, unit, holdings, delivery, now))
}

/// The store ask of the swap ended with `outcome`, which the service is told before the client
/// is written anything.
pub fn swap_stored(
  trade state: State,
  holdings holdings: Holdings,
  invite invite: InviteRef,
  attempt attempt: Int,
  swap swap: TradeSwap,
  outcome outcome: trades_rule.Outcome,
  now now: Now,
) -> #(State, List(Effect)) {
  in_world(state, fn(trade) {
    let done = case trade.watched {
      Some(connection) -> [
        tell_trades(connection, Done(invite:, attempt:, outcome:)),
      ]
      None -> []
    }
    let #(trade, effects) = case outcome {
      SwapSaved ->
        swapped(trade, holdings, swap.inviter, swap.invited, now: now)
      SwapNotSaved -> #(trade, [])
      SwapUnknown -> #(trade, [unknown()])
    }
    #(trade, list.append(done, effects))
  })
}

fn unknown() -> Effect {
  Ends(LogWarning, "whether the swap of a trade was stored is not known")
}

/// The stacks and credits the swap moved, as this side's character holds them now, with what
/// the client is told: each stack given, each got, the purse and the end of the trade.
fn swapped(
  trade: Trade,
  holdings: Holdings,
  mine: store.TradeSide,
  theirs: store.TradeSide,
  now now: Now,
) -> #(Trade, List(Effect)) {
  let given = list.map(mine.gives, fn(stack) { stack.item.item_guid })
  let got =
    list.map(theirs.gives, fn(stack) {
      let words = store.ItemWords(..stack.item.words, refund: None)
      HeldItem(
        ..stack.item,
        location: inventory.in_bags,
        bag_index: stack.to_index,
        words:,
      )
    })
  let items =
    list.filter(holdings.items, fn(item) {
      !list.contains(given, item.item_guid)
    })
    |> list.append(got)
  let credits = holdings.credits - mine.credits_given + theirs.credits_given
  let removed =
    list.map(given, fn(guid) {
      Send(item_frame.item_removed_frame(guid:, reason: item_frame.trade))
    })
  let added =
    list.map(got, fn(item) {
      Send(item_frame.held_item_frame(
        tables: holdings.tables,
        item:,
        now_unix_ms: step.unix_milliseconds(now:),
        reason: item_frame.trade,
      ))
    })
  let purse = case credits != holdings.credits {
    True ->
      currency.total_frames(
        currency_type_id: currency.credits_type,
        before: holdings.credits,
        total: credits,
      )
      |> list.map(Send)
    False -> []
  }
  #(
    Trade(..trade, record: None),
    list.flatten([
      removed,
      added,
      purse,
      [result_frame(FinishedSuccess), Holds(items:, credits:)],
    ]),
  )
}

/// Whether a trade is open, without which `changed` has nothing to read.
pub fn is_open(trade state: State) -> Bool {
  case state {
    InWorld(Trade(record: Some(Record(deal: Some(_), ..)), ..)) -> True
    InWorld(..) | Left -> False
  }
}

/// The guids of the stacks offered in the open trade, which no other flow may move, split,
/// delete, sell, bank or use: those that `items`, what the character holds, has as they were
/// offered, since `changed` takes back every other at the end of the step.
pub fn offered(trade state: State, items items: List(HeldItem)) -> Set(Int) {
  case state {
    InWorld(Trade(record: Some(Record(deal: Some(deal), ..)), ..)) ->
      deal.offered
      |> list.filter(list.contains(items, _))
      |> list.map(fn(item) { item.item_guid })
      |> set.from_list
    InWorld(..) | Left -> set.new()
  }
}

/// Whether the offered stacks are not the ones the unit was last given.
pub fn offered_unsent(trade state: State, items items: List(HeldItem)) -> Bool {
  case state {
    InWorld(trade:) -> offered(state, items) != trade.copied
    Left -> False
  }
}

/// The unit is given `items` now, and with them which of them are offered.
pub fn offered_sent(trade state: State, items items: List(HeldItem)) -> State {
  case state {
    InWorld(trade:) -> InWorld(Trade(..trade, copied: offered(state, items)))
    Left -> Left
  }
}

/// Another flow may have changed what the character holds: an offered stack that is gone or
/// is not as it was offered is taken back, and credits the purse no longer holds are offered
/// as none.
pub fn changed(
  trade state: State,
  holdings holdings: Holdings,
) -> #(State, List(Effect)) {
  in_world(
    state,
    on_deal(_, fn(connection, invite, deal) {
      let #(held, gone) =
        list.partition(deal.offered, list.contains(holdings.items, _))
      let withdrawn =
        list.map(gone, fn(item) {
          tell_trades(
            connection,
            WithdrawItem(invite:, item_guid: item.item_guid),
          )
        })
      let above = deal.credits > holdings.credits
      let #(credits, emptied) = case above {
        True -> #(0, [
          tell_trades(connection, OfferCredits(invite:, amount: 0)),
        ])
        False -> #(deal.credits, [])
      }
      #(Deal(..deal, offered: held, credits:), list.append(withdrawn, emptied))
    }),
  )
}

fn delivered_in_world(
  trade: Trade,
  unit: UnitAddress,
  holdings: Holdings,
  delivery: Delivery,
  now: Now,
) -> #(Trade, List(Effect)) {
  case delivery {
    Show(invite:, to:, inviter_unit_id:) if to == unit -> {
      let record =
        Some(Record(
          invite:,
          partner_unit_id: inviter_unit_id,
          waiting: None,
          deal: None,
        ))
      #(Trade(..trade, record:), [
        written(
          trade_invited.message_id,
          TradeInvited(inviter_unit_id:),
          trade_invited.encode,
        ),
      ])
    }
    Show(..) -> #(trade, [])
    Resulted(invite:, result:) ->
      of_record(trade, invite, fn(record) {
        let record = case
          trades_rule.ends(result:),
          result == PlayerAcceptedInvite
        {
          True, _ -> None
          False, True -> Some(Record(..record, deal: Some(no_offer())))
          False, False -> Some(record)
        }
        #(Trade(..trade, record:), [result_frame(result)])
      })
    Registered(invite:) ->
      of_record(trade, invite, fn(record) {
        case record.waiting {
          Some(#(to, tell)) -> {
            let record = Some(Record(..record, waiting: None))
            #(Trade(..trade, record:), [Shell(TellPartner(to:, tell:))])
          }
          None -> #(trade, [])
        }
      })
    Changed(invite:, version:, taken_back:, change:) ->
      of_record(trade, invite, fn(record) {
        on_deal(trade, fn(_, _, deal) {
          let me = party(invite, unit)
          let waits = change.by != me || list.contains(taken_back, me)
          let changed_at_ms = case waits {
            True -> Some(now.monotonic_ms)
            False -> deal.changed_at_ms
          }
          let uncommitted =
            list.map(taken_back, fn(party) {
              result_frame(trades_rule.uncommitted_code(party:))
            })
          let owner = case change.by == me {
            True -> trade.own_unit_id
            False -> record.partner_unit_id
          }
          #(
            Deal(..deal, version:, changed_at_ms:),
            list.append(uncommitted, [change_frame(holdings, change, owner)]),
          )
        })
      })
    Settle(invite:, attempt:) ->
      of_record(trade, invite, fn(_) {
        on_deal(trade, fn(connection, _, deal) {
          ready(connection, holdings, invite, deal, attempt)
        })
      })
    BagsFull(invite:) ->
      of_record(trade, invite, fn(_) {
        #(trade, [Send(inventory.failed(0, inventory.inventory_full))])
      })
    Answered(answer:) -> answered(trade, holdings, answer, now)
  }
}

/// What `decide` makes of the client's record while it names `invite`; nothing otherwise.
fn of_record(
  trade: Trade,
  invite: InviteRef,
  decide: fn(Record) -> #(Trade, List(Effect)),
) -> #(Trade, List(Effect)) {
  case trade.record {
    Some(record) if record.invite == invite -> decide(record)
    Some(_) | None -> #(trade, [])
  }
}

fn no_offer() -> Deal {
  Deal(offered: [], credits: 0, version: 0, changed_at_ms: None, attempt: 0)
}

/// 0x18e, 0x195 or 0x198, `owner` being the unit id of the side that made the change.
fn change_frame(
  holdings: Holdings,
  change: trades_rule.Change,
  owner: Int,
) -> Effect {
  case change {
    ItemOffered(entry_id:, item:, ..) -> {
      let sent =
        sent_words.of(
          tables: holdings.tables,
          item2_id: item.item2_id,
          item_guid: item.item_guid,
          random_stats: item.words.random_stats,
        )
      // Each multiplier of the item's stats leaves it as it is.
      let whole = float32.to_bits(1.0)
      written(
        trade_item_added.message_id,
        TradeItemAdded(
          entry_id:,
          owner_unit_id: owner,
          item_id: item.item2_id.value,
          item_guid: item.item_guid,
          quantity: item.stack_count,
          random_stats: sent.random_stats,
          rune_slots: sent.rune_slots,
          value: 0,
          budget_item_id: 0,
          stat_multiplier_1: whole,
          stat_multiplier_2: whole,
          stat_multiplier_3: whole,
          stat_multiplier_4: whole,
          stat_multiplier_5: whole,
        ),
        trade_item_added.encode,
      )
    }
    ItemWithdrawn(item_guid:, ..) ->
      written(
        trade_item_removed.message_id,
        TradeItemRemoved(item_guid:),
        trade_item_removed.encode,
      )
    CreditsOffered(amount:, ..) ->
      written(
        trade_money_changed.message_id,
        TradeMoneyChanged(unit_id: owner, amount:),
        trade_money_changed.encode,
      )
  }
}

/// The `Ready` of this side: the offered stacks as held now, the purse and the bag slots free,
/// those of the offered stacks among them.
fn ready(
  connection: ConnectionId,
  holdings: Holdings,
  invite: InviteRef,
  deal: Deal,
  attempt: Int,
) -> #(Deal, List(Effect)) {
  case inventory.size(items: holdings.items, tables: holdings.tables) {
    Ok(size) -> {
      let is_offered = fn(item: HeldItem) {
        list.any(deal.offered, fn(offered) {
          offered.item_guid == item.item_guid
        })
      }
      let #(gives, kept) = list.partition(holdings.items, is_offered)
      let trader =
        trades_rule.Trader(
          account_id: holdings.account_id,
          character_id: holdings.character_id,
          session_epoch: holdings.session_epoch,
          credits: holdings.credits,
          most_credits: currency.credits_cap(tables: holdings.tables),
          gives:,
          free: inventory.empty_slots(
            items: kept,
            location: inventory.in_bags,
            size:,
          ),
        )
      #(Deal(..deal, attempt:), [
        AskReady(connection:, invite:, attempt:, trader:),
      ])
    }
    Error(refusal) -> #(deal, [Log(LogError, inventory.describe(refusal:))])
  }
}

fn answered(
  trade: Trade,
  holdings: Holdings,
  answer: trades_rule.ReadyAnswer,
  now: Now,
) -> #(Trade, List(Effect)) {
  case answer {
    Go(swap:, settle_by_ms:) ->
      on_deal(trade, fn(_, invite, deal) {
        let ask =
          AskSwap(invite:, attempt: deal.attempt, swap:, by_ms: settle_by_ms)
        #(deal, [ask])
      })
    // Only the invited side is answered `Swapped`.
    Swapped(swap:) -> swapped(trade, holdings, swap.invited, swap.inviter, now:)
    NotSwapped -> #(trade, [])
    Unknown -> #(trade, [unknown()])
  }
}

/// A watch ended; `Error(Nil)` when it is not the feature's. The service that ended has lost
/// every trade, so the client's record, if it holds one, is freed.
pub fn watch_ended(
  trade state: State,
  watch watch: WatchId,
) -> Result(#(State, List(Effect)), Nil) {
  case state {
    InWorld(trade:) -> {
      use <- bool.guard(
        watch != trades_watch || trade.watched == None,
        Error(Nil),
      )
      let ended = InWorld(Trade(..trade, watched: None, record: None))
      Ok(#(ended, freed(trade, DbFailed)))
    }
    Left -> Error(Nil)
  }
}

/// The character left the world: its client's record is freed, the service told, and the
/// feature takes nothing more.
pub fn left(trade state: State) -> #(State, List(Effect)) {
  case state {
    InWorld(trade:) -> {
      let told = case trade.watched {
        Some(connection) -> [
          tell_trades(connection, Leave),
          Shell(Unwatch(watch: trades_watch)),
        ]
        None -> []
      }
      #(Left, list.append(freed(trade, PlayerLoggedOut), told))
    }
    Left -> #(Left, [])
  }
}

/// The 0x196 that frees the client's record, when it holds one.
fn freed(trade: Trade, result: TradeResult) -> List(Effect) {
  case trade.record {
    Some(_) -> [result_frame(result)]
    None -> []
  }
}

/// The feature watching the service for `connection`, with the watch to open.
fn watching(trade: Trade, connection: ConnectionId) -> #(Trade, List(Effect)) {
  case trade.watched {
    Some(_) -> #(trade, [])
    None -> #(Trade(..trade, watched: Some(connection)), [
      Shell(Watch(watch: trades_watch, target: step.Trades)),
    ])
  }
}

fn tell_trades(connection: ConnectionId, command: Command) -> Effect {
  Shell(TellTrades(watch: trades_watch, message: Message(connection:, command:)))
}

fn result_frame(result: TradeResult) -> Effect {
  written(
    trade_result.message_id,
    ResultMessage(
      result: trades_rule.code(result:),
      ended: case trades_rule.ends(result:) {
        True -> 1
        False -> 0
      },
    ),
    trade_result.encode,
  )
}

fn written(
  message_id: Int,
  message: a,
  encode: fn(a) -> Result(BitArray, bit_stream.EncodeError),
) -> Effect {
  Send(Frame(message_id:, body: bit_stream.must(message, encode)))
}
