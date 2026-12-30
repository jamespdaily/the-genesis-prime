//// What the unit does with what another process sent to it (`StaySent`): the map's notices, a
//// peer's news and moves, a relayed line of local chat, a creature's fight and a strike's
//// answer, another player's tell and a kill's credit. One row for each kind.
////
//// ```
//// StaySent(sent) at Unit(address) ─▶ the unit takes it by the kind of `sent`
////   SentByMap     ─▶ viewers.map_sent        ─▶ the picture, the viewers, the map's tells
////   SentByPeer    ─▶ viewers.viewer_takes    ─▶ a 0x262, 0x355 or the news of a shown unit
////   SentByMove    ─▶ viewers.move_sent       ─▶ a 0x638 for a shown unit
////   SentByLine    ─▶ chat_frame.said_frame         ─▶ a 0x1c8
////   SentByFoe     ─▶ life.foe_taken          ─▶ the fight, a death
////   SentByTarget  ─▶ casting.target_taken    ─▶ a strike's answer
////   SentByPlayer  ─▶ landing.struck | life.struck | casting.foe_taken | landing.changed
////                  | casting.player_taken | casting.ally_event_taken
////   SentByKill    ─▶ ToCharacter(Event(Killed(credit)))
////   SentByGather  ─▶ ToCharacter(Event(Gathered(gathered)))
////   SentByPushOff ─▶ casting.pushed_off_taken ─▶ the nodes of the replaced casts end
////   SentByTrader  ─▶ ToCharacter(Event(TradeTold(tell)), the facts of now)
//// ```
////
//// - **A send names the unit it was sent to**, and the unit takes it only when that is its
////   own address. The unit registry delivers only to that unit, so the check holds as a guard;
////   a send to an earlier unit of the connection finds no process and never gets here.
//// - **A kill's credit is the character's**: the unit tells it the kill with the facts it reads
////   now, and the character decides the experience and the objectives it counts.

import genesis_prime/character/message as character_message
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/step/step.{type Now}
import genesis_prime/shared/chat/chat_frame
import genesis_prime/shared/chat/chat_tell
import genesis_prime/unit/exchange.{type StaySent}
import genesis_prime/unit/life/landing as connection_landing
import genesis_prime/unit/life/life as connection_life
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/sight/viewers as connection_viewers
import genesis_prime/unit/spell/casting as connection_casting
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings.{type UnitSettings}
import gleam/bool
import gleam/option.{None, Some}

/// The unit after `sent`, which was sent to `address`, and what it does. A send to any other
/// address changes nothing.
pub fn taken(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  address address: UnitAddress,
  sent sent: StaySent,
) -> #(unit_state.State, List(Out)) {
  use <- bool.guard(when: entered.address != address, return: #(entered, []))
  case sent {
    exchange.SentByMap(notice:) ->
      connection_viewers.map_sent(entered:, unit_settings:, now:, notice:)
    exchange.SentByPeer(news:) ->
      connection_viewers.viewer_takes(entered:, unit_settings:, now:, news:)
    exchange.SentByMove(move:) ->
      connection_viewers.move_sent(entered:, unit_settings:, now:, move:)
    exchange.SentByLine(said:) -> #(entered, line_written(entered:, said:))
    exchange.SentByFoe(fight:) ->
      connection_life.foe_taken(entered:, unit_settings:, now:, fight:)
    exchange.SentByTarget(answered:) ->
      connection_casting.target_taken(entered:, unit_settings:, now:, answered:)
    exchange.SentByPlayer(tell:) ->
      case tell {
        exchange.Strike(strike:) ->
          connection_landing.struck(entered:, unit_settings:, now:, strike:)
        exchange.FoeStrike(tell:) ->
          connection_life.struck(entered:, unit_settings:, now:, tell:)
        exchange.FoeAnswer(answered:) ->
          connection_casting.foe_taken(
            entered:,
            unit_settings:,
            now:,
            answered:,
          )
        exchange.Change(change:) ->
          connection_landing.changed(entered:, unit_settings:, now:, change:)
        exchange.Answer(answered:) ->
          connection_casting.player_taken(
            entered:,
            unit_settings:,
            now:,
            answered:,
          )
        exchange.Event(event:) ->
          connection_casting.ally_event_taken(
            entered:,
            unit_settings:,
            now:,
            event:,
          )
      }
    exchange.SentByPushOff(pushed:) ->
      connection_casting.pushed_off_taken(
        entered:,
        unit_settings:,
        now:,
        pushed:,
      )
    exchange.SentByTrader(tell:) -> #(entered, [
      out.ToCharacter(message: character_message.Event(
        from: entered.address,
        facts: unit_state.facts_of(entered:, now:),
        event: character_message.TradeTold(tell:),
      )),
    ])
    exchange.SentByKill(credit:) -> #(entered, [
      out.ToCharacter(message: character_message.Event(
        from: entered.address,
        facts: unit_state.event_facts_of(
          entered:,
          tables: unit_settings.tables,
          now:,
        ),
        event: character_message.Killed(credit:),
      )),
    ])
    exchange.SentByGather(gathered:) -> #(entered, [
      out.ToCharacter(message: character_message.Event(
        from: entered.address,
        facts: unit_state.event_facts_of(
          entered:,
          tables: unit_settings.tables,
          now:,
        ),
        event: character_message.Gathered(gathered:),
      )),
    ])
  }
}

/// The 0x1c8 of a line of local chat the map relayed, written when the line is for this unit's
/// run (genesis_prime/shared/chat/chat_frame `said_frame`).
fn line_written(
  entered entered: unit_state.State,
  said said: chat_tell.Said,
) -> List(Out) {
  case
    chat_frame.said_frame(
      own_faction_id: entered.identity.faction_id,
      map: entered.map,
      incarnation: entered.incarnation,
      said:,
    )
  {
    Some(frame) -> [out.Write(frame)]
    None -> []
  }
}
