//// The rule of one game connection: the client's connection to the game
//// server, from the hello through character select to the player in the
//// world. It decides everything; its connection shell carries it out
//// (genesis_prime/connection/shell). The auth server's hand-off gives the
//// session key (genesis_prime/login/auth_connection). Its flows sit one
//// module each under genesis_prime/game/connection/: login, select, world,
//// movement, chat, casting, life, interaction and viewers.
////
//// ```
//// client                    rule                            asks
//// connects                ◀─ 0x3DC{0x0003 hello, realm id}, base key
//// 0x244{0x058F}           ─▶ re-keyed under the session key  ─▶ hand-off: Take(SessionKey)
//// 0x244{0x07E0}           ─▶ claim                           ─▶ sessions: Claim(..)
////                        ◀─ 0x3DC{0x0036}, 0x3DC{0x0117 character list}, session key
//// 0x244{0x025C{0x025B}}   ─▶ create                          ─▶ store: CreateCharacter(..)
//// 0x244{0x07DD}           ─▶ world entry              ─▶ store: LoadCharacter(..), map: Join(..)
//// 0x244{0x038C{kind, inner}} ─▶ in the world, the feature the routing row names
//// 0x244{0x0241}           ─▶ taken and dropped (genesis_prime/game/dropped)
//// 0x244{0x038C{0xC0}}     ─▶ camp done             ─▶ store: SavePlace(..), map: Leave(..)
//// every 60 s (save timer) ─▶ store: SavePlace(..)
//// the map ends; Sessions: TakenOver ◀─ 0x3DC{0x036A reason}; the connection ends
//// ping 0x0, bare          ◀─ pong 0x1, bare
//// ```
////
//// - A message before the hello ends the client's login with 0x801B2 (0x1400370d0, opcode.0x3).
//// - The client re-keys at once on 0x058F; the rule does too (vector.0x14003827c.session_fold).
//// - 0x058F's value, last value and account id are checked (genesis_prime/game/hello_reply).
//// - Frames that arrive during an ask wait in the bytes read and are taken when the answer comes.
//// - An end after the hello writes 0x036A first (lua.Character.OnCharacterList).
//// - Any 0x036A reason drops the client to its error screen, picking only its text (0x1400168a0).
//// - Which feature takes a message is the routing table's row (genesis_prime/game/routing).
//// - 0x038C carries a 5-bit kind, then exactly one whole frame (0x14007e180, opcode.0x38c).
//// - A kind other than 3, 11 or 19 ends the connection (opcode.0x38c.send_kind).
//// - A ping 0 gets a pong 1 (opcode.0x0, genesis_prime/connection/network_message).
//// - An id with no row at the stage is logged unhandled: a warning first, debug on repeats.
//// - A frame over 131,070 bytes is refused at its length field (MessageSizeLimit 0x140335ec0).
//// - More than `client_connection.held_limit` bytes held untaken ends the connection.
//// - More frames than `Settings.rate` allows ends the connection.
//// - A frame the client's reader would refuse ends the connection.
//// - 0x0241 and the dropped rows are taken with nothing sent or logged (opcode.0x241).

import genesis_prime/account_session
import genesis_prime/character/message as character_message
import genesis_prime/client_connection.{
  Broken, Bytes, Connect, Inside, Otherwise, Settled,
}
import genesis_prime/connection/frame.{type Frame, type FrameError}
import genesis_prime/game/character
import genesis_prime/game/character_ask
import genesis_prime/game/connection/casting as connection_casting
import genesis_prime/game/connection/character as connection_character
import genesis_prime/game/connection/chat as connection_chat
import genesis_prime/game/connection/dash as connection_dash
import genesis_prime/game/connection/departures as connection_departures
import genesis_prime/game/connection/dev_command as connection_dev_command
import genesis_prime/game/connection/dropped as connection_dropped
import genesis_prime/game/connection/landing as connection_landing
import genesis_prime/game/connection/level_up as connection_level_up
import genesis_prime/game/connection/life as connection_life
import genesis_prime/game/connection/link_host as connection_link_host
import genesis_prime/game/connection/state.{
  type Session, Asked, Entering, InWorld, NoPlayer, NotPlaying, Present, Session,
  Waiting,
} as connection_state
import genesis_prime/game/connection/unit_host
import genesis_prime/game/connection/unit_timer
import genesis_prime/game/connection/viewers as connection_viewers
import genesis_prime/game/connection/visibility_check
import genesis_prime/game/connection/world as connection_world
import genesis_prime/game/intent
import genesis_prime/game/intent/character as intent_character
import genesis_prime/game/intent/link as intent_link
import genesis_prime/game/intent/reader as intent_reader
import genesis_prime/game/intent/unit as intent_unit
import genesis_prime/game/link as game_link
import genesis_prime/game/movement
import genesis_prime/game/objective
import genesis_prime/game/routing
import genesis_prime/link/exchange.{
  type Answer, type Message, type Request, Continue, ForUnit, SentByChat,
  SentBySessions,
}
import genesis_prime/message/create_character
import genesis_prime/message/world_message
import genesis_prime/shared/player_change
import genesis_prime/shared/strike_tell
import genesis_prime/shared/unit_facts
import genesis_prime/step.{
  type ConnectionEffect, type ConnectionEvent, type ConnectionInput,
  type ConnectionRule, type ConnectionStep, type Effect, type Event, type Now,
  type Outcome, type TimerId, type WatchId, Effects, OwnEvent, Stopping,
  TimerFired, WatchEnded, Woken,
}
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/out
import genesis_prime/unit/state as unit_state
import genesis_prime/world_map/unit_address.{type UnitAddress}
import gleam/bool
import gleam/list
import gleam/option.{None, Some}
import gleam/set

/// The rule's name in a recording's header and in the server's tree.
pub const rule_name = "genesis_prime/game/connection"

/// What every game connection is made with, at start
/// (genesis_prime/game/connection/state).
pub type Settings =
  connection_state.Settings

/// Where the connection is. Once accepted, the state keeps the connection and
/// the peer for every log line it writes.
pub opaque type State {
  NotAccepted(settings: Settings)
  Connected(session: Session)
}

/// The longest the rule can hold the client's frames untaken, given how long
/// an ask may take: frames that arrive while an ask is out or the claim waits
/// are counted against the rate only when the answer comes. The longest run
/// without a frame taken is two asks in a row (the hand-off's then the claim,
/// or the store's then the map's) and the waits between the claims a Sessions
/// that is not running gets, `claim_retries` of `claim_wait_ms`. A rate's burst
/// must hold what a client sends at its rate through that
/// (`genesis_prime/client_connection.bucket`).
pub fn longest_wait_ms(ask_deadline_ms ask_deadline_ms: Int) -> Int {
  2 * ask_deadline_ms + game_link.claim_wait_ms * game_link.claim_retries
}

/// The rule as its connection shell runs it.
pub fn rule(
  settings: Settings,
) -> ConnectionRule(Settings, State, Request, Message, Answer) {
  step.Rule(name: rule_name, settings:, new:, step:)
}

/// The rule's first state.
pub fn new(settings: Settings) -> State {
  NotAccepted(settings:)
}

/// One input in, the new state and what the shell must do out.
pub fn step(
  state state: State,
  input input: ConnectionInput(Message, Answer),
) -> #(State, ConnectionStep(Request)) {
  case state {
    NotAccepted(settings:) ->
      case
        client_connection.hear(input.event, about: step.no_one, stopping: fn() {
          []
        })
      {
        Connect(connection:, peer:, seed:) -> {
          let #(linking, outs) =
            game_link.accepted(
              settings: connection_state.link_settings(settings),
              connection:,
            )
          let session =
            Session(
              settings:,
              link: client_connection.link(
                connection:,
                peer:,
                seed:,
                bucket: settings.rate,
                now: input.now,
              ),
              pending: <<>>,
              linking:,
              to_link: [],
              to_character: [],
              unhandled_channels_logged: set.new(),
              unknown_zones_logged: set.new(),
              next_whisper: 1,
              carried: connection_state.Carried(
                move_seq: 0,
                report_seq: 0,
                unrelayed_logged: set.new(),
              ),
              plays: 0,
              paused: False,
              status: NotPlaying,
            )
          settled(
            handled: connection_link_host.carried_out(
              session:,
              now: input.now,
              outs:,
              written: [],
            ),
            now: input.now,
          )
        }
        Bytes(..) | client_connection.Outcome(..) -> #(
          state,
          client_connection.before_accepted(rule: "game"),
        )
        Otherwise(step:) -> #(state, step)
      }
    Connected(session:) ->
      connected(session:, now: input.now, event: input.event)
  }
}

fn connected(
  session session: Session,
  now now: Now,
  event event: Event(ConnectionEvent(Message, Answer)),
) -> #(State, ConnectionStep(Request)) {
  case event {
    OwnEvent(Woken(message: SentBySessions(message:))) ->
      settled(handled: sessions_sent(session:, now:, message:), now:)
    OwnEvent(Woken(message: ForUnit(address:, sent:))) ->
      settled(handled: unit_sent(session:, now:, address:, sent:), now:)
    OwnEvent(Woken(message: SentByChat(tell:))) ->
      settled(handled: connection_character.told(session:, now:, tell:), now:)
    WatchEnded(watch:) ->
      settled(handled: watch_ended(session:, now:, watch:), now:)
    OwnEvent(TimerFired(timer:)) ->
      settled(handled: timer_fired(session:, now:, timer:), now:)
    OwnEvent(step.PeerClosed)
    | OwnEvent(step.ReadFailed(failure: step.Closed))
    | OwnEvent(step.WriteFailed(failure: step.Closed)) ->
      ended(session:, now:, cause: game_link.PeerClosed)
    OwnEvent(step.ReadFailed(failure:))
    | OwnEvent(step.WriteFailed(failure:)) ->
      ended(
        session:,
        now:,
        cause: game_link.SocketFailed(
          text: client_connection.socket_failed_text(failure),
        ),
      )
    Stopping(deadline_ms:) ->
      ended(session:, now:, cause: game_link.Stopping(deadline_ms:))
    OwnEvent(step.Accepted(..))
    | OwnEvent(step.Read(..))
    | OwnEvent(step.Answered(..)) -> heard(session:, now:, event:)
  }
}

/// An input that ends the connection: the link decides how (genesis_prime/game/link). With a
/// player in the world it tells the character to stop, which saves the player's place
/// within the time the cause leaves; with none it ends the connection itself.
fn ended(
  session session: Session,
  now now: Now,
  cause cause: game_link.Cause,
) -> #(State, ConnectionStep(Request)) {
  settled(
    handled: connection_link_host.taken(
      session:,
      now:,
      input: game_link.EndsFor(cause:),
    ),
    now:,
  )
}

/// An input the client's side or an ask's outcome gives, sorted by what every
/// client connection rule does alike.
fn heard(
  session session: Session,
  now now: Now,
  event event: Event(ConnectionEvent(Message, Answer)),
) -> #(State, ConnectionStep(Request)) {
  case
    client_connection.hear(
      event,
      about: connection_state.about_of(session),
      stopping: fn() { [] },
    )
  {
    Bytes(bytes:) ->
      case
        client_connection.hold(
          session:,
          held: session.pending,
          bytes:,
          about: connection_state.about_of(session),
        )
      {
        Error(handled) -> settled(handled:, now:)
        Ok(pending) -> {
          let session = Session(..session, pending:)
          case asking(session) {
            // A frame is taken only once the answer to the ask in flight comes.
            True -> #(Connected(session), Effects([]))
            False ->
              client_connection.drive(session:, flow: flow(now), carried: [])
          }
        }
      }
    client_connection.Outcome(outcome:) ->
      settled(handled: answered(session:, now:, outcome:), now:)
    Connect(..) -> #(
      Connected(session),
      client_connection.accepted_again(
        about: connection_state.about_of(session),
        rule: "game",
      ),
    )
    Otherwise(step:) -> #(Connected(session), step)
  }
}

/// What an input decided, carried out as the rule takes the client's frames at
/// the time of the input.
fn settled(
  handled handled: exchange.Handled(Session),
  now now: Now,
) -> #(State, ConnectionStep(Request)) {
  client_connection.settle(
    handled: input_settled(handled:, now:),
    flow: flow(now),
    carried: [],
  )
}

/// What every input of a player decided, finished in one order: what the unit left for the
/// character taken (`Session.to_character`), what the rest sent the link delivered, the casts whose
/// persistence stopped holding ended, each creature told what the player's casts now hold
/// on it, the sight rechecked and the turn-in completed. The two that follow change no cast
/// state, so nothing after the tell changes a node.
fn input_settled(
  handled handled: exchange.Handled(Session),
  now now: Now,
) -> exchange.Handled(Session) {
  connection_link_host.agreed(handled: connection_character.completing(
    handled: connection_character.unit_after(
      handled: creatures_told(
        handled: connection_character.unit_after(
          handled: connection_link_host.delivered(
            handled: connection_character.delivered(handled:, now:),
            now:,
          ),
          now:,
          leaf: fn(entered, rules) {
            connection_casting.persisted(entered:, rules:, now:)
          },
        ),
        now:,
      ),
      now:,
      leaf: fn(entered, rules) { visibility_check.checked(entered:, rules:) },
    ),
    now:,
  ))
}

/// What an input decided, with each creature told what the player's casts now hold on it
/// (`creature_view.compared`) after the input's own effects. It runs at the end of each
/// input of a player in the world that goes on, an ask's status included (an input held or
/// dropped while an ask is out), and keeps the compare's record in whatever status the player
/// is held in, so a change is told once: the answer's handler reads the record back from the
/// status. An input that ends in an ask is told at the end of the next input that goes on,
/// the compare being against what each creature was told.
fn creatures_told(
  handled handled: exchange.Handled(Session),
  now now: Now,
) -> exchange.Handled(Session) {
  case handled {
    Continue(session:, effects:) ->
      case connection_state.entered_of(session.status) {
        Some(entered) -> {
          let #(compared, told) = connection_casting.creatures_settled(entered:)
          let #(session, written) =
            unit_host.written(
              session: connection_state.with_entered_in_any_status(
                session:,
                change: fn(entered) {
                  unit_state.State(..entered, cast: compared)
                },
              ),
              now:,
              unit: entered,
              outs: told,
            )
          Continue(session, list.append(effects, written))
        }
        None -> handled
      }
    exchange.Asking(..) | exchange.Done(..) -> handled
  }
}

/// Whether an ask is in flight, so the frames after the one that asked wait: the link's
/// (`game_link.asking`) or the rest's.
fn asking(session: Session) -> Bool {
  game_link.asking(session.linking)
  || case session.status {
    Waiting(..) -> True
    InWorld(..) | NotPlaying -> False
  }
}

/// How the rule takes the client's frames, at the time of an input.
fn flow(now: Now) -> client_connection.Flow(Session, Frame, FrameError, State) {
  client_connection.Flow(
    pending: fn(session: Session) { session.pending },
    take: frame.take,
    taking: fn(session, whole, rest) {
      input_settled(
        handled: handle(
          session: Session(..session, pending: rest),
          now:,
          frame: whole,
        ),
        now:,
      )
    },
    refused: fn(session, error) {
      broken(
        session:,
        now:,
        text: "the bytes are no frame: " <> frame.describe(error),
      )
    },
    charged: fn(session) {
      client_connection.charge(
        session:,
        link: session.link,
        now:,
        about: connection_state.about_of(session),
        relinked: fn(link) { Session(..session, link:) },
      )
    },
    connected: Connected,
  )
}

/// What one whole frame does: the network layer's messages first, then the
/// message in the client's wrapper.
fn handle(
  session session: Session,
  now now: Now,
  frame whole: Frame,
) -> exchange.Handled(Session) {
  case
    client_connection.open(
      session:,
      about: connection_state.about_of(session),
      server: "game",
      frame: whole,
      cipher: game_link.cipher(session.linking),
    )
  {
    Settled(handled:) -> handled
    Inside(inner:) -> inner_message(session:, now:, inner:)
    Broken(text:) -> broken(session:, now:, text:)
  }
}

/// What the message in the client's wrapper does. With no player the link rule decides
/// (genesis_prime/game/link): the routing table says which owner takes it
/// (genesis_prime/game/routing), and a message with no row is logged as unhandled. With the
/// character holding the player the table's row sends it on: the link's own messages here
/// are the host's (`link_message`), and the rest takes the others from inside 0x038C.
fn inner_message(
  session session: Session,
  now now: Now,
  inner inner: Frame,
) -> exchange.Handled(Session) {
  case game_link.playing(session.linking) {
    False ->
      connection_link_host.taken(
        session:,
        now:,
        input: game_link.ClientSent(inner:),
      )
    True ->
      case connection_state.standing(session) {
        Present(..) -> routed(session:, now:, inner:)
        connection_state.Paused(..) ->
          connection_state.end_for(
            session:,
            now:,
            text: "a frame was taken while the character was paused",
          )
        NoPlayer ->
          connection_state.end_for(
            session:,
            now:,
            text: "the link is playing and the rest holds no player",
          )
      }
  }
}

/// A message in the client's wrapper with the player in the world, given to the owner the
/// table names, or logged as unhandled when it has no row there. Only the link's own
/// messages arrive in the wrapper.
fn routed(
  session session: Session,
  now now: Now,
  inner inner: Frame,
) -> exchange.Handled(Session) {
  case
    routing.routed(
      stage: routing.AtWorld,
      arrival: routing.OnItsOwn,
      message_id: inner.message_id,
    )
  {
    Ok(routing.Routed(owner: routing.Link, ..)) ->
      link_message(session:, now:, inner:)
    Ok(routing.Routed(owner: routing.Unit, ..))
    | Ok(routing.Routed(owner: routing.Character, ..))
    | Ok(routing.Routed(owner: routing.CharacterAfterUnit, ..)) ->
      connection_state.misrouted(session:, now:, inner:)
    Error(Nil) -> unhandled(session:, now:, message_id: inner.message_id)
  }
}

/// A message of the link's own with the player in the world: its bytes are read into an
/// intent (genesis_prime/game/intent/link), and a body the client's reader would refuse
/// ends the connection.
fn link_message(
  session session: Session,
  now now: Now,
  inner inner: Frame,
) -> exchange.Handled(Session) {
  case intent.for_link(message_id: inner.message_id, body: inner.body) {
    Error(refusal) ->
      connection_state.end_for(
        session:,
        now:,
        text: intent_reader.describe(refusal:),
      )
    Ok(intent) -> link_intent(session:, now:, inner:, intent:)
  }
}

/// What the link's message means with the player in the world: 0x038C carries the
/// player's messages, the reports and requests are taken and dropped, and the hello's reply
/// a second time and the messages of character select and of the play request are not
/// the client's to send here.
fn link_intent(
  session session: Session,
  now now: Now,
  inner inner: Frame,
  intent intent: intent_link.Intent,
) -> exchange.Handled(Session) {
  case intent {
    intent_link.WorldCarried(carried:) ->
      world_carried(session:, now:, carried:)
    intent_link.Dropped(report:) ->
      connection_dropped.dropped_message(session:, now:, report:)
    intent_link.HelloReplied(..) ->
      connection_state.end_for(
        session:,
        now:,
        text: "0x058F was sent a second time",
      )
    intent_link.CharacterListAsked
    | intent_link.CharacterCreateAsked(..)
    | intent_link.CharacterDeleteAsked(..)
    | intent_link.CharacterRenameAsked(..)
    | intent_link.PlayAsked(..) ->
      connection_state.misrouted(session:, now:, inner:)
  }
}

/// A whole frame of a message the rule does not take with the player in the world: the
/// link logs it as unhandled, a warning the first time its id comes on the connection and
/// a debug line for each repeat, since the client sends some of them on every move.
fn unhandled(
  session session: Session,
  now now: Now,
  message_id message_id: Int,
) -> exchange.Handled(Session) {
  connection_link_host.taken(
    session:,
    now:,
    input: game_link.NotTaken(message_id:),
  )
}

/// What the player's movement message gave, with the procs the movement raised fired
/// (`connection_casting.moved`, from the movement before the message) when the
/// connection goes on; a message that asks or ends the connection fires none. What the move
/// left for the character is taken first, so the objective frames (0x361) come before the procs'.
fn procs_after_movement(
  now now: Now,
  from from: movement.State,
  handled handled: exchange.Handled(Session),
) -> exchange.Handled(Session) {
  let taken = connection_character.delivered(handled:, now:)
  case taken {
    Continue(session, written) ->
      connection_character.unit_taken(session:, now:, leaf: fn(entered, rules) {
        connection_casting.moved(entered:, rules:, now:, from:)
      })
      |> client_connection.prepended(effects: written)
    exchange.Asking(..) | exchange.Done(..) -> taken
  }
}

/// The client's 0x038C: a 5-bit kind and one whole inner frame
/// (opcode.0x38c), which is every message the client sends in the world. The
/// routing table says which owner takes the inner message with the player in
/// the world (genesis_prime/game/routing), and any other is logged as unhandled
/// under its own id. A kind the client never writes (genesis_prime/game/routing),
/// a body that holds no whole frame, or bytes after it, are ones the client never
/// writes, and end the connection.
fn world_carried(
  session session: Session,
  now now: Now,
  carried carried: world_message.WorldMessage,
) -> exchange.Handled(Session) {
  case game_link.world_inner(carried:) {
    Error(unopened) ->
      connection_state.end_for(
        session:,
        now:,
        text: game_link.describe_unopened(unopened:),
      )
    Ok(whole) ->
      case connection_state.standing(session) {
        Present(character:, entered:, ..) ->
          world_owned(session:, now:, character:, entered:, whole:)
        NoPlayer | connection_state.Paused(..) ->
          unhandled(session:, now:, message_id: whole.message_id)
      }
  }
}

/// A message inside 0x038C with the player in the world, given to the owner the
/// table names: the link's own, the unit's, or the character's.
fn world_owned(
  session session: Session,
  now now: Now,
  character character: character.State,
  entered entered: unit_state.State,
  whole whole: Frame,
) -> exchange.Handled(Session) {
  case
    routing.routed(
      stage: routing.AtWorld,
      arrival: routing.InsideWorldMessage,
      message_id: whole.message_id,
    )
  {
    Ok(routing.Routed(owner: routing.Link, ..)) ->
      link_message(session:, now:, inner: whole)
    Ok(routing.Routed(owner: routing.Unit, ..)) ->
      world_unit_message(session:, now:, character:, entered:, whole:)
    Ok(routing.Routed(owner: routing.Character, ..))
    | Ok(routing.Routed(owner: routing.CharacterAfterUnit, ..)) ->
      world_character_intent(session:, now:, entered:, whole:)
    Error(Nil) -> unhandled(session:, now:, message_id: whole.message_id)
  }
}

/// A message of the unit's own: its bytes are read into an intent
/// (genesis_prime/game/intent/unit), and a body the client's reader would refuse
/// ends the connection. The unit's rule takes it from the unit's state.
fn world_unit_message(
  session session: Session,
  now now: Now,
  character character: character.State,
  entered entered: unit_state.State,
  whole whole: Frame,
) -> exchange.Handled(Session) {
  case intent.for_unit(message_id: whole.message_id, body: whole.body) {
    Error(refusal) ->
      connection_state.end_for(
        session:,
        now:,
        text: intent_reader.describe(refusal:),
      )
    Ok(intent) ->
      world_unit_intent(session:, now:, character:, entered:, intent:)
  }
}

/// What the unit does with what the client asked of it.
fn world_unit_intent(
  session session: Session,
  now now: Now,
  character character: character.State,
  entered entered: unit_state.State,
  intent intent: intent_unit.Intent,
) -> exchange.Handled(Session) {
  case intent {
    intent_unit.Moving(movement:) ->
      procs_after_movement(
        now:,
        from: entered.movement,
        handled: unit_host.moving(
          session:,
          now:,
          entered:,
          movement:,
          followed: zone_followed,
        ),
      )
    intent_unit.Camping(camp:) ->
      connection_world.camp_message(session:, now:, entered:, asked: camp)
    intent_unit.Casting(cast:) ->
      connection_character.unit_taken(session:, now:, leaf: fn(entered, rules) {
        connection_casting.cast_message(entered:, rules:, now:, asked: cast)
      })
    intent_unit.Activating(press:) ->
      connection_character.unit_taken(session:, now:, leaf: fn(entered, rules) {
        connection_casting.activate_message(entered:, rules:, now:, press:)
      })
    intent_unit.ShortcutPressed(press:) ->
      connection_character.unit_taken(session:, now:, leaf: fn(entered, rules) {
        connection_casting.shortcut_message(entered:, rules:, now:, press:)
      })
    intent_unit.UnitActivated(activation:) ->
      connection_character.unit_taken(session:, now:, leaf: fn(entered, rules) {
        connection_casting.activate_unit_message(
          entered:,
          rules:,
          now:,
          activation:,
          use_targets: objective.use_targets(
            log: character.quests,
            tables: rules.tables,
            scripts: session.settings.script_rows,
          ),
        )
      })
    intent_unit.ItemUsed(request:) ->
      connection_character.unit_taken(session:, now:, leaf: fn(entered, rules) {
        connection_casting.item_use_message(
          entered:,
          rules:,
          now:,
          press: request,
        )
      })
    intent_unit.ResurrectionChosen(choice:) ->
      connection_life.life_message(session:, now:, entered:, chosen: choice)
    intent_unit.LevelReplayed(asked:) ->
      connection_character.unit_taken(session:, now:, leaf: fn(entered, rules) {
        connection_level_up.take_message(entered:, rules:, now:, asked:)
      })
    intent_unit.InnateChosen(chosen:) ->
      connection_world.innate_message(session:, now:, entered:, chosen:)
    intent_unit.Dashing(kind:, direction:) ->
      connection_character.unit_taken(session:, now:, leaf: fn(entered, rules) {
        connection_dash.take_message(entered:, rules:, kind:, direction:)
      })
  }
}

/// The chat's zone channel follows the zone the client reported: the character takes the
/// unit's report and decides what to write and whom to tell.
fn zone_followed(
  session session: Session,
  now now: Now,
  entered entered: unit_state.State,
  world_zone_id world_zone_id: Int,
  by by: movement.ReportedBy,
) -> #(Session, List(Effect(ConnectionEffect(Request)))) {
  let event = case by {
    movement.ReportedByTerrainReady ->
      character_message.TerrainReady(world_zone_id:)
    movement.ReportedByZoneChanged(..) ->
      character_message.ZoneChanged(world_zone_id:)
  }
  case
    connection_character.taken(
      session:,
      now:,
      message: character_message.Event(
        from: entered.address,
        facts: unit_state.event_facts_of(
          entered:,
          tables: session.settings.tables,
          now:,
        ),
        event:,
      ),
    )
  {
    Continue(session, written) -> #(session, written)
    exchange.Asking(..) | exchange.Done(..) ->
      panic as "the character asked or ended the connection on a zone report"
  }
}

/// A message of the character's: its bytes are read into an intent
/// (genesis_prime/game/intent/character), and a body the client's reader would
/// refuse ends the connection. The facts of the unit are read once, now, and given to the
/// character's rule with the intent.
fn world_character_intent(
  session session: Session,
  now now: Now,
  entered entered: unit_state.State,
  whole whole: Frame,
) -> exchange.Handled(Session) {
  case intent.for_character(message_id: whole.message_id, body: whole.body) {
    Error(intent_reader.NotTheOwners(..)) ->
      connection_state.misrouted(session:, now:, inner: whole)
    Error(refusal) ->
      connection_state.end_for(
        session:,
        now:,
        text: intent_reader.describe(refusal:),
      )
    Ok(intent) -> {
      // Every character rule is given the units, the player's life and its place as
      // they stand now, never an empty stand-in.
      let facts = unit_state.facts_of(entered:, now:)
      character_intent(session:, now:, facts:, intent:)
    }
  }
}

/// What the character does with what the client asked of it.
fn character_intent(
  session session: Session,
  now now: Now,
  facts facts: unit_facts.Facts,
  intent intent: intent_character.Intent,
) -> exchange.Handled(Session) {
  case intent {
    intent_character.Chat(asked:) ->
      connection_dev_command.chat_message(session:, now:, facts:, asked:)
    intent_character.ActionSetSaved(..) ->
      connection_link_host.taken(
        session:,
        now:,
        input: game_link.IntentTaken(intent:),
      )
    intent_character.Interaction(..)
    | intent_character.Quest(..)
    | intent_character.QuestTurnedIn(..) ->
      connection_link_host.taken(
        session:,
        now:,
        input: game_link.IntentTaken(intent:),
      )
    intent_character.Inventory(..)
    | intent_character.Purchase(..)
    | intent_character.BuyBack(..)
    | intent_character.Sale(..) ->
      connection_link_host.taken(
        session:,
        now:,
        input: game_link.IntentTaken(intent:),
      )
  }
}

/// The heal rows another player's connection told this player, taken by the unit.
fn player_struck(
  session session: Session,
  now now: Now,
  strike strike: strike_tell.PlayerStrike,
) -> exchange.Handled(Session) {
  let #(session, effects) =
    unit_host.stepped(session:, now:, leaf: fn(entered, rules) {
      connection_landing.struck(entered:, rules:, now:, strike:)
    })
  Continue(session, effects)
}

/// A change another player's cast holds on this player, taken by the unit.
fn player_changed(
  session session: Session,
  now now: Now,
  change change: player_change.PlayerChange,
) -> exchange.Handled(Session) {
  let #(session, effects) =
    unit_host.stepped(session:, now:, leaf: fn(entered, rules) {
      connection_landing.changed(entered:, rules:, now:, change:)
    })
  Continue(session, effects)
}

/// The ids of the client's messages the rule takes: each row of the routing
/// table (genesis_prime/game/routing), and 0x025B, the create request that
/// 0x025C carries. A stage takes some of them: before the hello reply only
/// 0x058F, in the world 0x038C and, from inside it, the movement and camp
/// messages. The coverage measure counts all of them as handled.
pub fn taken_message_ids() -> List(Int) {
  list.flatten([
    [create_character.message_id],
    routing.message_ids(arrival: routing.OnItsOwn),
    carried_message_ids(),
  ])
}

/// The ids of the client's messages the rule takes only from inside 0x038C with
/// the player in the world: the movement and camp messages. Sent on their own,
/// as the client never does, or with no player in the world, they are logged as
/// unhandled.
pub fn carried_message_ids() -> List(Int) {
  routing.message_ids(arrival: routing.InsideWorldMessage)
}

/// The answer to the ask in flight. What other processes sent and the connection's own timers
/// that fired meanwhile are taken after it, in the order they arrived: the shell takes no input
/// but the answer while an ask is out (`genesis_prime/step/asking`). The client's frames read
/// meanwhile are taken first (`client_connection.settle`), before what is in the mailbox.
fn answered(
  session session: Session,
  now now: Now,
  outcome outcome: Outcome(Answer),
) -> exchange.Handled(Session) {
  use <- bool.lazy_guard(
    when: !game_link.playing(session.linking),
    return: fn() {
      connection_link_host.taken(
        session:,
        now:,
        input: game_link.AskAnswered(outcome:),
      )
    },
  )
  case session.status {
    NotPlaying ->
      connection_state.end_for(
        session:,
        now:,
        text: "the link is playing and the rest holds no player",
      )
    Waiting(holder:, on: Entering(entry:, from:)) ->
      connection_world.entry_answered(
        session:,
        now:,
        holder:,
        entry:,
        from:,
        outcome:,
      )
    Waiting(holder:, on: Asked(character:, ..)) ->
      case option.then(character.asking, character_ask.saved_then) {
        Some(_) ->
          connection_world.save_answered(
            session:,
            now:,
            holder:,
            character:,
            outcome:,
          )
        None -> connection_world.ask_answered(session:, now:, holder:, outcome:)
      }
    // The rest asks only from a status that waits for the answer and `InWorld` waits for
    // none, so an answer there is the link's: the claim made again with the player paused.
    InWorld(..) ->
      connection_link_host.taken(
        session:,
        now:,
        input: game_link.AskAnswered(outcome:),
      )
  }
}

/// What another process sent to a unit of the connection (`ForUnit`), taken at
/// this one entry point: only while the player is in the world, and only when
/// the address is the player's own (genesis_prime/world_map/unit_address). Any other is
/// dropped: it was sent to an earlier unit of the connection, before a camp or the
/// Holocrypt, and reaches a later one whose client holds none of the earlier units and
/// whose creatures and viewers are others. A dropped strike finds no answer, and the
/// caster's deadline leaves the player out.
fn unit_sent(
  session session: Session,
  now now: Now,
  address address: UnitAddress,
  sent sent: exchange.StaySent,
) -> exchange.Handled(Session) {
  case connection_state.held_in_the_world(session) {
    Some(#(_, entered)) if entered.address == address ->
      case sent {
        exchange.SentByMap(notice:) ->
          connection_viewers.map_sent(session:, now:, entered:, notice:)
        exchange.SentByPeer(news:) ->
          connection_viewers.viewer_takes(session:, now:, entered:, news:)
        exchange.SentByMove(move:) ->
          connection_viewers.move_sent(session:, now:, entered:, move:)
        exchange.SentByLine(said:) ->
          connection_chat.said_sent(session:, entered:, said:)
        exchange.SentByFoe(fight:) ->
          connection_life.foe_taken(session:, now:, entered:, fight:)
        exchange.SentByTarget(answered:) ->
          connection_character.unit_taken(
            session:,
            now:,
            leaf: fn(entered, rules) {
              connection_casting.target_taken(entered:, rules:, now:, answered:)
            },
          )
        exchange.SentByPlayer(tell:) ->
          case tell {
            exchange.Strike(strike:) -> player_struck(session:, now:, strike:)
            exchange.Change(change:) -> player_changed(session:, now:, change:)
            exchange.Answer(answered:) ->
              connection_character.unit_taken(
                session:,
                now:,
                leaf: fn(entered, rules) {
                  connection_casting.player_taken(
                    entered:,
                    rules:,
                    now:,
                    answered:,
                  )
                },
              )
            exchange.Event(event:) ->
              connection_character.unit_taken(
                session:,
                now:,
                leaf: fn(entered, rules) {
                  connection_casting.ally_event_taken(
                    entered:,
                    rules:,
                    now:,
                    event:,
                  )
                },
              )
          }
        exchange.SentByKill(credit:) ->
          // The experience first, then the kill's objectives, in the character's one step; a
          // connection the experience ended counts nothing.
          connection_character.taken(
            session:,
            now:,
            message: character_message.Event(
              from: entered.address,
              facts: unit_state.event_facts_of(
                entered:,
                tables: session.settings.tables,
                now:,
              ),
              event: character_message.Killed(credit:),
            ),
          )
      }
    Some(_) | None -> Continue(session, [])
  }
}

/// One of the connection's own timers fired: the claim's, or one the stay runs.
fn timer_fired(
  session session: Session,
  now now: Now,
  timer timer: TimerId,
) -> exchange.Handled(Session) {
  case timer == game_link.claim_timer {
    True -> claim_wait_over(session:, now:, timer:)
    False -> timer_fired_in_the_stay(session:, now:, timer:)
  }
}

/// One of the connection's own timers fired that is not the claim's. A stay timer that fires
/// while the character is paused is a bug: the pause cancelled it.
fn timer_fired_in_the_stay(
  session session: Session,
  now now: Now,
  timer timer: TimerId,
) -> exchange.Handled(Session) {
  use <- bool.lazy_guard(
    when: connection_state.stay_timer_fired_paused(session:, timer:),
    return: fn() {
      connection_state.end_for(
        session:,
        now:,
        text: "a stay timer fired while the character was paused, which cancelled it",
      )
    },
  )
  timer_due(session:, now:, timer:)
}

/// A timer of the connection fired and is taken now: the save timer's, the quest
/// reset's or the quest deadline's, the item expiry's, a cast's, a strike's, the class resource's, the
/// player's regeneration's, a departures terminal's move's, or the claim's.
fn timer_due(
  session session: Session,
  now now: Now,
  timer timer: TimerId,
) -> exchange.Handled(Session) {
  case timer {
    _ if timer == connection_state.save_timer ->
      connection_world.save_due(session:, now:)
    _ if timer == connection_state.quest_reset_timer ->
      connection_world.quest_reset_due(session:, now:)
    _ if timer == connection_state.quest_deadline_timer ->
      connection_world.quest_deadline_due(session:, now:)
    _ if timer == connection_state.item_expiry_timer ->
      connection_world.item_expiry_due(session:, now:)
    _ -> other_timer_fired(session:, now:, timer:)
  }
}

/// A timer fired that is not the save, quest reset or quest deadline timer: a cast's,
/// a strike's, the class resource's, the player's regeneration's, a departures
/// terminal's move's, or the claim's.
fn other_timer_fired(
  session session: Session,
  now now: Now,
  timer timer: TimerId,
) -> exchange.Handled(Session) {
  case unit_timer.of(timer:) {
    Error(Nil) -> claim_wait_over(session:, now:, timer:)
    Ok(unit_message.RegenerationTimer(..)) ->
      connection_life.regeneration_due(session:, now:, timer:)
    Ok(unit_message.DeparturesTimer) ->
      connection_departures.due(session:, now:)
    Ok(unit_message.CastTimer(..) as owned)
    | Ok(unit_message.StrikeTimer as owned)
    | Ok(unit_message.ResourceTimer(..) as owned) ->
      connection_character.unit_taken(session:, now:, leaf: fn(entered, rules) {
        case unit_timer.fired(entered:, rules:, now:, timer: owned) {
          Ok(done) -> done
          Error(Nil) -> #(entered, [
            out.End(
              text: "a timer of the life or the departures reached the unit's core",
            ),
          ])
        }
      })
  }
}

/// The claim timer fired: the link claims again. A timer the rule did not start, or one that
/// fires when the link is not waiting on it, is a bug.
fn claim_wait_over(
  session session: Session,
  now now: Now,
  timer timer: TimerId,
) -> exchange.Handled(Session) {
  connection_link_host.taken(session:, now:, input: game_link.TimerDue(timer:))
}

/// The end of a watch the rule opened. Sessions' (`sessions_watch`): the link waits on the
/// claim timer, then claims the account again from where it is, in character select or in
/// the world, with the character paused. The player's chat service's: the chat's own. The
/// player's map (`map_watch`): the player is gone from the world, so the client is told the
/// server failed (0x036A reason 8) and the connection ends. A watch this rule did not open,
/// or one that ends where the connection holds none, is a bug.
fn watch_ended(
  session session: Session,
  now now: Now,
  watch watch: WatchId,
) -> exchange.Handled(Session) {
  case
    game_link.playing(session.linking) && watch != game_link.sessions_watch,
    session.status
  {
    True, InWorld(..) ->
      case connection_character.whisper_watch_ended(session:, now:, watch:) {
        Ok(handled) -> handled
        Error(Nil) -> connection_world.map_watch_ended(session:, now:, watch:)
      }
    True, _ -> connection_world.map_watch_ended(session:, now:, watch:)
    False, _ ->
      connection_link_host.taken(
        session:,
        now:,
        input: game_link.WatchEnded(watch:),
      )
  }
}

/// What Sessions sent the connection: the link's, whether or not the character holds the
/// player.
fn sessions_sent(
  session session: Session,
  now now: Now,
  message message: account_session.Outgoing,
) -> exchange.Handled(Session) {
  connection_link_host.taken(
    session:,
    now:,
    input: game_link.SessionsSent(message:),
  )
}

/// The client's bytes or wrapper are broken: the link ends the connection, after the save
/// of the player's place when the character holds one.
fn broken(
  session session: Session,
  now now: Now,
  text text: String,
) -> exchange.Handled(Session) {
  connection_link_host.taken(
    session:,
    now:,
    input: game_link.EndsFor(cause: game_link.Broken(text:)),
  )
}
