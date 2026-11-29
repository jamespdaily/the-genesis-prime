//// The character's rule on the game connection (genesis_prime/game/character_rule): the host
//// steps the rule on the character the player holds and carries out what it decided, in the
//// order made. While the character is part of the connection's own process a message for the
//// unit is taken at once and the unit's answer is taken before the next output or input.
////
//// ```
//// message ─▶ character_rule.step(entered.character, rules, message) ─▶ outs, in order
////   Log             ─▶ a log line
////   ToLink(m)       ─▶ the link rule takes it at once; its writes follow the effects before it
////   ToUnit(Copy)    ─▶ genesis_prime/game/connection/copy (the unit writes it) ─▶ the unit's
////                      `Applied` is the next message, taken before the rest of the outs
//// ```
////
//// - **A copy the unit cannot take ends the connection with the player as it was**: the result
////   of the step is discarded (the bases of a level the tables lack, which ended the connection
////   before the experience changed).
//// - **The unit-first hop of a client intent** (`client`): the unit reads the facts at the moment
////   it takes the intent and forwards it with them.

import genesis_prime/character/message as character_message
import genesis_prime/client_connection.{type Handled, Continue}
import genesis_prime/connection/frame.{type Frame}
import genesis_prime/game/character_rule.{Log, Rules, ToLink, ToUnit}
import genesis_prime/game/connection/copy as connection_copy
import genesis_prime/game/connection/state.{type Session, Session} as connection_state
import genesis_prime/game/gear
import genesis_prime/game/intent/character as intent_character
import genesis_prime/game/link as game_link
import genesis_prime/game/movement
import genesis_prime/game/shown
import genesis_prime/game/world_entry
import genesis_prime/shared/copy
import genesis_prime/step.{type Now}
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
    unit_message.Copy(..), _ | unit_message.Say(..), _ ->
      panic as "a copy and a line come from the character, not the link"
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
  let facts =
    shown.facts(
      picture: entered.shown,
      life: entered.life,
      place: movement.place(state: entered.movement),
      now_ms: now.monotonic_ms,
    )
  taken(
    session:,
    now:,
    message: character_message.Forwarded(seq:, intent:, facts:),
  )
}

/// A message for the character, stepped on the character of the player in the world and carried
/// out.
pub fn taken(
  session session: Session,
  now now: Now,
  message message: character_message.Message,
) -> Handled(Session) {
  case connection_state.entered_of(session.status) {
    None -> Continue(session, [])
    Some(entered) -> {
      let #(state, outs) =
        character_rule.step(
          state: entered.character,
          rules: Rules(
            tables: session.settings.tables,
            numbers: session.settings.numbers,
            loadout: entered.loadout,
            realm_name: session.settings.realm_name,
            connection: client_connection.connection(session.link),
            dev_commands: session.settings.game.dev_commands,
          ),
          message:,
        )
      carried_out(
        session: connection_state.with_entered(session:, change: fn(entered) {
          world_entry.Entered(..entered, character: state)
        }),
        original: session,
        now:,
        outs:,
        written: [],
      )
    }
  }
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
    [ToUnit(unit_message.Client(..)), ..] ->
      panic as "the character does not send the unit a client intent"
    [ToUnit(unit_message.Say(..)), ..] ->
      panic as "the character does not tell a line to the unit yet"
    [character_rule.Chatted(..), ..] | [character_rule.RunCommand(..), ..] ->
      panic as "the character does not decide chat yet"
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
