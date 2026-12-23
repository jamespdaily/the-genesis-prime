//// A character's side of player trade (genesis_prime/platform/trades/trades_rule): the invite of
//// the record its client holds, the checks each side makes, and every 0x193 and 0x196 written.
////
//// ```
//// 0x192 ──▶ checks ──▶ refused: 0x196 with the end flag
////                  └─▶ held; tell trades Inviting, tell the partner's unit Invite
//// Invite from a peer ──▶ checks ──▶ tell trades Refuse or Offer
//// Show ──▶ held; 0x193
//// 0x18c, 0x191, 0x18f ──▶ tell trades for the held invite; with none, nothing
//// Result of the held invite ──▶ 0x196; its end flag frees the record
//// camp, map change, map lost ──▶ 0x196 PlayerLoggedOut to itself, tell trades Leave
//// the watch on trades ends Crashed ──▶ 0x196 DbFailed
//// ```
////
//// - **The record.** The client makes one as it sends 0x192 and as it takes 0x193, over any it
////   holds, and frees it only at a 0x196 with the end flag. `held` names the invite of the
////   record, and a result of any other invite is not written.
//// - **The watch on the service** is opened before the first tell and kept until the character
////   leaves the world or the watch ends.

import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{
  type ConnectionId, type EndKind, type LogLevel, type WatchId,
}
import genesis_prime/platform/trades/trades_rule.{type Delivery}
import genesis_prime/shared/trade/trade_tell.{type InviteRef}
import genesis_prime/shared/unit/unit_facts.{type Facts}
import gleam/option.{type Option, None}

/// The connection the service is watched under, the invite of the client's record, and the number of the
/// character's next invite.
pub type State {
  State(
    watched: Option(ConnectionId),
    held: Option(InviteRef),
    next_number: Int,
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
}

/// No record, and nothing watched.
pub fn new() -> State {
  State(watched: None, held: None, next_number: 1)
}

/// The client's 0x192, 0x18c, 0x191 or 0x18f.
pub fn asked(
  trade trade: State,
  player _player: Player,
  asked _asked: Asked,
) -> #(State, List(Effect)) {
  #(trade, [])
}

/// Another player's connection invited this one.
pub fn told(
  trade trade: State,
  player _player: Player,
  tell _tell: trade_tell.Tell,
) -> #(State, List(Effect)) {
  #(trade, [])
}

/// The service sent a delivery to the connection that plays the unit `unit`.
pub fn delivered(
  trade trade: State,
  unit _unit: UnitAddress,
  delivery _delivery: Delivery,
) -> #(State, List(Effect)) {
  #(trade, [])
}

/// A watch ended; `Error(Nil)` when it is not the feature's.
pub fn watch_ended(
  trade _trade: State,
  watch _watch: WatchId,
  end _end: EndKind,
) -> Result(#(State, List(Effect)), Nil) {
  Error(Nil)
}

/// The character left the world.
pub fn left(trade trade: State) -> #(State, List(Effect)) {
  #(trade, [])
}
