//// The host's side of the link (genesis_prime/connection/connection): runs the link rule's step
//// and carries out what it decided, in order, and delivers what the rest sent the link. The
//// character is still part of the connection's own process, so the host calls it by a
//// nested call: a message the link makes for the character (`Start`) is taken at once, with
//// the link's effects before it, and a message the rest makes for the link
//// (`Session.to_link`) is taken at once, after that step's effects and before the next input.
//// The messages are `Start`, `Stop`, `Pause` and `Resume`, and `ToSelect`, `Refused` and
//// `Ended`. Delivery is in the order made. Each real process that replaces a nested call replaces
//// its delivery here.

import genesis_prime/character/message as character_message
import genesis_prime/connection/character as connection_character
import genesis_prime/connection/entry as connection_entry
import genesis_prime/connection/state.{type Session, NotPlaying, Session} as connection_state
import genesis_prime/connection/world as connection_world
import genesis_prime/link/link as game_link
import genesis_prime/link/message as link_message
import genesis_prime/platform/client_connection
import genesis_prime/platform/socket/exchange.{Asking, Continue, Done} as _
import genesis_prime/platform/step/step.{
  type ConnectionEffect, type Effect, type Now, Stop,
}
import genesis_prime/unit/exchange.{type Request}
import genesis_prime/unit/message as unit_message
import gleam/list

/// One input to the link rule, with what it decided carried out.
pub fn taken(
  session session: Session,
  now now: Now,
  input input: game_link.Input,
) -> exchange.Handled(Session) {
  let #(linking, outs) = game_link.step(session.linking, now, input)
  carried_out(session: Session(..session, linking:), now:, outs:, written: [])
}

/// What the link decided, carried out in order after the effects `written`, the last
/// first. The ask ends the step, and so does a message for the character that asks or
/// ends the connection; any other message is taken and the rest goes on.
pub fn carried_out(
  session session: Session,
  now now: Now,
  outs outs: List(game_link.Out),
  written written: List(Effect(ConnectionEffect(Request))),
) -> exchange.Handled(Session) {
  case outs {
    [] -> finished(session:, written:)
    [game_link.Do(effect:), ..rest] ->
      carried_out(session:, now:, outs: rest, written: [effect, ..written])
    [game_link.Log(level:, text:), ..rest] ->
      carried_out(session:, now:, outs: rest, written: [
        connection_state.log(session:, level:, text:),
        ..written
      ])
    [game_link.Unhandled(message_id:, level:), ..rest] ->
      carried_out(session:, now:, outs: rest, written: [
        client_connection.unhandled_line(
          about: connection_state.about_of(session),
          server: "game",
          message_id:,
          level:,
        ),
        ..written
      ])
    [game_link.Ask(request:), ..rest] ->
      case rest {
        [] ->
          connection_state.ask(
            session:,
            now:,
            request:,
            before: list.reverse(written),
          )
        [_, ..] -> panic as "the link decided outputs after its ask"
      }
    [game_link.ToUnit(message:), ..rest] ->
      case rest {
        [] ->
          // The unit takes the intent and forwards it to the character with the facts it read,
          // the character decides it and the unit applies each copy it changed; the link takes
          // the character's `Settled` then, and the client's next frame waits for it.
          case
            connection_character.to_the_unit(
              session:,
              now:,
              told: unit_message.FromLinkTold(message:),
            )
          {
            Continue(session, effects) ->
              finished(
                session:,
                written: list.reverse(list.append(
                  list.reverse(written),
                  effects,
                )),
              )
            Asking(session, effects, ask) ->
              Asking(session, list.append(list.reverse(written), effects), ask)
            Done(session, effects) ->
              Done(session, list.append(list.reverse(written), effects))
          }
        [_, ..] ->
          panic as "the link decided outputs after a message for the unit"
      }
    [game_link.ToCharacter(message:), ..rest] ->
      case to_character(session:, now:, message:) {
        Continue(session, effects) ->
          carried_out(
            session:,
            now:,
            outs: rest,
            written: list.append(list.reverse(effects), written),
          )
        Asking(session, effects, ask) ->
          case rest {
            [] ->
              Asking(session, list.append(list.reverse(written), effects), ask)
            [_, ..] ->
              panic as "the link decided outputs after a message that asks"
          }
        Done(session, effects) ->
          case rest {
            [] -> Done(session, list.append(list.reverse(written), effects))
            [_, ..] ->
              panic as "the link decided outputs after a message that ends"
          }
      }
  }
}

/// A stop that shortened the budget of an end whose save waits to be asked again, to a time
/// the wait does not fit in, takes the retry now, for its timer would fire after the bound: the
/// same save is asked again at once with the time left, and the end is given up only when no
/// time is left (`save_step` `retry_due`), with the notice the end held.
fn stopped(
  handled handled: exchange.Handled(Session),
  now now: Now,
) -> exchange.Handled(Session) {
  case handled {
    Continue(session, lines) ->
      case connection_state.end_retry_out_of_time(session:, now:) {
        True ->
          case connection_world.save_retry_due(session:, now:) {
            Continue(session, due) -> Continue(session, list.append(lines, due))
            Done(session, due) -> Done(session, list.append(lines, due))
            Asking(..) as asking -> asking
          }
        False -> handled
      }
    Asking(..) | Done(..) -> handled
  }
}

/// A message for the character, taken by the rest.
fn to_character(
  session session: Session,
  now now: Now,
  message message: character_message.Message,
) -> exchange.Handled(Session) {
  case message {
    character_message.Start(holder:, request:) ->
      connection_entry.started(session:, now:, holder:, request:)
    character_message.Stop(ending:, within_ms:) ->
      stopped(
        handled: connection_state.end_with(session:, now:, ending:, within_ms:),
        now:,
      )
    character_message.Pause -> connection_world.paused(session:, now:)
    character_message.Resume -> connection_world.claimed_again(session:, now:)
    character_message.Forwarded(..)
    | character_message.Event(..)
    | character_message.Credited(..)
    | character_message.HeldChanged(..)
    | character_message.MatchMoved(..)
    | character_message.Expiring(..)
    | character_message.VisitReading(..)
    | character_message.ItemsGiven(..)
    | character_message.CurrencySet(..)
    | character_message.AccountCurrencySet(..)
    | character_message.AccountItemGiven(..)
    | character_message.Settle
    | character_message.DailyLoginEntered
    | character_message.DailyLoginRequested
    | character_message.RewardTrackClaimRequested(..)
    | character_message.ChallengeChosen(..)
    | character_message.GenericUnlockRequested(..)
    | character_message.ItemSalvageRequested(..)
    | character_message.PathExperienceAdd(..)
    | character_message.TitleGranted(..)
    | character_message.TitleRevoked(..)
    | character_message.TitleShowRequested(..)
    | character_message.QuestDone(..)
    | character_message.Spend(..)
    | character_message.Learn(..)
    | character_message.Bind(..)
    | character_message.Recall(..)
    | character_message.LeavePlot(..)
    | character_message.RapidTransport(..)
    | character_message.Craft(..)
    | character_message.Timer(..)
    | character_message.Completing(..)
    | character_message.Drawn(..)
    | character_message.Answered(..)
    | character_message.Reported(..)
    | character_message.ReportLate(..)
    | character_message.Camped(..)
    | character_message.MapEnded(..)
    | character_message.MapLost(..)
    | character_message.UnitEnded(..)
    | character_message.UnitFailed(..)
    | character_message.UnitLost(..)
    | character_message.Faced(..)
    | character_message.MemberReport(..)
    | character_message.Fired(..)
    | character_message.MapChange(..)
    | character_message.Save(..)
    | character_message.SaveRetry
    | character_message.Applied(..)
    | character_message.Chatted(..)
    | character_message.Told(..)
    | character_message.FriendTold(..)
    | character_message.Informed(..)
    | character_message.RotationAsked(..)
    | character_message.RollRequested(..)
    | character_message.Emoted(..)
    | character_message.FlightPurchased(..)
    | character_message.Friended(..)
    | character_message.MailEntered(..)
    | character_message.GroupEntered(..)
    | character_message.GroupAsked(..)
    | character_message.GroupTold(..)
    | character_message.GroupDelivered(..)
    | character_message.ChannelsEntered
    | character_message.ChannelAsked(..)
    | character_message.ChannelDelivered(..)
    | character_message.GuildEntered(..)
    | character_message.GuildAsked(..)
    | character_message.GuildPerkAsked(..)
    | character_message.GuildTabAsked(..)
    | character_message.GuildTold(..)
    | character_message.GuildInviteAnswered(..)
    | character_message.GuildDelivered(..)
    | character_message.TradeDelivered(..)
    | character_message.GridFinish(..)
    | character_message.ReportAsked(..)
    | character_message.KeysAsked(..)
    | character_message.Presence(..)
    | character_message.InvitedPresence(..)
    | character_message.FriendsEntered
    | character_message.FriendsRead(..)
    | character_message.WhoEntered
    | character_message.WhoAsked(..)
    | character_message.WhoFound(..)
    | character_message.EntranceAsked(..)
    | character_message.ResetAsked(..) ->
      panic as "the link sends the character only Start, Stop, Pause and Resume"
  }
}

/// The step's end when no ask ends it: the connection ends with a `Stop`, waits for an
/// ask's answer or a timer when the link says it waits, and takes the client's next
/// frame otherwise.
fn finished(
  session session: Session,
  written written: List(Effect(ConnectionEffect(Request))),
) -> exchange.Handled(Session) {
  let effects = list.reverse(written)
  case list.contains(effects, Stop) || game_link.asking(session.linking) {
    True -> Done(session, effects)
    False -> Continue(session, effects)
  }
}

/// What the rest sent the link during its step, taken now: each message of
/// `Session.to_link`, oldest first, after the step's own effects. A step that asks sent
/// none, and one that ends the connection sent only `Ended`.
pub fn delivered(
  handled handled: exchange.Handled(Session),
  now now: Now,
) -> exchange.Handled(Session) {
  case handled {
    Continue(session, effects) ->
      case session.to_link {
        [] -> handled
        [message, ..rest] ->
          taken(
            session: Session(..session, to_link: rest),
            now:,
            input: game_link.CharacterSent(message:),
          )
          |> delivered(now:)
          |> client_connection.prepended(effects:)
      }
    Done(session, effects) ->
      case session.to_link {
        [] -> handled
        [link_message.Ended(..) as message] ->
          taken(
            session: Session(..session, to_link: []),
            now:,
            input: game_link.CharacterSent(message:),
          )
          |> client_connection.prepended(effects:)
        [_, ..] -> panic as "the rest sent the link a message besides its end"
      }
    Asking(session, ..) ->
      case session.to_link {
        [] -> handled
        [_, ..] ->
          panic as "the rest sent the link a message in a step that asks"
      }
  }
}

/// Crashes when the link's stage and the rest's status disagree: the character holds the
/// player (`game_link.playing`) exactly when the rest is not `NotPlaying`, so an input is
/// never routed by one key to the wrong side. Checked at the end of every input.
pub fn agreed(
  handled handled: exchange.Handled(Session),
) -> exchange.Handled(Session) {
  let session = case handled {
    Continue(session, ..) | Asking(session, ..) | Done(session, ..) -> session
  }
  case game_link.playing(session.linking) == { session.status != NotPlaying } {
    True -> handled
    False ->
      panic as "the link's stage and the rest's status disagree about the player"
  }
}
