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

import genesis_prime/client_connection.{
  type Answer, type Message, type Request, AskHandOff, Broken, Bytes, Connect,
  Continue, ForUnit, Inside, Otherwise, SentByChat, SentBySessions, Settled,
}
import genesis_prime/connection/cipher.{type Cipher}
import genesis_prime/connection/encrypted_frame.{GameWrapper}
import genesis_prime/connection/frame.{type Frame, type FrameError}
import genesis_prime/connection/hello
import genesis_prime/game/cast/state as cast_state
import genesis_prime/game/character_select
import genesis_prime/game/chat
import genesis_prime/game/connection/casting as connection_casting
import genesis_prime/game/connection/chat as connection_chat
import genesis_prime/game/connection/dash as connection_dash
import genesis_prime/game/connection/departures as connection_departures
import genesis_prime/game/connection/dev_command as connection_dev_command
import genesis_prime/game/connection/dropped as connection_dropped
import genesis_prime/game/connection/effects as connection_effects
import genesis_prime/game/connection/experience as connection_experience
import genesis_prime/game/connection/interaction as connection_interaction
import genesis_prime/game/connection/inventory as connection_inventory
import genesis_prime/game/connection/item_spend as connection_item_spend
import genesis_prime/game/connection/landing as connection_landing
import genesis_prime/game/connection/level_up as connection_level_up
import genesis_prime/game/connection/life as connection_life
import genesis_prime/game/connection/limited_action_set as connection_limited_action_set
import genesis_prime/game/connection/login as connection_login
import genesis_prime/game/connection/movement as connection_movement
import genesis_prime/game/connection/objective as connection_objective
import genesis_prime/game/connection/quest as connection_quest
import genesis_prime/game/connection/quest_turn_in as connection_quest_turn_in
import genesis_prime/game/connection/resource as connection_resource
import genesis_prime/game/connection/select as connection_select
import genesis_prime/game/connection/state.{
  type Ending, type Session, type Status, AwaitingHelloReply, Busy, Buying,
  ClaimingSession, Ending, EnteringWorld, Granting, Greeting, InCharacterSelect,
  InWorld, LeavingMap, MovingItem, Present, SavingPlace, Selecting, Selling,
  Session, SpendingCharge, Summoning, TakingSessionKey, TurningIn,
  WaitingToClaim,
} as connection_state
import genesis_prime/game/connection/vendor_purchase as connection_vendor_purchase
import genesis_prime/game/connection/vendor_sale as connection_vendor_sale
import genesis_prime/game/connection/viewers as connection_viewers
import genesis_prime/game/connection/visibility_check
import genesis_prime/game/connection/world as connection_world
import genesis_prime/game/dash
import genesis_prime/game/departures
import genesis_prime/game/hello_reply
import genesis_prime/game/intent/character as intent_character
import genesis_prime/game/intent/link as intent_link
import genesis_prime/game/movement
import genesis_prime/game/objective
import genesis_prime/game/player_life
import genesis_prime/game/routing
import genesis_prime/game/shown
import genesis_prime/game/strike
import genesis_prime/game/world_entry
import genesis_prime/hand_off.{type Holder, SessionKey, Take}
import genesis_prime/login/guid
import genesis_prime/message/create_character
import genesis_prime/message/disconnect_reason.{LostUserServer}
import genesis_prime/message/game_hello_reply.{type GameHelloReply}
import genesis_prime/message/world_message
import genesis_prime/shared/class_resource
import genesis_prime/step.{
  type ConnectionEffect, type ConnectionEvent, type ConnectionInput,
  type ConnectionRule, type ConnectionStep, type Effect, type Event, type Now,
  type Outcome, type TimerId, type WatchId, Effects, LogDebug, LogWarning,
  OwnEffect, OwnEvent, Stopping, TimerFired, WatchEnded, Woken, Write,
}
import genesis_prime/store.{AccountId}
import genesis_prime/world_map/unit_address.{type UnitAddress}
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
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
  2
  * ask_deadline_ms
  + connection_login.claim_wait_ms
  * connection_login.claim_retries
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
        Connect(connection:, peer:, seed:) -> #(
          Connected(Session(
            settings:,
            link: client_connection.link(
              connection:,
              peer:,
              seed:,
              bucket: settings.rate,
              now: input.now,
            ),
            pending: <<>>,
            cipher: cipher.base(),
            unhandled_logged: set.new(),
            unrelayed_logged: set.new(),
            unhandled_channels_logged: set.new(),
            unknown_zones_logged: set.new(),
            interaction_logged: set.new(),
            next_whisper: 1,
            move_seq: 0,
            held: [],
            status: AwaitingHelloReply,
          )),
          Effects([OwnEffect(Write(hello_bytes(settings)))]),
        )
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
      settled(
        handled: connection_login.sessions_sent(session:, now:, message:),
        now:,
      )
    OwnEvent(Woken(message: ForUnit(address:, sent:))) ->
      settled(handled: unit_sent(session:, now:, address:, sent:), now:)
    OwnEvent(Woken(message: SentByChat(tell:))) ->
      settled(handled: connection_chat.chat_sent(session:, tell:), now:)
    WatchEnded(watch:) ->
      settled(handled: watch_ended(session:, now:, watch:), now:)
    OwnEvent(TimerFired(timer:)) ->
      settled(handled: timer_fired(session:, now:, timer:), now:)
    OwnEvent(step.PeerClosed)
    | OwnEvent(step.ReadFailed(failure: step.Closed))
    | OwnEvent(step.WriteFailed(failure: step.Closed)) ->
      leaves_or_hears(
        session:,
        now:,
        event:,
        ending: Ending(log: None, notice: None),
        within_ms: session.settings.ask_deadline_ms,
      )
    OwnEvent(step.ReadFailed(failure:))
    | OwnEvent(step.WriteFailed(failure:)) ->
      leaves_or_hears(
        session:,
        now:,
        event:,
        ending: Ending(
          log: Some(#(LogWarning, client_connection.socket_failed_text(failure))),
          notice: None,
        ),
        within_ms: session.settings.ask_deadline_ms,
      )
    Stopping(deadline_ms:) ->
      leaves_or_hears(
        session:,
        now:,
        event:,
        ending: Ending(log: None, notice: Some(LostUserServer)),
        within_ms: int.min(
          session.settings.ask_deadline_ms,
          deadline_ms - now.monotonic_ms,
        ),
      )
    OwnEvent(step.Accepted(..))
    | OwnEvent(step.Read(..))
    | OwnEvent(step.Answered(..)) -> heard(session:, now:, event:)
  }
}

/// An input that ends the connection when it is taken by one that holds a
/// player in the world: the end is `ending`, after the save of the player's
/// place within `within_ms`. In any other state it is the same input every
/// client connection rule takes (`heard`). The game rule takes these inputs
/// itself, before `client_connection.hear`, which ends the connection at once
/// for every rule.
fn leaves_or_hears(
  session session: Session,
  now now: Now,
  event event: Event(ConnectionEvent(Message, Answer)),
  ending ending: Ending,
  within_ms within_ms: Int,
) -> #(State, ConnectionStep(Request)) {
  case connection_state.holds_a_player(session.status) {
    Some(_) ->
      settled(
        handled: connection_state.end_with(session:, now:, ending:, within_ms:),
        now:,
      )
    None -> heard(session:, now:, event:)
  }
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
      stopping: fn() { server_stopping(session) },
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
          case asking(session.status) {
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
  handled handled: client_connection.Handled(Session),
  now now: Now,
) -> #(State, ConnectionStep(Request)) {
  client_connection.settle(
    handled: input_settled(handled:, now:),
    flow: flow(now),
    carried: [],
  )
}

/// What every input of a player decided, finished in one order: the casts whose
/// persistence stopped holding ended, each creature told what the player's casts now hold
/// on it, the sight rechecked and the turn-in completed. The two that follow change no cast
/// state, so nothing after the tell changes a node.
fn input_settled(
  handled handled: client_connection.Handled(Session),
  now now: Now,
) -> client_connection.Handled(Session) {
  connection_quest_turn_in.completing(
    handled: visibility_check.rechecked(
      handled: connection_casting.creatures_told(
        handled: connection_casting.persisted(handled:, now:),
      ),
    ),
    now:,
  )
}

/// Whether an ask is in flight, so the frames after the one that asked wait.
fn asking(status: Status) -> Bool {
  case status {
    TakingSessionKey(..)
    | ClaimingSession(..)
    | WaitingToClaim(..)
    | EnteringWorld(..)
    | Summoning(..)
    | MovingItem(..)
    | SpendingCharge(..)
    | Buying(..)
    | Granting(..)
    | Selling(..)
    | TurningIn(..)
    | SavingPlace(..)
    | LeavingMap(..) -> True
    InCharacterSelect(select:, ..) -> character_select.waiting(select)
    AwaitingHelloReply | InWorld(..) -> False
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
      connection_state.end_for(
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

/// The hello, in the game wrapper under the base key (genesis_prime/connection/hello).
fn hello_bytes(settings: Settings) -> BitArray {
  client_connection.wrapped(
    GameWrapper,
    hello.frame(realm_id: settings.realm_id),
    cipher.base(),
  )
}

/// What a connection writes before it ends when the server stops: the notice
/// that the server failed, so the client leaves its prompt. A stop is no
/// failure, so no log line comes with it.
fn server_stopping(
  session: Session,
) -> List(Effect(ConnectionEffect(Request))) {
  [connection_state.notice(session:, reason: LostUserServer)]
}

/// What one whole frame does: the network layer's messages first, then the
/// message in the client's wrapper.
fn handle(
  session session: Session,
  now now: Now,
  frame whole: Frame,
) -> client_connection.Handled(Session) {
  case
    client_connection.open(
      session:,
      about: connection_state.about_of(session),
      server: "game",
      frame: whole,
      cipher: session.cipher,
    )
  {
    Settled(handled:) -> handled
    Inside(inner:) -> inner_message(session:, now:, inner:)
    Broken(text:) -> connection_state.end_for(session:, now:, text: text)
  }
}

/// What the message in the client's wrapper does: the routing table says
/// which feature takes it at the connection's stage (genesis_prime/game/routing),
/// and the feature decides. Before the hello reply any other message ends the
/// connection; at any later stage a message with no row is logged as unhandled.
fn inner_message(
  session session: Session,
  now now: Now,
  inner inner: Frame,
) -> client_connection.Handled(Session) {
  case connection_state.standing(session.status) {
    Busy(text:) -> connection_state.end_for(session:, now:, text:)
    Greeting -> routed(session:, now:, inner:, stage: routing.BeforeHelloReply)
    Selecting(..) ->
      routed(session:, now:, inner:, stage: routing.AtCharacterSelect)
    Present(..) -> routed(session:, now:, inner:, stage: routing.AtWorld)
  }
}

/// A message in the client's wrapper at a stage, given to the owner the table
/// names, or logged as unhandled when it has no row there. Only the link's own
/// messages arrive in the wrapper.
fn routed(
  session session: Session,
  now now: Now,
  inner inner: Frame,
  stage stage: routing.Stage,
) -> client_connection.Handled(Session) {
  case
    routing.routed(
      stage:,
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
    Error(Nil) ->
      case stage {
        routing.BeforeHelloReply ->
          connection_state.end_for(
            session:,
            now:,
            text: "the first message of a game connection is 0x058F, not "
              <> frame.message_text(inner.message_id),
          )
        routing.AtCharacterSelect | routing.AtWorld ->
          unhandled(session:, message_id: inner.message_id)
      }
  }
}

/// A message of the link's own: its bytes are read into an intent
/// (genesis_prime/game/intent/link), and a body the client's reader would refuse
/// ends the connection.
fn link_message(
  session session: Session,
  now now: Now,
  inner inner: Frame,
) -> client_connection.Handled(Session) {
  case intent_link.decode(message_id: inner.message_id, body: inner.body) {
    Error(refusal) ->
      connection_state.end_for(
        session:,
        now:,
        text: intent_link.describe(refusal:),
      )
    Ok(intent) -> link_intent(session:, now:, inner:, intent:)
  }
}

/// What the link does with what the client asked of it.
fn link_intent(
  session session: Session,
  now now: Now,
  inner inner: Frame,
  intent intent: intent_link.Intent,
) -> client_connection.Handled(Session) {
  case intent {
    intent_link.HelloReplied(reply:) -> hello_message(session:, now:, reply:)
    intent_link.WorldCarried(carried:) ->
      world_carried(session:, now:, carried:)
    intent_link.CharacterListAsked
    | intent_link.CharacterCreateAsked(..)
    | intent_link.CharacterDeleteAsked(..)
    | intent_link.CharacterRenameAsked(..) ->
      connection_select.select_message(session:, now:, inner:, intent:)
    intent_link.PlayAsked(request:) ->
      connection_select.play_requested(session:, now:, inner:, request:)
    intent_link.Dropped(report:) ->
      connection_dropped.dropped_message(session:, now:, report:)
  }
}

/// The client's 0x058F: the first one is the hello's reply, and a second ends
/// the connection.
fn hello_message(
  session session: Session,
  now now: Now,
  reply reply: GameHelloReply,
) -> client_connection.Handled(Session) {
  case connection_state.standing(session.status) {
    Greeting -> hello_replied(session:, now:, reply:)
    Selecting(..) | Present(..) | Busy(..) ->
      connection_state.end_for(
        session:,
        now:,
        text: "0x058F was sent a second time",
      )
  }
}

/// A whole frame of a message the rule does not take, logged as unhandled:
/// a warning the first time its id comes on the connection, and a debug line
/// for each repeat, since the client sends some of them on every move.
fn unhandled(
  session session: Session,
  message_id message_id: Int,
) -> client_connection.Handled(Session) {
  let level = case set.contains(session.unhandled_logged, message_id) {
    True -> LogDebug
    False -> LogWarning
  }
  let session =
    Session(
      ..session,
      unhandled_logged: set.insert(session.unhandled_logged, message_id),
    )
  client_connection.unhandled(
    session:,
    about: connection_state.about_of(session),
    server: "game",
    message_id:,
    level:,
  )
}

/// What the player's movement message gave, with the procs the movement raised fired
/// (`connection_casting.moved`, from the movement before the message) when the
/// connection goes on; a message that asks or ends the connection fires none.
fn procs_after_movement(
  now now: Now,
  from from: movement.State,
  handled handled: client_connection.Handled(Session),
) -> client_connection.Handled(Session) {
  case handled {
    Continue(session, written) -> {
      let #(session, fired) = connection_casting.moved(session:, now:, from:)
      Continue(session, list.append(written, fired))
    }
    client_connection.Asking(..) | client_connection.Done(..) -> handled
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
) -> client_connection.Handled(Session) {
  case
    routing.send_kind_written(send_kind: carried.send_kind),
    frame.parse(carried.inner_frame)
  {
    Error(unwritten), _ ->
      connection_state.end_for(
        session:,
        now:,
        text: client_connection.describe_unwritten(unwritten:),
      )
    Ok(Nil), Error(error) ->
      connection_state.end_for(
        session:,
        now:,
        text: "0x038C holds no whole frame: " <> frame.describe(error),
      )
    Ok(Nil), Ok(whole) ->
      case connection_state.standing(session.status) {
        Present(holder:, entered:) ->
          world_owned(session:, now:, holder:, entered:, whole:)
        Greeting | Selecting(..) | Busy(..) ->
          unhandled(session:, message_id: whole.message_id)
      }
  }
}

/// A message inside 0x038C with the player in the world, given to the owner the
/// table names: the link's own, the unit's, or the character's.
fn world_owned(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  entered entered: world_entry.Entered,
  whole whole: Frame,
) -> client_connection.Handled(Session) {
  case
    routing.routed(
      stage: routing.AtWorld,
      arrival: routing.InsideWorldMessage,
      message_id: whole.message_id,
    )
  {
    Ok(routing.Routed(owner: routing.Link, ..)) ->
      link_message(session:, now:, inner: whole)
    Ok(routing.Routed(owner: routing.Unit, feature:, ..)) ->
      world_unit_intent(session:, now:, holder:, entered:, whole:, feature:)
    Ok(routing.Routed(owner: routing.Character, reads:, ..))
    | Ok(routing.Routed(owner: routing.CharacterAfterUnit, reads:, ..)) ->
      world_character_intent(session:, now:, holder:, entered:, whole:, reads:)
    Error(Nil) -> unhandled(session:, message_id: whole.message_id)
  }
}

/// A message of the unit's own, taken from the unit's state.
fn world_unit_intent(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  entered entered: world_entry.Entered,
  whole whole: Frame,
  feature feature: routing.Feature,
) -> client_connection.Handled(Session) {
  case feature {
    routing.Movement(message:) ->
      procs_after_movement(
        now:,
        from: entered.movement,
        handled: connection_movement.movement_message(
          session:,
          now:,
          holder:,
          entered:,
          inner: whole,
          message:,
        ),
      )
    routing.Camp(message:) ->
      connection_world.camp_message(
        session:,
        now:,
        holder:,
        entered:,
        inner: whole,
        message:,
      )
    routing.Cast(message:) ->
      connection_casting.cast_message(
        session:,
        now:,
        entered:,
        inner: whole,
        message:,
      )
    routing.Activation ->
      connection_casting.activate_message(
        session:,
        now:,
        entered:,
        inner: whole,
      )
    routing.Shortcut ->
      connection_casting.shortcut_message(
        session:,
        now:,
        entered:,
        inner: whole,
      )
    routing.UnitActivation ->
      connection_casting.activate_unit_message(
        session:,
        now:,
        entered:,
        inner: whole,
        use_targets: objective.use_targets(
          log: entered.quests,
          tables: session.settings.tables,
          scripts: session.settings.script_rows,
        ),
      )
    routing.ItemUse ->
      connection_casting.item_use_message(
        session:,
        now:,
        holder:,
        entered:,
        inner: whole,
      )
    routing.Life(message:) ->
      connection_life.life_message(
        session:,
        now:,
        holder:,
        entered:,
        inner: whole,
        message:,
      )
    routing.Innate(message:) ->
      connection_world.innate_message(
        session:,
        now:,
        entered:,
        inner: whole,
        message:,
      )
    routing.Dash ->
      connection_dash.take_message(
        session:,
        kind: dash.Knockdown,
        now:,
        entered:,
        inner: whole,
      )
    routing.DashPress ->
      connection_dash.take_message(
        session:,
        kind: dash.Press,
        now:,
        entered:,
        inner: whole,
      )
    routing.Chat(..)
    | routing.LevelUp
    | routing.LimitedActionSet
    | routing.Interaction(..)
    | routing.Quest(..)
    | routing.QuestTurnIn
    | routing.Inventory(..)
    | routing.VendorPurchase
    | routing.VendorBuyback
    | routing.VendorSale
    | routing.VendorSellJunk
    | routing.Hello
    | routing.CharacterSelect(..)
    | routing.WorldEntry
    | routing.WorldMessage
    | routing.Dropped(..) ->
      connection_state.misrouted(session:, now:, inner: whole)
  }
}

/// A message of the character's: its bytes are read into an intent
/// (genesis_prime/game/intent/character), and a body the client's reader would
/// refuse ends the connection. The unit facts the row names are read from the
/// units now, once, and given to the character's rule with the intent.
fn world_character_intent(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  entered entered: world_entry.Entered,
  whole whole: Frame,
  reads reads: List(routing.Fact),
) -> client_connection.Handled(Session) {
  case intent_character.decode(message_id: whole.message_id, body: whole.body) {
    Error(intent_character.NotTheCharacters(..)) ->
      connection_state.misrouted(session:, now:, inner: whole)
    Error(refusal) ->
      connection_state.end_for(
        session:,
        now:,
        text: intent_character.describe(refusal:),
      )
    Ok(intent) ->
      case list.contains(reads, routing.PictureFact) {
        False ->
          character_intent(
            session:,
            now:,
            holder:,
            entered:,
            facts: dict.new(),
            intent:,
          )
        True -> {
          let facts =
            shown.facts(picture: entered.shown, now_ms: now.monotonic_ms)
          logged_before(
            handled: character_intent(
              session:,
              now:,
              holder:,
              entered:,
              facts:,
              intent:,
            ),
            effect: connection_state.log(
              session:,
              level: LogDebug,
              text: shown.describe_size(facts:),
            ),
          )
        }
      }
  }
}

/// What the character does with what the client asked of it.
fn character_intent(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  entered entered: world_entry.Entered,
  facts facts: shown.Facts,
  intent intent: intent_character.Intent,
) -> client_connection.Handled(Session) {
  case intent {
    intent_character.Chat(asked:) ->
      connection_dev_command.chat_message(session:, now:, entered:, asked:)
    intent_character.LevelUpReplayed(asked:) ->
      connection_level_up.take_message(session:, now:, entered:, asked:)
    intent_character.ActionSetSaved(save:) ->
      connection_limited_action_set.take_message(
        session:,
        now:,
        entered:,
        save:,
      )
    intent_character.Interaction(asked:) ->
      connection_interaction.interaction_message(
        session:,
        now:,
        entered:,
        facts:,
        asked:,
      )
    intent_character.Quest(asked:) ->
      connection_quest.quest_message(session:, now:, entered:, facts:, asked:)
    intent_character.QuestTurnedIn(turn_in:) ->
      connection_quest_turn_in.turn_in_message(
        session:,
        now:,
        holder:,
        entered:,
        facts:,
        turn_in:,
      )
    intent_character.Inventory(asked:) ->
      connection_inventory.item_message(
        session:,
        now:,
        holder:,
        entered:,
        asked:,
      )
    intent_character.Purchase(buy:) ->
      connection_vendor_purchase.purchase_message(
        session:,
        now:,
        holder:,
        entered:,
        facts:,
        buy:,
      )
    intent_character.BuyBack(back:) ->
      connection_vendor_purchase.buy_back_message(
        session:,
        now:,
        holder:,
        entered:,
        facts:,
        back:,
      )
    intent_character.Sale(asked:) ->
      connection_vendor_sale.sale_message(
        session:,
        now:,
        holder:,
        entered:,
        facts:,
        asked:,
      )
  }
}

/// What the connection goes on with, with `effect` written before the effects the
/// message had.
fn logged_before(
  handled handled: client_connection.Handled(Session),
  effect effect: step.Effect(step.ConnectionEffect(client_connection.Request)),
) -> client_connection.Handled(Session) {
  case handled {
    Continue(session, written) -> Continue(session, [effect, ..written])
    client_connection.Asking(session, written, ask) ->
      client_connection.Asking(session, [effect, ..written], ask)
    client_connection.Done(session, written) ->
      client_connection.Done(session, [effect, ..written])
  }
}

/// The client's 0x058F: the connection is keyed from the session key at once,
/// as the client keys its own (vector.0x14003827c.session_fold), and the
/// hand-off is asked to take the key.
fn hello_replied(
  session session: Session,
  now now: Now,
  reply reply: GameHelloReply,
) -> client_connection.Handled(Session) {
  case hello_reply.written(reply:) {
    Error(refusal) ->
      connection_state.end_for(
        session:,
        now:,
        text: hello_reply.describe(refusal:),
      )
    Ok(Nil) -> {
      let assert Ok(key) = guid.from_wire(reply.session_key)
        as "the reply's session key is 16 bytes"
      case rekeyed(session_key: reply.session_key) {
        Error(error) ->
          connection_state.end_for(
            session:,
            now:,
            text: "the session key makes no cipher: "
              <> describe_key_error(error),
          )
        Ok(keyed) ->
          connection_state.ask(
            session: Session(
              ..session,
              cipher: keyed,
              status: TakingSessionKey(account_id: AccountId(reply.account_id)),
            ),
            now:,
            request: AskHandOff(Take(SessionKey(key:))),
            before: [],
          )
      }
    }
  }
}

/// The cipher a game connection is keyed to from the moment the client sends
/// 0x058F: the base key folded with the 16 bytes of the session key the
/// message carries (vector.0x14003827c.session_fold). Every frame after that
/// one, each way, is under it.
pub fn rekeyed(
  session_key session_key: BitArray,
) -> Result(Cipher, cipher.KeyError) {
  cipher.session_key(bytes: session_key, base_key: cipher.base_key)
  |> result.try(cipher.new)
}

fn describe_key_error(error: cipher.KeyError) -> String {
  case error {
    cipher.ZeroKey -> "the key is 0, which the client refuses"
    cipher.SessionKeyNotSixteenBytes(bytes:) ->
      "the session key is " <> int.to_string(bytes) <> " bytes, not 16"
  }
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

/// The answer to the ask in flight, then what other processes sent for a stay
/// while it was out, once the connection is back in the world to take it. The held
/// messages come before the held client frames (`client_connection.settle`), so a
/// held camp or leave frame cannot strand them in the old stay.
fn answered(
  session session: Session,
  now now: Now,
  outcome outcome: Outcome(Answer),
) -> client_connection.Handled(Session) {
  case
    without_superseded_firings(handled: answered_by_status(
      session:,
      now:,
      outcome:,
    ))
  {
    Continue(session, told) -> take_held(session:, now:, told:)
    client_connection.Asking(..) as asking -> asking
    client_connection.Done(..) as done -> done
  }
}

/// The handled step with each held timer firing dropped whose timer its effects start
/// or cancel. A held firing is of a timer the shell already removed from its book, so
/// a start of that timer in the effects that come after it makes the firing stale:
/// taken, it would start the timer again while the new one runs, and the shell stops
/// on a timer started twice. A cancel makes it stale likewise: the timer's work is not
/// wanted.
fn without_superseded_firings(
  handled handled: client_connection.Handled(Session),
) -> client_connection.Handled(Session) {
  case handled {
    Continue(session, effects) ->
      Continue(superseded_dropped(session:, effects:), effects)
    client_connection.Asking(session, effects, ask) ->
      client_connection.Asking(
        superseded_dropped(session:, effects:),
        effects,
        ask,
      )
    client_connection.Done(session, effects) ->
      client_connection.Done(superseded_dropped(session:, effects:), effects)
  }
}

fn superseded_dropped(
  session session: Session,
  effects effects: List(Effect(ConnectionEffect(Request))),
) -> Session {
  let moved =
    list.filter_map(effects, fn(effect) {
      case effect {
        OwnEffect(step.StartTimer(timer:, ..))
        | OwnEffect(step.CancelTimer(timer:)) -> Ok(timer)
        OwnEffect(Write(..))
        | OwnEffect(step.Tell(..))
        | OwnEffect(step.TellWatched(..))
        | OwnEffect(step.JoinGroup(..))
        | OwnEffect(step.LeaveGroup(..))
        | step.Watch(..)
        | step.Unwatch(..)
        | step.Log(..)
        | step.Stop -> Error(Nil)
      }
    })
  Session(
    ..session,
    held: list.filter(session.held, fn(held) {
      case held {
        connection_state.HeldTimer(timer:) -> !list.contains(moved, timer)
        connection_state.HeldSend(..) -> True
      }
    }),
  )
}

/// Takes what was held while the store worked, oldest first, each after the effects
/// `told` that came before it: a message through `unit_sent`, a timer through
/// `timer_due`. A held item that starts an ask leaves the rest held for that ask's
/// answer; one that ends the connection leaves the rest to go with the session. A
/// timer's firing is taken only with the player in the world; in the claim made
/// again it stays held for the claim's answer.
fn take_held(
  session session: Session,
  now now: Now,
  told told: List(Effect(ConnectionEffect(Request))),
) -> client_connection.Handled(Session) {
  case session.held, connection_state.held_in_the_world(session.status) {
    [connection_state.HeldSend(address:, sent:), ..rest], Some(_) ->
      take_next(
        handled: connection_quest_turn_in.completing(
          handled: unit_sent(
            session: Session(..session, held: rest),
            now:,
            address:,
            sent:,
          ),
          now:,
        ),
        now:,
        told:,
      )
    [connection_state.HeldTimer(timer:), ..rest], Some(_) ->
      case connection_state.standing(session.status) {
        connection_state.Present(..) ->
          take_next(
            handled: connection_quest_turn_in.completing(
              handled: timer_due(
                session: Session(..session, held: rest),
                now:,
                timer:,
              ),
              now:,
            ),
            now:,
            told:,
          )
        // The claim made again has not been answered: the player is not yet
        // back in the world, so the firing waits for the answer that brings it.
        connection_state.Greeting
        | connection_state.Selecting(..)
        | connection_state.Busy(..) -> Continue(session, told)
      }
    [], _ | _, None -> Continue(session, told)
  }
}

/// What taking one held item decided: the rest is taken after its effects, unless it
/// started an ask or ended the connection.
fn take_next(
  handled handled: client_connection.Handled(Session),
  now now: Now,
  told told: List(Effect(ConnectionEffect(Request))),
) -> client_connection.Handled(Session) {
  case without_superseded_firings(handled:) {
    Continue(session, more) ->
      take_held(session:, now:, told: list.append(told, more))
    client_connection.Asking(session, more, ask) ->
      client_connection.Asking(session, list.append(told, more), ask)
    client_connection.Done(session, more) ->
      client_connection.Done(session, list.append(told, more))
  }
}

fn answered_by_status(
  session session: Session,
  now now: Now,
  outcome outcome: Outcome(Answer),
) -> client_connection.Handled(Session) {
  case session.status {
    TakingSessionKey(account_id:) ->
      connection_login.key_taken(session:, now:, account_id:, outcome:)
    ClaimingSession(holder:, resume:, retries:) ->
      connection_login.claim_answered(
        session:,
        now:,
        holder:,
        resume:,
        retries:,
        outcome:,
      )
    InCharacterSelect(holder:, select:) ->
      connection_select.select_answered(
        session:,
        now:,
        holder:,
        select:,
        outcome:,
      )
    EnteringWorld(holder:, entry:, from:) ->
      connection_world.entry_answered(
        session:,
        now:,
        holder:,
        entry:,
        from:,
        outcome:,
      )
    Summoning(holder:, entered:) ->
      connection_chat.summon_answered(
        session:,
        now:,
        holder:,
        entered:,
        outcome:,
      )
    MovingItem(holder:, entered:, moving:) ->
      connection_inventory.move_answered(
        session:,
        now:,
        holder:,
        entered:,
        moving:,
        outcome:,
        standing: connection_casting.standing_changed,
      )
    SpendingCharge(holder:, entered:, spending:) ->
      connection_item_spend.answered(
        session:,
        now:,
        holder:,
        entered:,
        spending:,
        outcome:,
        release: connection_casting.cast_effects,
        standing: connection_casting.standing_changed,
      )
    Buying(holder:, entered:, purchase:) ->
      connection_vendor_purchase.buy_answered(
        session:,
        now:,
        holder:,
        entered:,
        purchase:,
        outcome:,
      )
    Granting(holder:, entered:, grant:) ->
      connection_dev_command.granted(
        session:,
        now:,
        holder:,
        entered:,
        grant:,
        outcome:,
      )
    TurningIn(holder:, entered:, turn_in:) ->
      connection_quest_turn_in.turn_in_answered(
        session:,
        now:,
        holder:,
        entered:,
        turn_in:,
        outcome:,
      )
    Selling(holder:, entered:, sale:) ->
      connection_vendor_sale.sale_answered(
        session:,
        now:,
        holder:,
        entered:,
        sale:,
        outcome:,
        standing: connection_casting.standing_changed,
      )
    SavingPlace(holder:, entered:, then:) ->
      connection_world.save_answered(
        session:,
        now:,
        holder:,
        entered:,
        then:,
        outcome:,
      )
    LeavingMap(holder:, entered:, then:) ->
      connection_world.leave_answered(
        session:,
        now:,
        holder:,
        entered:,
        then:,
        outcome:,
      )
    AwaitingHelloReply | WaitingToClaim(..) | InWorld(..) ->
      connection_state.end_for(
        session:,
        now:,
        text: "an answer came when no ask was out",
      )
  }
}

/// What another process sent to a unit of the connection (`ForUnit`), taken at
/// this one entry point: only while the player is in the world, and only when
/// the address is the player's own (genesis_prime/world_map/unit_address). While the
/// connection waits for an ask whose answer returns it to the world
/// (`holds_map_messages`), the message is held and taken here again once the
/// answer has returned the connection to the world, where `Joined` gave it an
/// address. Any other is dropped: it was sent to an earlier unit of the connection,
/// before a camp or the Holocrypt, and reaches a later one whose client holds none of
/// the earlier units and whose creatures and viewers are others. A dropped strike finds
/// no answer, and the caster's deadline leaves the player out.
fn unit_sent(
  session session: Session,
  now now: Now,
  address address: UnitAddress,
  sent sent: client_connection.StaySent,
) -> client_connection.Handled(Session) {
  case connection_state.held_in_the_world(session.status) {
    Some(#(holder, entered)) if entered.address == address ->
      case sent {
        client_connection.SentByMap(notice:) ->
          connection_viewers.map_sent(session:, now:, entered:, notice:)
        client_connection.SentByPeer(news:) ->
          connection_viewers.viewer_takes(session:, now:, entered:, news:)
        client_connection.SentByMove(move:) ->
          connection_viewers.move_sent(session:, now:, entered:, move:)
        client_connection.SentByLine(said:) ->
          connection_chat.said_sent(session:, entered:, said:)
        client_connection.SentByFoe(fight:) ->
          connection_life.foe_taken(session:, now:, holder:, entered:, fight:)
        client_connection.SentByTarget(answered:) ->
          connection_casting.target_taken(session:, now:, entered:, answered:)
        client_connection.SentByPlayer(tell:) ->
          case tell {
            client_connection.Strike(strike:) ->
              connection_landing.struck(session:, now:, entered:, strike:)
            client_connection.Change(change:) ->
              connection_landing.changed(session:, now:, entered:, change:)
            client_connection.Answer(answered:) ->
              connection_casting.player_taken(
                session:,
                now:,
                entered:,
                answered:,
              )
            client_connection.Event(event:) ->
              connection_casting.ally_event_taken(
                session:,
                now:,
                entered:,
                event:,
              )
          }
        client_connection.SentByKill(credit:) ->
          case
            connection_experience.credited(session:, now:, entered:, credit:)
          {
            // The experience first, then the kill's objectives; a connection
            // the experience ended counts nothing.
            Continue(session, told) -> {
              let #(session, counted) =
                connection_objective.killed(session:, now:, credit:)
              Continue(session, list.append(told, counted))
            }
            client_connection.Asking(..) as ended
            | client_connection.Done(..) as ended -> ended
          }
      }
    Some(_) | None ->
      case connection_state.holds_map_messages(session.status) {
        True ->
          Continue(
            Session(
              ..session,
              held: list.append(session.held, [
                connection_state.HeldSend(address:, sent:),
              ]),
            ),
            [],
          )
        False -> Continue(session, [])
      }
  }
}

/// One of the connection's own timers fired. While the connection waits for an ask
/// whose answer returns it to the world (`holds_map_messages`) the firing is held and
/// taken, through `timer_due`, once the answer has returned it there, as a message for
/// a unit is (`unit_sent`): its work needs the player in the world, and a timer that
/// fired once is not started again until its work has run.
///
/// The save timer is the one exception, in a wait whose ask saves the place itself
/// (`saves_the_place`): it starts again at once and nothing is held, so the place is
/// not saved a second time when the answer comes.
fn timer_fired(
  session session: Session,
  now now: Now,
  timer timer: TimerId,
) -> client_connection.Handled(Session) {
  case connection_state.holds_timer(status: session.status, timer:) {
    False -> timer_due(session:, now:, timer:)
    True ->
      case
        timer == connection_state.save_timer
        && connection_state.saves_the_place(session.status)
      {
        True -> Continue(session, [connection_effects.start_save_timer()])
        False ->
          Continue(
            Session(
              ..session,
              held: list.append(session.held, [
                connection_state.HeldTimer(timer:),
              ]),
            ),
            [],
          )
      }
  }
}

/// A timer of the connection fired and is taken now: the save timer's, the quest
/// reset's or the quest deadline's, the item expiry's, a cast's, a strike's, the class resource's, the
/// player's regeneration's, a departures terminal's move's, or the claim's.
fn timer_due(
  session session: Session,
  now now: Now,
  timer timer: TimerId,
) -> client_connection.Handled(Session) {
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
) -> client_connection.Handled(Session) {
  case
    cast_state.owns(timer),
    strike.owns(timer),
    class_resource.owns(timer:),
    player_life.owns(timer:),
    departures.owns(timer:)
  {
    True, _, _, _, _ -> connection_casting.cast_due(session:, now:, timer:)
    False, True, _, _, _ -> connection_casting.strike_due(session:, now:)
    False, False, True, _, _ -> {
      let #(session, written) =
        connection_resource.resource_due(session:, timer:)
      let #(session, fired) = connection_casting.raised(session:, now:)
      Continue(session, list.append(written, fired))
    }
    False, False, False, True, _ ->
      connection_life.regeneration_due(session:, now:, timer:)
    False, False, False, False, True ->
      connection_departures.due(session:, now:)
    False, False, False, False, False ->
      connection_login.claim_wait_over(session:, now:, timer:)
  }
}

/// The end of a watch the rule opened. Sessions' (`sessions_watch`): the
/// connection waits on the claim timer, then claims its account again from
/// where it is, in character select or in the world. The player's map
/// (`map_watch`): the player is gone from the world, so the client is told the
/// server failed (0x036A reason 8) and the connection ends. A watch this rule
/// did not open, or one that ends where the connection holds none, is a bug.
fn watch_ended(
  session session: Session,
  now now: Now,
  watch watch: WatchId,
) -> client_connection.Handled(Session) {
  case connection_state.held_in_the_world(session.status) {
    Some(#(_, entered)) ->
      case chat.watch_ended(chat: entered.chat, watch:) {
        Ok(#(updated, effects)) ->
          connection_chat.carry_chat(
            session: connection_chat.with_chat(session:, chat: updated),
            effects:,
          )
        Error(Nil) -> connection_login.own_watch_ended(session:, now:, watch:)
      }
    None -> connection_login.own_watch_ended(session:, now:, watch:)
  }
}
