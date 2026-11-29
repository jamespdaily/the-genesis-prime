//// The link's rule (the Design of #1483, 4.1 and 4.2): the stages of the
//// client's login with no player in the world: the hello, the session key, the
//// claim on Sessions and its wait, and character select. A pure rule: a state
//// and an input in, the new state and what to carry out out.
////
//// ```
//// accepted ─▶ AwaitingHelloReply ─0x058F─▶ TakingSessionKey ─Taken─▶ ClaimingSession
////        ClaimingSession ─Claimed─▶ InCharacterSelect ─0x07DD─▶ Playing (to the character)
////        ClaimingSession ─NotRunning─▶ WaitingToClaim ─claim timer─▶ ClaimingSession
////        Playing ─ToSelect, Refused─▶ InCharacterSelect
//// ```
////
//// - The host (genesis_prime/game/connection) reads the bytes, charges the rate, numbers
////   each ask, writes each effect and delivers each `Out` in order; the rule decides.
//// - The rule keeps its stage, the cipher and the ids already logged as unhandled.
//// - `Playing` is the stage while the character holds the player: the host takes every
////   input there but the character's `ToSelect` and `Refused` and `NotTaken`, so any
////   other input is a bug.
//// - A claim made again with the player in the world is the host's, with the player.

import genesis_prime/account_session
import genesis_prime/character/message as character_message
import genesis_prime/client_connection.{type Answer, type Request, AskHandOff}
import genesis_prime/connection/cipher.{type Cipher}
import genesis_prime/connection/encrypted_frame.{GameWrapper}
import genesis_prime/connection/frame.{type Frame, Frame}
import genesis_prime/connection/hello
import genesis_prime/game/character_select
import genesis_prime/game/hello_reply
import genesis_prime/game/intent/link as intent_link
import genesis_prime/game/routing
import genesis_prime/hand_off.{type Holder, SessionKey, Take}
import genesis_prime/link/message as link_message
import genesis_prime/login/guid
import genesis_prime/message/bit_stream
import genesis_prime/message/disconnect_notice.{DisconnectNotice}
import genesis_prime/message/disconnect_reason.{type DisconnectReason}
import genesis_prime/message/game_hello_reply.{type GameHelloReply}
import genesis_prime/step.{
  type ConnectionEffect, type ConnectionId, type Effect, type LogLevel, type Now,
  type Outcome, type TimerId, type WatchId, OwnEffect, Stop, TimerId, WatchId,
  Write,
}
import genesis_prime/store.{type AccountId}
import genesis_prime/table/loader/store as table_store
import gleam/int
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}

/// How long the link waits before it claims again after Sessions ended or was
/// not running. A restarted Sessions is started by its supervisor at once, so a
/// short wait finds it; the client's screen shows nothing meanwhile.
pub const claim_wait_ms = 100

/// How many times a claim that finds Sessions not running is made again. With the
/// wait, it bounds how long a client waits on its prompt: half a second.
pub const claim_retries = 5

/// The watch on Sessions: the connection's only one. A watch that ends is forgotten by
/// the shell, and one dropped with `Unwatch` leaves nothing behind, so the id is free
/// whenever a claim opens it again.
pub const sessions_watch = WatchId(1)

/// The timer the connection waits on before it claims again; one runs at a time.
pub const claim_timer = TimerId(1)

/// What the client's account is told when a newer login holds the session, as the
/// log line says.
pub const taken_over_text = "a newer login of the account holds the session"

/// What the link is made with, built by the host from its settings.
pub type Settings {
  Settings(
    /// The realm's id: the hello's, and the character list's.
    realm_id: Int,
    /// The number of characters the list is told the account may have.
    max_characters: Int,
    /// The slots the client counts (character select's `listed`).
    character_slots: Int,
    /// The client's tables, which a create request and the list read.
    tables: table_store.Tables,
    /// The credits a new character starts with.
    starting_credits: Int,
  )
}

/// Where the link is: the stages of the Design's table 4.2 that have no player.
pub type Stage {
  /// The hello is sent; 0x058F is awaited.
  AwaitingHelloReply
  /// The hand-off is asked to take the session key; `account_id` is the one the
  /// reply named, checked against the holder the hand-off gives.
  TakingSessionKey(account_id: AccountId)
  /// Sessions is asked to make the connection the account's session, and its
  /// answer is awaited; `retries` counts how often Sessions was not running.
  ClaimingSession(holder: Holder, retries: Int)
  /// The link waits on the claim timer before it asks again. No ask is out.
  WaitingToClaim(holder: Holder, retries: Int)
  /// The client is in character select, which holds its own state.
  InCharacterSelect(holder: Holder, select: character_select.State)
  /// The character holds the player of `holder`'s account.
  Playing(holder: Holder)
}

/// The link's state: its settings, stage, cipher and the unhandled-message log.
pub opaque type State {
  State(
    settings: Settings,
    /// The id of the connection, which the claim on Sessions names.
    connection: ConnectionId,
    stage: Stage,
    /// The cipher the connection's frames are read and written under: the base
    /// key's until 0x058F re-keys it.
    cipher: Cipher,
    /// The ids of the messages already logged as unhandled: the first of an id is
    /// a warning, a repeat a debug line.
    unhandled_logged: Set(Int),
  )
}

/// Why the connection ends, as the host hears it.
pub type Cause {
  /// The client closed the socket: no log line, nothing written.
  PeerClosed
  /// The socket failed: a warning with `text`, nothing written.
  SocketFailed(text: String)
  /// The server is stopping: the client is told it failed, with no log line.
  Stopping
  /// The client broke the protocol, or sent bytes that are no frame: an error
  /// line with `text`, nothing written.
  Broken(text: String)
}

/// What the link takes.
pub type Input {
  /// A whole message in the client's wrapper, opened by the host.
  ClientSent(inner: Frame)
  /// The outcome of the ask the link made last.
  AskAnswered(outcome: Outcome(Answer))
  /// What Sessions sent the connection (`SentBySessions`).
  SessionsSent(message: account_session.Outgoing)
  /// The end of a watch.
  WatchEnded(watch: WatchId)
  /// A timer fired.
  TimerDue(timer: TimerId)
  /// A cause that ends the connection with no player.
  Ending(cause: Cause)
  /// What the character sent.
  CharacterSent(message: link_message.Message)
  /// A whole message the host does not take at a stage the host holds, for the
  /// link's log of ids already logged as unhandled.
  NotTaken(message_id: Int)
}

/// What the link decided, in order, for the host to carry out.
pub type Out {
  /// A write, watch, timer or stop, as the shell takes it. A write is already
  /// in the game wrapper under the cipher the rule holds.
  Do(effect: Effect(ConnectionEffect(Request)))
  /// A log line; the host says whom it is about.
  Log(level: LogLevel, text: String)
  /// A whole frame of a message the link does not take, logged as unhandled.
  Unhandled(message_id: Int, level: LogLevel)
  /// The ask that ends the step: the host numbers it with the settings' deadline.
  Ask(request: Request)
  /// A message for the character, delivered at once after the effects before it.
  ToCharacter(message: character_message.Message)
}

/// A connection just accepted: the first state and the hello, in the game
/// wrapper under the base key (genesis_prime/connection/hello).
pub fn accepted(
  settings settings: Settings,
  connection connection: ConnectionId,
) -> #(State, List(Out)) {
  let base = cipher.base()
  #(
    State(
      settings:,
      connection:,
      stage: AwaitingHelloReply,
      cipher: base,
      unhandled_logged: set.new(),
    ),
    [
      Do(
        OwnEffect(
          Write(client_connection.wrapped(
            GameWrapper,
            hello.frame(realm_id: settings.realm_id),
            base,
          )),
        ),
      ),
    ],
  )
}

/// One input in, the new state and what to carry out, in order. Part 6a builds the stages
/// one at a time: the hello is the rule's so far, and every other cell is a bug of the
/// build, which ends the process.
pub fn step(
  state state: State,
  now _now: Now,
  input input: Input,
) -> #(State, List(Out)) {
  case input {
    ClientSent(inner:) -> client_sent(state:, inner:)
    AskAnswered(..)
    | SessionsSent(..)
    | WatchEnded(..)
    | TimerDue(..)
    | Ending(..)
    | CharacterSent(..)
    | NotTaken(..) ->
      panic as "the link rule's inputs are not built yet (part 6a)"
  }
}

/// A whole message from the client, by the stage: before the hello reply only 0x058F is
/// taken, and any other message ends the connection.
fn client_sent(state state: State, inner inner: Frame) -> #(State, List(Out)) {
  case state.stage {
    AwaitingHelloReply -> hello_awaited(state:, inner:)
    TakingSessionKey(..)
    | ClaimingSession(..)
    | WaitingToClaim(..)
    | InCharacterSelect(..)
    | Playing(..) ->
      panic as "the link rule's stages are not built yet (part 6a)"
  }
}

/// A message before the hello reply: the routing table gives the link 0x058F alone here
/// (genesis_prime/game/routing), and any other message ends the connection.
fn hello_awaited(
  state state: State,
  inner inner: Frame,
) -> #(State, List(Out)) {
  case
    routing.routed(
      stage: routing.BeforeHelloReply,
      arrival: routing.OnItsOwn,
      message_id: inner.message_id,
    )
  {
    Ok(routing.Routed(owner: routing.Link, ..)) ->
      case intent_link.decode(message_id: inner.message_id, body: inner.body) {
        Ok(intent_link.HelloReplied(reply:)) -> hello_replied(state:, reply:)
        Ok(intent_link.WorldCarried(..))
        | Ok(intent_link.CharacterListAsked)
        | Ok(intent_link.CharacterCreateAsked(..))
        | Ok(intent_link.CharacterDeleteAsked(..))
        | Ok(intent_link.CharacterRenameAsked(..))
        | Ok(intent_link.PlayAsked(..))
        | Ok(intent_link.Dropped(..)) ->
          end_for(state:, text: misrouted_text(inner:))
        Error(refusal) -> end_for(state:, text: intent_link.describe(refusal:))
      }
    Ok(routing.Routed(..)) -> end_for(state:, text: misrouted_text(inner:))
    Error(Nil) ->
      end_for(
        state:,
        text: "the first message of a game connection is 0x058F, not "
          <> frame.message_text(inner.message_id),
      )
  }
}

/// The client's 0x058F: the connection is keyed from the session key at once, as the
/// client keys its own (vector.0x14003827c.session_fold), and the hand-off is asked to
/// take the key.
fn hello_replied(
  state state: State,
  reply reply: GameHelloReply,
) -> #(State, List(Out)) {
  case hello_reply.written(reply:) {
    Error(refusal) -> end_for(state:, text: hello_reply.describe(refusal:))
    Ok(Nil) -> {
      let assert Ok(key) = guid.from_wire(reply.session_key)
        as "the reply's session key is 16 bytes"
      case rekeyed(session_key: reply.session_key) {
        Error(error) ->
          end_for(
            state:,
            text: "the session key makes no cipher: "
              <> describe_key_error(error),
          )
        Ok(keyed) -> #(
          State(
            ..state,
            cipher: keyed,
            stage: TakingSessionKey(account_id: store.AccountId(
              reply.account_id,
            )),
          ),
          [Ask(request: AskHandOff(Take(SessionKey(key:))))],
        )
      }
    }
  }
}

fn describe_key_error(error: cipher.KeyError) -> String {
  case error {
    cipher.ZeroKey -> "the key is 0, which the client refuses"
    cipher.SessionKeyNotSixteenBytes(bytes:) ->
      "the session key is " <> int.to_string(bytes) <> " bytes, not 16"
  }
}

/// The client broke the protocol: an error log line and the end of the connection, with
/// nothing written to a client that is no client.
fn end_for(state state: State, text text: String) -> #(State, List(Out)) {
  #(state, [Log(level: step.LogError, text:), Do(Stop)])
}

/// The sentence for a message the routing table sent to a part that does not take it here.
fn misrouted_text(inner inner: Frame) -> String {
  "the routing table sent "
  <> frame.message_text(inner.message_id)
  <> " to a feature that does not take it here"
}

/// A link in `stage` under `cipher`, for a test that starts a table row at a stage
/// without stepping the rule to it.
pub fn staged(
  settings settings: Settings,
  connection connection: ConnectionId,
  cipher cipher: Cipher,
  stage stage: Stage,
) -> State {
  State(settings:, connection:, stage:, cipher:, unhandled_logged: set.new())
}

/// Whether the character holds the player, so the host takes the inputs of the
/// stages the rule has no part in.
pub fn playing(state state: State) -> Bool {
  case state.stage {
    Playing(..) -> True
    AwaitingHelloReply
    | TakingSessionKey(..)
    | ClaimingSession(..)
    | WaitingToClaim(..)
    | InCharacterSelect(..) -> False
  }
}

/// The stage the link is in.
pub fn stage(state state: State) -> Stage {
  state.stage
}

/// The cipher the connection's frames are read and written under.
pub fn cipher(state state: State) -> Cipher {
  state.cipher
}

/// The id of the account once the hand-off has named the holder.
pub fn account_id(state state: State) -> Option(Int) {
  case state.stage {
    InCharacterSelect(holder:, ..)
    | ClaimingSession(holder:, ..)
    | WaitingToClaim(holder:, ..)
    | Playing(holder:) -> {
      let store.AccountId(id) = holder.account_id
      Some(id)
    }
    AwaitingHelloReply | TakingSessionKey(..) -> None
  }
}

/// Whether an ask is out or the claim waits, so the client's next frame waits
/// for the answer (character select says when its own is out).
pub fn asking(state state: State) -> Bool {
  case state.stage {
    TakingSessionKey(..) | ClaimingSession(..) | WaitingToClaim(..) -> True
    InCharacterSelect(select:, ..) -> character_select.waiting(select)
    AwaitingHelloReply | Playing(..) -> False
  }
}

/// The cipher a game connection is keyed to from the moment the client sends
/// 0x058F: the base key folded with the 16 bytes of the session key the message
/// carries (vector.0x14003827c.session_fold).
pub fn rekeyed(
  session_key session_key: BitArray,
) -> Result(Cipher, cipher.KeyError) {
  cipher.session_key(bytes: session_key, base_key: cipher.base_key)
  |> result.try(cipher.new)
}

/// 0x036A with the reason (genesis_prime/message/disconnect_notice), so the
/// client leaves its prompt.
pub fn notice_frame(reason reason: DisconnectReason) -> Frame {
  Frame(
    disconnect_notice.message_id,
    bit_stream.must(DisconnectNotice(reason:), disconnect_notice.encode),
  )
}
