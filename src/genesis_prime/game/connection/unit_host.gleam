//// The host's carrying of the unit's rule: it takes the unit the session holds, runs a leaf rule
//// of the unit on it (genesis_prime/unit/state, the modules `resource`, `look`, `properties`,
//// `life_effect`, `absorption`, `healing`, `landing`, `projector`, `copy`, `movement`), keeps the unit
//// it leaves, and carries each `Out` as the host carries what the process does: it writes a
//// frame to the client, tells the map, starts or cancels a timer, logs, leaves the unit's
//// message for the character, or ends the connection.
////
//// ```
//// session ─ stepped(leaf) ─▶ the unit it holds ─▶ leaf(unit, rules) ─▶ #(unit, List(Out))
////                                  │                                         │
////                           kept: the unit in the session            carried: Effects, in order
//// ```
////
//// - **This is the one place that builds `Effect(ConnectionEffect(Request))` for the unit's
////   leaves.** It lasts while one process plays the link, the character and the unit: the
////   unit's own process takes each `Out` itself.
//// - **A leaf runs only on a unit the client holds in the world** (`held_in_the_world`): a save
////   and a leave take no send, so the leaf is dropped.
//// - **An `End` ends the connection after the effects before it**, as the movement rule's refusal
////   does; the outs after it are not carried.
//// - **A `TellMap` of a request that is not a tell is the unit's bug**: it ends the connection.

import genesis_prime/character/message as character_message
import genesis_prime/client_connection
import genesis_prime/game/connection/casting as connection_casting
import genesis_prime/game/connection/leave as connection_leave
import genesis_prime/game/connection/movement as connection_movement
import genesis_prime/game/connection/state.{type Session, Session} as connection_state
import genesis_prime/game/intent/unit as intent_unit
import genesis_prime/game/movement
import genesis_prime/link/exchange.{type Request, Continue}
import genesis_prime/step.{
  type ConnectionEffect, type Effect, type Now, CancelTimer, OwnEffect,
  StartTimer,
}
import genesis_prime/unit/entry as unit_entry
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/rules.{type UnitRules, UnitRules}
import genesis_prime/unit/state as unit_state
import gleam/list
import gleam/option.{None, Some}
import gleam/result

/// What the unit's leaf rules read of the connection's settings.
pub fn rules(session session: Session) -> UnitRules {
  UnitRules(
    tables: session.settings.tables,
    zone_welcomes: session.settings.zone_welcomes,
    projector_landings: session.settings.projector_landings,
    server_proxies: session.settings.server_proxies,
    visibility: session.settings.visibility,
    numbers: session.settings.numbers,
    class_resources: session.settings.class_resources,
  )
}

/// The session with the leaf `leaf` run on the unit it holds in the world, and what the leaf did
/// carried out. With no unit the client holds in the world nothing changes and nothing is done.
pub fn stepped(
  session session: Session,
  now now: Now,
  leaf leaf: fn(unit_state.State, UnitRules) -> #(unit_state.State, List(Out)),
) -> #(Session, List(Effect(ConnectionEffect(Request)))) {
  case connection_state.held_in_the_world(session) {
    None -> #(session, [])
    Some(#(_, entered)) -> {
      let #(unit, outs) = leaf(entered, rules(session:))
      kept(session:, now:, unit:, outs:)
    }
  }
}

/// The session with the player's standing spells started and ended to what the held AMPs and the
/// worn items want (genesis_prime/game/connection/casting `standing_changed`), and what that did
/// carried out. The unit is the one the session holds in any status that holds one; a session
/// with none has no standing spells to change.
pub fn standing_changed(
  session session: Session,
  now now: Now,
) -> #(Session, List(Effect(ConnectionEffect(Request)))) {
  case connection_state.entered_of(session.status) {
    Some(entered) -> {
      let #(unit, outs) =
        connection_casting.standing_changed(
          entered:,
          rules: rules(session:),
          now:,
        )
      kept(session:, now:, unit:, outs:)
    }
    None -> #(session, [])
  }
}

/// The session with the unit left (genesis_prime/game/connection/leave `left`) as the unit it
/// holds, and what the leave did carried out.
pub fn left(
  session session: Session,
  now now: Now,
  entered entered: unit_state.State,
) -> #(Session, List(Effect(ConnectionEffect(Request)))) {
  let #(unit, outs) =
    connection_leave.left(entered:, rules: rules(session:), now:)
  kept(session:, now:, unit: unit_entry.ended(state: unit), outs:)
}

/// The session with `unit` as the unit it holds in the world, and `outs` carried out: the
/// effects of a leaf that ran on a unit the caller holds.
pub fn kept(
  session session: Session,
  now now: Now,
  unit unit: unit_state.State,
  outs outs: List(Out),
) -> #(Session, List(Effect(ConnectionEffect(Request)))) {
  written(
    session: connection_state.with_entered(session:, change: fn(_) { unit }),
    now:,
    unit:,
    outs:,
  )
}

/// The session after `outs` of the unit `unit`, which the session holds, and the effects they
/// are (`carried`); the outs of a leaf cannot end the connection.
pub fn written(
  session session: Session,
  now now: Now,
  unit unit: unit_state.State,
  outs outs: List(Out),
) -> #(Session, List(Effect(ConnectionEffect(Request)))) {
  case carried(session:, now:, unit:, outs:, for_the_character: queued) {
    Continue(session, effects) -> #(session, effects)
    exchange.Asking(..) | exchange.Done(..) ->
      panic as "a leaf of the unit that cannot end the connection ended it"
  }
}

/// The session after `outs` of the unit `unit`, in order, and the effects they are: a write is
/// the frame in the connection's wrapper, a tell goes to the run of the unit's map or to the
/// unit of a viewer, a timer starts or is cancelled, a line is logged about the connection, and
/// a message for the character is handed to `for_the_character` at its place among them. What
/// that step asks ends the walk, and an end of the connection too: the unit's outs after a
/// message that made the character ask are a bug of the unit's rule. An `End` ends the
/// connection after the effects before it.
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
        out.End(text:) -> connection_state.end_for(session:, now:, text:)
        out.ToCharacter(message:) ->
          case for_the_character(session, message) {
            Continue(session, answered) ->
              carried(session:, now:, unit:, outs: rest, for_the_character:)
              |> client_connection.prepended(effects: answered)
            exchange.Asking(..) as asked ->
              case rest {
                [] -> asked
                [_, ..] ->
                  panic as "the unit made an out after a message that made the character ask"
              }
            exchange.Done(..) as ended -> ended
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

/// The step of `carried` that leaves a message for the character in `Session.to_character`,
/// for the host to deliver after the step's own effects.
fn queued(
  session session: Session,
  message message: character_message.Message,
) -> exchange.Handled(Session) {
  Continue(left_for_the_character(session:, message:), [])
}

fn left_for_the_character(
  session session: Session,
  message message: character_message.Message,
) -> Session {
  Session(..session, to_character: list.append(session.to_character, [message]))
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
      client_connection.told_to_the_map(request:)
      |> result.map(fn(_) {
        connection_state.tells_the_map(entered: unit, request:)
      })
    out.TellMove(to:, move:) ->
      Ok(
        OwnEffect(step.Tell(
          to: step.Unit(to),
          request: exchange.TellMove(move:),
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

/// How the host follows the zone the client reported, which the character decides (the chat's
/// zone channel): the session and what it wrote. The host above the unit's modules supplies it,
/// since the character's host imports the modules that import this one.
pub type ZoneFollowed =
  fn(Session, Now, unit_state.State, Int, movement.ReportedBy) ->
    #(Session, List(Effect(ConnectionEffect(Request))))

/// What the unit does with a movement message of the client taken from inside 0x038C: the
/// movement rule decides (`connection_movement.take`), the host keeps the unit it leaves,
/// carries what the unit does before the zone the client reported, lets the character follow the
/// zone (`followed`, with the unit as it was) and carries what the unit does after.
pub fn moving(
  session session: Session,
  now now: Now,
  entered entered: unit_state.State,
  movement movement: intent_unit.Movement,
  followed followed: ZoneFollowed,
) -> exchange.Handled(Session) {
  let taken =
    connection_movement.take(entered:, rules: rules(session:), now:, movement:)
  let session =
    connection_state.with_entered(session:, change: fn(_) { taken.state })
  case
    carried(
      session:,
      now:,
      unit: taken.state,
      outs: taken.before,
      for_the_character: queued,
    )
  {
    Continue(session, before) ->
      case taken.zone {
        None ->
          carried(
            session:,
            now:,
            unit: taken.state,
            outs: taken.after,
            for_the_character: queued,
          )
          |> client_connection.prepended(effects: before)
        Some(connection_movement.ZoneReport(world_zone_id:, by:)) -> {
          let #(session, followed_written) =
            followed(session, now, entered, world_zone_id, by)
          carried(
            session:,
            now:,
            unit: taken.state,
            outs: taken.after,
            for_the_character: queued,
          )
          |> client_connection.prepended(effects: list.append(
            before,
            followed_written,
          ))
        }
      }
    exchange.Asking(..) as ended | exchange.Done(..) as ended -> ended
  }
}
