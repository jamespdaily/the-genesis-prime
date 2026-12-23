//// The trades service's rule: every invite that waits and every open trade, held in memory. One
//// process takes tells only and asks no process. Each connection does its own checks
//// (genesis_prime/character/trade/trade) and tells it; this rule decides who is busy and how each
//// invite ends.
////
//// ```
//// supervision: server ─ trades supervisor (temporary; 3 restarts in 60 s) ─ trades service
////
//// invite:  inviter conn ── Inviting ─────────────────────────────▶ trades (the 30 s clock starts)
////          inviter conn ◀───────────────────────────── Registered ── trades
////          inviter conn ── trade_tell.Invite ──▶ invited unit ──▶ invited conn
////          invited conn ── Offer (checks passed) ───────────────▶ trades ── Show ──▶ invited ─▶ 0x193
////                       ── Refuse (checks failed) ──────────────▶ trades ── Resulted ─▶ inviter ─▶ 0x196
//// accept:  invited ── Accept ──▶ trades ── Resulted(3) ──▶ both
//// decline: invited ── Decline ─▶ trades ── Resulted(4) ──▶ inviter, Resulted(18) ──▶ invited
//// cancel:  either ─── Cancel ──▶ trades ── Resulted(2) ──▶ both
//// leave:   camp, map change ─ Leave ─▶ trades ── Resulted(1) ──▶ the partner
////
//// offer:   either ─ OfferItem | WithdrawItem | OfferCredits ─▶ trades ── Changed(version, taken back) ──▶ both
//// commit:  either ─ Commit(seen) ─▶ trades ── Resulted(6..9) ──▶ both
////
//// swap, once both are committed (the settle timer starts):
////   trades ── Settle(attempt) ──▶ both
////   inviter ══ ask Ready ══▶ trades        the inviter waits
////   invited ══ ask Ready ══▶ trades        the invited waits
////   trades ══ answers the inviter Go(swap, settle_by_ms) ══▶ inviter
////   inviter ══ asks SwapTrade, by settle_by_ms ══▶ store (one transaction)
////   inviter ── Done(attempt, outcome), before it writes a frame ──▶ trades
////   trades ══ answers the invited Swapped(swap) | NotSwapped | Unknown ══▶ invited
//// ```
////
//// One sender's tells arrive in the order sent, so a `Cancel` or a `Leave` of the inviter is
//// always taken after its `Inviting`. The inviter tells the invited player only at `Registered`,
//// so an `Offer` or a `Refuse` is taken after the `Inviting` too.
////
//// What fails, and what a client sees:
//// - **An invite not answered in 30 s** ends with PlayerCanceled for each side the service
////   knows (the inviter, and the invited once shown). The time is bezgelor's value, a marked
////   guess. It also frees an invite that never reached the invited player.
//// - **A connection ends** (its watch here ends, for any reason): the partner gets
////   PlayerLoggedOut.
//// - **The service restarts**, every trade lost: each connection's watch on it ends, and each
////   writes DbFailed with the end flag for the record its client holds (a guess).
//// - **The service is not running:** the same, at once, to the inviter.
//// - **A shown invite replaces the record** of the client it is shown to, so the invites that
////   connection sent and nobody has been shown end in the same step, with no frame. One whose
////   `Inviting` is taken after that `Show` was sent is told to nobody, since its sender takes
////   the 0x193 before the `Registered`, and ends with its time.
//// - **Crossed invites:** the first `Offer` taken makes the trade, and so ends the other.
//// - **A message for an invite the service does not hold** (cancelled, expired, or from before a
////   restart) changes nothing; a `Ready` for one, or for another attempt, is answered NotSwapped.
////
//// The offers and the swap:
//// - **One order.** A change counts `version` up, takes back both commits and is told to both
////   sides in one `Changed`. A `Commit` names the version its client was last written, and one
////   that names an older version commits nothing: its sender alone is told it is un-committed.
//// - **Nothing changes under a swap.** A connection takes no input while its `Ready` is out, and
////   what it told before comes before it, so once both are held neither side can change its items,
////   credits or offer. A change, an un-commit, a cancel or an end that comes first ends the
////   attempt: every caller held is answered NotSwapped before anything is told.
//// - **Not swapped, trade open, both un-committed:** a side with no `Ready` within `settle_ms` of
////   the `Settle`, a `Ready` whose rows or credits are not the offer shown, bags with no room
////   (that side is told `BagsFull`), a purse past its cap, or too little time left for the store.
//// - **The clock.** `Ready` carries the time its asker waits until. `settle_by_ms` is the invited
////   side's less `answer_ms`, so the store has answered or was given up while the invited waits.
//// - **One attempt, asked once.** `Go` is given once for an attempt. From then on only `Done` says
////   how it ended: Swapped, NotSwapped (the store changed nothing: DbFailed ends the trade for
////   both) or Unknown. An inviter that ends or leaves with no `Done` told is Unknown. A side that
////   gets Unknown, or no answer to its `Ready` as the invited, ends its connection, and the next
////   login loads what the store holds. Nobody asks again.
//// - **Every caller held is answered once**, whatever ends the attempt and even when its
////   connection has ended, since the shell keeps a caller until its reply. The settle timer ends
////   the attempt, never the trade.
//// - **The invited ends after `Go`:** the swap goes on, or the store refuses it when a newer login
////   holds the character.

import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/step/step.{
  type CallerId, type ConnectionId, type Effect, type QuietServiceInput,
  type QuietServiceStep, type ServiceEffect, type TimerId, type WatchId,
  CancelServiceTimer, Connection, Effects, OwnEffect, OwnEvent, Reply, Rule,
  Send, ServiceTimerFired, StartServiceTimer, Stop, Stopping, TimerId, Told,
  Unwatch, Watch, WatchEnded, WatchId,
}
import genesis_prime/platform/store/store.{
  type AccountId, type CharacterId, type HeldItem, type SessionEpoch,
  type TradeSide, type TradeSwap, GivenStack, TradeSide, TradeSwap,
}
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}

/// One invite: the unit of the player who sent it and that player's own number of it. A unit
/// address is never issued twice on a node and a camp or a map change takes a new one, so no
/// two invites share a name. Every refusal and ending carries it, and a connection writes it to
/// its client only while it names the client's record.
pub type InviteRef {
  InviteRef(inviter: UnitAddress, number: Int)
}

/// The results of 0x196 an invite or an open trade uses (`P2PTrading.P2PTradeResultCode`).
pub type TradeResult {
  ErrorInitiating
  PlayerLoggedOut
  PlayerCanceled
  PlayerAcceptedInvite
  PlayerDeclinedInvite
  MissingPlayer
  DbFailed
  TargetBusy
  TargetNotAllowedToTrade
  InviteFailedNoTrading
  InitiatorCommitted
  InitiatorUncommitted
  TargetCommitted
  TargetUncommitted
  NothingToTrade
  FinishedSuccess
  ErrorAddingItem
  ErrorRemovingItem
}

/// The result's number in 0x196 (`P2PTrading.P2PTradeResultCode`).
pub fn code(result result: TradeResult) -> Int {
  case result {
    ErrorInitiating -> 0
    PlayerLoggedOut -> 1
    PlayerCanceled -> 2
    PlayerAcceptedInvite -> 3
    PlayerDeclinedInvite -> 4
    MissingPlayer -> 5
    InitiatorCommitted -> 6
    InitiatorUncommitted -> 7
    TargetCommitted -> 8
    TargetUncommitted -> 9
    NothingToTrade -> 10
    FinishedSuccess -> 11
    DbFailed -> 13
    ErrorAddingItem -> 14
    ErrorRemovingItem -> 15
    TargetBusy -> 16
    TargetNotAllowedToTrade -> 17
    InviteFailedNoTrading -> 18
  }
}

/// Whether a 0x196 with `result` ends the invite or trade: its end flag, at which the client
/// frees its record (`0x1403a6fa0`).
pub fn ends(result result: TradeResult) -> Bool {
  case result {
    PlayerAcceptedInvite
    | InitiatorCommitted
    | InitiatorUncommitted
    | TargetCommitted
    | TargetUncommitted
    | NothingToTrade
    | ErrorAddingItem
    | ErrorRemovingItem -> False
    FinishedSuccess
    | ErrorInitiating
    | PlayerLoggedOut
    | PlayerCanceled
    | PlayerDeclinedInvite
    | MissingPlayer
    | DbFailed
    | TargetBusy
    | TargetNotAllowedToTrade
    | InviteFailedNoTrading -> True
  }
}

/// What a connection tells the service. A tell carries no sender, so the teller names its
/// connection.
pub type Message {
  Message(connection: ConnectionId, command: Command)
}

/// What the teller's character does.
pub type Command {
  /// The inviter's 0x192 passed its checks: the invite exists and its time starts. The service
  /// answers `Registered`.
  Inviting(invite: InviteRef)
  /// The invited player's checks passed: show it, unless a side is busy. `invited` is the
  /// teller's unit, which `Show` names back, and `inviter_unit_id` the id 0x193 carries.
  Offer(invite: InviteRef, invited: UnitAddress, inviter_unit_id: Int)
  /// The invited player's checks refused it with `result`.
  Refuse(invite: InviteRef, result: TradeResult)
  /// The invited player's 0x18c.
  Accept(invite: InviteRef)
  /// The invited player's 0x191.
  Decline(invite: InviteRef)
  /// Either side's 0x18f.
  Cancel(invite: InviteRef)
  /// The teller's character left the world: every invite and trade of the connection ends.
  Leave
  /// The teller puts the held stack `item` in the open trade. Its connection made the client's
  /// checks and holds the stack as offered from this tell on.
  OfferItem(invite: InviteRef, item: HeldItem)
  /// The teller takes its item back, or the stack is not as it was offered.
  WithdrawItem(invite: InviteRef, item_guid: Int)
  /// The teller offers `amount` credits in all.
  OfferCredits(invite: InviteRef, amount: Int)
  /// The teller's 0x190, which commits or takes the commit back. `seen` is the version of the
  /// last `Changed` its connection wrote.
  Commit(invite: InviteRef, seen: Int)
  /// The one command that is asked, never told: the teller stands still for the attempt until it
  /// is answered. It is answered once, with a `ReadyAnswer`.
  Ready(invite: InviteRef, attempt: Int, trader: Trader, answer_by_ms: Int)
  /// How the store ask that `Go` allowed ended, told by the inviter.
  Done(invite: InviteRef, attempt: Int, outcome: Outcome)
}

/// A side of a trade.
pub type Party {
  Inviter
  Invited
}

/// A side as its connection holds it while it waits: `gives` are the offered stacks as held now,
/// `credits` the whole purse and `most_credits` the most it may hold, and `free` the bag slots a
/// stack may be put in, lowest first, the slots of `gives` among them.
pub type Trader {
  Trader(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    credits: Int,
    most_credits: Int,
    gives: List(HeldItem),
    free: List(Int),
  )
}

/// How the store ask of a swap ended.
pub type Outcome {
  /// The transaction committed.
  SwapSaved
  /// The transaction changed nothing.
  SwapNotSaved
  /// No answer says which.
  SwapUnknown
}

/// The answer to a `Ready`.
pub type ReadyAnswer {
  /// To the inviter only: ask the store for `swap` in this step, by the monotonic time
  /// `settle_by_ms`, then tell `Done`.
  Go(swap: TradeSwap, settle_by_ms: Int)
  /// To the invited only: `swap` is stored.
  Swapped(swap: TradeSwap)
  /// Nothing moved. What the client is told of it follows as a delivery.
  NotSwapped
  /// To the invited only: the swap may be stored or not.
  Unknown
}

/// One change of the offers.
pub type Change {
  /// 0x18e. `entry_id` is unique in the trade.
  ItemOffered(by: Party, entry_id: Int, item: HeldItem)
  /// 0x195.
  ItemWithdrawn(by: Party, item_guid: Int)
  /// 0x198.
  CreditsOffered(by: Party, amount: Int)
}

/// What the service sends a connection.
pub type Delivery {
  /// 0x193, for the player whose unit is `to`; a connection drops it when it plays another unit
  /// by then, or its character has left the world.
  Show(invite: InviteRef, to: UnitAddress, inviter_unit_id: Int)
  /// 0x196 with `result`, whose end flag is `ends`.
  Resulted(invite: InviteRef, result: TradeResult)
  /// The service holds the inviter's `Inviting`: the inviter's connection may tell the invited
  /// player, whose answer then finds the invite.
  Registered(invite: InviteRef)
  /// The offers changed, to `version`. The connection writes the un-commit of each side in
  /// `taken_back` first, since a client that holds both commits drops the change.
  Changed(
    invite: InviteRef,
    version: Int,
    taken_back: List(Party),
    change: Change,
  )
  /// Both sides are committed: ask `Ready` for this attempt.
  Settle(invite: InviteRef, attempt: Int)
  /// The receiver's bags have no room for what it would get.
  BagsFull(invite: InviteRef)
  /// The reply to a `Ready`, never sent as a tell.
  Answered(answer: ReadyAnswer)
}

/// How long an invite waits for its answer; how long after a `Settle` both `Ready`s may take
/// (a guess); and the time kept, before the invited side stops waiting, for `Done` and the reply.
pub type Settings {
  Settings(invite_ms: Int, settle_ms: Int, answer_ms: Int)
}

/// A side of an invite: its connection and the watch on it.
type Side {
  Side(connection: ConnectionId, watch: WatchId)
}

/// How far an invite has come. Until it is accepted its time runs.
type Stage {
  /// The inviter's: the invited player has not answered its checks.
  Sent(timer: TimerId)
  /// The invited player's client holds it.
  Shown(invited: Side, timer: TimerId)
  /// Accepted: the trade is open.
  Open(invited: Side, deal: Deal)
}

/// The two offers of an open trade, the version of the last change, the next entry id and how
/// far the swap has come.
type Deal {
  Deal(
    inviter: Offered,
    invited: Offered,
    version: Int,
    next_entry: Int,
    phase: Phase,
  )
}

type Offered {
  Offered(items: List(HeldItem), credits: Int, committed: Bool)
}

type Phase {
  /// The offers may change.
  Dealing
  /// `Settle` was sent. Each `Ready` taken is held with its caller.
  Settling(
    attempt: Int,
    timer: TimerId,
    inviter: Option(Waiting),
    invited: Option(Waiting),
  )
  /// `Go` was given: the store decides. `invited` is the caller still held, which `Done` or a
  /// side's end answers.
  Swapping(attempt: Int, invited: Option(CallerId), swap: TradeSwap)
}

type Waiting {
  Waiting(caller: CallerId, trader: Trader, answer_by_ms: Int)
}

type Invite {
  Invite(inviter: Side, stage: Stage)
}

/// An open trade: its invite, with the invited side and the deal its stage holds.
type Dealt {
  Dealt(invite: Invite, invited: Side, deal: Deal)
}

/// The most stacks one side may offer (`kMaxTradeItems`, `0x1403adc30`).
pub const most_offered = 8

/// Whether a side offering `offered` may add the stack `item_guid`: it is not offered yet and a
/// slot is free.
pub fn may_add(
  offered offered: List(HeldItem),
  item_guid item_guid: Int,
) -> Bool {
  list.length(offered) < most_offered
  && !list.any(offered, fn(item) { item.item_guid == item_guid })
}

/// The least time the store is asked with.
const least_store_ms = 1000

/// Every invite that waits and every open trade, and the number of the next watch or timer.
pub opaque type State {
  State(settings: Settings, invites: Dict(InviteRef, Invite), next: Int)
}

/// The rule as its service shell runs it.
pub fn rule() -> step.QuietServiceRule(Settings, State, Message, Delivery) {
  Rule(
    name: "trades",
    settings: Settings(invite_ms: 30_000, settle_ms: 1000, answer_ms: 1000),
    new:,
    step: take,
  )
}

/// No invite and no trade.
pub fn new(settings: Settings) -> State {
  State(settings:, invites: dict.new(), next: 1)
}

type Decided =
  #(State, List(Effect(ServiceEffect(Delivery))))

/// One input: a connection's tell, an invite's timer, the end of a watched connection or the
/// server stopping.
pub fn take(
  state state: State,
  input input: QuietServiceInput(Message),
) -> #(State, QuietServiceStep(Delivery)) {
  let #(state, effects) = case input.event {
    OwnEvent(Told(message: Message(connection:, command:))) ->
      told(state, connection, command)
    OwnEvent(ServiceTimerFired(timer:)) -> timed_out(state, timer)
    WatchEnded(watch:, ..) -> ended(state, watch)
    Stopping(..) -> #(state, [Stop])
    OwnEvent(step.Asked(caller:, message: Message(connection:, command:))) ->
      asked(state, caller, connection, command, input.now.monotonic_ms)
    OwnEvent(step.Started)
    | OwnEvent(step.ServiceAnswered(..))
    | OwnEvent(step.CreatureNotStarted(..))
    | OwnEvent(step.UnitStarted(..))
    | OwnEvent(step.UnitNotStarted(..)) -> #(state, [])
  }
  #(state, Effects(effects))
}

fn told(state: State, teller: ConnectionId, command: Command) -> Decided {
  case command {
    Inviting(invite:) -> inviting(state, teller, invite)
    Offer(invite:, invited:, inviter_unit_id:) ->
      offered(state, teller, invite, invited, inviter_unit_id)
    Refuse(invite:, result:) -> refused(state, invite, result)
    Accept(invite:) -> accepted(state, teller, invite)
    Decline(invite:) -> declined(state, teller, invite)
    Cancel(invite:) -> cancelled(state, teller, invite)
    Leave -> left(state, teller)
    OfferItem(invite:, item:) ->
      changed(state, teller, invite, item_added(item))
    WithdrawItem(invite:, item_guid:) ->
      changed(state, teller, invite, item_taken(item_guid))
    OfferCredits(invite:, amount:) ->
      changed(state, teller, invite, credits_set(amount))
    Commit(invite:, seen:) -> committed(state, teller, invite, seen)
    Ready(..) -> #(state, [])
    Done(invite:, attempt:, outcome:) ->
      done(state, teller, invite, attempt, outcome)
  }
}

fn asked(
  state: State,
  caller: CallerId,
  teller: ConnectionId,
  command: Command,
  now_ms: Int,
) -> Decided {
  case command {
    Ready(invite:, attempt:, trader:, answer_by_ms:) -> {
      let waiting = Waiting(caller:, trader:, answer_by_ms:)
      ready(state, teller, invite, attempt, waiting, now_ms)
    }
    Inviting(..)
    | Offer(..)
    | Refuse(..)
    | Accept(..)
    | Decline(..)
    | Cancel(..)
    | Leave
    | OfferItem(..)
    | WithdrawItem(..)
    | OfferCredits(..)
    | Commit(..)
    | Done(..) -> #(state, [answered(caller, NotSwapped)])
  }
}

fn open_trade(
  state: State,
  ref: InviteRef,
  teller: ConnectionId,
) -> Result(#(Dealt, Party), Nil) {
  case dict.get(state.invites, ref) {
    Ok(Invite(inviter:, stage: Open(invited:, deal:)) as invite) -> {
      let dealt = fn(party) { Ok(#(Dealt(invite:, invited:, deal:), party)) }
      case inviter.connection == teller, invited.connection == teller {
        True, _ -> dealt(Inviter)
        False, True -> dealt(Invited)
        False, False -> Error(Nil)
      }
    }
    Ok(Invite(stage: Sent(..), ..))
    | Ok(Invite(stage: Shown(..), ..))
    | Error(Nil) -> Error(Nil)
  }
}

/// The open trade with its offers and phase now `deal`.
fn kept(state: State, ref: InviteRef, dealt: Dealt, deal: Deal) -> State {
  let invite = Invite(..dealt.invite, stage: Open(dealt.invited, deal))
  State(..state, invites: dict.insert(state.invites, ref, invite))
}

fn to_both(
  invite: Invite,
  delivery: Delivery,
) -> List(Effect(ServiceEffect(Delivery))) {
  list.map(sides(invite), fn(side) { send(side.connection, delivery) })
}

fn offer_of(deal: Deal, party: Party) -> Offered {
  case party {
    Inviter -> deal.inviter
    Invited -> deal.invited
  }
}

fn with_offer(deal: Deal, party: Party, offer: Offered) -> Deal {
  case party {
    Inviter -> Deal(..deal, inviter: offer)
    Invited -> Deal(..deal, invited: offer)
  }
}

fn uncommitted(deal: Deal) -> Deal {
  Deal(
    ..deal,
    inviter: Offered(..deal.inviter, committed: False),
    invited: Offered(..deal.invited, committed: False),
  )
}

/// The deal with `item` offered too, unless it is offered or the side's slots are full.
fn item_added(
  item: HeldItem,
) -> fn(Party, Deal) -> Result(#(Deal, Change), Nil) {
  fn(party, deal: Deal) {
    let offer = offer_of(deal, party)
    use <- bool.guard(
      !may_add(offered: offer.items, item_guid: item.item_guid),
      Error(Nil),
    )
    let offer = Offered(..offer, items: list.append(offer.items, [item]))
    let deal = with_offer(deal, party, offer)
    Ok(#(
      Deal(..deal, next_entry: deal.next_entry + 1),
      ItemOffered(by: party, entry_id: deal.next_entry, item:),
    ))
  }
}

fn item_taken(
  item_guid: Int,
) -> fn(Party, Deal) -> Result(#(Deal, Change), Nil) {
  fn(party, deal) {
    let offer = offer_of(deal, party)
    let left =
      list.filter(offer.items, fn(item) { item.item_guid != item_guid })
    use <- bool.guard(left == offer.items, Error(Nil))
    Ok(#(
      with_offer(deal, party, Offered(..offer, items: left)),
      ItemWithdrawn(by: party, item_guid:),
    ))
  }
}

fn credits_set(amount: Int) -> fn(Party, Deal) -> Result(#(Deal, Change), Nil) {
  fn(party, deal) {
    let offer = Offered(..offer_of(deal, party), credits: amount)
    Ok(#(with_offer(deal, party, offer), CreditsOffered(by: party, amount:)))
  }
}

/// A change of the offers ends any attempt, takes back both commits and is told to both.
fn changed(
  state: State,
  teller: ConnectionId,
  ref: InviteRef,
  change: fn(Party, Deal) -> Result(#(Deal, Change), Nil),
) -> Decided {
  case open_trade(state, ref, teller) {
    Error(Nil) -> #(state, [])
    Ok(#(dealt, party)) ->
      case dealt.deal.phase, change(party, dealt.deal) {
        Swapping(..), _ | _, Error(Nil) -> #(state, [])
        Dealing, Ok(#(deal, change)) | Settling(..), Ok(#(deal, change)) -> {
          let taken_back =
            list.filter([Inviter, Invited], fn(party) {
              offer_of(deal, party).committed
            })
          let #(deal, ended) = abandoned(deal)
          let deal = uncommitted(Deal(..deal, version: deal.version + 1))
          let version = deal.version
          let told = Changed(invite: ref, version:, taken_back:, change: change)
          #(
            kept(state, ref, dealt, deal),
            list.append(ended, to_both(dealt.invite, told)),
          )
        }
      }
  }
}

fn committed_code(party: Party) -> TradeResult {
  case party {
    Inviter -> InitiatorCommitted
    Invited -> TargetCommitted
  }
}

/// The result that says the side's commit does not stand.
pub fn uncommitted_code(party party: Party) -> TradeResult {
  case party {
    Inviter -> InitiatorUncommitted
    Invited -> TargetUncommitted
  }
}

fn committed(
  state: State,
  teller: ConnectionId,
  ref: InviteRef,
  seen: Int,
) -> Decided {
  case open_trade(state, ref, teller) {
    Error(Nil) -> #(state, [])
    Ok(#(Dealt(invite:, invited:, deal:) as dealt, party)) ->
      case deal.phase {
        Swapping(..) -> #(state, [])
        Dealing | Settling(..) if seen != deal.version -> {
          let side = case party {
            Inviter -> invite.inviter
            Invited -> invited
          }
          #(state, [resulted(side, ref, uncommitted_code(party))])
        }
        Dealing | Settling(..) -> {
          let mine = offer_of(deal, party)
          let nothing =
            list.all([deal.inviter, deal.invited], fn(offer) {
              offer.items == [] && offer.credits == 0
            })
          let tell = fn(result) { to_both(invite, Resulted(ref, result)) }
          case mine.committed, nothing {
            True, _ -> {
              let #(deal, ended) = abandoned(deal)
              let offer = Offered(..mine, committed: False)
              #(
                kept(state, ref, dealt, with_offer(deal, party, offer)),
                list.append(ended, tell(uncommitted_code(party))),
              )
            }
            False, True -> #(state, tell(NothingToTrade))
            False, False -> {
              let offer = Offered(..mine, committed: True)
              let deal = with_offer(deal, party, offer)
              let told = tell(committed_code(party))
              case deal.inviter.committed && deal.invited.committed {
                False -> #(kept(state, ref, dealt, deal), told)
                True -> settling(state, ref, dealt, deal, told)
              }
            }
          }
        }
      }
  }
}

/// Both are committed: a new attempt, which each side is told to ask `Ready` for.
fn settling(
  state: State,
  ref: InviteRef,
  dealt: Dealt,
  deal: Deal,
  told: List(Effect(ServiceEffect(Delivery))),
) -> Decided {
  let #(attempt, timer) = #(state.next, TimerId(state.next))
  let phase = Settling(attempt:, timer:, inviter: None, invited: None)
  let state = State(..state, next: state.next + 1)
  #(
    kept(state, ref, dealt, Deal(..deal, phase:)),
    list.flatten([
      told,
      [
        OwnEffect(StartServiceTimer(timer:, after_ms: state.settings.settle_ms)),
      ],
      to_both(dealt.invite, Settle(invite: ref, attempt:)),
    ]),
  )
}

fn answered(
  caller: CallerId,
  answer: ReadyAnswer,
) -> Effect(ServiceEffect(Delivery)) {
  OwnEffect(Reply(caller:, answer: Answered(answer:)))
}

fn answered_if(
  held: Option(CallerId),
  answer: ReadyAnswer,
) -> List(Effect(ServiceEffect(Delivery))) {
  case held {
    Some(caller) -> [answered(caller, answer)]
    None -> []
  }
}

/// The answer each caller held is owed when the attempt ends with no `Done`: nothing moved
/// before `Go`, and nobody knows after it.
fn held_answers(deal: Deal) -> List(Effect(ServiceEffect(Delivery))) {
  case deal.phase {
    Dealing -> []
    Settling(inviter:, invited:, ..) ->
      [inviter, invited]
      |> option.values
      |> list.map(fn(waiting) { answered(waiting.caller, NotSwapped) })
    Swapping(invited:, ..) -> answered_if(invited, Unknown)
  }
}

/// The deal with an attempt that has not reached `Go` ended.
fn abandoned(deal: Deal) -> #(Deal, List(Effect(ServiceEffect(Delivery)))) {
  case deal.phase {
    Settling(timer:, ..) -> #(
      Deal(..deal, phase: Dealing),
      list.append(held_answers(deal), [
        OwnEffect(CancelServiceTimer(timer:)),
      ]),
    )
    Dealing | Swapping(..) -> #(deal, [])
  }
}

/// The attempt failed with nothing moved: the trade stays open with both commits off.
fn not_swapped(
  state: State,
  ref: InviteRef,
  dealt: Dealt,
  deal: Deal,
  more: List(Effect(ServiceEffect(Delivery))),
) -> Decided {
  let #(deal, ended) = abandoned(deal)
  let told =
    list.flat_map([Inviter, Invited], fn(party) {
      to_both(dealt.invite, Resulted(ref, uncommitted_code(party)))
    })
  #(
    kept(state, ref, dealt, uncommitted(deal)),
    list.flatten([ended, told, more]),
  )
}

fn ready(
  state: State,
  teller: ConnectionId,
  ref: InviteRef,
  attempt: Int,
  waiting: Waiting,
  now_ms: Int,
) -> Decided {
  let not_taken = #(state, [answered(waiting.caller, NotSwapped)])
  case open_trade(state, ref, teller) {
    Error(Nil) -> not_taken
    Ok(#(Dealt(deal:, ..) as dealt, party)) ->
      case deal.phase {
        Settling(attempt: current, timer:, inviter:, invited:)
          if current == attempt
        -> {
          let held = fn(inviter, invited) {
            let phase = Settling(attempt:, timer:, inviter:, invited:)
            Deal(..deal, phase:)
          }
          case party, inviter, invited {
            Inviter, None, None -> #(
              kept(state, ref, dealt, held(Some(waiting), None)),
              [],
            )
            Invited, None, None -> #(
              kept(state, ref, dealt, held(None, Some(waiting))),
              [],
            )
            Inviter, None, Some(other) -> {
              let deal = held(Some(waiting), Some(other))
              settle(state, ref, dealt, deal, waiting, other, now_ms)
            }
            Invited, Some(other), None -> {
              let deal = held(Some(other), Some(waiting))
              settle(state, ref, dealt, deal, other, waiting, now_ms)
            }
            Inviter, Some(_), _ | Invited, _, Some(_) -> not_taken
          }
        }
        Settling(..) | Dealing | Swapping(..) -> not_taken
      }
  }
}

/// Whether the side holds what its offer showed.
fn holds(trader: Trader, offer: Offered) -> Bool {
  let by_guid = list.sort(_, fn(a: HeldItem, b: HeldItem) {
    int.compare(a.item_guid, b.item_guid)
  })
  by_guid(trader.gives) == by_guid(offer.items)
  && trader.credits >= offer.credits
}

/// Whether the credits the side gets leave its purse within its cap.
fn under_cap(trader: Trader, given: Int, got: Int) -> Bool {
  got == 0 || trader.credits - given + got <= trader.most_credits
}

/// What one side gives, each stack to the lowest of the other side's free slots.
fn side(trader: Trader, offer: Offered, free: List(Int)) -> TradeSide {
  TradeSide(
    account_id: trader.account_id,
    character_id: trader.character_id,
    session_epoch: trader.session_epoch,
    credits_held: trader.credits,
    credits_given: offer.credits,
    most_credits: trader.most_credits,
    gives: list.map(list.zip(offer.items, free), fn(pair) {
      GivenStack(item: pair.0, to_index: pair.1)
    }),
  )
}

/// Both callers are held: the swap is checked, and the inviter told to ask the store for it.
fn settle(
  state: State,
  ref: InviteRef,
  dealt: Dealt,
  deal: Deal,
  inviter: Waiting,
  invited: Waiting,
  now_ms: Int,
) -> Decided {
  let gives = deal.inviter
  let gets = deal.invited
  let as_shown =
    holds(inviter.trader, gives)
    && holds(invited.trader, gets)
    && under_cap(inviter.trader, gives.credits, gets.credits)
    && under_cap(invited.trader, gets.credits, gives.credits)
  let full =
    [
      #(dealt.invite.inviter, inviter.trader, gets),
      #(dealt.invited, invited.trader, gives),
    ]
    |> list.filter_map(fn(row) {
      let #(side, trader, offer) = row
      case list.length(trader.free) < list.length(offer.items) {
        True -> Ok(send(side.connection, BagsFull(invite: ref)))
        False -> Error(Nil)
      }
    })
  let settle_by_ms = invited.answer_by_ms - state.settings.answer_ms
  case as_shown, full, settle_by_ms - now_ms >= least_store_ms, deal.phase {
    True, [], True, Settling(attempt:, timer:, ..) -> {
      let swap =
        TradeSwap(
          inviter: side(inviter.trader, gives, invited.trader.free),
          invited: side(invited.trader, gets, inviter.trader.free),
        )
      let phase = Swapping(attempt:, invited: Some(invited.caller), swap:)
      #(kept(state, ref, dealt, Deal(..deal, phase:)), [
        answered(inviter.caller, Go(swap:, settle_by_ms:)),
        OwnEffect(CancelServiceTimer(timer:)),
      ])
    }
    True, _, _, _ -> not_swapped(state, ref, dealt, deal, full)
    False, _, _, _ -> not_swapped(state, ref, dealt, deal, [])
  }
}

/// The inviter's store ask ended.
fn done(
  state: State,
  teller: ConnectionId,
  ref: InviteRef,
  attempt: Int,
  outcome: Outcome,
) -> Decided {
  case open_trade(state, ref, teller) {
    Ok(#(Dealt(invite:, invited:, deal:), Inviter)) ->
      case deal.phase {
        Swapping(attempt: current, invited: held, swap:) if current == attempt -> {
          let over =
            Invite(..invite, stage: Open(invited, Deal(..deal, phase: Dealing)))
          let effects = case outcome {
            SwapSaved -> answered_if(held, Swapped(swap:))
            SwapNotSaved ->
              list.append(
                answered_if(held, NotSwapped),
                to_both(invite, Resulted(ref, DbFailed)),
              )
            SwapUnknown -> answered_if(held, Unknown)
          }
          removed(state, ref, over, effects)
        }
        Swapping(..) | Settling(..) | Dealing -> #(state, [])
      }
    Ok(#(_, Invited)) | Error(Nil) -> #(state, [])
  }
}

fn inviting(state: State, teller: ConnectionId, ref: InviteRef) -> Decided {
  use <- bool.guard(dict.has_key(state.invites, ref), #(state, []))
  let #(watch, timer) = #(WatchId(state.next), TimerId(state.next))
  let invite = Invite(inviter: Side(teller, watch), stage: Sent(timer))
  #(
    State(
      ..state,
      invites: dict.insert(state.invites, ref, invite),
      next: state.next + 1,
    ),
    [
      Watch(watch:, target: Connection(teller)),
      OwnEffect(StartServiceTimer(timer:, after_ms: state.settings.invite_ms)),
      send(teller, Registered(invite: ref)),
    ],
  )
}

/// Whether the connection is a side of an invite a client holds or of an open trade.
fn busy(state: State, connection: ConnectionId) -> Bool {
  list.any(dict.values(state.invites), fn(invite) {
    case invite.stage {
      Sent(..) -> False
      Shown(invited:, ..) | Open(invited:, ..) ->
        invited.connection == connection
        || invite.inviter.connection == connection
    }
  })
}

fn offered(
  state: State,
  teller: ConnectionId,
  ref: InviteRef,
  invited: UnitAddress,
  inviter_unit_id: Int,
) -> Decided {
  case dict.get(state.invites, ref) {
    Ok(Invite(inviter:, stage: Sent(timer:)) as invite) -> {
      // A sender in a trade told the service of this invite after the `Offer` that made the
      // trade. Its client's record is the trade's, which an end would free.
      use <- bool.lazy_guard(busy(state, inviter.connection), fn() {
        removed(state, ref, invite, [])
      })
      use <- bool.lazy_guard(busy(state, teller), fn() {
        removed(state, ref, invite, [resulted(inviter, ref, TargetBusy)])
      })
      // The 0x193 replaces the teller's record of an invite it sent.
      let #(state, replaced) =
        removed_where(state, fn(_, sent) {
          case sent.stage {
            Sent(..) if sent.inviter.connection == teller -> Ok([])
            Sent(..) | Shown(..) | Open(..) -> Error(Nil)
          }
        })
      let watch = WatchId(state.next)
      let shown = Invite(..invite, stage: Shown(Side(teller, watch), timer))
      #(
        State(
          ..state,
          invites: dict.insert(state.invites, ref, shown),
          next: state.next + 1,
        ),
        list.append(replaced, [
          Watch(watch:, target: Connection(teller)),
          send(teller, Show(invite: ref, to: invited, inviter_unit_id:)),
        ]),
      )
    }
    Ok(Invite(stage: Shown(..), ..))
    | Ok(Invite(stage: Open(..), ..))
    | Error(Nil) -> #(state, [])
  }
}

fn refused(state: State, ref: InviteRef, result: TradeResult) -> Decided {
  case dict.get(state.invites, ref) {
    Ok(Invite(inviter:, stage: Sent(..)) as invite) ->
      removed(state, ref, invite, [resulted(inviter, ref, result)])
    Ok(Invite(stage: Shown(..), ..))
    | Ok(Invite(stage: Open(..), ..))
    | Error(Nil) -> #(state, [])
  }
}

fn accepted(state: State, teller: ConnectionId, ref: InviteRef) -> Decided {
  case dict.get(state.invites, ref) {
    Ok(Invite(inviter:, stage: Shown(invited:, timer:)) as invite)
      if invited.connection == teller
    -> {
      let open = Invite(..invite, stage: Open(invited, no_offers()))
      #(State(..state, invites: dict.insert(state.invites, ref, open)), [
        OwnEffect(CancelServiceTimer(timer:)),
        resulted(inviter, ref, PlayerAcceptedInvite),
        resulted(invited, ref, PlayerAcceptedInvite),
      ])
    }
    Ok(_) | Error(Nil) -> #(state, [])
  }
}

fn no_offers() -> Deal {
  let nothing = Offered(items: [], credits: 0, committed: False)
  Deal(
    inviter: nothing,
    invited: nothing,
    version: 0,
    next_entry: 1,
    phase: Dealing,
  )
}

fn declined(state: State, teller: ConnectionId, ref: InviteRef) -> Decided {
  case dict.get(state.invites, ref) {
    Ok(Invite(inviter:, stage: Shown(invited:, ..)) as invite)
      if invited.connection == teller
    ->
      removed(state, ref, invite, [
        resulted(inviter, ref, PlayerDeclinedInvite),
        resulted(invited, ref, InviteFailedNoTrading),
      ])
    Ok(_) | Error(Nil) -> #(state, [])
  }
}

/// The sides the service knows: the inviter, and the invited once shown.
fn sides(invite: Invite) -> List(Side) {
  case invite.stage {
    Sent(..) -> [invite.inviter]
    Shown(invited:, ..) | Open(invited:, ..) -> [invite.inviter, invited]
  }
}

fn cancelled(state: State, teller: ConnectionId, ref: InviteRef) -> Decided {
  case dict.get(state.invites, ref) {
    Ok(invite) -> {
      let known = sides(invite)
      use <- bool.guard(
        !list.any(known, fn(side) { side.connection == teller })
          || swapping(invite),
        #(state, []),
      )
      ended_for_all(state, ref, invite, PlayerCanceled)
    }
    Error(Nil) -> #(state, [])
  }
}

/// Whether the store has been allowed the swap, which only its outcome then ends.
fn swapping(invite: Invite) -> Bool {
  case invite.stage {
    Open(deal: Deal(phase: Swapping(..), ..), ..) -> True
    Sent(..) | Shown(..) | Open(..) -> False
  }
}

fn ended_for_all(
  state: State,
  ref: InviteRef,
  invite: Invite,
  result: TradeResult,
) -> Decided {
  removed(state, ref, invite, list.map(sides(invite), resulted(_, ref, result)))
}

fn timed_out(state: State, timer: TimerId) -> Decided {
  let found =
    list.find(dict.to_list(state.invites), fn(entry) {
      timer_of(entry.1) == Some(timer)
    })
  case found {
    Ok(#(ref, invite)) ->
      case invite.stage {
        // Only an attempt that waits for its `Ready`s has a timer once the trade is open.
        Open(invited:, deal:) -> {
          let dealt = Dealt(invite:, invited:, deal:)
          not_swapped(state, ref, dealt, deal, [])
        }
        Sent(..) | Shown(..) ->
          ended_for_all(state, ref, invite, PlayerCanceled)
      }
    Error(Nil) -> #(state, [])
  }
}

fn timer_of(invite: Invite) -> Option(TimerId) {
  case invite.stage {
    Sent(timer:) | Shown(timer:, ..) -> Some(timer)
    Open(deal: Deal(phase: Settling(timer:, ..), ..), ..) -> Some(timer)
    Open(..) -> None
  }
}

/// The invites whose sides meet `is_gone`, each ended with PlayerLoggedOut for the side that
/// stays. A swap the store was allowed outlives the invited side.
fn dropped_where(state: State, is_gone: fn(Side) -> Bool) -> Decided {
  list.fold(dict.to_list(state.invites), #(state, []), fn(done, entry) {
    let #(ref, invite) = entry
    let known = sides(invite)
    use <- bool.guard(!list.any(known, is_gone), done)
    let #(state, effects) = case invite.stage, is_gone(invite.inviter) {
      Open(
        invited:,
        deal: Deal(phase: Swapping(attempt:, invited: held, swap:), ..) as deal,
      ),
        False
      -> {
        let phase = Swapping(attempt:, invited: None, swap:)
        let dealt = Dealt(invite:, invited:, deal:)
        let deal = Deal(..deal, phase:)
        #(kept(done.0, ref, dealt, deal), answered_if(held, Unknown))
      }
      Sent(..), _ | Shown(..), _ | Open(..), _ ->
        logged_out(done.0, ref, invite, is_gone)
    }
    #(state, list.append(done.1, effects))
  })
}

fn logged_out(
  state: State,
  ref: InviteRef,
  invite: Invite,
  is_gone: fn(Side) -> Bool,
) -> Decided {
  list.filter(sides(invite), fn(side) { !is_gone(side) })
  |> list.map(resulted(_, ref, PlayerLoggedOut))
  |> removed(state, ref, invite, _)
}

/// Forgets each invite `ending` gives effects for, carrying those out as it goes.
fn removed_where(
  state: State,
  ending: fn(InviteRef, Invite) ->
    Result(List(Effect(ServiceEffect(Delivery))), Nil),
) -> Decided {
  list.fold(dict.to_list(state.invites), #(state, []), fn(done, entry) {
    let #(ref, invite) = entry
    case ending(ref, invite) {
      Ok(effects) -> {
        let #(state, effects) = removed(done.0, ref, invite, effects)
        #(state, list.append(done.1, effects))
      }
      Error(Nil) -> done
    }
  })
}

fn left(state: State, teller: ConnectionId) -> Decided {
  dropped_where(state, fn(side) { side.connection == teller })
}

/// A watched connection ended: only the invite that watch was opened for ends with it, each
/// other having its own watch.
fn ended(state: State, watch: WatchId) -> Decided {
  dropped_where(state, fn(side) { side.watch == watch })
}

/// The invite forgotten: `effects` first, then its watches and timer closed.
fn removed(
  state: State,
  ref: InviteRef,
  invite: Invite,
  effects: List(Effect(ServiceEffect(Delivery))),
) -> Decided {
  let timer = case timer_of(invite) {
    Some(timer) -> [OwnEffect(CancelServiceTimer(timer:))]
    None -> []
  }
  let watches = list.map(sides(invite), fn(side) { Unwatch(watch: side.watch) })
  let held = case invite.stage {
    Open(deal:, ..) -> held_answers(deal)
    Sent(..) | Shown(..) -> []
  }
  #(
    State(..state, invites: dict.delete(state.invites, ref)),
    list.flatten([held, effects, timer, watches]),
  )
}

fn send(
  to: ConnectionId,
  delivery: Delivery,
) -> Effect(ServiceEffect(Delivery)) {
  OwnEffect(Send(to: Connection(to), message: delivery))
}

fn resulted(
  side: Side,
  ref: InviteRef,
  result: TradeResult,
) -> Effect(ServiceEffect(Delivery)) {
  send(side.connection, Resulted(invite: ref, result:))
}
