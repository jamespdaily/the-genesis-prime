//// The host's carrying of the unit's rule: it runs a rule of the unit on the unit the session
//// holds (genesis_prime/unit/state, the modules of genesis_prime/game/connection that take it),
//// keeps the unit it leaves, and carries each `Out` as the host carries what the process does:
//// it writes a frame to the client, tells the map, starts or cancels a timer, logs, hands the
//// unit's message to the character, or ends the connection.
////
//// ```
//// session ─ the unit it holds ─▶ rule(unit, rules) ─▶ #(unit, List(Out))
////                  │                                         │
////           kept: the unit in the session            carried: Effects, in order, a message
////                                                    for the character taken at its place
//// ```
////
//// - **This is the one place that builds `Effect(ConnectionEffect(Request))` for the unit.** It
////   lasts while one process plays the link, the character and the unit: the unit's own process
////   takes each `Out` itself. The callers that keep the unit are genesis_prime/game/connection/character
////   (`unit_taken`, `unit_kept`), which hands each `ToCharacter` to the character.
//// - **A rule runs only on a unit the client holds in the world** (`held_in_the_world`): a save
////   and a leave take no send, so the rule is dropped.
//// - **An `End` ends the connection after the effects before it**; the outs after it are not
////   carried.
//// - **A `TellMap` of a request that is not a tell is the unit's bug**: it ends the connection.

import genesis_prime/character/message as character_message
import genesis_prime/client_connection
import genesis_prime/connection/exchange.{Continue} as connection_exchange
import genesis_prime/game/cast/state as cast_state
import genesis_prime/game/connection/state.{type Session} as connection_state
import genesis_prime/game/objective
import genesis_prime/game/tell_route
import genesis_prime/shared/unit_carried
import genesis_prime/shared/unit_facts
import genesis_prime/step.{
  type ConnectionEffect, type Effect, type Now, CancelTimer, OwnEffect,
  StartTimer,
}
import genesis_prime/unit/exchange.{type Request}
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/rules.{type UnitRules, UnitRules}
import genesis_prime/unit/stage
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/take as unit_take
import gleam/list
import gleam/option.{None, Some}
import gleam/result

/// The unit as the host holds it: a value the host passes on and reads through this module, so the
/// unit can become a process of its own without a decision of the host changing.
pub type Unit =
  unit_state.State

/// The unit after `input`, and what it does, in order (genesis_prime/unit/take). A unit that stops
/// with no last message, as one that has not begun does, is the unit's loss, which the host
/// takes here as it takes the end of its watch once the unit is a process: the character is
/// told `UnitLost`.
pub fn take(
  state state: Unit,
  rules rules: UnitRules,
  now now: Now,
  input input: unit_message.Input,
) -> #(Unit, List(Out)) {
  let #(next, outs) = unit_take.take(state:, rules:, now:, input:)
  case state.stage, next.stage, list.any(outs, with_a_last_message) {
    stage.Stopped, _, _ -> #(next, outs)
    stage.Entering(..), stage.Stopped, False
    | stage.Entered, stage.Stopped, False
    | stage.Ended, stage.Stopped, False
    -> #(
      next,
      list.append(outs, [
        out.ToCharacter(message: character_message.UnitLost(from: next.address)),
      ]),
    )
    stage.Entering(..), _, _ | stage.Entered, _, _ | stage.Ended, _, _ -> #(
      next,
      outs,
    )
  }
}

/// Whether an out is one of the unit's last messages.
fn with_a_last_message(out out: Out) -> Bool {
  case out {
    out.ToCharacter(character_message.UnitEnded(..))
    | out.ToCharacter(character_message.MapEnded(..))
    | out.ToCharacter(character_message.UnitFailed(..)) -> True
    out.ToCharacter(..)
    | out.Write(..)
    | out.TellMap(..)
    | out.TellMove(..)
    | out.StartTimer(..)
    | out.CancelTimer(..)
    | out.Log(..)
    | out.End(..) -> False
  }
}

/// What the character's rules read of the unit at `now` (genesis_prime/unit/state `facts_of`).
pub fn facts_of(entered entered: Unit, now now: Now) -> unit_facts.Facts {
  unit_state.facts_of(entered:, now:)
}

/// What the unit leaves for the next stay (genesis_prime/unit/state `carried`).
pub fn counters(entered entered: Unit) -> unit_carried.Carried {
  unit_state.carried(entered:)
}

/// The unit with the cast state the creatures were last told of (`creatures_settled`).
pub fn with_cast(entered entered: Unit, cast cast: cast_state.State) -> Unit {
  unit_state.State(..entered, cast:)
}

/// The unit with no landing kept, as a development command's move clears it.
pub fn without_landing(entered entered: Unit) -> Unit {
  unit_state.State(..entered, departing: None)
}

/// What the unit's rules read of the connection's settings.
pub fn rules(session session: Session) -> UnitRules {
  UnitRules(
    tables: session.settings.tables,
    zone_welcomes: session.settings.zone_welcomes,
    projector_landings: session.settings.projector_landings,
    server_proxies: session.settings.server_proxies,
    visibility: session.settings.visibility,
    ask_deadline_ms: session.settings.ask_deadline_ms,
    numbers: session.settings.numbers,
    class_resources: session.settings.class_resources,
    camp_countdown_ms: session.settings.game.camp_countdown_ms,
    use_targets: fn(view) {
      objective.use_targets(
        view:,
        tables: session.settings.tables,
        scripts: session.settings.script_rows,
      )
    },
  )
}

/// The session after `outs` of the unit `unit`, which the session holds, in order, and the
/// effects they are: a write is the frame in the connection's wrapper, a tell goes to the run
/// of the unit's map or to the unit of a viewer, a timer starts or is cancelled, a line is
/// logged about the connection, and a message for the character is handed to
/// `for_the_character` at its place among them. What that step asks ends the walk, and an end
/// of the connection too: the unit's outs after a message that made the character ask are a
/// bug of the unit's rule (a movement's outs cannot meet it: `take` `intended`). An `End` ends the connection after the effects before it.
pub fn carried(
  session session: Session,
  now now: Now,
  unit unit: unit_state.State,
  outs outs: List(Out),
  for_the_character for_the_character: fn(Session, character_message.Message) ->
    exchange.Handled(Session),
) -> exchange.Handled(Session) {
  case outs {
    [] -> Continue(session, [])
    [out, ..rest] ->
      case out {
        out.End(text:, notice: None) ->
          connection_state.end_for(session:, now:, text:)
        out.End(text:, notice: Some(reason)) ->
          connection_state.told(
            session:,
            now:,
            reason:,
            level: step.LogError,
            text:,
          )
        out.ToCharacter(message:) ->
          case for_the_character(session, message) {
            Continue(session, answered) ->
              carried(session:, now:, unit:, outs: rest, for_the_character:)
              |> client_connection.prepended(effects: answered)
            connection_exchange.Asking(..) as asked ->
              case rest {
                [] -> asked
                [_, ..] ->
                  panic as "the unit made an out after a message that made the character ask"
              }
            connection_exchange.Done(..) as ended -> ended
          }
        out.Write(..)
        | out.TellMap(..)
        | out.TellMove(..)
        | out.StartTimer(..)
        | out.CancelTimer(..)
        | out.Log(..) ->
          case effect_of(session:, unit:, out:) {
            Ok(effect) ->
              carried(session:, now:, unit:, outs: rest, for_the_character:)
              |> client_connection.prepended(effects: [effect])
            Error(Nil) ->
              connection_state.end_for(
                session:,
                now:,
                text: "the unit told its map a request that is not a tell of the map",
              )
          }
      }
  }
}

/// The effect of one out that does something in the world; `Error` when the out is a `TellMap`
/// of a request that no tell of the map makes.
fn effect_of(
  session session: Session,
  unit unit: unit_state.State,
  out out: Out,
) -> Result(Effect(ConnectionEffect(Request)), Nil) {
  case out {
    out.Write(frame:) -> Ok(connection_state.to_client(session, frame))
    out.TellMap(request:) ->
      // The map's own split of tells from the rest, so the two cannot drift.
      tell_route.told_to_the_map(request:)
      |> result.map(fn(_) {
        connection_state.tells_the_map(entered: unit, request:)
      })
    out.TellMove(to:, move:) ->
      Ok(
        OwnEffect(step.Tell(
          to: step.Unit(to),
          request: connection_exchange.AskGame(exchange.TellMove(move:)),
        )),
      )
    out.StartTimer(timer:, after_ms:) ->
      Ok(OwnEffect(StartTimer(timer:, after_ms:)))
    out.CancelTimer(timer:) -> Ok(OwnEffect(CancelTimer(timer:)))
    out.Log(level:, text:) -> Ok(connection_state.log(session:, level:, text:))
    out.ToCharacter(..) | out.End(..) ->
      panic as "a message for the character or an end is carried by `carried`, not turned into an effect"
  }
}
