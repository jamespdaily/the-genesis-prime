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
  CancelServiceTimer, Connection, Effects, OwnEffect, OwnEvent, Rule, Send,
  ServiceTimerFired, StartServiceTimer, Stop, Stopping, TimerId, Told, Unwatch,
  Watch, WatchEnded, WatchId,
}
import genesis_prime/platform/store/store.{
  type AccountId, type CharacterId, type HeldItem, type SessionEpoch,
  type TradeSwap,
}
import gleam/bool
import gleam/dict.{type Dict}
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
  /// `Go` was given: the store decides, and only `Done` or the inviter's end answers `invited`.
  Swapping(attempt: Int, invited: CallerId, swap: TradeSwap)
}

type Waiting {
  Waiting(caller: CallerId, trader: Trader, answer_by_ms: Int)
}

type Invite {
  Invite(inviter: Side, stage: Stage)
}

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
    OwnEvent(step.Asked(..)) -> todo as "a Ready, held or answered"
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
    OfferItem(..) | WithdrawItem(..) | OfferCredits(..) | Commit(..) ->
      todo as "a change or a commit of an open trade"
    Ready(..) -> #(state, [])
    Done(..) -> todo as "the end of the store ask"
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
        !list.any(known, fn(side) { side.connection == teller }),
        #(state, []),
      )
      ended_for_all(state, ref, invite, PlayerCanceled)
    }
    Error(Nil) -> #(state, [])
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
    Ok(#(ref, invite)) -> ended_for_all(state, ref, invite, PlayerCanceled)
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
/// stays.
fn dropped_where(state: State, is_gone: fn(Side) -> Bool) -> Decided {
  removed_where(state, fn(ref, invite) {
    let known = sides(invite)
    use <- bool.guard(!list.any(known, is_gone), Error(Nil))
    list.filter(known, fn(side) { !is_gone(side) })
    |> list.map(resulted(_, ref, PlayerLoggedOut))
    |> Ok
  })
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
  #(
    State(..state, invites: dict.delete(state.invites, ref)),
    list.flatten([effects, timer, watches]),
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
