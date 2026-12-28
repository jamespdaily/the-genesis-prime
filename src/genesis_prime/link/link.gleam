//// The link's rule: the stages of the
//// client's login with no player in the world: the hello, the session key, the
//// claim on Sessions and its wait, and character select. A pure rule: a state
//// and an input in, the new state and what to carry out out.
////
//// ```
//// accepted ─▶ AwaitingHelloReply ─0x058F─▶ TakingSessionKey ─Taken─▶ ClaimingSession
////        ClaimingSession ─Claimed─▶ InCharacterSelect ─0x07DD─▶ Playing (to the character)
////        ClaimingSession ─NotRunning─▶ WaitingToClaim ─claim timer─▶ ClaimingSession
////        Playing ─ToSelect, Refused─▶ InCharacterSelect
////        Playing ─Sessions' watch ends─▶ WaitingToClaim (Pause) ─Claimed─▶ Playing (Resume)
////        Playing ─a cause that ends the connection─▶ Ending (Stop) ─Ended─▶ the stop
//// ```
////
//// - The host (genesis_prime/connection/connection) reads the bytes, charges the rate, numbers
////   each ask, writes each effect and delivers each `Out` in order; the rule decides.
//// - The rule keeps its stage, the cipher and the ids already logged as unhandled.
//// - A client message the character decides after the unit is taken once or told again, never
////   both: a unit that ends without having forwarded it (`IntentForwarded`, which comes before the
////   unit's last message) never took it, and the next unit is told it as it enters (`Holding`).
//// - `Playing` is the stage while the character holds the player. While it does (`playing`:
////   `Playing`, `Ending` and the claim made again with the player in the world) the host
////   takes the client's frames, until the link forwards them (part 8), and the answers of
////   the asks of the character's own statuses; every other input is the link's. The claim
////   made again with the player in the world is the link's, with the character paused
////   meanwhile (`ResumePlaying`).
//// - A connection that ends while the character holds the player is told to stop (`Stop`,
////   which saves the place) and answers `Ended`; with no player the link ends it itself.

import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/connection/intent
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/disconnect_notice.{DisconnectNotice}
import genesis_prime/data/message/disconnect_reason.{type DisconnectReason}
import genesis_prime/data/message/game_hello_reply.{type GameHelloReply}
import genesis_prime/data/message/store_purchase
import genesis_prime/data/message/store_purchase_for_character
import genesis_prime/data/message/world_message.{type WorldMessage}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/link/character_select
import genesis_prime/link/dropped
import genesis_prime/link/hello_reply
import genesis_prime/link/intent/link as intent_link
import genesis_prime/link/intent/reader as intent_reader
import genesis_prime/link/message as link_message
import genesis_prime/link/routing
import genesis_prime/platform/account_session
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/client_connection
import genesis_prime/platform/hand_off.{type Holder, SessionKey, Take}
import genesis_prime/platform/login/guid
import genesis_prime/platform/socket/cipher.{type Cipher}
import genesis_prime/platform/socket/client_refusal
import genesis_prime/platform/socket/encrypted_frame.{GameWrapper}
import genesis_prime/platform/socket/exchange.{
  AskGame, AskHandOff, AskSessions, AskStore, FromGame, FromHandOff,
  FromSessions, FromStore,
} as _
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/socket/hello
import genesis_prime/platform/step/step.{
  type ConnectionEffect, type ConnectionId, type Effect, type LogLevel, type Now,
  type Outcome, type TimerId, type WatchId, OwnEffect, StartTimer, Stop, TimerId,
  Unwatch, Watch, WatchId, Write,
}
import genesis_prime/platform/store/store.{type AccountId}
import genesis_prime/shared/item_store/purchase_refusal
import genesis_prime/unit/exchange.{
  type Answer, type LinkMail, type Request, FromFriends, FromGuilds, FromMap,
  FromPresence, FromTrades,
}
import genesis_prime/unit/message as unit_message
import gleam/int
import gleam/list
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

/// The watch character select opens on the guilds service for one tell, closed in the same
/// step.
pub const guilds_watch = WatchId(3)

/// The timer the connection waits on before it claims again; one runs at a time.
pub const claim_timer = TimerId(1)

/// What the client's account is told when a newer login holds the session, as the
/// log line says.
const taken_over_text = "a newer login of the account holds the session"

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
    /// How long an ask may take: the time the character has to save the player's place
    /// when the connection ends.
    ask_deadline_ms: Int,
  )
}

/// What a claim on Sessions goes on to when Sessions answers `Claimed`.
pub type Resume {
  /// A new character select: the client was in select, or the play ended meanwhile.
  ResumeSelect
  /// The character holds the player, paused until the claim is answered.
  ResumePlaying
  /// The play was refused while the claim was out: a new character select that writes
  /// 0x0162 and asks for the list again, as `Refused` does at `Playing`.
  ResumeRefused(character_id: Int)
}

/// Where the link is: the stages that have no player.
pub type Stage {
  /// The hello is sent; 0x058F is awaited.
  AwaitingHelloReply
  /// The hand-off is asked to take the session key; `account_id` is the one the
  /// reply named, checked against the holder the hand-off gives.
  TakingSessionKey(account_id: AccountId)
  /// Sessions is asked to make the connection the account's session, and its
  /// answer is awaited; `retries` counts how often Sessions was not running.
  ClaimingSession(holder: Holder, retries: Int, resume: Resume)
  /// The link waits on the claim timer before it asks again. No ask is out.
  WaitingToClaim(holder: Holder, retries: Int, resume: Resume)
  /// The client is in character select, which holds its own state.
  InCharacterSelect(holder: Holder, select: character_select.State)
  /// The character holds the player of `holder`'s account.
  Playing(holder: Holder)
  /// The character was told to stop and has not answered `Ended`: the connection takes no
  /// client frame, and a cause that ends it now ends it at once.
  Ending(holder: Holder)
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
    /// The client intents the link forwarded to the character, and the one it waits on.
    intents: Intents,
    /// The unit the character holds the player with, as far as the link knows it: the frames the
    /// character writes wait until that unit has entered.
    unit: Attachment,
    /// Whether the character answered `Ended`: a cause after it ends the connection at once.
    character_ended: Bool,
  )
}

/// Whether the unit of the player's stay has entered, so that the unit's burst is the first the
/// client is sent of it and the character's frames follow.
pub type Attachment {
  /// No unit has entered since the last one ended: `named` is the unit the character attached
  /// to, whose `Entered` is the one taken, and `held` what the character wrote meanwhile, in
  /// order, written after that unit's first frames.
  Unattached(named: Option(UnitAddress), held: List(Held))
  /// The unit `unit` has entered and writes through the link.
  Attached(unit: UnitAddress)
}

/// What the character wrote while no unit was entered.
pub type Held {
  HeldFrames(frames: List(Frame))
  HeldSettled(seq: Int, frames: List(Frame))
}

/// The numbers of the client intents of the character's features, which the link gives from 1
/// over a connection, and the one it has told the unit and not yet seen settled. While one is
/// unsettled the link takes no client frame (`asking`): the next frame is judged after the
/// character's changes the intent made are applied by the unit.
pub type Intents {
  Intents(numbered: Int, unsettled: Option(Unsettled))
}

/// The intent the link waits on: its number and who has it.
pub type Unsettled {
  Unsettled(seq: Int, at: Holding)
}

/// Who has an unsettled intent.
pub type Holding {
  /// Told to the unit, which has not forwarded it: the link keeps it, in case the unit ends first.
  WithUnit(intent: intent_character.Intent)
  /// The unit ended without forwarding it: the next unit is told it as it enters.
  ForNextUnit(intent: intent_character.Intent)
  /// The unit forwarded it: the character has it and settles it, whatever becomes of the unit.
  WithCharacter
}

/// Why the connection ends, as the host hears it.
pub type Cause {
  /// The client closed the socket: no log line, nothing written.
  PeerClosed
  /// The socket failed: a warning with `text`, nothing written.
  SocketFailed(text: String)
  /// The server is stopping, and the connection has until the monotonic time
  /// `deadline_ms` to end: the client is told it failed, with no log line.
  Stopping(deadline_ms: Int)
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
  /// A cause that ends the connection.
  EndsFor(cause: Cause)
  /// What the character sent.
  CharacterSent(message: link_message.Message)
  /// What the unit sent: its entry, its frames and its end. The link takes a unit's message
  /// only from the unit the character named, and its `Entered` once.
  UnitSent(mail: LinkMail)
  /// The host took a client frame whose intent a feature of the character decides after the
  /// unit (`CharacterAfterUnit` in genesis_prime/link/routing): the link numbers it, tells the
  /// unit and takes no frame until the character settles it.
  IntentTaken(intent: intent_character.Intent)
  /// The unit forwarded the client message numbered `seq` to the character.
  IntentForwarded(seq: Int)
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
  /// A message for the unit, delivered at once after the effects before it.
  ToUnit(message: unit_message.LinkMessage)
}

/// A connection just accepted: the first state and the hello, in the game
/// wrapper under the base key (genesis_prime/platform/socket/hello).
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
      intents: Intents(numbered: 0, unsettled: None),
      unit: Unattached(named: None, held: []),
      character_ended: False,
    ),
    [
      Do(
        OwnEffect(
          Write(encrypted_frame.must_wrap(
            GameWrapper,
            hello.frame(realm_id: settings.realm_id),
            base,
          )),
        ),
      ),
    ],
  )
}

/// One input in, the new state and what to carry out, in order. The host sends every
/// input but the client's frames while the character holds the player, which it takes
/// itself until the link forwards them, and the answers of the character's asks: a frame
/// at `Playing` is a bug of the host that ends the connection.
pub fn step(
  state state: State,
  now now: Now,
  input input: Input,
) -> #(State, List(Out)) {
  case input {
    ClientSent(inner:) -> client_sent(state:, now:, inner:)
    AskAnswered(outcome:) -> answered(state:, now:, outcome:)
    SessionsSent(message:) -> sessions_sent(state:, message:)
    WatchEnded(watch:) -> watch_ended(state:, watch:)
    TimerDue(timer:) -> timer_due(state:, timer:)
    EndsFor(cause:) -> ending(state:, now:, cause:)
    CharacterSent(message:) -> character_sent(state:, message:)
    UnitSent(mail:) -> unit_sent(state:, mail:)
    IntentTaken(intent:) -> intent_taken(state:, intent:)
    IntentForwarded(seq:) -> #(intent_forwarded(state:, seq:), [])
    NotTaken(message_id:) ->
      case state.stage {
        Playing(..) -> unhandled(state:, message_id:)
        AwaitingHelloReply
        | TakingSessionKey(..)
        | ClaimingSession(..)
        | WaitingToClaim(..)
        | InCharacterSelect(..)
        | Ending(..) -> end_for(state:, text: not_here_text)
      }
  }
}

/// The text of an end for an input the host sends the link only at another stage.
const not_here_text = "the link took an input at a stage that does not take it"

/// A whole message from the client, by the stage: before the hello reply only 0x058F is
/// taken; while an ask is out (the store's too, in character select), the claim waits or the
/// character ends the connection, no frame is taken; in character select with no ask out
/// the routing table says which owner takes it.
fn client_sent(
  state state: State,
  now now: Now,
  inner inner: Frame,
) -> #(State, List(Out)) {
  case state.stage {
    AwaitingHelloReply -> hello_awaited(state:, inner:)
    TakingSessionKey(..) | ClaimingSession(..) ->
      end_for(state:, text: "a frame was taken while an ask was out")
    WaitingToClaim(..) ->
      end_for(
        state:,
        text: "a frame was taken while the claim waited on its timer",
      )
    InCharacterSelect(holder:, select:) ->
      case character_select.waiting(select) {
        True -> end_for(state:, text: "a frame was taken while an ask was out")
        False -> selected(state:, now:, holder:, inner:)
      }
    Playing(..) -> end_for(state:, text: not_here_text)
    Ending(..) ->
      end_for(state:, text: "a frame was taken while an ask was out")
  }
}

/// A message in character select, given to the owner the routing table names, or logged
/// as unhandled when it has no row there.
fn selected(
  state state: State,
  now now: Now,
  holder holder: Holder,
  inner inner: Frame,
) -> #(State, List(Out)) {
  case
    routing.routed(
      stage: routing.AtCharacterSelect,
      arrival: routing.OnItsOwn,
      message_id: inner.message_id,
    )
  {
    Ok(routing.Routed(owner: routing.Link, ..)) ->
      case intent.for_link(message_id: inner.message_id, body: inner.body) {
        Error(refusal) ->
          end_for(state:, text: intent_reader.describe(refusal:))
        Ok(intent) -> select_intent(state:, now:, holder:, intent:)
      }
    Ok(routing.Routed(..)) -> end_for(state:, text: misrouted_text(inner:))
    Error(Nil) -> unhandled(state:, message_id: inner.message_id)
  }
}

/// What the link does with what the client asked of it in character select.
fn select_intent(
  state state: State,
  now now: Now,
  holder holder: Holder,
  intent intent: intent_link.Intent,
) -> #(State, List(Out)) {
  let settings = state.settings
  case intent {
    intent_link.CharacterListAsked ->
      select_step(
        state:,
        holder:,
        step: character_select.started(account_id: holder.account_id),
      )
    intent_link.CharacterCreateAsked(request:) ->
      select_step(
        state:,
        holder:,
        step: character_select.create_requested(
          account_id: holder.account_id,
          request:,
          tables: settings.tables,
          character_slots: settings.character_slots,
          starting_credits: settings.starting_credits,
          now:,
        ),
      )
    intent_link.CharacterDeleteAsked(request:) ->
      select_step(
        state:,
        holder:,
        step: character_select.delete_requested(
          account_id: holder.account_id,
          request:,
        ),
      )
    intent_link.CharacterRenameAsked(request:) ->
      select_step(
        state:,
        holder:,
        step: character_select.rename_requested(
          account_id: holder.account_id,
          request:,
        ),
      )
    intent_link.PlayAsked(request:) -> #(
      State(
        ..state,
        stage: Playing(holder:),
        unit: Unattached(named: None, held: []),
      ),
      [ToCharacter(character_message.Start(holder:, request:))],
    )
    intent_link.HelloReplied(..) ->
      end_for(state:, text: "0x058F was sent a second time")
    intent_link.WorldCarried(carried:) ->
      case world_inner(carried:) {
        Ok(whole) -> carried_at_select(state:, whole:)
        Error(unopened) -> end_for(state:, text: describe_unopened(unopened:))
      }
    intent_link.Dropped(report:) ->
      case dropped.take(report:, tables: settings.tables, character_id: None) {
        Ok(Nil) -> #(state, [])
        Error(refusal) -> end_for(state:, text: dropped.describe(refusal:))
      }
  }
}

/// A world message the client sends inside 0x038C at character select. A store purchase is
/// refused, as it is in the world, since the small store of that screen waits for a result
/// (`Storefront.purchase_wait`); any other is unhandled.
fn carried_at_select(
  state state: State,
  whole whole: Frame,
) -> #(State, List(Out)) {
  case whole.message_id {
    message_id
      if message_id == store_purchase.message_id
      || message_id == store_purchase_for_character.message_id
    ->
      case intent.for_character(message_id:, body: whole.body) {
        Error(refusal) ->
          end_for(state:, text: intent_reader.describe(refusal:))
        Ok(_) -> #(state, [
          Log(level: step.LogWarning, text: purchase_refusal.text),
          write(state:, frame: purchase_refusal.frame()),
        ])
      }
    message_id -> unhandled(state:, message_id:)
  }
}

/// Why 0x038C holds no frame the client could have sent.
pub type Unopened {
  /// A kind the client never writes (opcode.0x38c.send_kind).
  KindNeverWritten(unwritten: client_refusal.Unwritten)
  /// A body that holds no whole frame.
  HoldsNoWholeFrame(error: frame.FrameError)
}

/// The sentence that ends the connection for a 0x038C that cannot be opened.
pub fn describe_unopened(unopened unopened: Unopened) -> String {
  case unopened {
    KindNeverWritten(unwritten:) ->
      client_refusal.describe_unwritten(unwritten:)
    HoldsNoWholeFrame(error:) ->
      "0x038C holds no whole frame: " <> frame.describe(error)
  }
}

/// The whole frame inside 0x038C, or why there is none. The link and the rule that takes
/// the player's messages open it the same way.
pub fn world_inner(carried carried: WorldMessage) -> Result(Frame, Unopened) {
  case
    routing.send_kind_written(send_kind: carried.send_kind),
    frame.parse(carried.inner_frame)
  {
    Error(unwritten), _ -> Error(KindNeverWritten(unwritten:))
    Ok(Nil), Error(error) -> Error(HoldsNoWholeFrame(error:))
    Ok(Nil), Ok(whole) -> Ok(whole)
  }
}

/// Character select's new state and what it decided, as the link's outputs.
fn select_step(
  state state: State,
  holder holder: Holder,
  step selected: #(character_select.State, List(character_select.Effect)),
) -> #(State, List(Out)) {
  #(
    State(..state, stage: InCharacterSelect(holder:, select: selected.0)),
    list.flat_map(selected.1, select_out(state:, effect: _)),
  )
}

/// What character select's effect is as the link's outputs: a write under the cipher, a
/// warning as a log line, the ask as the store's, a tell of the guilds service between the
/// opening and the closing of a watch on it.
fn select_out(
  state state: State,
  effect effect: character_select.Effect,
) -> List(Out) {
  case effect {
    character_select.Send(frame:) -> [write(state:, frame:)]
    character_select.Warn(text:) -> [Log(level: step.LogWarning, text:)]
    character_select.TellGuilds(message:) -> [
      Do(Watch(watch: guilds_watch, target: step.Guilds)),
      Do(
        OwnEffect(step.Tell(
          to: step.Guilds,
          request: AskGame(exchange.TellGuilds(message:)),
        )),
      ),
      Do(Unwatch(watch: guilds_watch)),
    ]
    character_select.Ask(request:) -> [
      Ask(request: AskStore(store.Select(request))),
    ]
  }
}

/// A write of `frame` in the game wrapper under the cipher the link holds.
fn write(state state: State, frame frame: Frame) -> Out {
  Do(
    OwnEffect(
      Write(encrypted_frame.must_wrap(GameWrapper, frame, state.cipher)),
    ),
  )
}

/// A whole frame of a message the link does not take, logged as unhandled: a warning the
/// first time its id comes on the connection, a debug line for each repeat.
fn unhandled(
  state state: State,
  message_id message_id: Int,
) -> #(State, List(Out)) {
  let level = case set.contains(state.unhandled_logged, message_id) {
    True -> step.LogDebug
    False -> step.LogWarning
  }
  #(
    State(
      ..state,
      unhandled_logged: set.insert(state.unhandled_logged, message_id),
    ),
    [Unhandled(message_id:, level:)],
  )
}

/// The connection ends after 0x036A with the reason, and a log line saying why.
fn told(
  state state: State,
  reason reason: DisconnectReason,
  level level: LogLevel,
  text text: String,
) -> #(State, List(Out)) {
  ended(
    state:,
    ending: character_message.Ending(
      log: Some(#(level, text)),
      notice: Some(reason),
    ),
    within_ms: state.settings.ask_deadline_ms,
  )
}

/// The server is stopping while an ask is out: the client is told, with no log line.
fn stopped(state state: State) -> #(State, List(Out)) {
  ended(
    state:,
    ending: character_message.Ending(
      log: None,
      notice: Some(disconnect_reason.LostUserServer),
    ),
    within_ms: state.settings.ask_deadline_ms,
  )
}

/// The one end of the connection, for every cause. While the character holds the player
/// the character is told to stop, with `within_ms` to save the player's place, and the
/// link waits for its `Ended`. At `Ending` before the character answered `Ended`, a second cause
/// is told to the character the same way, which keeps the first end's notice and the earlier
/// deadline and starts no second save. After the character answered `Ended` no character is left
/// to save, and at any other stage the link ends the connection at once: the log line, the
/// notice and the stop.
fn ended(
  state state: State,
  ending ending: character_message.Ending,
  within_ms within_ms: Int,
) -> #(State, List(Out)) {
  case state.stage {
    Playing(holder:)
    | ClaimingSession(holder:, resume: ResumePlaying, ..)
    | WaitingToClaim(holder:, resume: ResumePlaying, ..) -> #(
      State(..state, stage: Ending(holder:)),
      [ToCharacter(character_message.Stop(ending:, within_ms:))],
    )
    Ending(..) if !state.character_ended -> #(state, [
      ToCharacter(character_message.Stop(ending:, within_ms:)),
    ])
    AwaitingHelloReply
    | TakingSessionKey(..)
    | ClaimingSession(..)
    | WaitingToClaim(..)
    | InCharacterSelect(..)
    | Ending(..) -> #(
      state,
      list.flatten([
        case ending.log {
          Some(#(level, text)) -> [Log(level:, text:)]
          None -> []
        },
        case ending.notice {
          Some(reason) -> [write(state:, frame: notice_frame(reason:))]
          None -> []
        },
        [Do(Stop)],
      ]),
    )
  }
}

/// The answer to the ask in flight, by the stage that made it.
fn answered(
  state state: State,
  now now: Now,
  outcome outcome: Outcome(Answer),
) -> #(State, List(Out)) {
  case state.stage {
    TakingSessionKey(account_id:) -> key_taken(state:, account_id:, outcome:)
    ClaimingSession(holder:, retries:, resume:) ->
      claim_answered(state:, holder:, retries:, resume:, outcome:)
    InCharacterSelect(holder:, select:) ->
      select_answered(state:, now:, holder:, select:, outcome:)
    AwaitingHelloReply | WaitingToClaim(..) | Playing(..) | Ending(..) ->
      end_for(state:, text: "an answer came when no ask was out")
  }
}

/// The hand-off's answer to taking the session key: the holder, whose account Sessions is
/// asked to claim, or a client that is told it is disconnected.
fn key_taken(
  state state: State,
  account_id account_id: AccountId,
  outcome outcome: Outcome(Answer),
) -> #(State, List(Out)) {
  case outcome {
    step.Answer(FromHandOff(hand_off.Taken(holder:))) ->
      case hello_reply.names_handed_off(named: account_id, holder:) {
        Ok(Nil) -> claim(state:, holder:, retries: 0, resume: ResumeSelect)
        Error(refusal) -> end_for(state:, text: hello_reply.describe(refusal:))
      }
    step.Answer(FromHandOff(hand_off.NoHolder)) ->
      told(
        state:,
        reason: disconnect_reason.AccountDisconnected,
        level: step.LogWarning,
        text: "the hand-off does not hold the session key",
      )
    step.Answer(FromHandOff(hand_off.Kept))
    | step.Answer(FromHandOff(hand_off.AlreadyHeld))
    | step.Answer(FromStore(..))
    | step.Answer(FromSessions(..))
    | step.Answer(FromGame(FromMap(..)))
    | step.Answer(FromGame(FromPresence(..)))
    | step.Answer(FromGame(FromFriends(..)))
    | step.Answer(FromGame(FromTrades(..)))
    | step.Answer(FromGame(FromGuilds(..))) ->
      told(
        state:,
        reason: disconnect_reason.LostUserServer,
        level: step.LogError,
        text: "the hand-off's answer is none a Take gets",
      )
    step.NotRunning | step.NoAnswerInTime | step.EndedBeforeAnswer ->
      told(
        state:,
        reason: disconnect_reason.LostUserServer,
        level: step.LogWarning,
        text: client_connection.without_answer(who: "the hand-off", outcome:),
      )
    step.StoppedWaiting -> stopped(state:)
  }
}

/// Opens a watch on Sessions and asks it to make this connection the account's session.
/// The watch is opened with every claim, so a restarted Sessions is watched again.
fn claim(
  state state: State,
  holder holder: Holder,
  retries retries: Int,
  resume resume: Resume,
) -> #(State, List(Out)) {
  #(State(..state, stage: ClaimingSession(holder:, retries:, resume:)), [
    Do(Watch(watch: sessions_watch, target: step.Sessions)),
    Ask(
      request: AskSessions(account_session.Claim(
        account: holder.account_id,
        connection: state.connection,
      )),
    ),
  ])
}

/// Sessions' answer to the claim: `Claimed` goes on as `resume` says: a new character
/// select, or the character told to `Resume` where it was. `TakenOver` means a newer login
/// holds the slot: the connection ends as a takeover does. Sessions not running is waited
/// out up to `claim_retries` times, with the watch dropped; any other failure of the ask
/// tells the client the server failed, as the store's do.
fn claim_answered(
  state state: State,
  holder holder: Holder,
  retries retries: Int,
  resume resume: Resume,
  outcome outcome: Outcome(Answer),
) -> #(State, List(Out)) {
  case outcome {
    step.Answer(FromSessions(account_session.Claimed)) ->
      claimed(state:, holder:, resume:)
    step.Answer(FromSessions(account_session.TakenOver)) -> taken_over(state:)
    step.Answer(FromStore(..))
    | step.Answer(FromHandOff(..))
    | step.Answer(FromGame(FromMap(..)))
    | step.Answer(FromGame(FromPresence(..)))
    | step.Answer(FromGame(FromFriends(..)))
    | step.Answer(FromGame(FromTrades(..)))
    | step.Answer(FromGame(FromGuilds(..))) ->
      told(
        state:,
        reason: disconnect_reason.LostUserServer,
        level: step.LogError,
        text: "Sessions' answer is none a claim gets",
      )
    step.NotRunning if retries < claim_retries -> #(
      State(
        ..state,
        stage: WaitingToClaim(holder:, retries: retries + 1, resume:),
      ),
      [Do(Unwatch(watch: sessions_watch)), claim_timer_started()],
    )
    step.NotRunning | step.NoAnswerInTime | step.EndedBeforeAnswer ->
      told(
        state:,
        reason: disconnect_reason.LostUserServer,
        level: step.LogWarning,
        text: client_connection.without_answer(who: "Sessions", outcome:),
      )
    // The stop that cut the claim short comes as the next input and ends the connection
    // with the player's place saved, so the character is not told yet.
    step.StoppedWaiting if resume == ResumePlaying -> #(state, [])
    step.StoppedWaiting -> stopped(state:)
  }
}

/// What the claim went on to once Sessions answered `Claimed`.
fn claimed(
  state state: State,
  holder holder: Holder,
  resume resume: Resume,
) -> #(State, List(Out)) {
  case resume {
    ResumeSelect -> #(
      State(
        ..state,
        stage: InCharacterSelect(holder:, select: character_select.new()),
      ),
      [],
    )
    ResumePlaying -> #(State(..state, stage: Playing(holder:)), [
      ToCharacter(character_message.Resume),
    ])
    ResumeRefused(character_id:) -> {
      let #(select, effects) =
        character_select.play_refused(
          account_id: holder.account_id,
          character_id:,
        )
      #(
        State(..state, stage: InCharacterSelect(holder:, select:)),
        list.flat_map(effects, select_out(state:, effect: _)),
      )
    }
  }
}

fn claim_timer_started() -> Out {
  Do(OwnEffect(StartTimer(timer: claim_timer, after_ms: claim_wait_ms)))
}

/// A newer login of the account holds the session: the client is told its account was
/// disconnected (0x036A reason 19) and the connection ends.
fn taken_over(state state: State) -> #(State, List(Out)) {
  told(
    state:,
    reason: disconnect_reason.AccountDisconnected,
    level: step.LogInfo,
    text: taken_over_text,
  )
}

/// The store's answer to character select's ask: the failures every store ask shares tell
/// the client the server failed; any other answer is character select's to take.
fn select_answered(
  state state: State,
  now now: Now,
  holder holder: Holder,
  select select: character_select.State,
  outcome outcome: Outcome(Answer),
) -> #(State, List(Out)) {
  let settings = state.settings
  let failed = fn(level, text) {
    told(state:, reason: disconnect_reason.LostUserServer, level:, text:)
  }
  case outcome {
    step.Answer(FromStore(store.Unavailable)) ->
      failed(step.LogWarning, "the store is unavailable")
    step.Answer(FromStore(store.ForSelect(answer))) ->
      select_taken(state:, holder:, taken: case answer {
        store.Listed(characters:, account_currencies:) ->
          character_select.listed(
            select,
            characters:,
            filetime: now.filetime,
            realm_id: settings.realm_id,
            max_characters: settings.max_characters,
            character_slots: settings.character_slots,
            account_currencies:,
            tables: settings.tables,
          )
        store.Created(answer:) -> character_select.created(select, answer)
        store.Deleted(answer:) -> character_select.deleted(select, answer)
        store.Renamed(answer:) -> character_select.renamed(select, answer)
      })
    step.Answer(FromStore(store.ForLogin(..)))
    | step.Answer(FromStore(store.ForWorld(..)))
    | step.Answer(FromStore(store.ForMove(..)))
    | step.Answer(FromStore(store.ForItems(..)))
    | step.Answer(FromStore(store.ForSchematics(..)))
    | step.Answer(FromStore(store.ForAccountItems(..)))
    | step.Answer(FromStore(store.ForTaxiNodes(..)))
    | step.Answer(FromStore(store.ForTradeskills(..)))
    | step.Answer(FromStore(store.ForTalents(..)))
    | step.Answer(FromStore(store.ForGridCraft(..)))
    | step.Answer(FromStore(store.ForAchievements(..)))
    | step.Answer(FromStore(store.ForPathMissions(..)))
    | step.Answer(FromStore(store.ForTitles(..)))
    | step.Answer(FromStore(store.ForBind(..)))
    | step.Answer(FromStore(store.ForFriendships(..)))
    | step.Answer(FromStore(store.ForNeighbours(..)))
    | step.Answer(FromStore(store.ForMail(..)))
    | step.Answer(FromStore(store.ForMarket(..)))
    | step.Answer(FromStore(store.ForAuctionHouse(..)))
    | step.Answer(FromStore(store.ForSupport(..)))
    | step.Answer(FromStore(store.ForKeySets(..)))
    | step.Answer(FromStore(store.ForOwnStatus(..)))
    | step.Answer(FromStore(store.ForAccountFriends(..)))
    | step.Answer(FromStore(store.ForChat(..)))
    | step.Answer(FromStore(store.ForInfo(..)))
    | step.Answer(FromStore(store.ForResidence(..)))
    | step.Answer(FromStore(store.ForHomes(..)))
    | step.Answer(FromStore(store.ForDecor(..)))
    | step.Answer(FromStore(store.ForGuilds(..))) ->
      select_taken(state:, holder:, taken: Error(Nil))
    step.Answer(FromHandOff(..)) ->
      failed(step.LogError, "the hand-off's answer is none a store ask gets")
    step.Answer(FromSessions(..)) ->
      failed(step.LogError, "Sessions' answer is none a store ask gets")
    step.Answer(FromGame(FromMap(..))) ->
      failed(step.LogError, "a map's answer is none a store ask gets")
    step.Answer(FromGame(FromPresence(..)))
    | step.Answer(FromGame(FromFriends(..)))
    | step.Answer(FromGame(FromTrades(..)))
    | step.Answer(FromGame(FromGuilds(..))) ->
      failed(step.LogError, "the registry's answer is none a store ask gets")
    step.NotRunning | step.NoAnswerInTime | step.EndedBeforeAnswer ->
      failed(
        step.LogWarning,
        client_connection.without_answer(who: "the store", outcome:),
      )
    step.StoppedWaiting -> stopped(state:)
  }
}

/// What character select made of the store's answer: its new state and effects, or, for
/// an answer it has no ask for, the client told the server failed.
fn select_taken(
  state state: State,
  holder holder: Holder,
  taken taken: Result(
    #(character_select.State, List(character_select.Effect)),
    Nil,
  ),
) -> #(State, List(Out)) {
  case taken {
    Ok(selected) -> select_step(state:, holder:, step: selected)
    Error(Nil) ->
      told(
        state:,
        reason: disconnect_reason.LostUserServer,
        level: step.LogError,
        text: "the store's answer is none character select asked for",
      )
  }
}

/// What Sessions sent the connection: `TakenOver` tells the client its account was
/// disconnected and ends the connection, after the save of the player's place when the
/// character holds one. `Claimed` is an answer, never sent, and is a bug, as is a takeover
/// before the connection has claimed.
fn sessions_sent(
  state state: State,
  message message: account_session.Outgoing,
) -> #(State, List(Out)) {
  case message, state.stage {
    account_session.TakenOver, InCharacterSelect(..)
    | account_session.TakenOver, ClaimingSession(..)
    | account_session.TakenOver, WaitingToClaim(..)
    | account_session.TakenOver, Playing(..)
    | account_session.TakenOver, Ending(..)
    -> taken_over(state:)
    account_session.TakenOver, AwaitingHelloReply
    | account_session.TakenOver, TakingSessionKey(..)
    -> end_for(state:, text: "Sessions sent a takeover before the claim")
    account_session.Claimed, _ ->
      end_for(state:, text: "Sessions sent an answer as a message")
  }
}

/// The end of a watch the link opened: Sessions' in character select starts the wait on
/// the claim timer, then claims again, and at `Playing` it first pauses the character. At
/// `Ending` the connection is ending anyway, so it is dropped. Any other is a watch the
/// rule did not open.
fn watch_ended(
  state state: State,
  watch watch: WatchId,
) -> #(State, List(Out)) {
  case state.stage, watch {
    InCharacterSelect(holder:, ..), id if id == sessions_watch -> #(
      State(
        ..state,
        stage: WaitingToClaim(holder:, retries: 0, resume: ResumeSelect),
      ),
      [claim_timer_started()],
    )
    Playing(holder:), id if id == sessions_watch -> #(
      State(
        ..state,
        stage: WaitingToClaim(holder:, retries: 0, resume: ResumePlaying),
      ),
      // The timer first: a Pause the rest takes as a bug asks for a save, and nothing may
      // follow a message that asks.
      [claim_timer_started(), ToCharacter(character_message.Pause)],
    )
    Ending(..), id if id == sessions_watch -> #(state, [])
    InCharacterSelect(..), _
    | AwaitingHelloReply, _
    | TakingSessionKey(..), _
    | ClaimingSession(..), _
    | WaitingToClaim(..), _
    | Playing(..), _
    | Ending(..), _
    -> end_for(state:, text: "a watch the rule did not open ended")
  }
}

/// The claim timer fired: the link claims again. A timer the rule did not start, or one
/// that fires when the link is not waiting on it, is a bug.
fn timer_due(state state: State, timer timer: TimerId) -> #(State, List(Out)) {
  case state.stage {
    WaitingToClaim(holder:, retries:, resume:) if timer == claim_timer ->
      claim(state:, holder:, retries:, resume:)
    WaitingToClaim(..)
    | AwaitingHelloReply
    | TakingSessionKey(..)
    | ClaimingSession(..)
    | InCharacterSelect(..)
    | Playing(..)
    | Ending(..) ->
      end_for(state:, text: "a timer the rule did not start fired")
  }
}

/// A cause that ends the connection. The peer closing ends it with nothing written, a
/// failed socket with a warning, broken bytes with an error line, and the server stopping
/// with the notice that it failed and no line, within the time left before its deadline.
fn ending(
  state state: State,
  now now: Now,
  cause cause: Cause,
) -> #(State, List(Out)) {
  let within_ms = state.settings.ask_deadline_ms
  case cause {
    PeerClosed ->
      ended(
        state:,
        ending: character_message.Ending(log: None, notice: None),
        within_ms:,
      )
    SocketFailed(text:) ->
      ended(
        state:,
        ending: character_message.Ending(
          log: Some(#(step.LogWarning, text)),
          notice: None,
        ),
        within_ms:,
      )
    Broken(text:) -> end_for(state:, text:)
    Stopping(deadline_ms:) ->
      ended(
        state:,
        ending: character_message.Ending(
          log: None,
          notice: Some(disconnect_reason.LostUserServer),
        ),
        within_ms: int.min(within_ms, deadline_ms - now.monotonic_ms),
      )
  }
}

/// What the character sent. `ToSelect`: the play is over and the client is in character
/// select again, after the frames. `Refused`: world entry refused the play: a warning,
/// 0x0162 and the list asked for again. `Ended`: the character is done, so the notice is
/// written and the connection stops, at whatever stage; the frames held for a unit that has not
/// entered are written first, except before reason 8 (a lost unit), where none is written. A character that holds no
/// player ends the connection too, when it takes a stray timer for a bug. While a claim is out or
/// waited on with the player in the world, a `ToSelect` or `Refused` is kept for the claim's
/// answer (`Resume`); at `Ending` it is dropped, since the connection is ending and `Ended`
/// follows. At any other stage the link holds no player, so a `ToSelect` or `Refused` is a
/// bug.
fn character_sent(
  state state: State,
  message message: link_message.Message,
) -> #(State, List(Out)) {
  case message {
    link_message.Ended(notice: Some(disconnect_reason.LostUserServer) as notice) -> {
      let state = case state.unit {
        Unattached(named:, ..) ->
          State(..state, unit: Unattached(named:, held: []))
        Attached(..) -> state
      }
      character_ended(state:, notice:)
    }
    link_message.Ended(notice:) -> {
      let #(state, held) = flushed(state:)
      let #(state, ended) = character_ended(state:, notice:)
      #(state, list.append(held, ended))
    }
    link_message.UnitNamed(unit:) ->
      case state.unit {
        Unattached(held:, ..) -> #(
          State(..state, unit: Unattached(named: Some(unit), held:)),
          [],
        )
        Attached(..) -> #(
          State(..state, unit: Unattached(named: Some(unit), held: [])),
          [],
        )
      }
    link_message.ToSelect(frames:) -> {
      let #(state, held) = flushed(state:)
      let #(state, selected) = to_select(state:, frames:)
      #(play_ended(state), list.append(held, selected))
    }
    link_message.Settled(seq:, frames:) ->
      case waiting_for_the_unit(state:) {
        True -> held(state:, message: HeldSettled(seq:, frames:))
        False -> settled(state:, seq:, frames:)
      }
    link_message.Frames(frames:) ->
      case waiting_for_the_unit(state:) {
        True -> held(state:, message: HeldFrames(frames:))
        False -> frames_written(state:, frames:)
      }
    link_message.Refused(character_id:, warning:) -> {
      let #(state, held) = flushed(state:)
      let #(state, refused) = refused(state:, character_id:, warning:)
      #(play_ended(state), list.append(held, refused))
    }
  }
}

/// The unit `mail` came from the character's: its entry attaches it and writes its first frames
/// before the character's, then tells it an intent no unit has taken, its frames are written in
/// the order it made them, and its end leaves the link waiting for the next unit. A message from a unit the character did not name, or an
/// `Entered` of a unit already attached, is dropped.
fn unit_sent(state state: State, mail mail: LinkMail) -> #(State, List(Out)) {
  case mail, state.unit {
    exchange.Entered(from:, frames:), Unattached(named: Some(named), held:)
      if from == named
    -> {
      let #(state, replayed) =
        replayed(state: State(..state, unit: Attached(unit: from)), held:)
      let #(state, told) = told_again(state:)
      #(state, list.flatten([written(state:, frames:), replayed, told]))
    }
    exchange.Wrote(from:, frames:), Attached(unit:) if from == unit -> #(
      state,
      written(state:, frames:),
    )
    exchange.Gone(from:), Attached(unit:) if from == unit -> #(
      left_untaken(State(..state, unit: Unattached(named: None, held: []))),
      [],
    )
    exchange.Gone(from:), Unattached(named: Some(named), held:)
      if from == named
    -> #(left_untaken(State(..state, unit: Unattached(named: None, held:))), [])
    exchange.Entered(..), _ | exchange.Wrote(..), _ | exchange.Gone(..), _ -> #(
      state,
      [
        Log(
          level: step.LogDebug,
          text: "a message of a unit the character did not name, or of one that already entered, was dropped",
        ),
      ],
    )
  }
}

/// The unit ended: an intent it had not forwarded was never taken, and is the next unit's.
fn left_untaken(state: State) -> State {
  case state.intents.unsettled {
    Some(Unsettled(seq:, at: WithUnit(intent:))) ->
      waiting_on(state:, seq:, at: ForNextUnit(intent:))
    Some(Unsettled(at: ForNextUnit(..), ..))
    | Some(Unsettled(at: WithCharacter, ..))
    | None -> state
  }
}

/// The unit that has just entered is told the intent no unit took. A connection that is ending
/// tells none.
fn told_again(state state: State) -> #(State, List(Out)) {
  case state.stage, state.intents.unsettled {
    Ending(..), _ -> #(state, [])
    _, Some(Unsettled(seq:, at: ForNextUnit(intent:))) -> #(
      waiting_on(state:, seq:, at: WithUnit(intent:)),
      [ToUnit(message: unit_message.Client(seq:, intent:))],
    )
    _, Some(Unsettled(at: WithUnit(..), ..))
    | _, Some(Unsettled(at: WithCharacter, ..))
    | _, None
    -> #(state, [])
  }
}

/// The unit forwarded the intent numbered `seq`: the character has it.
fn intent_forwarded(state state: State, seq seq: Int) -> State {
  case state.intents.unsettled {
    Some(Unsettled(seq: waited, at: WithUnit(..))) if waited == seq ->
      waiting_on(state:, seq:, at: WithCharacter)
    Some(_) | None -> state
  }
}

fn waiting_on(state state: State, seq seq: Int, at at: Holding) -> State {
  State(
    ..state,
    intents: Intents(..state.intents, unsettled: Some(Unsettled(seq:, at:))),
  )
}

/// The play is over, and with it an intent still unsettled; the unit the character names next
/// is another play's.
fn play_ended(state: State) -> State {
  State(
    ..state,
    unit: Unattached(named: None, held: []),
    intents: Intents(..state.intents, unsettled: None),
  )
}

/// Whether the character's frames wait: the character holds the player and no unit has entered.
fn waiting_for_the_unit(state state: State) -> Bool {
  case state.unit, state.stage {
    Attached(..), _ -> False
    Unattached(..), Playing(..)
    | Unattached(..), ClaimingSession(resume: ResumePlaying, ..)
    | Unattached(..), WaitingToClaim(resume: ResumePlaying, ..)
    -> True
    Unattached(..), AwaitingHelloReply
    | Unattached(..), TakingSessionKey(..)
    | Unattached(..), ClaimingSession(..)
    | Unattached(..), WaitingToClaim(..)
    | Unattached(..), InCharacterSelect(..)
    | Unattached(..), Ending(..)
    -> False
  }
}

/// What the character wrote while no unit was entered, kept after what it held before.
fn held(state state: State, message message: Held) -> #(State, List(Out)) {
  case state.unit {
    Unattached(named:, held:) -> #(
      State(
        ..state,
        unit: Unattached(named:, held: list.append(held, [message])),
      ),
      [],
    )
    Attached(..) -> #(state, [])
  }
}

/// What the character held, written now in the order it wrote it, the link no longer waiting
/// for a unit before its end.
fn flushed(state state: State) -> #(State, List(Out)) {
  case state.unit {
    Unattached(named:, held:) ->
      replayed(state: State(..state, unit: Unattached(named:, held: [])), held:)
    Attached(..) -> #(state, [])
  }
}

/// The held messages of the character taken as they would have been had the unit been entered.
fn replayed(state state: State, held held: List(Held)) -> #(State, List(Out)) {
  list.fold(held, #(state, []), fn(so_far, each) {
    let #(state, outs) = so_far
    let #(state, more) = case each {
      HeldFrames(frames:) -> frames_written(state:, frames:)
      HeldSettled(seq:, frames:) -> settled(state:, seq:, frames:)
    }
    #(state, list.append(outs, more))
  })
}

/// Frames the character wrote with no client intent behind them, as the stage takes them.
fn frames_written(
  state state: State,
  frames frames: List(Frame),
) -> #(State, List(Out)) {
  case state.stage {
    Ending(..) -> #(state, [])
    AwaitingHelloReply
    | TakingSessionKey(..)
    | ClaimingSession(..)
    | WaitingToClaim(..)
    | InCharacterSelect(..)
    | Playing(..) -> #(state, written(state:, frames:))
  }
}

/// The play is over and the client is in character select again, with `frames` written first.
fn to_select(
  state state: State,
  frames frames: List(Frame),
) -> #(State, List(Out)) {
  case state.stage {
    Playing(holder:) -> #(
      State(
        ..state,
        stage: InCharacterSelect(holder:, select: character_select.new()),
      ),
      written(state:, frames:),
    )
    ClaimingSession(holder:, retries:, resume: ResumePlaying) -> #(
      State(
        ..state,
        stage: ClaimingSession(holder:, retries:, resume: ResumeSelect),
      ),
      written(state:, frames:),
    )
    WaitingToClaim(holder:, retries:, resume: ResumePlaying) -> #(
      State(
        ..state,
        stage: WaitingToClaim(holder:, retries:, resume: ResumeSelect),
      ),
      written(state:, frames:),
    )
    Ending(..) -> #(state, [])
    AwaitingHelloReply
    | TakingSessionKey(..)
    | ClaimingSession(..)
    | WaitingToClaim(..)
    | InCharacterSelect(..) -> no_player_sent(state:)
  }
}

/// The character's play was refused: the log line, and character select again.
fn refused(
  state state: State,
  character_id character_id: Int,
  warning warning: String,
) -> #(State, List(Out)) {
  case state.stage {
    Playing(holder:) -> {
      let #(select, effects) =
        character_select.play_refused(
          account_id: holder.account_id,
          character_id:,
        )
      #(State(..state, stage: InCharacterSelect(holder:, select:)), [
        Log(level: step.LogWarning, text: warning),
        ..list.flat_map(effects, select_out(state:, effect: _))
      ])
    }
    ClaimingSession(holder:, retries:, resume: ResumePlaying) -> #(
      State(
        ..state,
        stage: ClaimingSession(
          holder:,
          retries:,
          resume: ResumeRefused(character_id:),
        ),
      ),
      [Log(level: step.LogWarning, text: warning)],
    )
    WaitingToClaim(holder:, retries:, resume: ResumePlaying) -> #(
      State(
        ..state,
        stage: WaitingToClaim(
          holder:,
          retries:,
          resume: ResumeRefused(character_id:),
        ),
      ),
      [Log(level: step.LogWarning, text: warning)],
    )
    Ending(..) -> #(state, [])
    AwaitingHelloReply
    | TakingSessionKey(..)
    | ClaimingSession(..)
    | WaitingToClaim(..)
    | InCharacterSelect(..) -> no_player_sent(state:)
  }
}

/// A client intent of a feature of the character: numbered, told to the unit, and the link
/// takes no client frame until the character settles it. Only at `Playing`, and only while
/// no other intent is unsettled: the host takes no frame while `asking`. One taken with no unit
/// named, after a unit's end, is the next unit's (`told_again`).
fn intent_taken(
  state state: State,
  intent intent: intent_character.Intent,
) -> #(State, List(Out)) {
  case state.stage, state.intents.unsettled {
    Playing(..), None -> {
      let seq = state.intents.numbered + 1
      let state =
        State(..state, intents: Intents(..state.intents, numbered: seq))
      case state.unit {
        Unattached(named: None, ..) -> #(
          waiting_on(state:, seq:, at: ForNextUnit(intent:)),
          [],
        )
        Unattached(named: Some(_), ..) | Attached(..) -> #(
          waiting_on(state:, seq:, at: WithUnit(intent:)),
          [ToUnit(message: unit_message.Client(seq:, intent:))],
        )
      }
    }
    Playing(..), Some(_) ->
      end_for(
        state:,
        text: "a client intent was taken while another was unsettled",
      )
    AwaitingHelloReply, _
    | TakingSessionKey(..), _
    | ClaimingSession(..), _
    | WaitingToClaim(..), _
    | InCharacterSelect(..), _
    | Ending(..), _
    -> end_for(state:, text: not_here_text)
  }
}

/// The character settled the intent numbered `seq`: its `frames` are written after the unit's
/// burst and the client's next frame is taken. A number that is not the unsettled one is
/// dropped with a debug line.
fn settled(
  state state: State,
  seq seq: Int,
  frames frames: List(Frame),
) -> #(State, List(Out)) {
  case state.stage, state.intents.unsettled {
    Ending(..), _ -> #(state, [])
    _, Some(Unsettled(seq: waited, ..)) if waited == seq -> #(
      State(..state, intents: Intents(..state.intents, unsettled: None)),
      written(state:, frames:),
    )
    _, Some(Unsettled(seq: waited, ..)) -> #(state, [
      Log(
        level: step.LogDebug,
        text: "Settled "
          <> int.to_string(seq)
          <> " was dropped: the link waits on intent "
          <> int.to_string(waited),
      ),
    ])
    _, None -> #(state, [
      Log(
        level: step.LogDebug,
        text: "Settled "
          <> int.to_string(seq)
          <> " was dropped: the link waits on no intent",
      ),
    ])
  }
}

/// The character is done: the notice when there is one, then the stop. A stage that holds
/// the player becomes `Ending`; the others stay as they are.
fn character_ended(
  state state: State,
  notice notice: Option(DisconnectReason),
) -> #(State, List(Out)) {
  let stage = case state.stage {
    Playing(holder:)
    | ClaimingSession(holder:, resume: ResumePlaying, ..)
    | WaitingToClaim(holder:, resume: ResumePlaying, ..) -> Ending(holder:)
    AwaitingHelloReply
    | TakingSessionKey(..)
    | ClaimingSession(..)
    | WaitingToClaim(..)
    | InCharacterSelect(..)
    | Ending(..) -> state.stage
  }
  // The end of the connection is not waited on any intent: the character that ended did not
  // settle the one a store failure, a takeover or a stop cut short.
  #(
    State(
      ..state,
      stage:,
      intents: Intents(..state.intents, unsettled: None),
      character_ended: True,
    ),
    list.append(
      case notice {
        Some(reason) -> [write(state:, frame: notice_frame(reason:))]
        None -> []
      },
      [Do(Stop)],
    ),
  )
}

/// A `ToSelect` or `Refused` while the link holds no player: a bug of the character.
fn no_player_sent(state state: State) -> #(State, List(Out)) {
  end_for(
    state:,
    text: "the character sent a message while the link held no player",
  )
}

/// The frames as writes under the link's cipher.
fn written(state state: State, frames frames: List(Frame)) -> List(Out) {
  list.map(frames, fn(frame) { write(state:, frame:) })
}

/// A message before the hello reply: the routing table gives the link 0x058F alone here
/// (genesis_prime/link/routing), and any other message ends the connection.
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
      case intent.for_link(message_id: inner.message_id, body: inner.body) {
        Ok(intent_link.HelloReplied(reply:)) -> hello_replied(state:, reply:)
        Ok(intent_link.WorldCarried(..))
        | Ok(intent_link.CharacterListAsked)
        | Ok(intent_link.CharacterCreateAsked(..))
        | Ok(intent_link.CharacterDeleteAsked(..))
        | Ok(intent_link.CharacterRenameAsked(..))
        | Ok(intent_link.PlayAsked(..))
        | Ok(intent_link.Dropped(..)) ->
          end_for(state:, text: misrouted_text(inner:))
        Error(refusal) ->
          end_for(state:, text: intent_reader.describe(refusal:))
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
  ended(
    state:,
    ending: character_message.Ending(
      log: Some(#(step.LogError, text)),
      notice: None,
    ),
    within_ms: state.settings.ask_deadline_ms,
  )
}

/// The sentence for a message the routing table sent to a part that does not take it
/// here: the link's and the host's end for it are the same.
pub fn misrouted_text(inner inner: Frame) -> String {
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
  State(
    settings:,
    connection:,
    stage:,
    cipher:,
    unhandled_logged: set.new(),
    intents: Intents(numbered: 0, unsettled: None),
    unit: Unattached(named: None, held: []),
    character_ended: False,
  )
}

/// Whether the character holds the player: the stages the host's rest is not `NotPlaying`
/// in. That includes the claim made again with the player in the world, which the link
/// decides with the character paused.
pub fn playing(state state: State) -> Bool {
  case state.stage {
    Playing(..) | Ending(..) -> True
    ClaimingSession(resume:, ..) | WaitingToClaim(resume:, ..) ->
      resume == ResumePlaying
    AwaitingHelloReply | TakingSessionKey(..) | InCharacterSelect(..) -> False
  }
}

/// Whether the claim made again with the player in the world has its ask out, so that what
/// other processes send for the stay waits for the answer; while the link only waits on the
/// claim timer, the client still holds the world and a send is taken.
pub fn claim_asked(state state: State) -> Bool {
  case state.stage {
    ClaimingSession(resume: ResumePlaying, ..) -> True
    ClaimingSession(..)
    | AwaitingHelloReply
    | TakingSessionKey(..)
    | WaitingToClaim(..)
    | InCharacterSelect(..)
    | Playing(..)
    | Ending(..) -> False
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
    | Playing(holder:)
    | Ending(holder:) -> {
      let store.AccountId(id) = holder.account_id
      Some(id)
    }
    AwaitingHelloReply | TakingSessionKey(..) -> None
  }
}

/// Whether a client intent of the character's is forwarded and not yet settled.
pub fn unsettled(state state: State) -> Bool {
  option.is_some(state.intents.unsettled)
}

/// Whether an ask is out or the claim waits or the character is ending the connection, so
/// the client's next frame waits (character select says when its own ask is out).
pub fn asking(state state: State) -> Bool {
  case state.stage {
    TakingSessionKey(..)
    | ClaimingSession(..)
    | WaitingToClaim(..)
    | Ending(..) -> True
    InCharacterSelect(select:, ..) -> character_select.waiting(select)
    Playing(..) -> option.is_some(state.intents.unsettled)
    AwaitingHelloReply -> False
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

/// 0x036A with the reason (genesis_prime/data/message/disconnect_notice), so the
/// client leaves its prompt.
pub fn notice_frame(reason reason: DisconnectReason) -> Frame {
  Frame(
    disconnect_notice.message_id,
    bit_stream.must(DisconnectNotice(reason:), disconnect_notice.encode),
  )
}
