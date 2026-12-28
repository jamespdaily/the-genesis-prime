//// The rule of one game connection: the client's connection to the game
//// server, from the hello through character select to the player in the
//// world. It decides everything; its connection shell carries it out
//// (genesis_prime/platform/socket/shell). The auth server's hand-off gives the
//// session key (genesis_prime/platform/login/auth_connection). Its flows sit one
//// module each under genesis_prime/connection/, genesis_prime/link/ and genesis_prime/unit/: login, select, world,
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
//// 0x244{0x0241}           ─▶ taken and dropped (genesis_prime/link/dropped)
//// 0x244{0x038C{0xC0}}     ─▶ camp done             ─▶ store: SavePlace(..), map: Leave(..)
//// every 60 s (save timer) ─▶ store: SavePlace(..)
//// the map crashes, the unit's last message MapLost ─▶ store: SavePlace(..), then as 0x07DD's join
////                        ◀─ 0xAD in-world and the entry burst, the connection stays
//// the world ends or a unit ends silent; Sessions: TakenOver ◀─ 0x3DC{0x036A reason}; the connection ends
//// ping 0x0, bare          ◀─ pong 0x1, bare
//// ```
////
//// - A message before the hello ends the client's login with 0x801B2 (0x1400370d0, opcode.0x3).
//// - The client re-keys at once on 0x058F; the rule does too (vector.0x14003827c.session_fold).
//// - 0x058F's value, last value and account id are checked (genesis_prime/link/hello_reply).
//// - Frames that arrive during an ask wait in the bytes read and are taken when the answer comes.
//// - An end after the hello writes 0x036A first (lua.Character.OnCharacterList).
//// - Any 0x036A reason drops the client to its error screen, picking only its text (0x1400168a0).
//// - Which feature takes a message is the routing table's row (genesis_prime/link/routing).
//// - 0x038C carries a 5-bit kind, then exactly one whole frame (0x14007e180, opcode.0x38c).
//// - A kind other than 3, 11 or 19 ends the connection (opcode.0x38c.send_kind).
//// - A ping 0 gets a pong 1 (opcode.0x0, genesis_prime/platform/socket/network_message).
//// - An id with no row at the stage is logged unhandled: a warning first, debug on repeats.
//// - A frame over 131,070 bytes is refused at its length field (MessageSizeLimit 0x140335ec0).
//// - More than `client_connection.held_limit` bytes held untaken ends the connection.
//// - More frames than `Settings.rate` allows ends the connection.
//// - A frame the client's reader would refuse ends the connection.
//// - 0x0241 and the dropped rows are taken with nothing sent or logged (opcode.0x241).

import genesis_prime/character/character_ask
import genesis_prime/character/friendship/friend_invite
import genesis_prime/character/group/group
import genesis_prime/character/guild/guild_invite
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/connection/character as connection_character
import genesis_prime/connection/chat as connection_chat
import genesis_prime/connection/dev_command as connection_dev_command
import genesis_prime/connection/dropped as connection_dropped
import genesis_prime/connection/intent
import genesis_prime/connection/link_host as connection_link_host
import genesis_prime/connection/state.{
  type Session, Asked, Entering, InWorld, Looking, NoPlayer, NotPlaying, Present,
  Refused, Session, Waiting,
} as connection_state
import genesis_prime/connection/world as connection_world
import genesis_prime/data/message/create_character
import genesis_prime/data/message/world_message
import genesis_prime/link/intent/link as intent_link
import genesis_prime/link/intent/reader as intent_reader
import genesis_prime/link/link as game_link
import genesis_prime/link/routing
import genesis_prime/platform/account_session
import genesis_prime/platform/address/unit_address
import genesis_prime/platform/client_connection.{
  Broken, Bytes, Connect, Inside, Otherwise, Settled,
}
import genesis_prime/platform/socket/frame.{type Frame, type FrameError}
import genesis_prime/platform/step/step.{
  type ConnectionEvent, type ConnectionInput, type ConnectionRule,
  type ConnectionStep, type Event, type Now, type Outcome, type TimerId,
  type WatchId, OwnEvent, Stopping, TimerFired, WatchEnded, Woken,
}
import genesis_prime/shared/combat/ability_charges
import genesis_prime/shared/spell/sprint
import genesis_prime/shared/unit/unit_carried
import genesis_prime/unit/exchange.{
  type Answer, type GameAsk, type Message, type Request, SentByChannels,
  SentByChat, SentByFriend, SentByGroupPeer, SentByGroups, SentByGuildPeer,
  SentByGuilds, SentBySessions, SentByTrades, SentByWho, SentToCharacter,
  SentToLink,
}
import genesis_prime/unit/message as unit_message
import gleam/bool
import gleam/list
import gleam/option.{None, Some}
import gleam/set

/// The rule's name in a recording's header and the stem of its file's name. It is a fixed name,
/// the one the rule's module had when the recordings in `~/.genesis-prime/sittings` and the
/// committed ones were made, so a move of the module neither renames new recordings nor
/// strands old ones (the replay tool and the play updater find a connection by it).
pub const rule_name = "genesis_prime/game/connection"

/// What every game connection is made with, at start
/// (genesis_prime/connection/state).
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
/// (`genesis_prime/platform/client_connection.bucket`). One hold is not counted: a camp's save
/// that is asked again holds the frames up to 29 s in an outage, and longer by any other ask made
/// in its waits. A client that sends more in it than the burst or `client_connection.held_limit`
/// holds is ended, and that end saves the place as any end does.
pub fn longest_wait_ms(ask_deadline_ms ask_deadline_ms: Int) -> Int {
  2 * ask_deadline_ms + game_link.claim_wait_ms * game_link.claim_retries
}

/// The rule of a listener's connections, each of which makes its settings once, as it starts,
/// by calling `source` in its own process.
pub fn rule(
  source: fn() -> Settings,
) -> ConnectionRule(fn() -> Settings, State, Request, Message, Answer) {
  step.Rule(
    name: rule_name,
    settings: source,
    new: fn(source) { new(source()) },
    step:,
  )
}

/// The settings the connection holds, for a test that reads what a connection started with.
pub fn settings_of(state: State) -> Settings {
  case state {
    NotAccepted(settings:) -> settings
    Connected(session:) -> session.settings
  }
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
        Connect(connection:, peer:, seed:, ordinal:) -> {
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
                ordinal:,
                bucket: settings.rate,
                now: input.now,
              ),
              pending: <<>>,
              linking:,
              to_link: [],
              unhandled_channels_logged: set.new(),
              unknown_zones_logged: set.new(),
              next_whisper: 1,
              invite_numbers: friend_invite.first_numbers(),
              next_group_watch: group.new().next_watch,
              next_guild_invite: guild_invite.first_number(),
              last_channel_entry: 0,
              carried: unit_carried.Carried(
                move_seq: 0,
                report_seq: 0,
                unrelayed_logged: set.new(),
                sprint_setting: sprint.sprint_setting,
                moving: False,
                charges: ability_charges.new(),
                camping: False,
              ),
              plays: 0,
              starts: 0,
              paused: False,
              ending: None,
              recoveries: connection_state.no_recoveries,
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
    OwnEvent(Woken(message: SentToLink(mail:, ..))) ->
      settled(
        handled: connection_world.unit_linked(session:, now:, mail:),
        now:,
      )
    OwnEvent(Woken(message: SentToCharacter(from:, message:, ..))) ->
      settled(handled: unit_told(session:, now:, from:, message:), now:)
    OwnEvent(Woken(message: SentByChat(tell:))) ->
      settled(handled: connection_character.told(session:, now:, tell:), now:)
    OwnEvent(Woken(message: SentByFriend(tell:))) ->
      settled(
        handled: connection_character.friend_told(session:, now:, tell:),
        now:,
      )
    OwnEvent(Woken(message: SentByGuildPeer(tell:))) ->
      settled(
        handled: connection_character.guild_told(session:, now:, tell:),
        now:,
      )
    OwnEvent(Woken(message: SentByGroups(addressed:))) ->
      settled(
        handled: connection_character.group_delivered(
          session:,
          now:,
          addressed:,
        ),
        now:,
      )
    OwnEvent(Woken(message: SentByChannels(addressed:))) ->
      settled(
        handled: connection_character.channels_delivered(
          session:,
          now:,
          addressed:,
        ),
        now:,
      )
    OwnEvent(Woken(message: SentByGuilds(addressed:))) ->
      settled(
        handled: connection_character.guild_delivered(
          session:,
          now:,
          addressed:,
        ),
        now:,
      )
    OwnEvent(Woken(message: SentByWho(asker:, request:, found:))) ->
      settled(
        handled: connection_character.who_found(
          session:,
          now:,
          asker:,
          request:,
          found:,
        ),
        now:,
      )
    OwnEvent(Woken(message: SentByTrades(delivery:))) ->
      settled(
        handled: connection_character.trade_delivered(session:, now:, delivery:),
        now:,
      )
    OwnEvent(Woken(message: SentByGroupPeer(tell:))) ->
      settled(
        handled: connection_character.group_told(session:, now:, tell:),
        now:,
      )
    WatchEnded(watch:, end:) ->
      settled(handled: watch_ended(session:, now:, watch:, end:), now:)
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

/// An input that ends the connection: the link decides how (genesis_prime/link/link). With a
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
          held: session.pending,
          bytes:,
          ended: limit_end(session:, now:),
        )
      {
        Error(handled) -> settled(handled:, now:)
        Ok(pending) ->
          client_connection.drive(
            session: Session(..session, pending:),
            flow: flow(now),
            carried: [],
          )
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

/// What every input of a player decided, finished in one order: what the rest sent the link
/// delivered, then the turn-in completed and the link's and the rest's view of the player
/// checked.
fn input_settled(
  handled handled: exchange.Handled(Session),
  now now: Now,
) -> exchange.Handled(Session) {
  connection_link_host.agreed(handled: connection_character.completing(
    handled: connection_link_host.delivered(handled:, now:),
    now:,
  ))
}

/// Whether an ask is in flight, so the frames after the one that asked wait: the link's
/// (`game_link.asking`) or the rest's. A connection whose end has begun takes no more frames,
/// whether its save waits for the unit's report, for the store or for its retry timer: what the
/// client sends then is not heard. The frames wait too while the player is held for a camp's save
/// that waits to be asked again (`state.held_for_a_retry`).
fn asking(session: Session) -> Bool {
  game_link.asking(session.linking)
  || session.ending != None
  || connection_state.held_for_a_retry(session:)
  || case session.status {
    Waiting(..) -> True
    InWorld(..) | NotPlaying -> False
  }
}

/// How the rule takes the client's frames, at the time of an input.
fn flow(
  now: Now,
) -> client_connection.Flow(Session, Frame, FrameError, State, GameAsk) {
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
        link: session.link,
        now:,
        relinked: fn(link) { Session(..session, link:) },
        ended: limit_end(session:, now:),
      )
    },
    asking:,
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

/// The end of a client that passed a limit (the rate or the held bytes): through the one end of
/// the connection, so a player in the world has its place saved first, and nothing is written to
/// a client that is no client.
fn limit_end(
  session session: Session,
  now now: Now,
) -> fn(step.LogLevel, String) -> exchange.Handled(Session) {
  fn(level, text) {
    connection_state.end_with(
      session:,
      now:,
      ending: character_message.Ending(log: Some(#(level, text)), notice: None),
      within_ms: session.settings.ask_deadline_ms,
    )
  }
}

/// What the message in the client's wrapper does. With no player the link rule decides
/// (genesis_prime/link/link): the routing table says which owner takes it
/// (genesis_prime/link/routing), and a message with no row is logged as unhandled. With the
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
        // The character is paused only while the link waits to claim or asks, and the frame
        // loop takes no frame then (`client_connection.drive` reads `asking`): a frame taken
        // here is a bug.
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
/// intent (genesis_prime/link/intent/link), and a body the client's reader would refuse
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

/// The client's 0x038C: a 5-bit kind and one whole inner frame
/// (opcode.0x38c), which is every message the client sends in the world. The
/// routing table says which owner takes the inner message with the player in
/// the world (genesis_prime/link/routing), and any other is logged as unhandled
/// under its own id. A kind the client never writes (genesis_prime/link/routing),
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
        Present(..) -> world_owned(session:, now:, whole:)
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
      world_unit_message(session:, now:, whole:)
    Ok(routing.Routed(owner: routing.Character, ..))
    | Ok(routing.Routed(owner: routing.CharacterAfterUnit, ..)) ->
      world_character_intent(session:, now:, whole:)
    Error(Nil) -> unhandled(session:, now:, message_id: whole.message_id)
  }
}

/// A message of the unit's own: its bytes are read into an intent
/// (genesis_prime/unit/intent/unit), and a body the client's reader would refuse
/// ends the connection. The unit's rule takes it from the unit's state.
fn world_unit_message(
  session session: Session,
  now now: Now,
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
      connection_character.to_the_unit(
        session:,
        now:,
        told: unit_message.IntentTold(intent:),
      )
  }
}

/// A message of the character's: its bytes are read into an intent
/// (genesis_prime/character/intent/character), and a body the client's reader would
/// refuse ends the connection. A chat line is the character's own; the rest go to the unit,
/// which reads the facts the character's rule needs and forwards the intent with them.
fn world_character_intent(
  session session: Session,
  now now: Now,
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
    Ok(intent) -> character_intent(session:, now:, intent:)
  }
}

/// What the character does with what the client asked of it.
fn character_intent(
  session session: Session,
  now now: Now,
  intent intent: intent_character.Intent,
) -> exchange.Handled(Session) {
  case intent {
    intent_character.Chat(asked:) ->
      connection_dev_command.chat_message(session:, now:, asked:)
    intent_character.ActionSetSaved(..)
    | intent_character.ActionSetSwitched(..)
    | intent_character.AmpReset(..) ->
      connection_link_host.taken(
        session:,
        now:,
        input: game_link.IntentTaken(intent:),
      )
    intent_character.Interaction(..)
    | intent_character.Quest(..)
    | intent_character.QuestTurnedIn(..)
    | intent_character.PathUnlock(..)
    | intent_character.PathChange(..)
    | intent_character.PathPlace(..)
    | intent_character.AccountItemTake(..)
    | intent_character.ChairSit(..)
    | intent_character.GuildRegister(..)
    | intent_character.GuildBank(..)
    | intent_character.Mail(..)
    | intent_character.Trade(..)
    | intent_character.Market(..)
    | intent_character.Auction(..)
    | intent_character.FriendWindow(..)
    | intent_character.ItemStore(..)
    | intent_character.Decor(..)
    | intent_character.HousingPlug(..)
    | intent_character.HousingVisit(..)
    | intent_character.Instance(..)
    | intent_character.Finder(..)
    | intent_character.GridCraft(..) ->
      connection_link_host.taken(
        session:,
        now:,
        input: game_link.IntentTaken(intent:),
      )
    intent_character.Inventory(..)
    | intent_character.SatchelMove(..)
    | intent_character.Purchase(..)
    | intent_character.BuyBack(..)
    | intent_character.Sale(..)
    | intent_character.Repair(..)
    | intent_character.RuneSlots(..)
    | intent_character.Conversion(..)
    | intent_character.LootTake(..)
    | intent_character.LootVacuum
    | intent_character.TradeskillLearn(..)
    | intent_character.Talent(..) ->
      connection_link_host.taken(
        session:,
        now:,
        input: game_link.IntentTaken(intent:),
      )
    intent_character.Info(asked:) ->
      connection_character.taken(
        session:,
        now:,
        message: character_message.Informed(
          asked:,
          own_realm: session.settings.realm_id,
        ),
      )
    intent_character.Who(request:) ->
      connection_character.taken(
        session:,
        now:,
        message: character_message.WhoAsked(request:),
      )
    intent_character.DailyLogin ->
      connection_character.taken(
        session:,
        now:,
        message: character_message.DailyLoginRequested,
      )
    intent_character.RewardTrackClaim(reward_id:, choice_index:) ->
      connection_character.taken(
        session:,
        now:,
        message: character_message.RewardTrackClaimRequested(
          reward_id:,
          choice_index:,
        ),
      )
    intent_character.TitleShowRequest(title_id:) ->
      connection_character.taken(
        session:,
        now:,
        message: character_message.TitleShowRequested(title_id:),
      )
    intent_character.GenericUnlock(request:) ->
      connection_character.taken(
        session:,
        now:,
        message: character_message.GenericUnlockRequested(request:),
      )
    intent_character.ChallengeChoice(challenge_id:, choice:) ->
      connection_character.taken(
        session:,
        now:,
        message: character_message.ChallengeChosen(challenge_id:, choice:),
      )
    intent_character.ItemSalvage(request:) ->
      connection_character.taken(
        session:,
        now:,
        message: character_message.ItemSalvageRequested(request:),
      )
    intent_character.RewardRotationAsked(content_type:) ->
      connection_character.taken(
        session:,
        now:,
        message: character_message.RotationAsked(content_type:),
      )
    intent_character.FlightPurchase(request:) ->
      connection_character.taken(
        session:,
        now:,
        message: character_message.FlightPurchased(request:),
      )
    intent_character.Emote(request:) ->
      connection_character.taken(
        session:,
        now:,
        message: character_message.Emoted(request:),
      )
    intent_character.Roll(request:) ->
      connection_character.taken(
        session:,
        now:,
        message: character_message.RollRequested(
          request:,
          own_realm: session.settings.realm_id,
        ),
      )
    intent_character.Group(asked:) ->
      connection_character.taken(
        session:,
        now:,
        message: character_message.GroupAsked(
          asked:,
          own_realm: session.settings.realm_id,
        ),
      )
    intent_character.GuildOperation(request:) ->
      connection_character.taken(
        session:,
        now:,
        message: character_message.GuildAsked(
          request:,
          own_realm: session.settings.realm_id,
        ),
      )
    intent_character.GuildBankTab(request:) ->
      connection_character.taken(
        session:,
        now:,
        message: character_message.GuildTabAsked(
          request:,
          own_realm: session.settings.realm_id,
        ),
      )
    intent_character.Channel(asked:) ->
      connection_character.taken(
        session:,
        now:,
        message: character_message.ChannelAsked(request: asked),
      )
    intent_character.GuildInviteResponse(response:) ->
      connection_character.taken(
        session:,
        now:,
        message: character_message.GuildInviteAnswered(
          accepted: response.accepted == 1,
        ),
      )
    intent_character.Friendship(asked:) ->
      connection_character.taken(
        session:,
        now:,
        message: character_message.Friended(
          asked:,
          own_realm: session.settings.realm_id,
        ),
      )
    intent_character.Report(asked:) ->
      connection_character.taken(
        session:,
        now:,
        message: character_message.ReportAsked(
          asked:,
          own_realm: session.settings.realm_id,
        ),
      )
    intent_character.Keys(asked:) ->
      connection_character.taken(
        session:,
        now:,
        message: character_message.KeysAsked(asked:),
      )
  }
}

/// The ids of the client's messages the rule takes: each row of the routing
/// table (genesis_prime/link/routing), and 0x025B, the create request that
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
/// but the answer while an ask is out (`genesis_prime/platform/step/asking`). The client's frames read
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
    Waiting(on: Refused, ..) ->
      connection_world.refused_save_answered(session:, now:, outcome:)
    Waiting(holder:, on: Looking(what:, ..)) ->
      connection_world.looked(session:, now:, holder:, what:, outcome:)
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

/// What the player's unit sent the character, taken at this one entry point: only from the unit the
/// connection holds (`unit_handle`), which the character takes as the message it is. A development
/// command's `!go` the unit's facts are in is run here (`connection_dev_command.went`), since
/// that module imports the world's.
fn unit_told(
  session session: Session,
  now now: Now,
  from from: unit_address.UnitAddress,
  message message: character_message.Message,
) -> exchange.Handled(Session) {
  case connection_world.unit_told(session:, now:, from:, message:) {
    connection_chat.Taken(handled:) -> handled
    connection_chat.Went(session:, written:, destination:, facts:, residence:) ->
      connection_dev_command.went(
        session:,
        now:,
        facts:,
        written:,
        destination:,
        residence:,
      )
    connection_chat.Command(..) | connection_chat.Rejoin(..) ->
      panic as "the unit's message is neither a chat command nor an unhandled join"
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
/// reset's, a character deadline's (the quest deadline's, the item expiry's, the loot holder's),
/// a cast's, a strike's, the class resource's, the player's regeneration's, a departures
/// terminal's move's, or the claim's.
fn timer_due(
  session session: Session,
  now now: Now,
  timer timer: TimerId,
) -> exchange.Handled(Session) {
  case timer {
    _ if timer == connection_state.save_timer ->
      connection_world.save_due(session:, now:)
    _ if timer == connection_state.save_retry_timer ->
      connection_world.save_retry_due(session:, now:)
    _ if timer == connection_state.end_deadline_timer ->
      connection_state.end_deadline_due(session:)
    _ if timer == connection_state.quest_reset_timer ->
      connection_world.quest_reset_due(session:, now:)
    _ if timer == connection_state.daily_login_timer ->
      connection_world.daily_login_due(session:, now:)
    _ if timer == connection_state.group_retry_timer ->
      connection_character.taken(
        session:,
        now:,
        message: character_message.Timer(character_message.GroupRetryTimer),
      )
    _ if timer == connection_state.guild_retry_timer ->
      connection_character.taken(
        session:,
        now:,
        message: character_message.Timer(character_message.GuildRetryTimer),
      )
    _ if timer == connection_state.channel_retry_timer ->
      connection_character.taken(
        session:,
        now:,
        message: character_message.Timer(character_message.ChannelRetryTimer),
      )
    _ if timer == connection_state.friend_round_timer ->
      connection_character.taken(
        session:,
        now:,
        message: character_message.Timer(character_message.FriendRoundTimer),
      )
    _ if timer == connection_state.account_round_timer ->
      connection_character.taken(
        session:,
        now:,
        message: character_message.Timer(character_message.AccountRoundTimer),
      )
    _ if timer == connection_state.who_resend_timer ->
      connection_character.taken(
        session:,
        now:,
        message: character_message.Timer(character_message.WhoResendTimer),
      )
    _ ->
      case connection_state.deadline_of(timer:) {
        Ok(deadline) -> connection_world.deadline_due(session:, now:, deadline:)
        Error(Nil) ->
          case connection_state.report_deadline_of(timer:) {
            Ok(request) ->
              connection_character.taken(
                session:,
                now:,
                message: character_message.ReportLate(request:),
              )
            Error(Nil) -> invite_due(session:, now:, timer:)
          }
      }
  }
}

/// A timer that is no deadline's: a held friend or guild invite's or a removal countdown's,
/// else one of the rest.
fn invite_due(
  session session: Session,
  now now: Now,
  timer timer: TimerId,
) -> exchange.Handled(Session) {
  case connection_state.guild_invite_timer_of(timer:) {
    Ok(invite) ->
      connection_character.taken(
        session:,
        now:,
        message: character_message.Timer(character_message.GuildInviteTimer(
          invite:,
        )),
      )
    Error(Nil) ->
      case connection_state.invite_timer_of(timer:) {
        Ok(invite) ->
          connection_character.taken(
            session:,
            now:,
            message: character_message.Timer(character_message.InviteTimer(
              invite:,
            )),
          )
        Error(Nil) ->
          case connection_state.removal_timer_of(timer:) {
            Ok(number) ->
              connection_character.taken(
                session:,
                now:,
                message: character_message.Timer(character_message.RemovalTimer(
                  number:,
                )),
              )
            Error(Nil) -> other_timer_fired(session:, now:, timer:)
          }
      }
  }
}

/// A timer fired that is not the save, quest reset, quest deadline, item expiry or report deadline
/// timer: the claim's. The unit's timers are the unit's own.
fn other_timer_fired(
  session session: Session,
  now now: Now,
  timer timer: TimerId,
) -> exchange.Handled(Session) {
  claim_wait_over(session:, now:, timer:)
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
/// player's unit (`unit_watch_ended`): the unit stopped with no last message, so the client is
/// told the server failed (0x036A reason 8) and the connection ends. A unit whose map crashed
/// sends `MapLost` first, so the connection stays and joins the rebuilt map (genesis_prime/connection/world). A watch this rule did not open,
/// or one that ends where the connection holds none, is a bug.
fn watch_ended(
  session session: Session,
  now now: Now,
  watch watch: WatchId,
  end end: step.EndKind,
) -> exchange.Handled(Session) {
  case
    game_link.playing(session.linking) && watch != game_link.sessions_watch,
    session.status
  {
    True, InWorld(..) ->
      case
        connection_character.character_watch_ended(session:, now:, watch:, end:)
      {
        Ok(handled) -> handled
        Error(Nil) -> connection_world.unit_watch_ended(session:, now:, watch:)
      }
    True, _ -> connection_world.unit_watch_ended(session:, now:, watch:)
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
