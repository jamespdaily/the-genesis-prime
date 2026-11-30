//// Which message a `Tell` effect's request becomes, for the process the directory
//// sends it to: a map's message, a connection's message, or the tell a relayed
//// landing is delivered as (genesis_prime/server holds the directory; the game's
//// connection host sends its map tells the same way).

import genesis_prime/connection/exchange.{
  AskGame, AskHandOff, AskSessions, AskStore,
} as _
import genesis_prime/map/message as map_message
import genesis_prime/step.{type Address}
import genesis_prime/unit/exchange.{
  type Message, type PlayerTell, type Request, Answer, AskMap, AskMapRun, Change,
  Event, ForUnit, SentByChat, SentByMove, Strike, TellBroadcast, TellChat,
  TellCreature, TellLanding, TellLifeChanged, TellMove, TellMoved, TellReady,
  TellReleased, TellSay, TellSnapshot, TellStealthChanged, TellVisibilityChanged,
}

/// The message a map takes a `Tell` effect's request as, or `Error(Nil)` for a request that is
/// no tell of a map: an ask, or a tell to a connection.
pub fn told_to_the_map(
  request request: Request,
) -> Result(map_message.Message, Nil) {
  case request {
    AskGame(TellMoved(unit:, place:, seq:)) ->
      Ok(map_message.Moved(unit:, place:, seq:))
    AskGame(TellReady(unit:, seq:)) -> Ok(map_message.Ready(unit:, seq:))
    AskGame(TellStealthChanged(unit:, stealthed:)) ->
      Ok(map_message.StealthChanged(unit:, stealthed:))
    AskGame(TellVisibilityChanged(unit:, hidden:)) ->
      Ok(map_message.VisibilityChanged(unit:, hidden:))
    AskGame(TellLifeChanged(unit:, alive:)) ->
      Ok(map_message.LifeChanged(unit:, alive:))
    AskGame(TellReleased(unit_id:)) -> Ok(map_message.Released(unit_id:))
    AskGame(TellCreature(from:, unit_id:, life:, payload:)) ->
      Ok(map_message.TellCreature(from:, unit_id:, life:, payload:))
    AskGame(TellBroadcast(unit:, news:)) ->
      Ok(map_message.PlayerBroadcast(from: unit, news:))
    AskGame(TellSnapshot(unit:, viewer:, generation:, burst:)) ->
      Ok(map_message.PlayerSnapshot(by: unit, viewer:, generation:, burst:))
    AskGame(TellLanding(unit:, to:, landing:)) ->
      Ok(map_message.TellLanding(from: unit, to:, landing:))
    AskGame(TellSay(unit:, said:)) -> Ok(map_message.Say(from: unit, said:))
    AskGame(TellMove(..))
    | AskGame(TellChat(..))
    | AskStore(..)
    | AskHandOff(..)
    | AskSessions(..)
    | AskGame(AskMap(..))
    | AskGame(AskMapRun(..)) -> Error(Nil)
  }
}

/// The message a connection takes a `Tell` effect's request as, told to the address `to`,
/// or `Error(Nil)` for a request that is no tell to a connection: an ask, a tell to a map,
/// or a move told to anything but the viewer's `Unit`.
pub fn told_to_a_connection(
  to to: Address,
  request request: Request,
) -> Result(Message, Nil) {
  case request, to {
    AskGame(TellMove(move:)), step.Unit(address:) ->
      Ok(ForUnit(address:, sent: SentByMove(move:)))
    AskGame(TellMove(..)), _ -> Error(Nil)
    AskGame(TellChat(tell:)), _ -> Ok(SentByChat(tell:))
    AskGame(TellMoved(..)), _
    | AskGame(TellReady(..)), _
    | AskGame(TellStealthChanged(..)), _
    | AskGame(TellLifeChanged(..)), _
    | AskGame(TellVisibilityChanged(..)), _
    | AskGame(TellReleased(..)), _
    | AskGame(TellCreature(..)), _
    | AskGame(TellBroadcast(..)), _
    | AskGame(TellSnapshot(..)), _
    | AskGame(TellLanding(..)), _
    | AskGame(TellSay(..)), _
    | AskStore(..), _
    | AskHandOff(..), _
    | AskSessions(..), _
    | AskGame(AskMap(..)), _
    | AskGame(AskMapRun(..)), _
    -> Error(Nil)
  }
}

/// The tell a landing is delivered to the told player's connection as, when the map relays
/// it (`Relayed(Landed)`).
pub fn player_tell_of(landing landing: map_message.Landing) -> PlayerTell {
  case landing {
    map_message.HealStrike(strike:) -> Strike(strike:)
    map_message.HealAnswer(answered:) -> Answer(answered:)
    map_message.ChangeStart(change:)
    | map_message.ChangeEnd(change:)
    | map_message.CastWent(change:) -> Change(change:)
    map_message.AllyEvent(event:) -> Event(event:)
  }
}
