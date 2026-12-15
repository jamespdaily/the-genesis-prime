//// The sessions: who is logged in to the game server, one slot per account. A
//// game connection claims its account's slot; when a newer connection claims
//// the slot, the holder is sent `TakenOver` and its client is disconnected
//// (opcode.0x036A reason 19, which the old connection's rule writes).
////
//// This is the rule of the sessions service. Its slots live only in the
//// process: a restart loses them, each game connection claims again
//// (genesis_prime/connection/connection), and the ids settle which login keeps each
//// slot.
////
//// Takeover: a newer connection c2 claims the account c1 holds. `Watch`,
//// `Send` and `Reply` are effects the service shell carries out
//// (genesis_prime/platform/service/shell); a connection is named by its `ConnectionId`,
//// never a process.
////
//// ```
//// connection c2              Sessions                              c1
////   Claim(account, c2) ─▶ Asked ─▶ slot names c1
////                                  slot = (c2, watch w2)
////                                  Watch(w2, Connection(c2))
////                                  OwnEffect(Send(Connection(c1), TakenOver)) ─▶ Woken(TakenOver)
////   ◀─ Claimed          ◀─ OwnEffect(Reply(caller, Claimed))               c1 writes 0x036A
////                                                                  reason 19 and stops
//// ```
////
//// - The newest login is the one with the highest `ConnectionId`: the id is
////   `erlang:unique_integer([positive, monotonic])`, taken as the connection
////   starts (src/genesis_prime/platform/step/genesis_prime_step_runtime_ffi.erl `unique_id`), unique and
////   strictly increasing on the node.
//// - A claim on an empty slot, or with a higher id than the holder's, takes
////   the slot: the takeover above.
//// - A claim by the holder is answered `Claimed` and changes nothing.
//// - A claim with a lower id than the holder's is answered `TakenOver` and
////   changes nothing.
//// - A `WatchEnded` forgets the watch, and frees the slot if the slot names it.

import genesis_prime/platform/step/step.{
  type CallerId, type ConnectionId, type QuietServiceInput,
  type QuietServiceRule, type QuietServiceStep, type WatchId, Asked, Connection,
  ConnectionId, CreatureNotStarted, Effects, OwnEffect, OwnEvent, Reply, Rule,
  Send, ServiceTimerFired, Started, Stop, Stopping, Told, Watch, WatchEnded,
  WatchId,
}
import genesis_prime/platform/store/store.{type AccountId}
import gleam/dict.{type Dict}
import gleam/list

/// The rule's name: its module path.
const rule_name = "genesis_prime/platform/account_session"

/// What another process asks Sessions.
pub type Message {
  /// Make `connection` the holder of `account`'s slot: a new login's first
  /// claim, or a connection's claim again after Sessions restarted. The slot
  /// goes to the higher id: a claim on an empty slot, or with a higher id than
  /// the holder's, takes it and the answer is `Claimed`, after the previous
  /// holder, if there is another, is sent `TakenOver`; a claim with a lower id
  /// than the holder's is answered `TakenOver` and nothing else changes.
  Claim(account: AccountId, connection: ConnectionId)
}

/// What Sessions answers and what it sends.
pub type Outgoing {
  /// The answer to a `Claim`: the connection holds the slot.
  Claimed
  /// Sent to the connection that held a slot a newer connection has claimed,
  /// and the answer to a `Claim` of a slot a newer connection holds: the
  /// connection's client is told the account was disconnected, and it ends.
  TakenOver
}

/// A slot's holder and the watch that tells Sessions when it ends.
type Slot {
  Slot(connection: ConnectionId, watch: WatchId)
}

/// The slots held, by account; each watch Sessions has open, with the account
/// it was opened for, so the end of a connection a takeover replaced is told
/// from the end of the holder; and the number of the next watch.
pub opaque type State {
  State(
    slots: Dict(AccountId, Slot),
    watches: Dict(WatchId, AccountId),
    next_watch: Int,
  )
}

/// The rule as its service shell runs it.
pub fn rule() -> QuietServiceRule(Nil, State, Message, Outgoing) {
  Rule(name: rule_name, settings: Nil, new:, step:)
}

/// Sessions' first state: no slots and no watches.
pub fn new(_settings: Nil) -> State {
  State(slots: dict.new(), watches: dict.new(), next_watch: 1)
}

/// One input in, the new state and what the shell must do out. `Asked` with a
/// `Claim` is answered with `Reply`, after the effects the sequences above
/// give; `WatchEnded` frees or forgets as above; `Stopping` stops; `Started`
/// does nothing. An input a service's shell never gives, or a `WatchEnded` for
/// a watch this rule never opened, is a bug, and crashes the process.
pub fn step(
  state state: State,
  input input: QuietServiceInput(Message),
) -> #(State, QuietServiceStep(Outgoing)) {
  case input.event {
    OwnEvent(step.ServiceAnswered(..)) ->
      panic as "Sessions makes no ask, so no outcome comes to it"
    OwnEvent(Started) -> #(state, Effects([]))
    Stopping(..) -> #(state, Effects([Stop]))
    OwnEvent(Asked(caller:, message: Claim(account:, connection:))) ->
      claimed(state:, caller:, account:, connection:)
    OwnEvent(Told(..)) ->
      panic as "Sessions takes Started, Asked and Stopping only; nothing tells it"
    OwnEvent(ServiceTimerFired(..))
    | OwnEvent(CreatureNotStarted(..))
    | OwnEvent(step.UnitNotStarted(..))
    | OwnEvent(step.UnitStarted(..)) ->
      panic as "Sessions starts no timer, no creature and no unit"
    WatchEnded(watch:, ..) -> ended(state:, watch:)
  }
}

/// A claim takes the slot when it is empty or the claimer's id is higher than
/// the holder's; the holder, if another, is told `TakenOver`. A claim by the
/// holder changes nothing, and a claim with a lower id than the holder's is
/// answered `TakenOver` and changes nothing.
fn claimed(
  state state: State,
  caller caller: CallerId,
  account account: AccountId,
  connection connection: ConnectionId,
) -> #(State, QuietServiceStep(Outgoing)) {
  let held = dict.get(state.slots, account)
  let ConnectionId(claimer) = connection
  case held {
    Ok(Slot(connection: holder, ..)) if holder == connection -> #(
      state,
      Effects([OwnEffect(Reply(caller, Claimed))]),
    )
    Ok(Slot(connection: ConnectionId(holder), ..)) if holder > claimer -> #(
      state,
      Effects([OwnEffect(Reply(caller, TakenOver))]),
    )
    Ok(Slot(..)) | Error(Nil) -> {
      let told = case held {
        Ok(Slot(connection: previous, ..)) -> [
          OwnEffect(Send(to: Connection(previous), message: TakenOver)),
        ]
        Error(Nil) -> []
      }
      let watch = WatchId(state.next_watch)
      #(
        State(
          slots: dict.insert(state.slots, account, Slot(connection:, watch:)),
          watches: dict.insert(state.watches, watch, account),
          next_watch: state.next_watch + 1,
        ),
        Effects(
          list.flatten([
            [Watch(watch:, target: Connection(connection))],
            told,
            [OwnEffect(Reply(caller, Claimed))],
          ]),
        ),
      )
    }
  }
}

fn ended(
  state state: State,
  watch watch: WatchId,
) -> #(State, QuietServiceStep(Outgoing)) {
  let assert Ok(account) = dict.get(state.watches, watch)
    as "a watch ends only if Sessions opened it and has not seen it end"
  let watches = dict.delete(state.watches, watch)
  let slots = case dict.get(state.slots, account) {
    Ok(Slot(watch: held, ..)) if held == watch ->
      dict.delete(state.slots, account)
    Ok(Slot(..)) | Error(Nil) -> state.slots
  }
  #(State(..state, slots:, watches:), Effects([]))
}
