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
//// - **The chat's outs** are carried out as the entry's and the camp's chat effects are
////   (genesis_prime/game/connection/chat): a line for the map is the unit's `Say`, a command
////   is handed back (`chatted`) because the commands' module imports this one.
//// - **A copy the unit cannot take ends the connection with the player as it was**: the result
////   of the step is discarded (the bases of a level the tables lack, which ended the connection
////   before the experience changed).
//// - **The unit-first hop of a client intent** (`client`): the unit reads the facts at the moment
////   it takes the intent and forwards it with them.

import genesis_prime/character/message as character_message
import genesis_prime/client_connection.{type Handled, Continue, TellSay}
import genesis_prime/connection/frame.{type Frame}
import genesis_prime/game/character
import genesis_prime/game/character_rule.{Log, Rules, ToLink, ToUnit}
import genesis_prime/game/chat
import genesis_prime/game/connection/chat as connection_chat
import genesis_prime/game/connection/copy as connection_copy
import genesis_prime/game/connection/state.{type Session, Session} as connection_state
import genesis_prime/game/gear
import genesis_prime/game/intent/character as intent_character
import genesis_prime/game/link as game_link
import genesis_prime/game/movement
import genesis_prime/game/shown
import genesis_prime/game/world_entry
import genesis_prime/shared/chat_tell
import genesis_prime/shared/copy
import genesis_prime/step.{type Now, type WatchId}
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
  case stepped(session:, now:, message:) {
    connection_chat.Taken(handled:) -> handled
    connection_chat.Command(..) ->
      panic as "only the client's chat line can be a command, and it is taken by chatted"
  }
}

/// The client's chat line or whisper, decided by the character and carried out. A command
/// line the tables allow is handed back with the session and the effects before it, for the
/// commands' module to run.
pub fn chatted(
  session session: Session,
  now now: Now,
  asked asked: chat.Asked,
) -> connection_chat.Taken {
  stepped(session:, now:, message: character_message.Chatted(asked:))
}

/// The end of a watch the character opened for a whisper, carried out; `Error(Nil)` when the
/// watch is none of the character's.
pub fn whisper_watch_ended(
  session session: Session,
  now now: Now,
  watch watch: WatchId,
) -> Result(Handled(Session), Nil) {
  case connection_state.entered_of(session.status) {
    None -> Error(Nil)
    Some(entered) ->
      case character_rule.watch_ended(state: entered.character, watch:) {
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
    connection_chat.Taken(handled:) -> handled
    connection_chat.Command(..) ->
      panic as "only the client's chat line can be a command"
  }
}

fn with_character(
  session session: Session,
  state state: character.State,
) -> Session {
  connection_state.with_entered(session:, change: fn(entered) {
    world_entry.Entered(..entered, character: state)
  })
}

fn stepped(
  session session: Session,
  now now: Now,
  message message: character_message.Message,
) -> connection_chat.Taken {
  case connection_state.entered_of(session.status) {
    None -> connection_chat.Taken(Continue(session, []))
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
        session: with_character(session:, state:),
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
    [ToUnit(unit_message.Say(said:)), ..rest] -> {
      let told = case connection_state.entered_of(session.status) {
        Some(entered) ->
          connection_state.tells_the_map(
            entered:,
            request: TellSay(unit: entered.address, said:),
          )
        None ->
          connection_state.log(
            session:,
            level: step.LogError,
            text: "a line was said with no player in the world, so it is not told to the map",
          )
      }
      carried_out(
        session:,
        original:,
        now:,
        outs: rest,
        written: list.append(written, [told]),
      )
    }
    [ToUnit(unit_message.Client(..)), ..] ->
      panic as "the character does not send the unit a client intent"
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
) -> connection_chat.Taken {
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
      connection_chat.Taken(connection_state.end_for(
        session: original,
        now:,
        text: gear.describe(error:),
      ))
    Ok(#(session, effects)) ->
      case
        stepped(
          session:,
          now:,
          message: character_message.Applied(
            from: entered.address,
            kind: copy.kind_of(change:),
            revision:,
          ),
        )
      {
        connection_chat.Taken(Continue(session, answered)) ->
          carried_out(
            session:,
            original:,
            now:,
            outs: rest,
            written: list.flatten([written, effects, answered]),
          )
        connection_chat.Taken(client_connection.Asking(..))
        | connection_chat.Taken(client_connection.Done(..))
        | connection_chat.Command(..) ->
          panic as "the character asked, ended the connection or ran a command on an Applied"
      }
  }
}
