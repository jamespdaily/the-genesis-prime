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
//// - **The checks** are the client's own before it sends 0x192 (`0x1403ada10`), made again
////   here by the side whose state each reads: the inviter the partner in sight and the range,
////   each side its own life, fight and ride. The client names no result for a failed range or
////   an own state, so those end with ErrorInitiating, and an invited player that may not trade
////   with TargetNotAllowedToTrade (both guesses).

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/trade_invited.{TradeInvited}
import genesis_prime/data/message/trade_result.{TradeResult as ResultMessage}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{
  type ConnectionId, type EndKind, type LogLevel, type WatchId, LogWarning,
  WatchId,
}
import genesis_prime/platform/trades/trades_rule.{
  type Command, type Delivery, type InviteRef, type TradeResult, Accept, Cancel,
  DbFailed, Decline, ErrorInitiating, InviteRef, Inviting, Leave, Message,
  MissingPlayer, Offer, PlayerLoggedOut, Refuse, Resulted, Show,
  TargetNotAllowedToTrade,
}
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/trade/trade_tell.{Invite}
import genesis_prime/shared/unit/unit_facts.{type Facts, AnotherPlayer}
import gleam/bool
import gleam/dict
import gleam/list
import gleam/option.{type Option, None, Some}

/// How far apart two players may be, less both hit radii, to trade (`0x1403ada10`, the float at
/// 0x140b7a00c).
const trade_range = 6.0

/// The one watch the feature holds on the trades service. The other watch ids of a connection
/// are below it (chat, mail) or from 500,000,000 (groups and friend invites).
const trades_watch = WatchId(250_000_000)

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
  player player: Player,
  asked asked: Asked,
) -> #(State, List(Effect)) {
  case asked {
    Invites(partner_unit_id:) -> invites(trade, player, partner_unit_id)
    Accepts -> told_of_held(trade, player, Accept)
    Declines -> told_of_held(trade, player, Decline)
    Cancels -> told_of_held(trade, player, Cancel)
  }
}

/// Tells the service `command` of the invite of the client's record; with none, nothing: the
/// client sends a cancel as its window loads and every frame its partner is out of reach.
fn told_of_held(
  trade: State,
  player: Player,
  command: fn(InviteRef) -> Command,
) -> #(State, List(Effect)) {
  case trade.held, trade.watched {
    Some(invite), Some(_) -> #(trade, [
      tell_trades(player.connection, command(invite)),
    ])
    _, _ -> #(trade, [])
  }
}

fn invites(
  trade: State,
  player: Player,
  partner_unit_id: Int,
) -> #(State, List(Effect)) {
  use <- bool.guard(
    option.is_some(trade.held),
    #(trade, [
      Log(
        LogWarning,
        "an invite while the client holds a trade record was dropped",
      ),
    ]),
  )
  let number = trade.next_number
  let ref = InviteRef(inviter: player.unit, number:)
  let refused = fn(result) { #(trade, [result_frame(result, True)]) }
  use <- bool.lazy_guard(barred(player), fn() { refused(ErrorInitiating) })
  case dict.get(player.facts.units, partner_unit_id) {
    Ok(AnotherPlayer(address: Some(address), place: Some(place), hit_radius:)) -> {
      let apart =
        creature_path.distance(from: player.facts.place, to: place)
        -. player.hit_radius
        -. hit_radius
      use <- bool.lazy_guard(apart >. trade_range, fn() {
        refused(ErrorInitiating)
      })
      let #(trade, watch) = watching(trade, player.connection)
      #(
        State(..trade, held: Some(ref), next_number: number + 1),
        list.append(watch, [
          tell_trades(player.connection, Inviting(ref)),
          Shell(TellPartner(
            to: address,
            tell: Invite(
              invite: ref,
              inviter_unit_id: player.facts.own_unit_id,
              inviter_character_id: player.character_id,
            ),
          )),
        ]),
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
  trade trade: State,
  player player: Player,
  tell tell: trade_tell.Tell,
) -> #(State, List(Effect)) {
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

/// The service sent a delivery to the connection that plays the unit `unit`.
pub fn delivered(
  trade trade: State,
  unit unit: UnitAddress,
  delivery delivery: Delivery,
) -> #(State, List(Effect)) {
  case delivery {
    Show(invite:, to:, inviter_unit_id:) if to == unit -> #(
      State(..trade, held: Some(invite)),
      [
        written(
          trade_invited.message_id,
          TradeInvited(inviter_unit_id:),
          trade_invited.encode,
        ),
      ],
    )
    Resulted(invite:, result:, ended:) ->
      case trade.held == Some(invite) {
        True -> #(
          State(..trade, held: case ended {
            True -> None
            False -> trade.held
          }),
          [result_frame(result, ended)],
        )
        False -> #(trade, [])
      }
    Show(..) -> #(trade, [])
    trades_rule.Registered(..) -> #(trade, [])
  }
}

/// A watch ended; `Error(Nil)` when it is not the feature's. The service that ended has lost
/// every trade, so the client's record, if it holds one, is freed.
pub fn watch_ended(
  trade trade: State,
  watch watch: WatchId,
  end _end: EndKind,
) -> Result(#(State, List(Effect)), Nil) {
  use <- bool.guard(watch != trades_watch || trade.watched == None, Error(Nil))
  Ok(#(State(..trade, watched: None, held: None), freed(trade, DbFailed)))
}

/// The character left the world: its client's record is freed and the service told.
pub fn left(trade trade: State) -> #(State, List(Effect)) {
  let told = case trade.watched {
    Some(connection) -> [
      tell_trades(connection, Leave),
      Shell(Unwatch(watch: trades_watch)),
    ]
    None -> []
  }
  #(
    State(..trade, watched: None, held: None),
    list.append(freed(trade, PlayerLoggedOut), told),
  )
}

/// The 0x196 that frees the client's record, when it holds one.
fn freed(trade: State, result: TradeResult) -> List(Effect) {
  case trade.held {
    Some(_) -> [result_frame(result, True)]
    None -> []
  }
}

/// The feature watching the service for `connection`, with the watch to open.
fn watching(trade: State, connection: ConnectionId) -> #(State, List(Effect)) {
  case trade.watched {
    Some(_) -> #(trade, [])
    None -> #(State(..trade, watched: Some(connection)), [
      Shell(Watch(watch: trades_watch, target: step.Trades)),
    ])
  }
}

fn tell_trades(connection: ConnectionId, command: Command) -> Effect {
  Shell(TellTrades(watch: trades_watch, message: Message(connection:, command:)))
}

fn result_frame(result: TradeResult, ended: Bool) -> Effect {
  written(
    trade_result.message_id,
    ResultMessage(result: trades_rule.code(result:), ended: case ended {
      True -> 1
      False -> 0
    }),
    trade_result.encode,
  )
}

fn written(
  message_id: Int,
  message: a,
  encode: fn(a) -> Result(BitArray, bit_stream.EncodeError),
) -> Effect {
  Send(frame.of_message(message_id:, message:, encode:))
}
