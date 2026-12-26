//// The player's chat on the game connection (genesis_prime/connection/connection):
//// what the chat decided carried out and the relayed local line the unit writes. The character
//// decides the client's
//// chat messages and what other connections tell it (genesis_prime/character/character_rule,
//// carried out by genesis_prime/connection/character).
////
//// - **Chat** is a feature of its own (genesis_prime/character/chat/chat): the character keeps its
////   chat, and takes 0x1c3 and 0x1d4, the WorldZone id the client reports (0xF2 and 0x63A,
////   the first 0xF2 of a stay also writes each joined channel's 0x1BC again) and what other
////   connections tell it (`SentByChat`). Its effects here are the tells (`TellChat`, to a
////   `ZoneChannel`, the realm's `RealmChannel` and to a whisper's `CharacterNamed`), the watch on a whisper's target and
////   the `JoinGroup` and `LeaveGroup` of the player's groups. A line the player says goes to its
////   unit as `Say`, whose `TellSay` to the player's map relays it to each viewer for the viewer's
////   stay as `SentByLine`, which the unit writes (genesis_prime/unit/sight/unit_sent). The player joins its groups as the entry burst is written and leaves
////   them in the step that starts the camp's leave, so a new entry joins again
////   (genesis_prime/character/chat/chat has the sequences, the refusals and the failure table).
//// - **A development command** (genesis_prime/character/chat/dev_command): a `!` line the
////   tables allow, with the setting on, is answered by the chat's 0x1c2 and
////   handed back as `Command` for genesis_prime/connection/dev_command to
////   run. A `!summon` is the character's own ask of the player's map
////   (`character_rule`), whose refusal the character writes as its own frame.

import genesis_prime/character/chat/chat
import genesis_prime/character/chat/dev_command
import genesis_prime/connection/state.{type Session, Session} as connection_state
import genesis_prime/data/world/start_place
import genesis_prime/platform/socket/exchange.{AskGame} as _
import genesis_prime/platform/step/step.{
  type ConnectionEffect, type Effect, LogWarning, OwnEffect, Unwatch, Watch,
}
import genesis_prime/platform/store/store
import genesis_prime/shared/chat/chat_channel
import genesis_prime/shared/unit/unit_facts
import genesis_prime/unit/exchange.{type Request, TellChat}
import gleam/int
import gleam/list
import gleam/option.{type Option}
import gleam/set

/// What taking a chat message decided.
pub type Taken {
  /// The message is taken: its effects are carried out or its ask is made.
  Taken(handled: exchange.Handled(Session))
  /// A development command line the tables allow, to be run by
  /// genesis_prime/connection/dev_command: the session holds the chat the
  /// line left, and `written` holds the effects that come before the command
  /// (the 0x1c2 that answers the line). The command is not run here because
  /// the commands' module imports the connection's world rules, which import
  /// this one through their effects.
  Command(
    session: Session,
    written: List(Effect(ConnectionEffect(Request))),
    command: dev_command.Command,
  )
  /// A `!go` the unit's facts are in: the host runs the command's checks against `facts` and the
  /// residence the character holds, with the effects `written` first.
  Went(
    session: Session,
    written: List(Effect(ConnectionEffect(Request))),
    destination: dev_command.Destination,
    facts: unit_facts.Facts,
    residence: Option(store.HeldResidence),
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
          OwnEffect(step.Tell(to:, request: AskGame(TellChat(tell)))),
          ..written
        ])
        chat.TellSay(..) ->
          panic as "the character tells the unit its player's line as `Say`, never as a chat effect"
        chat.TellWatched(watch:, tell:) -> #(session, [
          OwnEffect(step.TellWatched(watch:, request: AskGame(TellChat(tell)))),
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
        chat.SaysToParty(..) ->
          panic as "the character takes a party line to its group, never as a chat effect"
        chat.SaysToGuild(..) ->
          panic as "the character asks its guild of a guild line, never as a chat effect"
        chat.SaysToCustom(..) ->
          panic as "the character asks its custom channels of a line, never as a chat effect"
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
