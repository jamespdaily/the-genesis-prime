//// What the unit tells the character about the quests, on the game connection: a use of a
//// creature or object, a cast that counts, a cast's quest advances, a position or zone
//// that changed, and what the player holds changing (genesis_prime/game/character_rule decides
//// each: the objectives, their frames, the buttons, the deadline timer, the copy of the quests
//// the unit reads, the units taken out of sight).
////
//// ```
//// use        ─▶ departures.landing on the unit's copy of the quests (before the count)
////               ─▶ Event(Counted(Used)) ─▶ then, with a landing: `Entered.departing` and the 0 ms timer
//// cast, talk ─▶ Event(Counted) | Event(Advanced)
//// held       ─▶ HeldChanged            (a pickup, a purchase, a sale: until 7b1)
//// ```
////
//// - **The facts an event carries** are the unit's life and place, and its units only when the
////   player's quests count them (`connection_state.event_facts_of`).
//// - **An event never asks or ends the connection**: only a kill's level can (and the kill is
////   taken in `connection`); `Completing` is the one that asks, at the end of each input.

import genesis_prime/character/message as character_message
import genesis_prime/client_connection.{type Request, Continue}
import genesis_prime/game/connection/character as connection_character
import genesis_prime/game/connection/state.{type Session} as connection_state
import genesis_prime/game/departures
import genesis_prime/game/objective
import genesis_prime/game/quest_advance
import genesis_prime/game/target_group
import genesis_prime/game/world_entry
import genesis_prime/step.{
  type ConnectionEffect, type Effect, type Now, OwnEffect, StartTimer,
}
import gleam/list
import gleam/option.{type Option, None, Some}

/// The session and what is written after the player's yes finished a cast that used the unit
/// `target`: the use, `event` of `objective.Used`, is counted, and when the unit is a departures
/// terminal whose landing the player's log still opens (`departures.landing`, asked before the
/// count, which can finish the quest), the landing is kept in `Entered.departing` and the 0 ms
/// timer that starts the move is asked for (`connection/departures.due`). A use `by_item`
/// counts for no objective that waits for the creature's own activate cast
/// (`objective.Used`). A player not in the world counts nothing.
pub fn used(
  session session: Session,
  now now: Now,
  target target: target_group.Unit,
  event event: objective.Event,
) -> #(Session, List(Effect(ConnectionEffect(Request)))) {
  let landing = case connection_state.entered_of(session.status) {
    None -> Error(departures.NotATerminal)
    Some(entered) ->
      departures.landing(
        tables: session.settings.tables,
        quests: entered.copies.quests.view,
        creature_id: target.creature_id,
      )
  }
  let #(session, written) = counted(session:, now:, event:)
  case landing {
    Ok(place) -> #(
      connection_state.with_entered(session:, change: fn(entered) {
        world_entry.Entered(..entered, departing: Some(place))
      }),
      list.append(written, [
        OwnEffect(StartTimer(timer: departures.timer, after_ms: 0)),
      ]),
    )
    Error(departures.NotATerminal) | Error(departures.TravelClosed) -> #(
      session,
      written,
    )
  }
}

/// The session and what is written after the player did this to a creature, and then after
/// what that opened is counted as well. A connection with no player in the world counts nothing.
pub fn counted(
  session session: Session,
  now now: Now,
  event event: objective.Event,
) -> #(Session, List(Effect(ConnectionEffect(Request)))) {
  told(session:, now:, event: character_message.Counted(event:))
}

/// The session and what is written after a cast's QuestAdvanceObjective rows advanced the
/// player's objectives (genesis_prime/game/quest_advance), `with` the event of the cast's own
/// use or cast when it made one, and then after what that opened is counted as well.
pub fn advanced(
  session session: Session,
  now now: Now,
  advances advances: List(quest_advance.Advance),
  with with: Option(objective.Event),
) -> #(Session, List(Effect(ConnectionEffect(Request)))) {
  told(session:, now:, event: character_message.Advanced(advances:, with:))
}

/// The session and what is written after what the player holds changed (a pickup, a drop, a
/// purchase, a sale) or a quest was taken: what that opens is counted.
pub fn settled(
  session session: Session,
  now now: Now,
) -> #(Session, List(Effect(ConnectionEffect(Request)))) {
  case connection_state.entered_of(session.status) {
    None -> #(session, [])
    Some(entered) ->
      handled(handled: connection_character.taken(
        session:,
        now:,
        message: character_message.HeldChanged(
          facts: connection_state.event_facts_of(session:, entered:, now:),
        ),
      ))
  }
}

/// The unit's event, taken by the character with the facts the unit reads now.
fn told(
  session session: Session,
  now now: Now,
  event event: character_message.Event,
) -> #(Session, List(Effect(ConnectionEffect(Request)))) {
  case connection_state.entered_of(session.status) {
    None -> #(session, [])
    Some(entered) ->
      handled(handled: connection_character.taken(
        session:,
        now:,
        message: character_message.Event(
          from: entered.address,
          facts: connection_state.event_facts_of(session:, entered:, now:),
          event:,
        ),
      ))
  }
}

fn handled(
  handled handled: client_connection.Handled(Session),
) -> #(Session, List(Effect(ConnectionEffect(Request)))) {
  case handled {
    Continue(session, effects) -> #(session, effects)
    client_connection.Asking(..) | client_connection.Done(..) ->
      panic as "an event of the unit asked or ended the connection: only the end of an input asks"
  }
}
