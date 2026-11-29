//// The player's chat on the game connection (genesis_prime/game/connection):
//// what the chat decided carried out and the relayed local line the unit writes. The character
//// decides the client's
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
////   run. A `!summon` is the character's own ask of the player's map
////   (`character_rule`), whose refusal is written by `not_summoned_text`'s words.

import genesis_prime/client_connection.{
  type Request, Continue, TellChat, TellSay,
}
import genesis_prime/game/chat
import genesis_prime/game/connection/state.{type Session, Session} as connection_state
import genesis_prime/game/dev_command
import genesis_prime/game/start_place
import genesis_prime/game/world_entry
import genesis_prime/map/message as map_message
import genesis_prime/shared/chat_channel
import genesis_prime/shared/chat_tell
import genesis_prime/step.{
  type ConnectionEffect, type Effect, LogWarning, OwnEffect, Unwatch, Watch,
}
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
  /// The old unit has ended after a map change's leave: the host joins the map of `place`'s
  /// world with the effects `written` first. The character cannot do it itself: the join's
  /// module imports the connection's effects, which import this one.
  Rejoin(
    session: Session,
    written: List(Effect(ConnectionEffect(Request))),
    place: start_place.Place,
    health: Option(Int),
    told: Option(String),
  )
}

/// Why the map refused a summon, in words for the player.
pub fn not_summoned_text(reason reason: map_message.NotSummoned) -> String {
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
