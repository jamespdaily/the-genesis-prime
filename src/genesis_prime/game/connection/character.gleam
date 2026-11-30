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
////   ToUnit(Begin)       ─▶ the unit writes its entry burst (genesis_prime/unit/entry `begin`) and the
////                          standing spells start, before the outs that follow
////   MovesItemExpiry     ─▶ the item expiry timer started or cancelled
////   Breaks              ─▶ the connection ends with the error line and nothing written to the client
////   Draw(n)             ─▶ n bytes of the connection's stream ─▶ `Drawn`, which ends the step
////   Ask(request, kind)  ─▶ the connection waits for the answer (a status for the kind: TurningIn, SavingPlace, MovingItem, Buying, Selling, Granting, Spending)
////   AskMap(message, kind) ─▶ the connection waits for the map's answer (Summoning, LeavingMap)
////   ToUnit(Leave)       ─▶ the unit's casts and strikes leave (`unit_host.left`) and the
////                          watch on the map is dropped
////   CancelsStayTimers   ─▶ the character's four timers cancelled
////   Joins(place, ..)    ─▶ handed back (`connection_chat.Rejoin`) for the world module to join
////   SaveDone, Ends, StopsWaiting ─▶ what an ended ask leaves to its caller
//// ```
////
//// - **The chat's outs** are carried out as the entry's and the camp's chat effects are
////   (genesis_prime/game/connection/chat): a line for the map is the unit's `Say`, a command
////   is handed back (`chatted`) because the commands' module imports this one.
//// - **A copy the unit cannot take ends the connection with the player as it was**: the result
////   of the step is discarded (the bases of a level the tables lack, which ended the connection
////   before the experience changed).
//// - **The unit-first hop of a client intent** (`client`): the unit reads the facts at the moment
////   it takes the intent and forwards it with them.
//// - **What the unit tells the character is taken at once** where the host above the unit's rule
////   steps it (`unit_taken`, `unit_after`): each `ToCharacter` out is delivered in its place among
////   the unit's writes, as the unit's frames and the character's answer were ordered.

import genesis_prime/character/message as character_message
import genesis_prime/client_connection
import genesis_prime/connection/exchange.{Continue, Done} as connection_exchange
import genesis_prime/game/character
import genesis_prime/game/character_ask
import genesis_prime/game/character_rule.{
  Ask, Draw, Ends, Log, MovesQuestDeadline, SaveDone, StartsQuestResetTimer,
  StartsSaveTimer, StopsWaiting, ToLink, ToUnit, WaitsForTheStop,
}
import genesis_prime/game/chat
import genesis_prime/game/connection/casting as connection_casting
import genesis_prime/game/connection/chat as connection_chat
import genesis_prime/game/connection/state.{type Session, Session} as connection_state
import genesis_prime/game/connection/unit_host
import genesis_prime/game/link as game_link
import genesis_prime/link/message as link_message
import genesis_prime/message/disconnect_reason.{LostUserServer}
import genesis_prime/shared/chat_tell
import genesis_prime/shared/place_save
import genesis_prime/step.{type Now, type WatchId, OwnEffect, StartTimer}
import genesis_prime/unit/exchange.{type Handled}
import genesis_prime/unit/mail as unit_mail
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/out as unit_out
import genesis_prime/unit/rules.{type UnitRules}
import genesis_prime/unit/stage
import gleam/list
import gleam/option.{None, Some}

/// A client intent the link forwarded to the unit: the unit reads the facts the character's
/// rule needs and forwards the intent with them.
pub fn client(
  session session: Session,
  now now: Now,
  message message: unit_message.LinkMessage,
) -> Handled(Session) {
  case message, connection_state.entered_of(session.status) {
    unit_message.Client(..), Some(entered) -> {
      let #(unit, outs) =
        unit_host.take(
          state: entered,
          rules: unit_host.rules(session:),
          now:,
          input: unit_message.FromLink(message:),
        )
      delivering(
        session: connection_state.with_entered(session:, change: fn(_) { unit }),
        now:,
        unit:,
        outs:,
      )
    }
    unit_message.Client(..), None ->
      panic as "the link forwarded an intent with no player in the world"
  }
}

/// The unit the session holds in the world stepped by `leaf` (a rule of the unit's core that
/// takes the unit and what it reads), the unit it leaves kept, and each out carried out in
/// order, a `ToCharacter` taken by the character at its place. With no unit the client holds
/// in the world nothing is done.
pub fn unit_taken(
  session session: Session,
  now now: Now,
  leaf leaf: fn(unit_host.Unit, UnitRules) ->
    #(unit_host.Unit, List(unit_out.Out)),
) -> Handled(Session) {
  case connection_state.held_in_the_world(session) {
    None -> Continue(session, [])
    Some(#(_, entered)) -> {
      let #(unit, outs) = leaf(entered, unit_host.rules(session:))
      delivering(
        session: connection_state.with_entered(session:, change: fn(_) { unit }),
        now:,
        unit:,
        outs:,
      )
    }
  }
}

/// The unit the session holds in the world stepped by the taker on `input`
/// (genesis_prime/unit/take), as `unit_taken` steps it.
pub fn unit_input(
  session session: Session,
  now now: Now,
  input input: unit_message.Input,
) -> Handled(Session) {
  unit_taken(session:, now:, leaf: fn(entered, rules) {
    unit_host.take(state: entered, rules:, now:, input:)
  })
}

/// What `unit_taken` does for a rule that cannot ask or end the connection: the session and the
/// effects.
pub fn unit_stepped(
  session session: Session,
  now now: Now,
  leaf leaf: fn(unit_host.Unit, UnitRules) ->
    #(unit_host.Unit, List(unit_out.Out)),
) -> #(Session, List(step.Effect(step.ConnectionEffect(exchange.Request)))) {
  written(handled: unit_taken(session:, now:, leaf:))
}

/// The unit `unit` the session holds in the world kept, and its `outs` carried out in order as
/// `unit_taken` carries them; for a step of the unit that cannot ask or end the connection.
pub fn unit_kept(
  session session: Session,
  now now: Now,
  unit unit: unit_host.Unit,
  outs outs: List(unit_out.Out),
) -> #(Session, List(step.Effect(step.ConnectionEffect(exchange.Request)))) {
  unit_written(
    session: connection_state.with_entered(session:, change: fn(_) { unit }),
    now:,
    unit:,
    outs:,
  )
}

/// The outs of the unit `unit`, which the session holds in any status that holds one, carried
/// out in order; for a step of the unit that cannot ask or end the connection.
pub fn unit_written(
  session session: Session,
  now now: Now,
  unit unit: unit_host.Unit,
  outs outs: List(unit_out.Out),
) -> #(Session, List(step.Effect(step.ConnectionEffect(exchange.Request)))) {
  written(handled: delivering(session:, now:, unit:, outs:))
}

/// The session with the player's standing spells started and ended to what the held AMPs and
/// the worn items want (genesis_prime/game/connection/casting `standing_changed`), and what that
/// did carried out. The unit is the one the session holds in any status that holds one; a
/// session with none has no standing spells to change.
pub fn standing_changed(
  session session: Session,
  now now: Now,
) -> #(Session, List(step.Effect(step.ConnectionEffect(exchange.Request)))) {
  case connection_state.entered_of(session.status) {
    Some(entered) -> {
      let #(unit, outs) =
        connection_casting.standing_changed(
          entered:,
          rules: unit_host.rules(session:),
          now:,
        )
      unit_kept(session:, now:, unit:, outs:)
    }
    None -> #(session, [])
  }
}

/// What an input decided, then the unit stepped by `leaf` as `unit_taken` steps it, its effects
/// after those of the input. A step that asked or ended the connection is as it was.
pub fn unit_after(
  handled handled: Handled(Session),
  now now: Now,
  leaf leaf: fn(unit_host.Unit, UnitRules) ->
    #(unit_host.Unit, List(unit_out.Out)),
) -> Handled(Session) {
  use session <- client_connection.then(handled)
  unit_taken(session:, now:, leaf:)
}

/// The unit's outs carried out in order (`unit_host.carried`), the character taking each message
/// the unit left for it at its place among them (`taken`).
fn delivering(
  session session: Session,
  now now: Now,
  unit unit: unit_host.Unit,
  outs outs: List(unit_out.Out),
) -> Handled(Session) {
  unit_host.carried(
    session:,
    now:,
    unit:,
    outs:,
    for_the_character: fn(session, message) { taken(session:, now:, message:) },
  )
}

/// What the character decided as it entered (`outs`: the unit's `Begin` and what its barrier
/// released), carried out in order with the player in the world.
pub fn entering(
  session session: Session,
  now now: Now,
  outs outs: List(character_rule.Out),
) -> Handled(Session) {
  finished(carried_out(session:, original: session, now:, outs:, written: []))
}

/// A message for the character, stepped on the character of the player in the world and carried
/// out.
pub fn taken(
  session session: Session,
  now now: Now,
  message message: character_message.Message,
) -> Handled(Session) {
  finished(step_message(session:, now:, message:))
}

/// The client's chat line or whisper, decided by the character and carried out. A command
/// line the tables allow is handed back with the session and the effects before it, for the
/// commands' module to run.
pub fn chatted(
  session session: Session,
  now now: Now,
  asked asked: chat.Asked,
) -> connection_chat.Taken {
  step_message(session:, now:, message: character_message.Chatted(asked:))
}

/// The end of a watch the character opened for a whisper, carried out; `Error(Nil)` when the
/// watch is none of the character's.
pub fn whisper_watch_ended(
  session session: Session,
  now now: Now,
  watch watch: WatchId,
) -> Result(Handled(Session), Nil) {
  case connection_state.character_of(session.status) {
    None -> Error(Nil)
    Some(character) ->
      case character_rule.watch_ended(state: character, watch:) {
        Error(Nil) -> Error(Nil)
        Ok(#(state, outs)) ->
          Ok(
            finished(
              carried_out(
                session: with_character(session:, state:),
                original: session,
                now:,
                outs:,
                written: [],
              ),
            ),
          )
      }
  }
}

/// What another player's connection told this one about chat (genesis_prime/shared/chat_tell):
/// the character takes it with the player in the world; with none, the outs of
/// `character_rule.without_player` are carried out (a whisper is answered `NotHeard`, any other
/// tell is dropped).
pub fn told(
  session session: Session,
  now now: Now,
  tell tell: chat_tell.Tell,
) -> Handled(Session) {
  case connection_state.held_in_the_world(session) {
    Some(_) -> taken(session:, now:, message: character_message.Told(tell:))
    None ->
      finished(
        carried_out(
          session:,
          original: session,
          now:,
          outs: character_rule.without_player(tell:),
          written: [],
        ),
      )
  }
}

fn finished(taken: connection_chat.Taken) -> Handled(Session) {
  case taken {
    connection_chat.Taken(handled:) -> without_settled_deadlines(handled:)
    connection_chat.Command(..) ->
      panic as "only the client's chat line can be a command"
    connection_chat.Rejoin(..) ->
      panic as "only the end of a leaving unit can start a join"
  }
}

/// The step's effects without a report deadline the same step started and cancelled: the unit is
/// part of this process and answers the pull at once, so the timer never runs.
fn without_settled_deadlines(
  handled handled: Handled(Session),
) -> Handled(Session) {
  case handled {
    Continue(session, effects) -> Continue(session, settled_out(effects:))
    connection_exchange.Asking(session, effects, ask) ->
      connection_exchange.Asking(session, settled_out(effects:), ask)
    Done(session, effects) -> Done(session, settled_out(effects:))
  }
}

fn settled_out(
  effects effects: List(step.Effect(step.ConnectionEffect(exchange.Request))),
) -> List(step.Effect(step.ConnectionEffect(exchange.Request))) {
  let kinds = list.map(effects, deadline_effect)
  let started =
    list.filter_map(kinds, fn(kind) {
      case kind {
        StartsDeadline(request:) -> Ok(request)
        CancelsDeadline(..) | NotADeadline -> Error(Nil)
      }
    })
  let settled =
    list.filter(started, fn(request) {
      list.contains(kinds, CancelsDeadline(request:))
    })
  list.filter(effects, fn(effect) {
    case deadline_effect(effect) {
      StartsDeadline(request:) | CancelsDeadline(request:) ->
        !list.contains(settled, request)
      NotADeadline -> True
    }
  })
}

/// What an effect does to a report deadline.
type DeadlineEffect {
  StartsDeadline(request: Int)
  CancelsDeadline(request: Int)
  NotADeadline
}

fn deadline_effect(
  effect effect: step.Effect(step.ConnectionEffect(exchange.Request)),
) -> DeadlineEffect {
  case effect {
    OwnEffect(StartTimer(timer:, ..)) ->
      case connection_state.report_deadline_of(timer:) {
        Ok(request) -> StartsDeadline(request:)
        Error(Nil) -> NotADeadline
      }
    OwnEffect(step.CancelTimer(timer:)) ->
      case connection_state.report_deadline_of(timer:) {
        Ok(request) -> CancelsDeadline(request:)
        Error(Nil) -> NotADeadline
      }
    OwnEffect(step.Write(..))
    | OwnEffect(step.Tell(..))
    | OwnEffect(step.TellWatched(..))
    | OwnEffect(step.JoinGroup(..))
    | OwnEffect(step.LeaveGroup(..))
    | step.Watch(..)
    | step.Unwatch(..)
    | step.Log(..)
    | step.Stop -> NotADeadline
  }
}

fn with_character(
  session session: Session,
  state state: character.State,
) -> Session {
  connection_state.with_character(session:, change: fn(_) { state })
}

/// A message for the character, stepped on the player the session holds; `original` is the
/// session as the step began, whose status an end of the connection keeps.
fn stepped(
  session session: Session,
  original original: Session,
  now now: Now,
  message message: character_message.Message,
) -> connection_chat.Taken {
  let session = link_told_of_unit_end(session:, now:, message:)
  case
    connection_state.character_of(session.status),
    connection_state.holder_of(session.status)
  {
    Some(character), Some(holder) -> {
      let #(state, outs) =
        character_rule.step(
          state: character,
          rules: connection_state.character_rules(session:, holder:, character:),
          now:,
          message:,
        )
      carried_out(
        session: with_character(session:, state:),
        original:,
        now:,
        outs:,
        written: [],
      )
    }
    Some(_), None | None, Some(_) | None, None ->
      connection_chat.Taken(Continue(session, []))
  }
}

/// The session with the link told, as the unit tells it, that the unit has ended when `message`
/// is the unit's last: the link then holds what the character writes until the next unit enters.
fn link_told_of_unit_end(
  session session: Session,
  now now: Now,
  message message: character_message.Message,
) -> Session {
  case message {
    character_message.UnitEnded(from:, ..)
    | character_message.MapEnded(from:, ..)
    | character_message.UnitFailed(from:, ..)
    | character_message.UnitLost(from:) -> {
      let #(linking, _) =
        game_link.step(
          session.linking,
          now,
          game_link.UnitSent(mail: unit_mail.Gone(from:)),
        )
      Session(..session, linking:)
    }
    character_message.Start(..)
    | character_message.Stop(..)
    | character_message.Pause
    | character_message.Resume
    | character_message.Forwarded(..)
    | character_message.Event(..)
    | character_message.Expiring(..)
    | character_message.ItemsGiven(..)
    | character_message.CurrencySet(..)
    | character_message.Credited(..)
    | character_message.HeldChanged(..)
    | character_message.QuestDone(..)
    | character_message.Spend(..)
    | character_message.Timer(..)
    | character_message.Completing(..)
    | character_message.Drawn(..)
    | character_message.Answered(..)
    | character_message.Reported(..)
    | character_message.ReportLate(..)
    | character_message.Camped(..)
    | character_message.Fired(..)
    | character_message.Faced(..)
    | character_message.MapChange(..)
    | character_message.Save(..)
    | character_message.Applied(..)
    | character_message.Chatted(..)
    | character_message.Told(..) -> session
  }
}

/// A message for the character, stepped on the player the session holds, for a caller that
/// handles a join (`Rejoin`) itself.
pub fn step_message(
  session session: Session,
  now now: Now,
  message message: character_message.Message,
) -> connection_chat.Taken {
  stepped(session:, original: session, now:, message:)
}

/// The ask the character had out ended with `outcome`.
pub fn answered(
  session session: Session,
  now now: Now,
  outcome outcome: step.Outcome(exchange.Answer),
) -> Handled(Session) {
  finished(answered_step(session:, now:, outcome:))
}

/// How an ask ended, as the character's ask table reads it.
pub fn ask_outcome(
  outcome outcome: step.Outcome(exchange.Answer),
) -> character_ask.Outcome {
  case outcome {
    step.Answer(connection_exchange.FromStore(answer)) ->
      character_ask.Answered(answer:)
    step.Answer(connection_exchange.FromGame(exchange.FromMap(answer))) ->
      character_ask.Mapped(answer:)
    step.Answer(connection_exchange.FromHandOff(..))
    | step.Answer(connection_exchange.FromSessions(..)) ->
      character_ask.Misdirected
    step.NotRunning -> character_ask.NotRunning
    step.NoAnswerInTime -> character_ask.NoAnswerInTime
    step.EndedBeforeAnswer -> character_ask.EndedBeforeAnswer
    step.StoppedWaiting -> character_ask.StoppedWaiting
  }
}

/// The ask the character had out ended with `outcome`, for a caller that handles a join
/// itself.
pub fn answered_step(
  session session: Session,
  now now: Now,
  outcome outcome: step.Outcome(exchange.Answer),
) -> connection_chat.Taken {
  // The player is in the world while the character takes the answer, so what the answer changes
  // reaches the session (`with_entered` leaves an ask's status as it is); an end of the
  // connection keeps the status of the ask, which saves nothing more.
  let in_world = case
    option.then(connection_state.holder_of(session.status), fn(holder) {
      connection_state.in_world(session.status, holder:)
    })
  {
    Some(status) -> Session(..session, status:)
    None -> session
  }
  stepped(
    session: in_world,
    original: session,
    now:,
    message: character_message.Answered(outcome: ask_outcome(outcome:)),
  )
}

fn carried_out(
  session session: Session,
  original original: Session,
  now now: Now,
  outs outs: List(character_rule.Out),
  written written: List(step.Effect(step.ConnectionEffect(exchange.Request))),
) -> connection_chat.Taken {
  case outs {
    [] -> connection_chat.Taken(Continue(session, written))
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
    [character_rule.Chatted(effect:), ..rest] -> {
      let #(session, effects) =
        connection_chat.chat_effects(session:, effects: [effect])
      carried_out(
        session:,
        original:,
        now:,
        outs: rest,
        written: list.append(written, effects),
      )
    }
    [character_rule.RunCommand(command:), ..rest] ->
      case rest {
        [] -> connection_chat.Command(session:, written:, command:)
        [_, ..] -> panic as "the character decided outputs after a command"
      }
    [ToLink(message:), ..rest] -> {
      // The link takes it at once, after the effects before it, as the host delivers every
      // message in the order made: its writes stay in order with the unit's and the host's.
      let #(linking, linked) =
        game_link.step(session.linking, now, game_link.CharacterSent(message:))
      // A new character select holds no player: the character's end is the host's too.
      let session = case message {
        link_message.ToSelect(..) ->
          Session(
            ..carrying_the_unit(session:),
            status: connection_state.NotPlaying,
            paused: False,
          )
        link_message.Frames(..)
        | link_message.Settled(..)
        | link_message.Refused(..)
        | link_message.UnitNamed(..)
        | link_message.Ended(..) -> session
      }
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
    [ToUnit(message:), ..rest] ->
      to_unit(session:, original:, now:, message:, rest:, written:)
    [character_rule.CancelsStayTimers, ..rest] ->
      carried_out(
        session:,
        original:,
        now:,
        outs: rest,
        written: list.append(written, connection_state.stay_timers_cancelled()),
      )
    [character_rule.AskMap(message:, ..), ..rest] ->
      case rest, connection_state.holder_of(session.status) {
        [_, ..], _ -> panic as "the character decided outputs after its ask"
        [], None -> panic as "the character asks the map with the player held"
        [], Some(holder) ->
          case
            connection_state.character_of(session.status),
            connection_state.entered_of(session.status)
          {
            Some(character), Some(entered) ->
              connection_chat.Taken(connection_state.asking_map(
                session:,
                now:,
                holder:,
                character:,
                entered:,
                message:,
                before: written,
              ))
            _, _ -> panic as "the character asks the map with the player held"
          }
      }
    [character_rule.Joins(place:, health:, told:), ..rest] ->
      case rest {
        [_, ..] -> panic as "the character decided outputs after its join"
        [] -> connection_chat.Rejoin(session:, written:, place:, health:, told:)
      }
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
    [Ask(request:, ..), ..rest] ->
      case rest, connection_state.holder_of(session.status) {
        [_, ..], _ -> panic as "the character decided outputs after its ask"
        [], None ->
          panic as "the character asks while the player is in the world"
        [], Some(holder) ->
          case
            connection_state.character_of(session.status),
            connection_state.entered_of(session.status)
          {
            Some(character), Some(entered) ->
              connection_chat.Taken(connection_state.asking_character(
                session:,
                now:,
                holder:,
                character:,
                entered:,
                request:,
                before: written,
                within_ms: session.settings.ask_deadline_ms,
              ))
            _, _ ->
              panic as "the character asks while the player is in the world"
          }
      }
    [SaveDone(..), ..rest] ->
      // What follows a save is its caller's: the status says which ask ended.
      case rest {
        [_, ..] -> panic as "the character decided outputs after its save ended"
        [] -> connection_chat.Taken(Continue(session, written))
      }
    [Ends(level:, text:), ..rest] ->
      case rest {
        [_, ..] ->
          panic as "the character decided outputs after it ended the connection"
        [] ->
          connection_chat.Taken(
            connection_state.told(
              session: Session(..session, status: original.status),
              now:,
              reason: LostUserServer,
              level:,
              text:,
            )
            |> client_connection.prepended(effects: written),
          )
      }
    [StopsWaiting, ..rest] ->
      case rest {
        [_, ..] ->
          panic as "the character decided outputs after the server began stopping"
        [] ->
          connection_chat.Taken(
            connection_state.stopped(
              Session(..session, status: original.status),
              now,
            )
            |> client_connection.prepended(effects: written),
          )
      }
    [WaitsForTheStop, ..rest] ->
      case rest {
        [_, ..] ->
          panic as "the character decided outputs after the server began stopping"
        [] -> connection_chat.Taken(Done(session, written))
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
            after_ms: place_save.save_period_ms,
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
    [character_rule.MovesItemExpiry(move:), ..rest] ->
      carried_out(
        session:,
        original:,
        now:,
        outs: rest,
        written: list.append(written, [
          connection_state.deadline_timer_move(
            connection_state.item_expiry_timer,
            move,
          ),
        ]),
      )
    [character_rule.StartsReportDeadline(request:), ..rest] ->
      carried_out(
        session:,
        original:,
        now:,
        outs: rest,
        written: list.append(written, [
          OwnEffect(StartTimer(
            timer: connection_state.report_deadline_timer(request:),
            after_ms: session.settings.ask_deadline_ms,
          )),
        ]),
      )
    [character_rule.CancelsReportDeadline(request:), ..rest] ->
      carried_out(
        session:,
        original:,
        now:,
        outs: rest,
        written: list.append(written, [
          OwnEffect(
            step.CancelTimer(timer: connection_state.report_deadline_timer(
              request:,
            )),
          ),
        ]),
      )
    [character_rule.Fails(text:, notice:), ..rest] ->
      case rest {
        [_, ..] -> panic as "the character decided outputs after the unit failed"
        [] ->
          connection_chat.Taken(
            case notice {
              None -> connection_state.end_for(session:, now:, text:)
              Some(reason) ->
                connection_state.told(
                  session: Session(..session, status: original.status),
                  now:,
                  reason:,
                  level: step.LogError,
                  text:,
                )
            }
            |> client_connection.prepended(effects: written),
          )
      }
    [character_rule.Breaks(text:), ..rest] ->
      case rest {
        [_, ..] ->
          panic as "the character decided outputs after it broke the connection"
        [] ->
          connection_chat.Taken(
            connection_state.end_for(session:, now:, text:)
            |> client_connection.prepended(effects: written),
          )
      }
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

/// A message of the character for the unit of the player in the world, taken by the unit
/// (genesis_prime/unit/take) and carried out in order, the character taking each message the
/// unit leaves for it at its place; then the rest of the character's outs. A copy the unit
/// cannot take ends the connection with the character's step undone: the status it began with
/// stays and the effects written before are kept. A unit that begins has the player's standing
/// spells started after its burst, in the same step and before any frame of the character's.
fn to_unit(
  session session: Session,
  original original: Session,
  now now: Now,
  message message: unit_message.CharacterMessage,
  rest rest: List(character_rule.Out),
  written written: List(step.Effect(step.ConnectionEffect(exchange.Request))),
) -> connection_chat.Taken {
  case connection_state.entered_of(session.status) {
    None -> without_a_unit(session:, original:, now:, message:, rest:, written:)
    Some(entered) -> {
      let #(unit, outs) =
        unit_host.take(
          state: entered,
          rules: unit_host.rules(session:),
          now:,
          input: unit_message.FromCharacter(message:),
        )
      let session = link_told_of_entry(session:, now:, entered: unit, message:)
      case outs {
        [
          unit_out.ToCharacter(character_message.UnitFailed(notice: Some(_), ..)),
          ..
        ] ->
          connection_chat.Taken(
            delivering(
              session: Session(..session, status: original.status),
              now:,
              unit:,
              outs:,
            )
            |> client_connection.prepended(effects: written),
          )
        [] | [_, ..] ->
          after_nested(
            nested: unit_delivered(session:, now:, message:, unit:, outs:),
            original:,
            now:,
            rest:,
            written:,
          )
      }
    }
  }
}

/// The session with the link told, as the unit tells it, that the unit has entered when `message`
/// is the `Begin` the unit took: the link then writes what the character wrote while it waited.
/// The unit's own frames are written by the host in the order the unit made them.
fn link_told_of_entry(
  session session: Session,
  now now: Now,
  entered entered: unit_host.Unit,
  message message: unit_message.CharacterMessage,
) -> Session {
  case message, entered.stage {
    unit_message.Begin(..), stage.Entered -> {
      let #(linking, _) =
        game_link.step(
          session.linking,
          now,
          game_link.UnitSent(
            mail: unit_mail.Entered(from: entered.address, frames: []),
          ),
        )
      Session(..session, linking:)
    }
    unit_message.Begin(..), _
    | unit_message.Copy(..), _
    | unit_message.ReportNow(..), _
    | unit_message.Release(..), _
    | unit_message.Leave(..), _
    | unit_message.Say(..), _
    | unit_message.Probe(..), _
    | unit_message.Place(..), _
    | unit_message.DepartureHeld(..), _
    -> session
  }
}

/// The unit the taker left kept and its outs carried out in order, then what the host adds for
/// the kind of message: the leave copies the whisper number, a begun unit starts the standing
/// spells.
fn unit_delivered(
  session session: Session,
  now now: Now,
  message message: unit_message.CharacterMessage,
  unit unit: unit_host.Unit,
  outs outs: List(unit_out.Out),
) -> Handled(Session) {
  let nested =
    delivering(
      session: connection_state.with_entered(session:, change: fn(_) { unit }),
      now:,
      unit:,
      outs:,
    )
  case message {
    unit_message.Leave(..) -> whisper_number_kept(handled: nested)
    unit_message.Begin(..) -> standing_started(handled: nested, now:)
    unit_message.Copy(..)
    | unit_message.ReportNow(..)
    | unit_message.Release(..)
    | unit_message.Probe(..)
    | unit_message.Place(..)
    | unit_message.DepartureHeld(..)
    | unit_message.Say(..) -> nested
  }
}

/// A message of the character for a connection that holds no unit: a line said is logged as an
/// error and not told, and any other is the character's bug.
fn without_a_unit(
  session session: Session,
  original original: Session,
  now now: Now,
  message message: unit_message.CharacterMessage,
  rest rest: List(character_rule.Out),
  written written: List(step.Effect(step.ConnectionEffect(exchange.Request))),
) -> connection_chat.Taken {
  case message {
    unit_message.Say(..) ->
      carried_out(
        session:,
        original:,
        now:,
        outs: rest,
        written: list.append(written, [
          connection_state.log(
            session:,
            level: step.LogError,
            text: "a line was said with no player in the world, so it is not told to the map",
          ),
        ]),
      )
    unit_message.Copy(..)
    | unit_message.ReportNow(..)
    | unit_message.Release(..)
    | unit_message.Leave(..)
    | unit_message.Begin(..)
    | unit_message.Probe(..)
    | unit_message.Place(..)
    | unit_message.DepartureHeld(..) ->
      panic as "the character sent the unit of the player in the world a message with no unit held"
  }
}

/// The session with the chat's next whisper number, which counts for the connection's life,
/// copied from the character that left, so a reply to a whisper of this stay never meets a new
/// one.
fn whisper_number_kept(handled handled: Handled(Session)) -> Handled(Session) {
  use session <- client_connection.then(handled)
  case connection_state.character_of(session.status) {
    Some(character) ->
      Continue(
        Session(
          ..session,
          next_whisper: chat.next_whisper(chat: character.chat),
        ),
        [],
      )
    None -> Continue(session, [])
  }
}

/// The player's standing spells started once the unit's burst is carried out
/// (`standing_changed`); a burst that asked or ended the connection is a bug of the unit's.
fn standing_started(
  handled handled: Handled(Session),
  now now: Now,
) -> Handled(Session) {
  case handled {
    Continue(session, burst) -> {
      let #(session, standing) = standing_changed(session:, now:)
      Continue(session, list.append(burst, standing))
    }
    connection_exchange.Asking(..) | Done(..) ->
      panic as "the unit's burst asked or ended the connection"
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
  written written: List(step.Effect(step.ConnectionEffect(exchange.Request))),
) -> connection_chat.Taken {
  case nested {
    Continue(session, answered) ->
      carried_out(
        session:,
        original:,
        now:,
        outs: rest,
        written: list.append(written, answered),
      )
    connection_exchange.Asking(..) | Done(..) ->
      case rest {
        [] ->
          connection_chat.Taken(client_connection.prepended(
            handled: nested,
            effects: written,
          ))
        [_, ..] ->
          panic as "the character decided outputs after a step that asks or ends"
      }
  }
}

/// The effects of a step of the character that only writes, or the step that asked or ended the
/// connection instead (a gear copy the unit cannot work out ends it with reason 8). For a caller
/// that returns `Handled`: it puts the effects it wrote before in front of the `Error`.
pub fn written_or_ended(
  handled handled: Handled(Session),
) -> Result(
  #(Session, List(step.Effect(step.ConnectionEffect(exchange.Request)))),
  Handled(Session),
) {
  case handled {
    Continue(session, effects) -> Ok(#(session, effects))
    connection_exchange.Asking(..) | Done(..) -> Error(handled)
  }
}

/// The effects of a step of the character that only writes: a step that asks or ends the
/// connection is a bug where the caller takes an event of the unit, which cannot end the
/// connection.
pub fn written(
  handled handled: Handled(Session),
) -> #(Session, List(step.Effect(step.ConnectionEffect(exchange.Request)))) {
  case handled {
    Continue(session, effects) -> #(session, effects)
    connection_exchange.Asking(..) | Done(..) ->
      panic as "a step of the character that takes an event of the unit asked or ended the connection: only the end of an input asks"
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
        connection_state.Present(character:, ..) ->
          case character.completing {
            [] -> handled
            [_, ..] ->
              taken(
                session:,
                now:,
                message: character_message.Fired(
                  trigger: character_message.QuestCompletion,
                ),
              )
              |> client_connection.prepended(effects:)
          }
        connection_state.NoPlayer | connection_state.Paused(..) -> handled
      }
    connection_exchange.Asking(..) | Done(..) -> handled
  }
}

/// The session carrying the counters of the unit it holds, which leaves its stay with the
/// character's end of the play.
fn carrying_the_unit(session session: Session) -> Session {
  case connection_state.entered_of(session.status) {
    Some(unit) ->
      connection_state.carrying(
        session:,
        carried: unit_host.counters(entered: unit),
      )
    None -> session
  }
}
