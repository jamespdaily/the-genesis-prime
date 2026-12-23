//// The trades service's rule: every invite that waits and every open trade, held in memory. One
//// process takes tells only and asks no process. Each connection does its own checks
//// (genesis_prime/character/trade/trade) and tells it; this rule decides who is busy and how each
//// invite ends.
////
//// ```
//// supervision: server ─ trades supervisor (temporary; 3 restarts in 60 s) ─ trades service
////
//// invite:  inviter conn ── Inviting ─────────────────────────────▶ trades (the 30 s clock starts)
////          inviter conn ── trade_tell.Invite ──▶ invited unit ──▶ invited conn
////          invited conn ── Offer (checks passed) ───────────────▶ trades ── Show ──▶ invited ─▶ 0x193
////                       ── Refuse (checks failed) ──────────────▶ trades ── Ended ─▶ inviter ─▶ 0x196
//// accept:  invited ── Accept ──▶ trades ── Accepted ──▶ both ─▶ 0x196 (3)
//// decline: invited ── Decline ─▶ trades ── Ended(4) ──▶ inviter, Ended(18) ──▶ invited
//// cancel:  either ─── Cancel ──▶ trades ── Ended(2) ──▶ both
//// leave:   camp, map change ─ Leave ─▶ trades ── Ended(1) ──▶ the partner
//// ```
////
//// One sender's tells arrive in the order sent, so a `Cancel` or a `Leave` of the inviter is
//// always taken after its `Inviting`.
////
//// What fails, and what a client sees:
//// - **An invite not answered in 30 s** ends with PlayerCanceled for each side the service
////   knows (the inviter, and the invited once shown). The time is a guess the server takes from
////   another server's rule. It also frees an invite that never reached the invited player.
//// - **A connection ends** (its watch here ends, for any reason): the partner gets
////   PlayerLoggedOut.
//// - **The service restarts**, every trade lost: each connection's watch on it ends, and each
////   writes DbFailed with the end flag for the record its client holds (a guess).
//// - **The service is not running:** the same, at once, to the inviter.
//// - **Crossed invites:** the first `Offer` taken makes the trade. The other's sender is then in
////   a trade, and its invite is dropped with no frame: the 0x193 the winner's connection wrote
////   replaced its client's record, and an end would free the winning trade.
//// - **A message for an invite the service does not hold** (cancelled, expired, or from before a
////   restart) changes nothing.

import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/step/step.{
  type ConnectionId, type QuietServiceInput, type QuietServiceStep, Effects,
  Rule,
}
import genesis_prime/shared/trade/trade_tell.{type InviteRef, type TradeResult}

/// What a connection tells the service. A tell carries no sender, so the teller names its
/// connection.
pub type Message {
  Message(connection: ConnectionId, command: Command)
}

/// What the teller's character does.
pub type Command {
  /// The inviter's, before it tells the invited player: the invite exists and its time starts.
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
}

/// What the service sends a connection.
pub type Delivery {
  /// 0x193, for the player whose unit is `to`; a connection now playing another unit drops it.
  Show(invite: InviteRef, to: UnitAddress, inviter_unit_id: Int)
  /// 0x196 with `result`; `ended` is its end flag.
  Resulted(invite: InviteRef, result: TradeResult, ended: Bool)
}

/// How long an invite waits for its answer.
pub type Settings {
  Settings(invite_ms: Int)
}

/// Every invite that waits and every open trade.
pub opaque type State {
  State(settings: Settings)
}

/// The rule as its service shell runs it.
pub fn rule() -> step.QuietServiceRule(Settings, State, Message, Delivery) {
  Rule(name: "trades", settings: Settings(invite_ms: 30_000), new:, step: take)
}

/// No invite and no trade.
pub fn new(settings: Settings) -> State {
  State(settings:)
}

/// One input: a connection's tell, an invite's timer, the end of a watched connection or the
/// server stopping.
pub fn take(
  state state: State,
  input _input: QuietServiceInput(Message),
) -> #(State, QuietServiceStep(Delivery)) {
  #(state, Effects([]))
}
