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
////                                       │     then 0x148, 0x111, 0x919, 0x196 FinishedSuccess
////                                       └─▶ Unknown, no answer ──▶ ends
//// ```
////
//// - **The offered stack is locked** from the tell that offers it until this side takes it back or
////   the record ends: every flow that moves, splits, deletes, sells, banks or uses a stack asks
////   `offers` first. The lock is for the player. What keeps the swap right is that `Ready` and the
////   store both name the stack as held.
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

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/trade_invited.{TradeInvited}
import genesis_prime/data/message/trade_result.{TradeResult as ResultMessage}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{
  type ConnectionId, type LogLevel, type Now, type WatchId, LogWarning, WatchId,
}
import genesis_prime/platform/store/store.{
  type AccountId, type CharacterId, type HeldItem, type SessionEpoch,
  type TradeSwap,
}
import genesis_prime/platform/trades/trades_rule.{
  type Command, type Delivery, type InviteRef, type TradeResult, type Trader,
  Accept, Cancel, DbFailed, Decline, ErrorInitiating, InviteRef, Inviting, Leave,
  Message, MissingPlayer, Offer, PlayerLoggedOut, Refuse, Registered, Resulted,
  Show, TargetNotAllowedToTrade,
}
import genesis_prime/shared/item/reward_property.{type ItemAllowances}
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

/// The one watch the feature holds on the trades service. The other watch ids of a connection
/// are below it (chat, mail) or from 500,000,000 (groups and friend invites).
const trades_watch = WatchId(250_000_000)

/// The feature through one stay of the character, and after the character left the world.
pub opaque type State {
  InWorld(trade: Trade)
  Left
}

/// The connection the service is watched under, the client's record of an invite, and the
/// number of the character's next invite.
type Trade {
  Trade(watched: Option(ConnectionId), record: Option(Record), next_number: Int)
}

/// The record the client holds of an invite.
type Record {
  /// The client's own invite, of which the unit `to` is told `tell` once the service holds it.
  Asking(invite: InviteRef, to: UnitAddress, tell: trade_tell.Tell)
  /// An invite with no tell waiting.
  Held(invite: InviteRef)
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
  /// Ask the service `Ready` for the attempt, and take nothing more until it is answered.
  AskReady(invite: InviteRef, attempt: Int, trader: Trader)
  /// Ask the store for the swap, by the monotonic time `by_ms`.
  AskSwap(invite: InviteRef, attempt: Int, swap: TradeSwap, by_ms: Int)
  /// The character holds these from here; the frames before this say what changed.
  Holds(items: List(HeldItem), credits: Int)
  /// The connection ends: what a swap left is not known.
  Ends(level: LogLevel, text: String)
}

/// A stay's start: no record, and nothing watched.
pub fn new() -> State {
  InWorld(Trade(watched: None, record: None, next_number: 1))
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
    InWorld(..) -> in_world(state, asked_in_world(_, player, asked))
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
  asked: Asked,
) -> #(Trade, List(Effect)) {
  case asked {
    Invites(partner_unit_id:) -> invites(trade, player, partner_unit_id)
    Accepts -> told_of_held(trade, player, Accept)
    Declines -> told_of_held(trade, player, Decline)
    Cancels -> {
      let #(trade, told) = told_of_held(trade, player, Cancel)
      let record = option.map(trade.record, fn(record) { Held(record.invite) })
      #(Trade(..trade, record:), told)
    }
    AddsItem(..) | RemovesItem(..) | SetsMoney(..) | Commits ->
      todo as "an offer or a commit of the open trade"
  }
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
      ..,
    )) -> {
      let range =
        activate.range_of(
          limits: trade_limits,
          caster: activate.Body(
            place: player.facts.place,
            radius: player.hit_radius,
          ),
          target: activate.Body(place:, radius: hit_radius),
        )
      use <- bool.lazy_guard(range != activate.Within, fn() {
        refused(ErrorInitiating)
      })
      let #(trade, watch) = watching(trade, player.connection)
      let tell =
        Invite(
          invite: ref,
          inviter_unit_id: player.facts.own_unit_id,
          inviter_character_id: player.character_id,
        )
      let record = Some(Asking(invite: ref, to: address, tell:))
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
  in_world(state, delivered_in_world(_, unit, delivery))
}

/// The store ask of the swap ended with `outcome`.
pub fn swap_stored(
  trade state: State,
  holdings holdings: Holdings,
  invite invite: InviteRef,
  attempt attempt: Int,
  swap swap: TradeSwap,
  outcome outcome: trades_rule.Outcome,
) -> #(State, List(Effect)) {
  todo as "the end of the store ask"
}

/// The guids of the stacks offered in the open trade, which no other flow may move, split,
/// delete, sell, bank or use.
pub fn offered(trade state: State) -> Set(Int) {
  set.new()
}

/// Another flow may have changed what the character holds.
pub fn changed(
  trade state: State,
  holdings holdings: Holdings,
  now now: Now,
) -> #(State, List(Effect)) {
  #(state, [])
}

fn delivered_in_world(
  trade: Trade,
  unit: UnitAddress,
  delivery: Delivery,
) -> #(Trade, List(Effect)) {
  case delivery {
    Show(invite:, to:, inviter_unit_id:) if to == unit -> #(
      Trade(..trade, record: Some(Held(invite))),
      [
        written(
          trade_invited.message_id,
          TradeInvited(inviter_unit_id:),
          trade_invited.encode,
        ),
      ],
    )
    Resulted(invite:, result:) ->
      case
        option.map(trade.record, fn(record) { record.invite }) == Some(invite)
      {
        True -> #(
          Trade(..trade, record: case trades_rule.ends(result:) {
            True -> None
            False -> trade.record
          }),
          [result_frame(result)],
        )
        False -> #(trade, [])
      }
    trades_rule.Changed(..)
    | trades_rule.Settle(..)
    | trades_rule.BagsFull(..)
    | trades_rule.Answered(..) -> todo as "the open trade and its swap"
    Registered(invite:) ->
      case trade.record {
        Some(Asking(invite: asked, to:, tell:)) if asked == invite -> #(
          Trade(..trade, record: Some(Held(invite))),
          [Shell(TellPartner(to:, tell:))],
        )
        Some(Asking(..)) | Some(Held(..)) | None -> #(trade, [])
      }
    Show(..) -> #(trade, [])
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
