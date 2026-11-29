//// The player's chat on the game connection (genesis_prime/game/connection):
//// what the chat decided carried out, the relayed local line the unit writes, and
//// the summon the connection asks the map for. The character decides the client's
//// chat messages and what other connections tell it (genesis_prime/game/character_rule,
//// carried out by genesis_prime/game/connection/character).
////
//// - **Chat** is a feature of its own (genesis_prime/game/chat): the character keeps its
////   chat, and takes 0x1c3 and 0x1d4, the WorldZone id the client reports (0xF2 and 0x63A,
////   the first 0xF2 of a stay also writes the zone channel's 0x1BC again) and what other
////   connections tell it (`SentByChat`). Its effects here are the tells (`TellSay`, to the
////   player's map, which relays the line to each viewer for the viewer's stay as `SentByLine`,
////   which the unit writes with `said_sent`; `TellChat`, to a `ZoneChannel` and to a whisper's
////   `CharacterNamed`), the watch on a whisper's target and the `JoinGroup` and `LeaveGroup` of
////   the player's groups. The player joins its groups as the entry burst is written and leaves
////   them in the step that starts the camp's leave, so a new entry joins again
////   (genesis_prime/game/chat has the sequences, the refusals and the failure table).
//// - **A development command** (genesis_prime/game/dev_command): a `!` line the
////   tables allow, with the setting on, is answered by the chat's 0x1c2 and
////   handed back as `Command` for genesis_prime/game/connection/dev_command to
////   run. A `!summon` is run by `summoning`: the connection asks the player's
////   map to start the creature and waits in `Summoning`; the answer is told to
////   the player only when it is a refusal, as one System line.
////
//// ```
//// InWorld ─ !summon id [level] ─▶ 0x1c2, AskMapRun(Summon) ─▶ Summoning ─ answer ─▶ InWorld
////                                                               Summoned: nothing
////                                                               otherwise: one System line
//// ```

import genesis_prime/client_connection.{
  type Answer, type Request, AskMapRun, Continue, FromMap, TellChat, TellSay,
}
import genesis_prime/game/chat
import genesis_prime/game/connection/state.{
  type Session, Buying, EnteringWorld, Granting, InWorld, LeavingMap, MovingItem,
  NotPlaying, SavingPlace, Selling, Session, Spending, SpendingCharge, Summoning,
  TurningIn,
} as connection_state
import genesis_prime/game/dev_command
import genesis_prime/game/world_entry
import genesis_prime/hand_off.{type Holder}
import genesis_prime/map/message as map_message
import genesis_prime/message/disconnect_reason.{LostUserServer}
import genesis_prime/shared/chat_channel
import genesis_prime/shared/chat_tell
import genesis_prime/step.{
  type ConnectionEffect, type Effect, type Now, type Outcome, LogWarning,
  OwnEffect, Unwatch, Watch,
}
import genesis_prime/table/id.{type Creature2Id}
import genesis_prime/world_map/spawn
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set

/// What taking a chat message decided.
pub type Taken {
  /// The message is taken: its effects are carried out or its ask is made.
  Taken(handled: client_connection.Handled(Session))
  /// A development command line the tables allow, to be run by
  /// genesis_prime/game/connection/dev_command: the session holds the chat the
  /// line left, and `written` holds the effects that come before the command
  /// (the 0x1c2 that answers the line). The command is not run here because
  /// the commands' module imports the connection's world rules, which import
  /// this one through their effects.
  Command(
    session: Session,
    written: List(Effect(ConnectionEffect(Request))),
    command: dev_command.Command,
  )
}

/// The connection asks the run of its player's map to start the creature of a
/// `!summon` line (`map_message.Summon`), after the effects `before`, with the settings'
/// ask deadline, and waits in `Summoning`: the player stays in the world with the
/// client's frames held, as in a save, and the shell takes no other input
/// until the outcome. A status other than `InWorld` cannot have taken the line,
/// so it is a bug that ends the connection.
pub fn summoning(
  session session: Session,
  now now: Now,
  creature2_id creature2_id: Creature2Id,
  level level: Option(Int),
  before before: List(Effect(ConnectionEffect(Request))),
) -> client_connection.Handled(Session) {
  case session.status {
    InWorld(holder:, entered:) ->
      connection_state.ask(
        session: Session(..session, status: Summoning(holder:, entered:)),
        now:,
        request: AskMapRun(
          map: entered.map,
          incarnation: entered.incarnation,
          message: map_message.Summon(
            unit: entered.address,
            creature_id: creature2_id,
            level:,
          ),
        ),
        before:,
      )
    Summoning(..)
    | MovingItem(..)
    | SpendingCharge(..)
    | Spending(..)
    | Buying(..)
    | Granting(..)
    | Selling(..)
    | TurningIn(..)
    | SavingPlace(..)
    | LeavingMap(..)
    | EnteringWorld(..)
    | NotPlaying ->
      connection_state.end_for(
        session:,
        now:,
        text: "a summon was asked while the player was not in the world",
      )
  }
}

/// The outcome of the summon ask. `Summoned` writes nothing: the creature sent
/// its 0x262 as it started, and that waits in the mailbox for the status to
/// return to `InWorld`. `NotSummoned` writes one system line naming the
/// refusal (`spawn.describe_refusal`), or that the player is not in the map. A
/// map that is not running, that ended before it answered or that gave no
/// answer in time writes the system line "not summoned" and the connection goes
/// on, since the map's own end ends the connection by its watch; the server
/// stopping ends it as a stop does. An answer that is none a summon asks for
/// ends the connection as a bug, as a save's does.
pub fn summon_answered(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  entered entered: world_entry.Entered,
  outcome outcome: Outcome(Answer),
) -> client_connection.Handled(Session) {
  let session = Session(..session, status: InWorld(holder:, entered:))
  case outcome {
    step.Answer(FromMap(map_message.Summoned(..))) -> Continue(session, [])
    step.Answer(FromMap(map_message.NotSummoned(reason:))) ->
      not_summoned(session:, because: not_summoned_text(reason:))
    step.NotRunning | step.EndedBeforeAnswer | step.NoAnswerInTime ->
      not_summoned(
        session:,
        because: client_connection.without_answer(who: "the map", outcome:),
      )
    step.StoppedWaiting -> connection_state.stopped(session, now)
    step.Answer(FromMap(..))
    | step.Answer(client_connection.FromStore(..))
    | step.Answer(client_connection.FromHandOff(..))
    | step.Answer(client_connection.FromSessions(..)) ->
      connection_state.told(
        session:,
        now:,
        reason: LostUserServer,
        level: step.LogError,
        text: "the answer is none a summon asked for",
      )
  }
}

/// The System line that tells the player no creature came, with why.
fn not_summoned(
  session session: Session,
  because because: String,
) -> client_connection.Handled(Session) {
  Continue(session, [
    connection_state.to_client(
      session,
      chat.system_line_frame(text: "not summoned: " <> because),
    ),
  ])
}

/// Why the map refused a summon, in words for the player.
fn not_summoned_text(reason reason: map_message.NotSummoned) -> String {
  case reason {
    map_message.NoPlayerHere -> "the player is not in the map"
    map_message.CreatureRefused(refusal:) -> spawn.describe_refusal(refusal:)
    map_message.CreatureNotStarted(..) -> "the creature did not start"
  }
}

/// What a line of local chat the map relayed does: written by `chat.said` for the player in
/// the world in the stay the line names.
pub fn said_sent(
  session session: Session,
  entered entered: world_entry.Entered,
  said said: chat_tell.Said,
) -> client_connection.Handled(Session) {
  carry_chat(session:, effects: chat.said(chat: entered.character.chat, said:))
}

/// Turns what the chat decided into writes, tells, watches, group joins and log
/// lines. A channel the server does not build is logged as unhandled once for
/// each channel on the connection.
fn carry_chat(
  session session: Session,
  effects effects: List(chat.Effect),
) -> client_connection.Handled(Session) {
  let #(session, written) = chat_effects(session:, effects:)
  Continue(session, written)
}

/// The connection's effects for what the chat decided, in order, and the session
/// with the channels it logged as unhandled.
pub fn chat_effects(
  session session: Session,
  effects effects: List(chat.Effect),
) -> #(Session, List(Effect(ConnectionEffect(Request)))) {
  let #(session, written) =
    list.fold(effects, #(session, []), fn(so_far, effect) {
      let #(session, written) = so_far
      case effect {
        chat.Send(frame:) -> #(session, [
          connection_state.to_client(session, frame),
          ..written
        ])
        chat.Tell(to:, tell:) -> #(session, [
          OwnEffect(step.Tell(to:, request: TellChat(tell))),
          ..written
        ])
        chat.TellSay(said:) ->
          case connection_state.entered_of(session.status) {
            Some(entered) -> #(session, [
              connection_state.tells_the_map(
                entered:,
                request: TellSay(unit: entered.address, said:),
              ),
              ..written
            ])
            None -> #(session, [
              connection_state.log(
                session:,
                level: step.LogError,
                text: "a line was said with no player in the world, so it is not told to the map",
              ),
              ..written
            ])
          }
        chat.TellWatched(watch:, tell:) -> #(session, [
          OwnEffect(step.TellWatched(watch:, request: TellChat(tell))),
          ..written
        ])
        chat.Watch(watch:, target:) -> #(session, [
          Watch(watch:, target:),
          ..written
        ])
        chat.Unwatch(watch:) -> #(session, [Unwatch(watch:), ..written])
        chat.JoinGroup(address:) -> #(session, [
          OwnEffect(step.JoinGroup(address:)),
          ..written
        ])
        chat.LeaveGroup(address:) -> #(session, [
          OwnEffect(step.LeaveGroup(address:)),
          ..written
        ])
        chat.RunCommand(..) ->
          panic as "a command is handed back by chat_message, which ends the step with it"
        chat.UnknownZone(world_zone_id:) ->
          case set.contains(session.unknown_zones_logged, world_zone_id) {
            True -> #(session, written)
            False -> #(
              Session(
                ..session,
                unknown_zones_logged: set.insert(
                  session.unknown_zones_logged,
                  world_zone_id,
                ),
              ),
              [
                connection_state.log(
                  session:,
                  level: LogWarning,
                  text: "WorldZone "
                    <> int.to_string(world_zone_id)
                    <> " has no row in the client's table, so the player is in no zone channel",
                ),
                ..written
              ],
            )
          }
        chat.Unhandled(channel_type:) -> {
          let id = chat_channel.id(channel_type)
          case set.contains(session.unhandled_channels_logged, id) {
            True -> #(session, written)
            False -> #(
              Session(
                ..session,
                unhandled_channels_logged: set.insert(
                  session.unhandled_channels_logged,
                  id,
                ),
              ),
              [
                connection_state.log(
                  session:,
                  level: LogWarning,
                  text: "chat channel "
                    <> int.to_string(id)
                    <> " is not built: a line on it is refused with result 3",
                ),
                ..written
              ],
            )
          }
        }
      }
    })
  #(session, list.reverse(written))
}
