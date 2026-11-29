//// The character's rule on the game connection (genesis_prime/game/character_rule): the host
//// steps the rule on the character the player holds and carries out what it decided, in the
//// order made. While the character is part of the connection's own process a message for the
//// unit is taken at once and the unit's answer is taken before the next output or input.
////
//// ```
//// message ─▶ character_rule.step(entered.character, rules, now, message) ─▶ outs, in order
////   Log                 ─▶ a log line
////   ToLink(m)           ─▶ the link rule takes it at once; its writes follow the effects before it
////   ToUnit(Copy)        ─▶ genesis_prime/game/connection/copy (the unit writes it) ─▶ the unit's
////                          `Applied` is the next message, taken before the rest of the outs
////   ToUnit(ReportNow)   ─▶ the unit's report (genesis_prime/game/connection/report) ─▶ `Reported`
////   ToUnit(Release)     ─▶ the unit tells its map the unit used is out of sight
////   Draw(n)             ─▶ n bytes of the connection's stream ─▶ `Drawn`, which ends the step
////   Ask(request, kind)  ─▶ the connection waits for the answer (status TurningIn, SavingPlace)
////   SaveDone, Ends, StopsWaiting ─▶ what an ended ask leaves to its caller
//// ```
////
//// - **A copy the unit cannot take ends the connection with the player as it was**: the result
////   of the step is discarded (the bases of a level the tables lack, which ended the connection
////   before the experience changed).
//// - **The unit-first hop of a client intent** (`client`): the unit reads the facts at the moment
////   it takes the intent and forwards it with them.

import genesis_prime/character/message as character_message
import genesis_prime/client_connection.{type Handled, Continue, Done}
import genesis_prime/connection/frame.{type Frame}
import genesis_prime/game/character_ask
import genesis_prime/game/character_rule.{
  Ask, Draw, Ends, Log, MovesQuestDeadline, SaveDone, StartsQuestResetTimer,
  StartsSaveTimer, StopsWaiting, ToLink, ToUnit, WaitsForTheStop,
}
import genesis_prime/game/connection/copy as connection_copy
import genesis_prime/game/connection/report as connection_report
import genesis_prime/game/connection/state.{type Session, Session} as connection_state
import genesis_prime/game/gear
import genesis_prime/game/intent/character as intent_character
import genesis_prime/game/link as game_link
import genesis_prime/game/movement
import genesis_prime/game/world_entry
import genesis_prime/hand_off.{type Holder}
import genesis_prime/message/disconnect_reason.{LostUserServer}
import genesis_prime/shared/copy
import genesis_prime/step.{type Now, OwnEffect, StartTimer}
import genesis_prime/unit/message as unit_message
import gleam/list
import gleam/option.{None, Some}

/// A client intent the link forwarded to the unit: the unit reads the facts the character's
/// rule needs and forwards the intent with them.
pub fn client(
  session session: Session,
  now now: Now,
  message message: unit_message.Message,
) -> Handled(Session) {
  case message, connection_state.entered_of(session.status) {
    unit_message.Client(seq:, intent:), Some(entered) ->
      forwarded(session:, now:, entered:, seq:, intent:)
    unit_message.Copy(..), _
    | unit_message.ReportNow(..), _
    | unit_message.Release(..), _
    ->
      panic as "a copy, a report request or a release comes from the character, not the link"
    unit_message.Client(..), None ->
      panic as "the link forwarded an intent with no player in the world"
  }
}

fn forwarded(
  session session: Session,
  now now: Now,
  entered entered: world_entry.Entered,
  seq seq: Int,
  intent intent: intent_character.Intent,
) -> Handled(Session) {
  taken(
    session:,
    now:,
    message: character_message.Forwarded(
      seq:,
      intent:,
      facts: connection_state.facts_of(entered:, now:),
    ),
  )
}

/// A message for the character, stepped on the character of the player in the world and carried
/// out.
pub fn taken(
  session session: Session,
  now now: Now,
  message message: character_message.Message,
) -> Handled(Session) {
  taken_from(session:, original: session, now:, message:)
}

/// A message for the character, stepped on the player the session holds; `original` is the
/// session as the step began, whose status an end of the connection keeps.
fn taken_from(
  session session: Session,
  original original: Session,
  now now: Now,
  message message: character_message.Message,
) -> Handled(Session) {
  case
    connection_state.entered_of(session.status),
    connection_state.holder_of(session.status)
  {
    Some(entered), Some(holder) -> {
      let #(state, outs) =
        character_rule.step(
          state: entered.character,
          rules: connection_state.character_rules(session:, holder:, entered:),
          now:,
          message:,
        )
      carried_out(
        session: connection_state.with_entered(session:, change: fn(entered) {
          world_entry.Entered(..entered, character: state)
        }),
        original:,
        now:,
        outs:,
        written: [],
      )
    }
    Some(_), None | None, Some(_) | None, None -> Continue(session, [])
  }
}

/// The ask the character had out ended with `outcome`.
pub fn answered(
  session session: Session,
  now now: Now,
  outcome outcome: step.Outcome(client_connection.Answer),
) -> Handled(Session) {
  // The player is in the world while the character takes the answer, so what the answer changes
  // reaches the session (`with_entered` leaves an ask's status as it is); an end of the
  // connection keeps the status of the ask, which saves nothing more.
  let in_world = case
    connection_state.holder_of(session.status),
    connection_state.entered_of(session.status)
  {
    Some(holder), Some(entered) ->
      Session(..session, status: connection_state.InWorld(holder:, entered:))
    _, _ -> session
  }
  taken_from(
    session: in_world,
    original: session,
    now:,
    message: character_message.Answered(outcome: case outcome {
      step.Answer(client_connection.FromStore(answer)) ->
        character_ask.Answered(answer:)
      step.Answer(client_connection.FromHandOff(..))
      | step.Answer(client_connection.FromSessions(..))
      | step.Answer(client_connection.FromMap(..)) -> character_ask.Misdirected
      step.NotRunning -> character_ask.NotRunning
      step.NoAnswerInTime -> character_ask.NoAnswerInTime
      step.EndedBeforeAnswer -> character_ask.EndedBeforeAnswer
      step.StoppedWaiting -> character_ask.StoppedWaiting
    }),
  )
}

fn carried_out(
  session session: Session,
  original original: Session,
  now now: Now,
  outs outs: List(character_rule.Out),
  written written: List(
    step.Effect(step.ConnectionEffect(client_connection.Request)),
  ),
) -> Handled(Session) {
  case outs {
    [] -> Continue(session, written)
    [Log(level:, text:), ..rest] ->
      carried_out(
        session:,
        original:,
        now:,
        outs: rest,
        written: list.append(written, [
          connection_state.log(session:, level:, text:),
        ]),
      )
    [ToLink(message:), ..rest] -> {
      // The link takes it at once, after the effects before it, as the host delivers every
      // message in the order made: its writes stay in order with the unit's and the host's.
      let #(linking, linked) =
        game_link.step(session.linking, now, game_link.CharacterSent(message:))
      let effects =
        list.map(linked, fn(out) {
          case out {
            game_link.Do(effect:) -> effect
            game_link.Log(level:, text:) ->
              connection_state.log(session:, level:, text:)
            game_link.Unhandled(..)
            | game_link.Ask(..)
            | game_link.ToCharacter(..)
            | game_link.ToUnit(..) ->
              panic as "the link did more than write for a message of the character"
          }
        })
      carried_out(
        session: Session(..session, linking:),
        original:,
        now:,
        outs: rest,
        written: list.append(written, effects),
      )
    }
    [ToUnit(unit_message.Copy(revision:, change:, before:)), ..rest] -> {
      case connection_state.entered_of(session.status) {
        None -> panic as "a copy is sent to the unit of the player in the world"
        Some(entered) ->
          copied(
            session:,
            original:,
            now:,
            entered:,
            revision:,
            change:,
            before:,
            rest:,
            written:,
          )
      }
    }
    [ToUnit(unit_message.ReportNow(request:)), ..rest] ->
      case connection_state.entered_of(session.status) {
        None ->
          panic as "a report is asked of the unit of the player in the world"
        Some(entered) -> {
          let #(session, reported) =
            connection_report.taken(session:, entered:, request:)
          after_nested(
            nested: taken(session:, now:, message: reported),
            original:,
            now:,
            rest:,
            written:,
          )
        }
      }
    [ToUnit(unit_message.Release(unit_id:)), ..rest] ->
      case connection_state.entered_of(session.status) {
        None -> panic as "a unit is released for the player in the world"
        Some(entered) ->
          carried_out(
            session:,
            original:,
            now:,
            outs: rest,
            written: list.append(written, [
              connection_state.tells_the_map(
                entered:,
                request: client_connection.TellReleased(unit_id:),
              ),
            ]),
          )
      }
    [ToUnit(unit_message.Client(..)), ..] ->
      panic as "the character does not send the unit a client intent"
    [Draw(count:), ..rest] ->
      case rest {
        [_, ..] -> panic as "the character decided outputs after its draw"
        [] -> {
          let #(link, entropy) = client_connection.draw(session.link, count)
          after_nested(
            nested: taken(
              session: Session(..session, link:),
              now:,
              message: character_message.Drawn(entropy:),
            ),
            original:,
            now:,
            rest: [],
            written:,
          )
        }
      }
    [Ask(request:, kind:), ..rest] ->
      case rest, connection_state.holder_of(session.status) {
        [_, ..], _ -> panic as "the character decided outputs after its ask"
        [], None ->
          panic as "the character asks while the player is in the world"
        [], Some(holder) ->
          case connection_state.entered_of(session.status) {
            None ->
              panic as "the character asks while the player is in the world"
            Some(entered) ->
              connection_state.asking_character(
                session:,
                now:,
                holder:,
                entered:,
                request:,
                kind:,
                before: written,
                within_ms: session.settings.ask_deadline_ms,
              )
          }
      }
    [SaveDone(..), ..rest] ->
      // What follows a save is its caller's: the status says which ask ended.
      case rest {
        [_, ..] -> panic as "the character decided outputs after its save ended"
        [] -> Continue(session, written)
      }
    [Ends(text:), ..rest] ->
      case rest {
        [_, ..] ->
          panic as "the character decided outputs after it ended the connection"
        [] ->
          connection_state.told(
            session: Session(..session, status: original.status),
            now:,
            reason: LostUserServer,
            level: step.LogError,
            text:,
          )
          |> with_written(written:)
      }
    [StopsWaiting, ..rest] ->
      case rest {
        [_, ..] ->
          panic as "the character decided outputs after the server began stopping"
        [] ->
          connection_state.stopped(
            Session(..session, status: original.status),
            now,
          )
          |> with_written(written:)
      }
    [WaitsForTheStop, ..rest] ->
      case rest {
        [_, ..] ->
          panic as "the character decided outputs after the server began stopping"
        [] -> Done(session, written)
      }
    [StartsSaveTimer, ..rest] ->
      carried_out(
        session:,
        original:,
        now:,
        outs: rest,
        written: list.append(written, [
          OwnEffect(StartTimer(
            timer: connection_state.save_timer,
            after_ms: movement.save_period_ms,
          )),
        ]),
      )
    [StartsQuestResetTimer(after_ms:), ..rest] ->
      carried_out(
        session:,
        original:,
        now:,
        outs: rest,
        written: list.append(written, [
          OwnEffect(StartTimer(
            timer: connection_state.quest_reset_timer,
            after_ms:,
          )),
        ]),
      )
    [MovesQuestDeadline(move:), ..rest] ->
      carried_out(
        session:,
        original:,
        now:,
        outs: rest,
        written: list.append(written, [
          connection_state.deadline_timer_move(
            connection_state.quest_deadline_timer,
            move,
          ),
        ]),
      )
  }
}

/// A handled step with the effects `written` before it.
fn with_written(
  handled handled: Handled(Session),
  written written: List(
    step.Effect(step.ConnectionEffect(client_connection.Request)),
  ),
) -> Handled(Session) {
  case handled {
    Continue(session, effects) ->
      Continue(session, list.append(written, effects))
    client_connection.Asking(session, effects, ask) ->
      client_connection.Asking(session, list.append(written, effects), ask)
    Done(session, effects) -> Done(session, list.append(written, effects))
  }
}

/// A message the character took in the middle of carrying out its outs (the unit's report, its
/// entropy): what it answered is carried out before the outs that follow. An ask, or the end of
/// the connection, ends the step and nothing may follow it.
fn after_nested(
  nested nested: Handled(Session),
  original original: Session,
  now now: Now,
  rest rest: List(character_rule.Out),
  written written: List(
    step.Effect(step.ConnectionEffect(client_connection.Request)),
  ),
) -> Handled(Session) {
  case nested {
    Continue(session, answered) ->
      carried_out(
        session:,
        original:,
        now:,
        outs: rest,
        written: list.append(written, answered),
      )
    client_connection.Asking(..) | Done(..) ->
      case rest {
        [] -> with_written(handled: nested, written:)
        [_, ..] ->
          panic as "the character decided outputs after a step that asks or ends"
      }
  }
}

fn copied(
  session session: Session,
  original original: Session,
  now now: Now,
  entered entered: world_entry.Entered,
  revision revision: Int,
  change change: copy.Change,
  before before: List(Frame),
  rest rest: List(character_rule.Out),
  written written: List(
    step.Effect(step.ConnectionEffect(client_connection.Request)),
  ),
) -> Handled(Session) {
  case
    connection_copy.applied(
      session:,
      now:,
      entered:,
      revision:,
      change:,
      before:,
    )
  {
    Error(error) ->
      connection_state.end_for(
        session: original,
        now:,
        text: gear.describe(error:),
      )
    Ok(#(session, effects)) ->
      case
        taken(
          session:,
          now:,
          message: character_message.Applied(
            from: entered.address,
            kind: copy.kind_of(change:),
            revision:,
          ),
        )
      {
        Continue(session, answered) ->
          carried_out(
            session:,
            original:,
            now:,
            outs: rest,
            written: list.flatten([written, effects, answered]),
          )
        client_connection.Asking(..) | client_connection.Done(..) ->
          panic as "the character asked or ended the connection on an Applied"
      }
  }
}

/// What the unit left for the character during the step (`Session.to_character`), taken now,
/// oldest first, after the step's own effects. An event never asks or ends the connection.
pub fn delivered(
  handled handled: Handled(Session),
  now now: Now,
) -> Handled(Session) {
  case handled {
    Continue(session, effects) ->
      case session.to_character {
        [] -> handled
        [message, ..rest] ->
          case
            taken(
              session: Session(..session, to_character: rest),
              now:,
              message:,
            )
          {
            Continue(session, more) ->
              delivered(
                handled: Continue(session, list.append(effects, more)),
                now:,
              )
            client_connection.Asking(..) | Done(..) ->
              panic as "an event of the unit asked or ended the connection"
          }
      }
    client_connection.Asking(..) | Done(..) -> handled
  }
}

/// The store's answer to the turn-in the client asked or the server completed: the character
/// takes it by its ask table (a store that could not answer ends the connection with reason 8,
/// and the turn-in saves nothing more), and the player is in the world again with what the
/// answer left.
pub fn turned_in(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  outcome outcome: step.Outcome(client_connection.Answer),
) -> Handled(Session) {
  case answered(session:, now:, outcome:) {
    Continue(session, effects) ->
      case connection_state.entered_of(session.status) {
        Some(entered) ->
          Continue(
            Session(
              ..session,
              status: connection_state.InWorld(holder:, entered:),
            ),
            effects,
          )
        None ->
          panic as "the player is in the world while its turn-in is answered"
      }
    client_connection.Asking(..) as ended | Done(..) as ended -> ended
  }
}

/// What the end of an input leaves for the character to complete: the next quest the server owes
/// the player is taken (`character_rule` `Completing`), only when the input goes on with the
/// player in the world, and carried out after the input's effects. The facts are built only when
/// a quest is owed.
pub fn completing(
  handled handled: Handled(Session),
  now now: Now,
) -> Handled(Session) {
  case handled {
    Continue(session, effects) ->
      case connection_state.standing(session) {
        connection_state.Present(entered:, ..) ->
          case entered.character.completing {
            [] -> handled
            [_, ..] ->
              taken(
                session:,
                now:,
                message: character_message.Completing(
                  facts: connection_state.facts_of(entered:, now:),
                ),
              )
              |> with_written(written: effects)
          }
        connection_state.NoPlayer | connection_state.Busy(..) -> handled
      }
    client_connection.Asking(..) | Done(..) -> handled
  }
}
