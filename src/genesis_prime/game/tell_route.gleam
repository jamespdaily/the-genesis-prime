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
  TellReleased, TellSay, TellSnapshot, TellStealthChanged, TellUnit,
  TellVisibilityChanged,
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
    | AskGame(TellUnit(..)), _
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
