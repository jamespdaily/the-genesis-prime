//// The link's rule (`genesis_prime/link/link`), run as the pure function it is: a stage
//// and an input in, the new stage and the outputs out. Every row is `#(stage, input,
//// stage after, outputs)` and one cell of the stage-by-input table. Expected values
//// come from these places: the rule's doc comment, 0x036A reason 19 for a takeover and
//// reason 8 for the server's own failure (0x1400168a0, opcode.0x36a), the claim's
//// contract in `genesis_prime/platform/account_session`, the routing table for what each stage
//// takes (`genesis_prime/link/routing`), and the texts the connection already wrote
//// before the rule moved (the guard tests `game_connection_*` run unchanged).

import bots/game_client
import character/ability/limited_action_set_support as limited
import genesis_prime/character/barrier
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/connection/intent
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/create_character
import genesis_prime/data/message/delete_character.{DeleteCharacter}
import genesis_prime/data/message/delete_character_result.{DeleteCharacterResult}
import genesis_prime/data/message/delete_result
import genesis_prime/data/message/disconnect_reason.{
  type DisconnectReason, AccountDisconnected, LostUserServer,
}
import genesis_prime/data/message/game_hello_reply
import genesis_prime/data/message/play_character.{PlayCharacter}
import genesis_prime/data/message/rename_character.{RenameCharacter}
import genesis_prime/link/character_select
import genesis_prime/link/hello_reply
import genesis_prime/link/intent/reader as intent_reader
import genesis_prime/link/link.{
  type Input, type Out, type Stage, AskAnswered, AwaitingHelloReply,
  CharacterSent, ClaimingSession, ClientSent, Do, Ending, EndsFor,
  InCharacterSelect, IntentForwarded, IntentTaken, Log, NotTaken, Playing,
  ResumePlaying, ResumeRefused, ResumeSelect, SessionsSent, TakingSessionKey,
  TimerDue, ToCharacter, ToUnit, Unhandled, UnitSent, WaitingToClaim, WatchEnded,
} as game_link
import genesis_prime/link/message as link_message
import genesis_prime/link/routing
import genesis_prime/map/message as map_message
import genesis_prime/platform/account_session.{Claimed, TakenOver}
import genesis_prime/platform/address/unit_address
import genesis_prime/platform/client_connection
import genesis_prime/platform/guilds/guilds_rule
import genesis_prime/platform/hand_off.{type Holder, Holder, Kept}
import genesis_prime/platform/login/guid
import genesis_prime/platform/socket/cipher.{type Cipher}
import genesis_prime/platform/socket/client_refusal
import genesis_prime/platform/socket/encrypted_frame.{GameWrapper}
import genesis_prime/platform/socket/exchange.{
  AskGame, AskHandOff, AskSessions, AskStore, FromGame, FromHandOff,
  FromSessions, FromStore,
} as _
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{
  type LogLevel, ConnectionId, EndedBeforeAnswer, LogDebug, LogError, LogInfo,
  LogWarning, NoAnswerInTime, NotRunning, OwnEffect, Sessions, StartTimer, Stop,
  StoppedWaiting, TimerId, Watch, WatchId, Write,
}
import genesis_prime/platform/store/store.{
  AccountId, GuildId, Listed, Select, Unavailable,
}
import genesis_prime/shared/unit/copy
import genesis_prime/unit/exchange.{FromMap, TellGuilds}
import genesis_prime/unit/message as unit_message
import gleam/bit_array
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import link/dropped_support
import map/map_support
import support/character_intent_support
import support/connection_rule_support as support
import support/game_connection_support as connection_support
import support/order_explorer
import tools/owned_test

// ---- rows and what they share ----

/// One cell: its name, the stage, the input, the stage after and the outputs.
type Row {
  Row(name: String, stage: Stage, input: Input, then: Stage, outs: List(Out))
}

fn settings() -> game_link.Settings {
  connection_state.link_settings(connection_support.settings())
}

fn holder() -> Holder {
  connection_support.holder()
}

/// The cipher a stage writes under: the base key's until the hello reply re-keys.
fn cipher_of(stage: Stage) -> Cipher {
  case stage {
    AwaitingHelloReply -> connection_support.base()
    TakingSessionKey(..)
    | ClaimingSession(..)
    | WaitingToClaim(..)
    | InCharacterSelect(..)
    | Playing(..)
    | Ending(..) -> connection_support.keyed()
  }
}

fn at(stage: Stage) -> game_link.State {
  game_link.staged(
    settings: settings(),
    connection: ConnectionId(1),
    cipher: cipher_of(stage),
    stage:,
  )
}

fn now() -> step.Now {
  step.Now(monotonic_ms: support.now_ms, filetime: 0)
}

/// Runs each row: the stage after and the outputs are the row's.
fn run(rows: List(Row)) -> Nil {
  list.each(rows, fn(row) {
    let #(state, outs) = game_link.step(at(row.stage), now(), row.input)
    assert game_link.stage(state) == row.then
      as { row.name <> ": the stage after" }
    assert outs == row.outs as { row.name <> ": the outputs" }
  })
}

fn stages_without_a_player() -> List(Stage) {
  [
    AwaitingHelloReply,
    TakingSessionKey(AccountId(7)),
    claiming(0),
    waiting(0),
    selecting(),
  ]
}

fn claiming(retries: Int) -> Stage {
  ClaimingSession(holder: holder(), retries:, resume: ResumeSelect)
}

fn waiting(retries: Int) -> Stage {
  WaitingToClaim(holder: holder(), retries:, resume: ResumeSelect)
}

/// The claim made again with the player in the world: the character is paused meanwhile.
fn claiming_playing(retries: Int) -> Stage {
  ClaimingSession(holder: holder(), retries:, resume: ResumePlaying)
}

fn waiting_playing(retries: Int) -> Stage {
  WaitingToClaim(holder: holder(), retries:, resume: ResumePlaying)
}

fn selecting() -> Stage {
  InCharacterSelect(holder: holder(), select: character_select.new())
}

/// Character select with its list asked of the store: its ask is out.
pub fn in_select_waiting() -> Stage {
  InCharacterSelect(
    holder: holder(),
    select: character_select.started(account_id: AccountId(7)).0,
  )
}

fn name_of(stage: Stage) -> String {
  case stage {
    AwaitingHelloReply -> "awaiting the hello reply"
    TakingSessionKey(..) -> "taking the session key"
    ClaimingSession(resume: ResumePlaying, ..) -> "claiming with a player"
    WaitingToClaim(resume: ResumePlaying, ..) ->
      "waiting to claim with a player"
    ClaimingSession(..) -> "claiming"
    WaitingToClaim(..) -> "waiting to claim"
    InCharacterSelect(..) -> "in character select"
    Playing(..) -> "playing"
    Ending(..) -> "ending"
  }
}

// ---- what the rule writes ----

fn wrote(frame: Frame, cipher: Cipher) -> Out {
  Do(OwnEffect(Write(encrypted_frame.must_wrap(GameWrapper, frame, cipher))))
}

fn notice(reason: DisconnectReason, cipher: Cipher) -> Out {
  wrote(game_link.notice_frame(reason:), cipher)
}

const stop = Do(Stop)

fn line(level: LogLevel, text: String) -> Out {
  Log(level:, text:)
}

/// The end of a connection told `reason` with a log line: the line, 0x036A, the stop.
fn told(
  stage stage: Stage,
  reason reason: DisconnectReason,
  level level: LogLevel,
  text text: String,
) -> List(Out) {
  [line(level, text), notice(reason, cipher_of(stage)), stop]
}

/// The end of a connection that broke the protocol: an error line and the stop.
fn ended_for(text: String) -> List(Out) {
  [line(LogError, text), stop]
}

fn claim_ask() -> Out {
  game_link.Ask(
    AskSessions(account_session.Claim(
      account: AccountId(7),
      connection: ConnectionId(1),
    )),
  )
}

fn store_ask(request: store.SelectRequest) -> Out {
  game_link.Ask(AskStore(Select(request)))
}

fn the_claim() -> List(Out) {
  [Do(Watch(WatchId(1), Sessions)), claim_ask()]
}

fn the_claim_wait() -> List(Out) {
  [
    Do(step.Unwatch(WatchId(1))),
    Do(OwnEffect(StartTimer(TimerId(1), 100))),
  ]
}

// ---- what the client sends ----

fn hello_frame() -> Frame {
  Frame(game_hello_reply.message_id, connection_support.hello_reply_body())
}

fn hello_with(
  change: fn(game_hello_reply.GameHelloReply) -> game_hello_reply.GameHelloReply,
) -> Frame {
  let assert Ok(body) =
    game_hello_reply.encode(change(connection_support.reply()))
    as "0x058F encodes"
  Frame(game_hello_reply.message_id, body)
}

fn select_start_frame() -> Frame {
  Frame(0x07E0, <<>>)
}

fn play_frame(character_id: Int) -> Frame {
  let assert Ok(body) = play_character.encode(PlayCharacter(character_id:))
    as "0x07DD encodes"
  Frame(0x07DD, body)
}

fn delete_frame(character_id: Int) -> Frame {
  let assert Ok(body) = delete_character.encode(DeleteCharacter(character_id:))
    as "0x0352 encodes"
  Frame(0x0352, body)
}

fn rename_frame(character_id: Int, name: String) -> Frame {
  let assert Ok(body) =
    rename_character.encode(RenameCharacter(character_id:, name:))
    as "0x0786 encodes"
  Frame(0x0786, body)
}

fn create_frame(name: String) -> Frame {
  let assert Ok(body) =
    create_character.encode(connection_support.a_create_request(name))
    as "0x025B encodes"
  let assert Ok(plain) = frame.encode(0x025B, body) as "0x025B frames"
  Frame(0x025C, plain)
}

fn dropped_frame() -> Frame {
  let assert Ok(dropped_support.Recorded(message_id:, body:, ..)) =
    list.find(dropped_support.recorded(), fn(recorded) {
      recorded.message_id == 0x0241
    })
    as "the recorded 0x0241"
  Frame(message_id, body)
}

fn world_frame(kind kind: Int, message_id message_id: Int) -> Frame {
  Frame(
    0x038C,
    game_client.world_body(kind:, message_id:, body: <<0x34, 0x12>>),
  )
}

// ---- 1. the hello ----

pub fn the_hello_rows_test() -> Nil {
  use <- owned_test.run(10_000)
  let assert Ok(key) = guid.from_wire(connection_support.session_key())
  let asked_for_the_key =
    game_link.Ask(AskHandOff(hand_off.Take(hand_off.SessionKey(key:))))
  let first_is_not_the_hello = fn(frame: Frame) {
    ended_for(
      "the first message of a game connection is 0x058F, not "
      <> frame.message_text(frame.message_id),
    )
  }
  let wrong = fn(change) {
    let assert Error(refusal) =
      hello_reply.written(reply: change(connection_support.reply()))
      as "the changed reply is refused"
    ended_for(hello_reply.describe(refusal:))
  }
  let cut_body = {
    let body = connection_support.hello_reply_body()
    let assert Ok(shorter) =
      bit_array.slice(body, 0, bit_array.byte_size(body) - 1)
    shorter
  }
  let assert Error(undecoded) =
    intent.for_link(message_id: game_hello_reply.message_id, body: cut_body)
    as "a body one byte short is refused"
  let second = fn(stage: Stage) {
    case stage {
      InCharacterSelect(..) -> ended_for("0x058F was sent a second time")
      TakingSessionKey(..) | ClaimingSession(..) ->
        ended_for("a frame was taken while an ask was out")
      WaitingToClaim(..) ->
        ended_for("a frame was taken while the claim waited on its timer")
      AwaitingHelloReply | Playing(..) | Ending(..) -> []
    }
  }
  let later = [
    TakingSessionKey(AccountId(7)),
    claiming(0),
    waiting(0),
    selecting(),
  ]
  run(
    list.flatten([
      [
        Row(
          "0x058F accepted: re-keyed and the hand-off asked for the key",
          AwaitingHelloReply,
          ClientSent(hello_frame()),
          TakingSessionKey(AccountId(7)),
          [asked_for_the_key],
        ),
        Row(
          "a 64-bit value other than 0 is refused",
          AwaitingHelloReply,
          ClientSent(
            hello_with(fn(reply) {
              game_hello_reply.GameHelloReply(..reply, zero: 1)
            }),
          ),
          AwaitingHelloReply,
          wrong(fn(reply) { game_hello_reply.GameHelloReply(..reply, zero: 1) }),
        ),
        Row(
          "a last value other than 3 is refused",
          AwaitingHelloReply,
          ClientSent(
            hello_with(fn(reply) {
              game_hello_reply.GameHelloReply(..reply, three: 4)
            }),
          ),
          AwaitingHelloReply,
          wrong(fn(reply) { game_hello_reply.GameHelloReply(..reply, three: 4) }),
        ),
        Row(
          "a body the client's reader refuses",
          AwaitingHelloReply,
          ClientSent(Frame(game_hello_reply.message_id, cut_body)),
          AwaitingHelloReply,
          ended_for(intent_reader.describe(refusal: undecoded)),
        ),
        Row(
          // The client's key is ((fold(bytes) + base_key) * 0xAA7F8EA9) mod 2^64 with an
          // odd multiplier (vector.0x14003827c.session_fold, genesis_prime/connection/
          // cipher), so it is 0 for these bytes, where fold(bytes) is -base_key. The
          // client refuses a zero key, so the link ends the connection.
          "a session key that makes the key 0 is refused",
          AwaitingHelloReply,
          ClientSent(
            hello_with(fn(reply) {
              game_hello_reply.GameHelloReply(..reply, session_key: <<
                0x877b84887f7a7d86877f7d877e7d8784:128,
              >>)
            }),
          ),
          AwaitingHelloReply,
          ended_for(
            "the session key makes no cipher: the key is 0, which the client refuses",
          ),
        ),
        Row(
          "a first frame that is not 0x058F ends the connection",
          AwaitingHelloReply,
          ClientSent(select_start_frame()),
          AwaitingHelloReply,
          first_is_not_the_hello(select_start_frame()),
        ),
      ],
      list.map(later, fn(stage) {
        Row(
          "a second 0x058F " <> name_of(stage),
          stage,
          ClientSent(hello_frame()),
          stage,
          second(stage),
        )
      }),
    ]),
  )
  // The reply re-keys the link: its frames are written under the session key.
  let #(state, _) =
    game_link.step(at(AwaitingHelloReply), now(), ClientSent(hello_frame()))
  assert game_link.cipher(state) == connection_support.keyed()
}

// ---- 2. the hand-off's answer ----

pub fn the_hand_off_answer_rows_test() -> Nil {
  use <- owned_test.run(10_000)
  let stage = TakingSessionKey(AccountId(7))
  let other = Holder(..holder(), account_id: AccountId(8))
  let own = fn(who: String, outcome: step.Outcome(exchange.Answer)) {
    told(
      stage: stage,
      reason: LostUserServer,
      level: LogWarning,
      text: client_connection.without_answer(who:, outcome:),
    )
  }
  let none_a_take_gets =
    told(
      stage: stage,
      reason: LostUserServer,
      level: LogError,
      text: "the hand-off's answer is none a Take gets",
    )
  run([
    Row(
      "Taken for the account the reply named: the claim, with its watch",
      stage,
      AskAnswered(step.Answer(FromHandOff(hand_off.Taken(holder: holder())))),
      claiming(0),
      the_claim(),
    ),
    Row(
      "Taken for another account ends the connection",
      stage,
      AskAnswered(step.Answer(FromHandOff(hand_off.Taken(holder: other)))),
      stage,
      ended_for(
        "0x058F names account 7, but the session key was handed off for account 8",
      ),
    ),
    Row(
      "NoHolder is told reason 19",
      stage,
      AskAnswered(step.Answer(FromHandOff(hand_off.NoHolder))),
      stage,
      told(
        stage: stage,
        reason: AccountDisconnected,
        level: LogWarning,
        text: "the hand-off does not hold the session key",
      ),
    ),
    Row(
      "Kept",
      stage,
      AskAnswered(step.Answer(FromHandOff(Kept))),
      stage,
      none_a_take_gets,
    ),
    Row(
      "AlreadyHeld",
      stage,
      AskAnswered(step.Answer(FromHandOff(hand_off.AlreadyHeld))),
      stage,
      none_a_take_gets,
    ),
    Row(
      "a store answer",
      stage,
      AskAnswered(step.Answer(FromStore(Unavailable))),
      stage,
      none_a_take_gets,
    ),
    Row(
      "a Sessions answer",
      stage,
      AskAnswered(step.Answer(FromSessions(Claimed))),
      stage,
      none_a_take_gets,
    ),
    Row(
      "a map answer",
      stage,
      AskAnswered(step.Answer(FromGame(FromMap(map_message.Retire)))),
      stage,
      none_a_take_gets,
    ),
    Row(
      "NotRunning",
      stage,
      AskAnswered(NotRunning),
      stage,
      own("the hand-off", NotRunning),
    ),
    Row(
      "NoAnswerInTime",
      stage,
      AskAnswered(NoAnswerInTime),
      stage,
      own("the hand-off", NoAnswerInTime),
    ),
    Row(
      "EndedBeforeAnswer",
      stage,
      AskAnswered(EndedBeforeAnswer),
      stage,
      own("the hand-off", EndedBeforeAnswer),
    ),
    Row(
      "StoppedWaiting: the client is told the server failed, with no line",
      stage,
      AskAnswered(StoppedWaiting),
      stage,
      [notice(LostUserServer, cipher_of(stage)), stop],
    ),
  ])
}

// ---- 3. the claim's answer ----

pub fn the_claim_answer_rows_test() -> Nil {
  use <- owned_test.run(10_000)
  let none_a_claim_gets =
    told(
      stage: claiming(0),
      reason: LostUserServer,
      level: LogError,
      text: "Sessions' answer is none a claim gets",
    )
  let without = fn(outcome) {
    told(
      stage: claiming(0),
      reason: LostUserServer,
      level: LogWarning,
      text: client_connection.without_answer(who: "Sessions", outcome:),
    )
  }
  let retry_rows =
    list.map([0, 1, 2, 3, 4], fn(retries) {
      Row(
        "NotRunning at retry " <> int.to_string(retries) <> " waits and retries",
        claiming(retries),
        AskAnswered(NotRunning),
        waiting(retries + 1),
        the_claim_wait(),
      )
    })
  run(
    list.flatten([
      [
        Row(
          "Claimed puts the client in a new character select",
          claiming(0),
          AskAnswered(step.Answer(FromSessions(Claimed))),
          selecting(),
          [],
        ),
        Row(
          "TakenOver ends the connection as a takeover does",
          claiming(0),
          AskAnswered(step.Answer(FromSessions(TakenOver))),
          claiming(0),
          told(
            stage: claiming(0),
            reason: AccountDisconnected,
            level: LogInfo,
            text: "a newer login of the account holds the session",
          ),
        ),
      ],
      retry_rows,
      [
        Row(
          "NotRunning at the last retry tells the client the server failed",
          claiming(5),
          AskAnswered(NotRunning),
          claiming(5),
          told(
            stage: claiming(5),
            reason: LostUserServer,
            level: LogWarning,
            text: client_connection.without_answer(
              who: "Sessions",
              outcome: NotRunning,
            ),
          ),
        ),
        Row(
          "NoAnswerInTime is the failure at once",
          claiming(0),
          AskAnswered(NoAnswerInTime),
          claiming(0),
          without(NoAnswerInTime),
        ),
        Row(
          "EndedBeforeAnswer is the failure at once",
          claiming(0),
          AskAnswered(EndedBeforeAnswer),
          claiming(0),
          without(EndedBeforeAnswer),
        ),
        Row(
          "StoppedWaiting ends with the notice and no line",
          claiming(0),
          AskAnswered(StoppedWaiting),
          claiming(0),
          [notice(LostUserServer, cipher_of(claiming(0))), stop],
        ),
        Row(
          "a store answer",
          claiming(0),
          AskAnswered(step.Answer(FromStore(Unavailable))),
          claiming(0),
          none_a_claim_gets,
        ),
        Row(
          "a hand-off answer",
          claiming(0),
          AskAnswered(step.Answer(FromHandOff(Kept))),
          claiming(0),
          none_a_claim_gets,
        ),
        Row(
          "a map answer",
          claiming(0),
          AskAnswered(step.Answer(FromGame(FromMap(map_message.Retire)))),
          claiming(0),
          none_a_claim_gets,
        ),
      ],
    ]),
  )
}

// ---- 4. character select's answers ----

pub fn the_select_answer_rows_test() -> Nil {
  use <- owned_test.run(10_000)
  let account = AccountId(7)
  let waiting_on_list = character_select.started(account_id: account).0
  let deleting =
    character_select.delete_requested(
      account_id: account,
      request: DeleteCharacter(character_id: 5),
    ).0
  let renaming =
    character_select.rename_requested(
      account_id: account,
      request: RenameCharacter(character_id: 6, name: "Neo"),
    ).0
  let in_select = fn(select) { InCharacterSelect(holder: holder(), select:) }
  let taken = fn(
    stage: Stage,
    selected: Result(
      #(character_select.State, List(character_select.Effect)),
      Nil,
    ),
  ) -> #(Stage, List(Out)) {
    case selected {
      Ok(#(select, effects)) -> #(
        in_select(select),
        list.flat_map(effects, select_out(_, stage)),
      )
      Error(Nil) -> #(
        stage,
        told(
          stage: stage,
          reason: LostUserServer,
          level: LogError,
          text: "the store's answer is none character select asked for",
        ),
      )
    }
  }
  let listed = fn(select, held) {
    character_select.listed(
      select,
      characters: [],
      filetime: 0,
      realm_id: 5,
      max_characters: 9,
      character_slots: 3,
      account_currencies: held,
      tables: connection_support.settings().tables,
    )
  }
  let held = [
    store.HeldAccountCurrency(account_currency_type_id: 6, amount: 40),
    store.HeldAccountCurrency(account_currency_type_id: 15, amount: 250),
  ]
  let rows = [
    #(
      "a list with the list asked for hands the totals the store answered to the 0x966 it sends, none dropped",
      in_select(waiting_on_list),
      store.ForSelect(Listed(characters: [], account_currencies: held)),
      listed(waiting_on_list, held),
    ),
    #(
      "a list with select not waiting",
      selecting(),
      store.ForSelect(Listed(characters: [], account_currencies: [])),
      listed(character_select.new(), []),
    ),
    #(
      "a delete answer with a delete asked for",
      in_select(deleting),
      store.ForSelect(store.Deleted(answer: store.CharacterDeleted)),
      character_select.deleted(deleting, store.CharacterDeleted),
    ),
    #(
      "a delete answer with select not waiting",
      selecting(),
      store.ForSelect(store.Deleted(answer: store.CharacterDeleted)),
      character_select.deleted(character_select.new(), store.CharacterDeleted),
    ),
    #(
      "a rename answer with a rename asked for",
      in_select(renaming),
      store.ForSelect(store.Renamed(answer: store.NewNameTaken)),
      character_select.renamed(renaming, store.NewNameTaken),
    ),
    #(
      "a create answer with a list asked for is the wrong kind",
      in_select(waiting_on_list),
      store.ForSelect(store.Created(answer: store.NameTaken)),
      character_select.created(waiting_on_list, store.NameTaken),
    ),
    #(
      "a world answer is none select asked for",
      in_select(waiting_on_list),
      store.ForWorld(store.NotTheAccounts),
      Error(Nil),
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, stage, answer, selected) = row
    let #(then, outs) = taken(stage, selected)
    run([
      Row(name, stage, AskAnswered(step.Answer(FromStore(answer))), then, outs),
    ])
  })
  let stage = in_select(waiting_on_list)
  let none = fn(text, level) {
    told(stage: stage, reason: LostUserServer, level: level, text: text)
  }
  run([
    Row(
      "the store unavailable",
      stage,
      AskAnswered(step.Answer(FromStore(Unavailable))),
      stage,
      none("the store is unavailable", LogWarning),
    ),
    Row(
      "a hand-off answer",
      stage,
      AskAnswered(step.Answer(FromHandOff(Kept))),
      stage,
      none("the hand-off's answer is none a store ask gets", LogError),
    ),
    Row(
      "a Sessions answer",
      stage,
      AskAnswered(step.Answer(FromSessions(Claimed))),
      stage,
      none("Sessions' answer is none a store ask gets", LogError),
    ),
    Row(
      "a map answer",
      stage,
      AskAnswered(step.Answer(FromGame(FromMap(map_message.Retire)))),
      stage,
      none("a map's answer is none a store ask gets", LogError),
    ),
    Row(
      "no answer in time",
      stage,
      AskAnswered(NoAnswerInTime),
      stage,
      none(
        client_connection.without_answer(
          who: "the store",
          outcome: NoAnswerInTime,
        ),
        LogWarning,
      ),
    ),
    Row("stopped waiting", stage, AskAnswered(StoppedWaiting), stage, [
      notice(LostUserServer, cipher_of(stage)),
      stop,
    ]),
  ])
}

/// What character select's effect is as the link's outputs: the writes under the link's
/// cipher, a warning as a log line, the ask as the store's, a tell of the guilds service
/// between the opening and the closing of a watch on it.
fn select_out(effect: character_select.Effect, stage: Stage) -> List(Out) {
  case effect {
    character_select.Send(frame:) -> [wrote(frame, cipher_of(stage))]
    character_select.Warn(text:) -> [line(LogWarning, text)]
    character_select.Ask(request:) -> [store_ask(request)]
    character_select.TellGuilds(message:) -> [
      Do(Watch(game_link.guilds_watch, step.Guilds)),
      Do(
        OwnEffect(step.Tell(
          to: step.Guilds,
          request: AskGame(TellGuilds(message:)),
        )),
      ),
      Do(step.Unwatch(game_link.guilds_watch)),
    ]
  }
}

/// The delete of a guild's member succeeds whether or not the service runs: the watch is
/// opened only to carry the tell and closed in the same step, so no end of it comes back, and
/// with no service the shell drops the tell with a log line.
pub fn guild_delete_member_tells_the_service_test() -> Nil {
  use <- owned_test.run(10_000)
  let deleting =
    character_select.delete_requested(
      account_id: AccountId(7),
      request: DeleteCharacter(character_id: 5),
    ).0
  let stage = InCharacterSelect(holder: holder(), select: deleting)
  let answer =
    store.Deleted(
      answer: store.CharacterDeletedFromGuilds(guild_ids: [GuildId(3)]),
    )
  let #(_, outs) =
    game_link.step(
      at(stage),
      now(),
      AskAnswered(step.Answer(FromStore(store.ForSelect(answer)))),
    )
  let assert [watch, tell, unwatch, deleted] = outs
  assert watch == Do(Watch(game_link.guilds_watch, step.Guilds))
  assert tell
    == Do(
      OwnEffect(step.Tell(
        to: step.Guilds,
        request: AskGame(
          TellGuilds(message: guilds_rule.CharacterGone(
            guild: GuildId(3),
            character: store.character_id(5),
          )),
        ),
      )),
    )
  assert unwatch == Do(step.Unwatch(game_link.guilds_watch))
  let assert Ok(body) =
    delete_character_result.encode(DeleteCharacterResult(
      result: delete_result.DeleteOk,
      data: 0,
    ))
    as "0x00E6 encodes"
  assert deleted
    == wrote(Frame(delete_character_result.message_id, body), cipher_of(stage))
}

// ---- 5. an answer where no ask is out ----

pub fn an_answer_in_a_stage_with_no_ask_out_ends_the_connection_for_each_stage_test() -> Nil {
  use <- owned_test.run(10_000)
  let answers = [
    #(
      "a hand-off answer",
      step.Answer(FromHandOff(hand_off.Taken(holder: holder()))),
    ),
    #("a Sessions answer", step.Answer(FromSessions(Claimed))),
    #("no answer in time", NoAnswerInTime),
    #("stopped waiting", StoppedWaiting),
  ]
  run(
    list.flat_map([AwaitingHelloReply, waiting(0)], fn(stage) {
      list.map(answers, fn(answer) {
        Row(
          name_of(stage) <> ", " <> answer.0,
          stage,
          AskAnswered(answer.1),
          stage,
          ended_for("an answer came when no ask was out"),
        )
      })
    }),
  )
}

// ---- 6. the claim timer and the watch ----

pub fn the_claim_timer_and_watch_rows_test() -> Nil {
  use <- owned_test.run(10_000)
  let bug_timer = ended_for("a timer the rule did not start fired")
  let bug_watch = ended_for("a watch the rule did not open ended")
  let timer_rows =
    list.map(stages_without_a_player(), fn(stage) {
      case stage {
        WaitingToClaim(..) ->
          Row(
            "the claim timer when waiting claims again",
            stage,
            TimerDue(TimerId(1)),
            claiming(0),
            the_claim(),
          )
        AwaitingHelloReply
        | TakingSessionKey(..)
        | ClaimingSession(..)
        | InCharacterSelect(..)
        | Playing(..)
        | Ending(..) ->
          Row(
            "the claim timer " <> name_of(stage) <> " is a bug",
            stage,
            TimerDue(TimerId(1)),
            stage,
            bug_timer,
          )
      }
    })
  let watch_rows =
    list.map(stages_without_a_player(), fn(stage) {
      case stage {
        InCharacterSelect(..) ->
          Row(
            "the Sessions watch ends in select: wait and claim again",
            stage,
            WatchEnded(WatchId(1)),
            waiting(0),
            [Do(OwnEffect(StartTimer(TimerId(1), 100)))],
          )
        AwaitingHelloReply
        | TakingSessionKey(..)
        | ClaimingSession(..)
        | WaitingToClaim(..)
        | Playing(..)
        | Ending(..) ->
          Row(
            "the Sessions watch ends " <> name_of(stage) <> " is a bug",
            stage,
            WatchEnded(WatchId(1)),
            stage,
            bug_watch,
          )
      }
    })
  run(
    list.flatten([
      timer_rows,
      [
        Row(
          "a timer the rule did not start, when waiting",
          waiting(0),
          TimerDue(TimerId(99)),
          waiting(0),
          bug_timer,
        ),
        Row(
          "a retry count is kept by the wait",
          waiting(3),
          TimerDue(TimerId(1)),
          claiming(3),
          the_claim(),
        ),
      ],
      watch_rows,
      [
        Row(
          "a watch id the link did not open, in select",
          selecting(),
          WatchEnded(WatchId(7)),
          selecting(),
          bug_watch,
        ),
        Row(
          "the unit's watch, in select",
          selecting(),
          WatchEnded(connection_state.unit_watch),
          selecting(),
          bug_watch,
        ),
      ],
    ]),
  )
}

// ---- 7. what Sessions sends ----

pub fn the_sessions_message_rows_test() -> Nil {
  use <- owned_test.run(10_000)
  let takeover_rows =
    list.map(stages_without_a_player(), fn(stage) {
      case stage {
        AwaitingHelloReply | TakingSessionKey(..) ->
          Row(
            "TakenOver " <> name_of(stage) <> " is the bug end",
            stage,
            SessionsSent(TakenOver),
            stage,
            ended_for("Sessions sent a takeover before the claim"),
          )
        ClaimingSession(..)
        | WaitingToClaim(..)
        | InCharacterSelect(..)
        | Playing(..)
        | Ending(..) ->
          Row(
            "TakenOver " <> name_of(stage) <> " writes reason 19",
            stage,
            SessionsSent(TakenOver),
            stage,
            told(
              stage: stage,
              reason: AccountDisconnected,
              level: LogInfo,
              text: "a newer login of the account holds the session",
            ),
          )
      }
    })
  let claimed_rows =
    list.map(stages_without_a_player(), fn(stage) {
      Row(
        "Claimed as a message " <> name_of(stage),
        stage,
        SessionsSent(Claimed),
        stage,
        ended_for("Sessions sent an answer as a message"),
      )
    })
  run(list.append(takeover_rows, claimed_rows))
}

// ---- 8. an end with no player ----

pub fn an_end_with_no_player_rows_test() -> Nil {
  use <- owned_test.run(10_000)
  run(
    list.flat_map(stages_without_a_player(), fn(stage) {
      [
        Row(
          name_of(stage) <> ", the peer closed",
          stage,
          EndsFor(game_link.PeerClosed),
          stage,
          [stop],
        ),
        Row(
          name_of(stage) <> ", the socket failed",
          stage,
          EndsFor(game_link.SocketFailed("the socket failed (closed)")),
          stage,
          [line(LogWarning, "the socket failed (closed)"), stop],
        ),
        Row(
          name_of(stage) <> ", the bytes are no frame",
          stage,
          EndsFor(game_link.Broken("the bytes are no frame")),
          stage,
          ended_for("the bytes are no frame"),
        ),
        Row(
          name_of(stage) <> ", the server is stopping",
          stage,
          EndsFor(game_link.Stopping(deadline_ms: support.now_ms + 60_000)),
          stage,
          [notice(LostUserServer, cipher_of(stage)), stop],
        ),
      ]
    }),
  )
}

// ---- the frames of character select, the play request and the unhandled log ----

pub fn the_frames_of_character_select_rows_test() -> Nil {
  use <- owned_test.run(10_000)
  let busy_ask = ended_for("a frame was taken while an ask was out")
  let busy_wait =
    ended_for("a frame was taken while the claim waited on its timer")
  let at_select = fn(name, frame, then, outs) {
    Row(name, selecting(), ClientSent(frame), then, outs)
  }
  let short_world_frame = Frame(0x038C, <<0x13:5>>)
  let assert Error(short_world_refusal) =
    intent.for_link(message_id: 0x038C, body: <<0x13:5>>)
    as "a body of one field is refused"
  let list_asked = character_select.started(account_id: AccountId(7))
  let creating =
    character_select.create_requested(
      account_id: AccountId(7),
      request: connection_support.a_create_request("Neo"),
      tables: connection_support.settings().tables,
      character_slots: 3,
      starting_credits: connection_support.settings().numbers.starting_credits,
      now: now(),
    )
  let deleting =
    character_select.delete_requested(
      account_id: AccountId(7),
      request: DeleteCharacter(character_id: 5),
    )
  let renaming =
    character_select.rename_requested(
      account_id: AccountId(7),
      request: RenameCharacter(character_id: 6, name: "Neo"),
    )
  let select_of = fn(
    step: #(character_select.State, List(character_select.Effect)),
  ) {
    #(
      InCharacterSelect(holder: holder(), select: step.0),
      list.flat_map(step.1, select_out(_, selecting())),
    )
  }
  run([
    at_select(
      "0x07E0 asks the store for the list",
      select_start_frame(),
      select_of(list_asked).0,
      select_of(list_asked).1,
    ),
    at_select(
      "0x025C asks the store to create, as character select decides",
      create_frame("Neo"),
      select_of(creating).0,
      select_of(creating).1,
    ),
    at_select(
      "0x0352 asks the store to delete",
      delete_frame(5),
      select_of(deleting).0,
      select_of(deleting).1,
    ),
    at_select(
      "0x0786 asks the store to rename",
      rename_frame(6, "Neo"),
      select_of(renaming).0,
      select_of(renaming).1,
    ),
    at_select(
      "a message not taken at select is logged as unhandled",
      Frame(0x07CC, <<>>),
      selecting(),
      [Unhandled(0x07CC, LogWarning)],
    ),
    at_select(
      "0x0241 is taken and dropped at select",
      dropped_frame(),
      selecting(),
      [],
    ),
    at_select(
      "0x038C at select with a kind the client never writes ends the connection",
      world_frame(kind: 4, message_id: 0x082D),
      selecting(),
      {
        let assert Error(unwritten) = routing.send_kind_written(send_kind: 4)
        ended_for(client_refusal.describe_unwritten(unwritten:))
      },
    ),
    at_select(
      "0x038C at select with a body the client's reader refuses ends the connection",
      short_world_frame,
      selecting(),
      ended_for(intent_reader.describe(refusal: short_world_refusal)),
    ),
    at_select(
      "0x038C at select holding a message no feature takes is logged as unhandled",
      world_frame(kind: 0x13, message_id: 0x082D),
      selecting(),
      [Unhandled(0x082D, LogWarning)],
    ),
    Row(
      "0x07E0 while character select waits on the store",
      in_select_waiting(),
      ClientSent(select_start_frame()),
      in_select_waiting(),
      busy_ask,
    ),
    Row(
      "0x07DD while character select waits on the store",
      in_select_waiting(),
      ClientSent(play_frame(42)),
      in_select_waiting(),
      busy_ask,
    ),
    Row(
      "0x07E0 while an ask is out",
      claiming(0),
      ClientSent(select_start_frame()),
      claiming(0),
      busy_ask,
    ),
    Row(
      "0x07E0 while the claim waits",
      waiting(0),
      ClientSent(select_start_frame()),
      waiting(0),
      busy_wait,
    ),
  ])
}

// ---- the Playing stage: the hand-over and the return ----

pub fn the_link_playing_rows_test() -> Nil {
  use <- owned_test.run(10_000)
  let frames = [Frame(0x0594, <<>>)]
  let refused =
    character_select.play_refused(account_id: AccountId(7), character_id: 42)
  let after_refusal = InCharacterSelect(holder: holder(), select: refused.0)
  let bug =
    ended_for("the character sent a message while the link held no player")
  let not_playing = [
    AwaitingHelloReply,
    TakingSessionKey(AccountId(7)),
    claiming(0),
    waiting(0),
    selecting(),
  ]
  run(
    list.flatten([
      [
        Row(
          "0x07DD in select hands over to the character",
          selecting(),
          ClientSent(play_frame(42)),
          Playing(holder()),
          [ToCharacter(character_message.Start(holder(), PlayCharacter(42)))],
        ),
        Row(
          "ToSelect at Playing writes the frames and starts a new select",
          Playing(holder()),
          CharacterSent(link_message.ToSelect(frames:)),
          selecting(),
          [wrote(Frame(0x0594, <<>>), cipher_of(Playing(holder())))],
        ),
        Row(
          "Refused at Playing warns, writes 0x0162 and asks for the list again",
          Playing(holder()),
          CharacterSent(link_message.Refused(
            character_id: 42,
            warning: "refused",
          )),
          after_refusal,
          [
            line(LogWarning, "refused"),
            ..list.flat_map(refused.1, select_out(_, Playing(holder())))
          ],
        ),
        Row(
          "an unhandled id at Playing is a warning the first time",
          Playing(holder()),
          NotTaken(0x0123),
          Playing(holder()),
          [Unhandled(0x0123, LogWarning)],
        ),
      ],
      list.map(not_playing, fn(stage) {
        Row(
          "ToSelect " <> name_of(stage) <> " is a bug end",
          stage,
          CharacterSent(link_message.ToSelect(frames:)),
          stage,
          bug,
        )
      }),
      list.map(not_playing, fn(stage) {
        Row(
          "Refused " <> name_of(stage) <> " is a bug end",
          stage,
          CharacterSent(link_message.Refused(character_id: 42, warning: "w")),
          stage,
          bug,
        )
      }),
    ]),
  )
  // A repeat of an id is a debug line.
  let #(state, _) =
    game_link.step(at(Playing(holder())), now(), NotTaken(0x0123))
  let #(_, outs) = game_link.step(state, now(), NotTaken(0x0123))
  assert outs == [Unhandled(0x0123, LogDebug)]
    as "a repeat of an unhandled id is a debug line"
  // Part 7a1, Design 4.3: a client intent of the character's is numbered, told to the unit,
  // and holds the client's next frame until the character settles that number.
  let intent =
    intent_character.ActionSetSaved(
      save: character_intent_support.action_set_save(body: limited.body(
        ids: limited.ids_a,
        set: 0,
      )),
    )
  let playing = attached_unit(at(Playing(holder())))
  assert !game_link.asking(playing)
    as "a playing link with no intent out takes frames"
  let #(unsettled, outs) = game_link.step(playing, now(), IntentTaken(intent:))
  assert outs == [ToUnit(unit_message.Client(seq: 1, intent:))]
    as "the first intent is number 1 and goes to the unit"
  assert game_link.asking(unsettled)
    as "a client frame with an intent unsettled is held: the link takes none"
  let #(still, outs) =
    game_link.step(
      unsettled,
      now(),
      CharacterSent(link_message.Settled(seq: 2, frames: [Frame(0x0001, <<>>)])),
    )
  assert game_link.asking(still)
    as "a Settled of another seq leaves the intent unsettled"
  assert outs
    == [
      line(LogDebug, "Settled 2 was dropped: the link waits on intent 1"),
    ]
    as "and is dropped with a debug line, its frames unwritten"
  let #(settled, outs) =
    game_link.step(
      unsettled,
      now(),
      CharacterSent(link_message.Settled(seq: 1, frames: [Frame(0x0001, <<>>)])),
    )
  assert outs == [wrote(Frame(0x0001, <<>>), cipher_of(Playing(holder())))]
    as "Settled of the unsettled seq writes its frames"
  assert !game_link.asking(settled) as "and releases the client's next frame"
  let #(_, outs) =
    game_link.step(
      settled,
      now(),
      CharacterSent(link_message.Settled(seq: 1, frames: [Frame(0x0001, <<>>)])),
    )
  assert outs
    == [line(LogDebug, "Settled 1 was dropped: the link waits on no intent")]
    as "a second Settled of a settled seq is dropped"
  let #(_, outs) = game_link.step(settled, now(), IntentTaken(intent:))
  assert outs == [ToUnit(unit_message.Client(seq: 2, intent:))]
    as "the next intent is number 2: the numbers run over the connection"
  let #(_, outs) =
    game_link.step(
      settled,
      now(),
      CharacterSent(link_message.Frames(frames: [Frame(0x01AC, <<>>)])),
    )
  assert outs == [wrote(Frame(0x01AC, <<>>), cipher_of(Playing(holder())))]
    as "frames of the character with no intent behind them are written"
}

// ---- an end drops the intent the link waits on (part 7a2, review H1) ----

pub fn an_end_drops_the_intent_the_link_waits_on_for_each_end_kind_test() -> Nil {
  use <- owned_test.run(10_000)
  let intent =
    intent_character.ActionSetSaved(
      save: character_intent_support.action_set_save(body: limited.body(
        ids: limited.ids_a,
        set: 0,
      )),
    )
  // A client's turn-in is unsettled while the store works; any end of the connection (a
  // store failure or no answer: reason 8; a takeover: 19; a peer's close or a stop: no
  // notice) writes its notice and stops, and the intent is not waited for any more, so the
  // step that ends is not one that ends with an intent unsettled.
  let notices = [
    #("a store failure or no answer", Some(LostUserServer)),
    #("a takeover", Some(AccountDisconnected)),
    #("a peer's close or the server's stop", None),
  ]
  list.each(notices, fn(row) {
    let #(name, notice) = row
    let #(unsettled, _) =
      game_link.step(at(Playing(holder())), now(), IntentTaken(intent:))
    assert game_link.unsettled(unsettled) as name
    let #(ended, outs) =
      game_link.step(
        unsettled,
        now(),
        CharacterSent(link_message.Ended(notice:)),
      )
    assert !game_link.unsettled(ended)
      as { name <> ": the end clears the intent" }
    assert list.contains(outs, Do(Stop)) as { name <> ": the connection stops" }
  })
}

// ---- 6b: the stages with a player ----

/// The stages in which the character holds the player: the play itself and the claim made
/// again with the player in the world, whose character is paused meanwhile.
fn stages_with_a_player() -> List(Stage) {
  [Playing(holder()), claiming_playing(0), waiting_playing(0)]
}

/// How long the character has to save the place when the connection ends: the settings'
/// ask deadline, which the old rule gave every end but the server's stop.
fn ask_ms() -> Int {
  connection_support.settings().ask_deadline_ms
}

/// The link's message to the character that the connection ends, with what the end
/// writes and logs and the time the character has to save the player's place.
fn stop_with(
  log log: Option(#(LogLevel, String)),
  notice notice: Option(DisconnectReason),
  within_ms within_ms: Int,
) -> Out {
  ToCharacter(character_message.Stop(
    ending: character_message.Ending(log:, notice:),
    within_ms:,
  ))
}

/// The end of a connection that broke the protocol, with the player in the world: the
/// character is told to stop, with the error line and no notice.
fn stop_for(text: String) -> List(Out) {
  [stop_with(log: Some(#(LogError, text)), notice: None, within_ms: ask_ms())]
}

/// The end of a connection told `reason` with a log line, with the player in the world.
fn stop_told(
  reason reason: DisconnectReason,
  level level: LogLevel,
  text text: String,
) -> List(Out) {
  [
    stop_with(
      log: Some(#(level, text)),
      notice: Some(reason),
      within_ms: ask_ms(),
    ),
  ]
}

fn ending_of(stage: Stage) -> Stage {
  case stage {
    Playing(holder:)
    | ClaimingSession(holder:, ..)
    | WaitingToClaim(holder:, ..)
    | Ending(holder:)
    | InCharacterSelect(holder:, ..) -> Ending(holder:)
    AwaitingHelloReply | TakingSessionKey(..) -> stage
  }
}

pub fn the_play_request_rows_test() -> Nil {
  use <- owned_test.run(10_000)
  let busy_ask = "a frame was taken while an ask was out"
  let busy_wait = "a frame was taken while the claim waited on its timer"
  let frame = play_frame(42)
  run([
    Row(
      "0x07DD in select hands over to the character and the link is Playing",
      selecting(),
      ClientSent(frame),
      Playing(holder()),
      [ToCharacter(character_message.Start(holder(), PlayCharacter(42)))],
    ),
    Row(
      "0x07DD before the hello reply is not the first message of a game connection",
      AwaitingHelloReply,
      ClientSent(frame),
      AwaitingHelloReply,
      ended_for(
        "the first message of a game connection is 0x058F, not "
        <> frame.message_text(0x07DD),
      ),
    ),
    Row(
      "0x07DD while the hand-off is asked",
      TakingSessionKey(AccountId(7)),
      ClientSent(frame),
      TakingSessionKey(AccountId(7)),
      ended_for(busy_ask),
    ),
    Row(
      "0x07DD while the claim is out",
      claiming(0),
      ClientSent(frame),
      claiming(0),
      ended_for(busy_ask),
    ),
    Row(
      "0x07DD while the claim waits",
      waiting(0),
      ClientSent(frame),
      waiting(0),
      ended_for(busy_wait),
    ),
    Row(
      "0x07DD while the character plays is the host's, so a bug here: the character is told to stop",
      Playing(holder()),
      ClientSent(frame),
      Ending(holder()),
      stop_for("the link took an input at a stage that does not take it"),
    ),
    Row(
      "0x07DD while the claim is out with the player in the world: the character is told to stop",
      claiming_playing(0),
      ClientSent(frame),
      Ending(holder()),
      stop_for(busy_ask),
    ),
    Row(
      "0x07DD while the claim waits with the player in the world: the character is told to stop",
      waiting_playing(0),
      ClientSent(frame),
      Ending(holder()),
      stop_for(busy_wait),
    ),
    Row(
      "0x07DD while the character is ending the connection",
      Ending(holder()),
      ClientSent(frame),
      Ending(holder()),
      stop_for("a frame was taken while an ask was out"),
    ),
  ])
}

pub fn the_end_with_a_player_rows_test() -> Nil {
  use <- owned_test.run(10_000)
  let far = support.now_ms + 60_000
  let causes = [
    #(
      "the peer closed",
      game_link.PeerClosed,
      stop_with(log: None, notice: None, within_ms: ask_ms()),
    ),
    #(
      "the socket failed",
      game_link.SocketFailed("the socket failed (closed)"),
      stop_with(
        log: Some(#(LogWarning, "the socket failed (closed)")),
        notice: None,
        within_ms: ask_ms(),
      ),
    ),
    #(
      "the bytes are no frame",
      game_link.Broken("the bytes are no frame"),
      stop_with(
        log: Some(#(LogError, "the bytes are no frame")),
        notice: None,
        within_ms: ask_ms(),
      ),
    ),
    #(
      "the server is stopping",
      game_link.Stopping(deadline_ms: far),
      stop_with(log: None, notice: Some(LostUserServer), within_ms: ask_ms()),
    ),
  ]
  run(
    list.flat_map(stages_with_a_player(), fn(stage) {
      list.map(causes, fn(cause) {
        Row(
          name_of(stage) <> ", " <> cause.0,
          stage,
          EndsFor(cause.1),
          ending_of(stage),
          [cause.2],
        )
      })
    }),
  )
  // The character is told, so nothing is written to the client by the link.
  assert list.all(
    list.flat_map(stages_with_a_player(), fn(stage) {
      list.flat_map(causes, fn(cause) {
        game_link.step(at(stage), now(), EndsFor(cause.1)).1
      })
    }),
    fn(out) {
      case out {
        Do(..) | Log(..) -> False
        ToCharacter(..) | ToUnit(..) | Unhandled(..) | game_link.Ask(..) -> True
      }
    },
  )
    as "the link writes and logs nothing itself while the character holds the player"
}

/// A second cause while the character is already ending the connection: the cause is told to the
/// character as one more `Stop`, and the link neither writes, logs nor stops, so the character's
/// save of the place and the first cause's notice are not cut short. The character keeps the
/// earlier of the two deadlines (`connection/state.end_with`).
pub fn a_second_end_cause_at_ending_is_forwarded_as_a_stop_and_the_link_does_not_stop_test() -> Nil {
  use <- owned_test.run(10_000)
  let ending = Ending(holder())
  let forwarded = fn(log, notice, within_ms) {
    [stop_with(log:, notice:, within_ms:)]
  }
  run([
    Row(
      "the socket closed",
      ending,
      EndsFor(game_link.PeerClosed),
      ending,
      forwarded(None, None, ask_ms()),
    ),
    Row(
      "a write failed",
      ending,
      EndsFor(game_link.SocketFailed("the socket failed (closed)")),
      ending,
      forwarded(
        Some(#(LogWarning, "the socket failed (closed)")),
        None,
        ask_ms(),
      ),
    ),
    Row(
      "the bytes are no frame",
      ending,
      EndsFor(game_link.Broken("the bytes are no frame")),
      ending,
      forwarded(Some(#(LogError, "the bytes are no frame")), None, ask_ms()),
    ),
    Row(
      "a takeover",
      ending,
      SessionsSent(TakenOver),
      ending,
      forwarded(
        Some(#(LogInfo, "a newer login of the account holds the session")),
        Some(AccountDisconnected),
        ask_ms(),
      ),
    ),
    Row(
      "the server is stopping with time to spare",
      ending,
      EndsFor(game_link.Stopping(deadline_ms: support.now_ms + 60_000)),
      ending,
      forwarded(None, Some(LostUserServer), ask_ms()),
    ),
    Row(
      "the server is stopping with less time than the ask deadline",
      ending,
      EndsFor(game_link.Stopping(deadline_ms: support.now_ms + 1500)),
      ending,
      forwarded(None, Some(LostUserServer), 1500),
    ),
    Row(
      "the client sent a frame while the end waits",
      ending,
      ClientSent(play_frame(42)),
      ending,
      stop_for("a frame was taken while an ask was out"),
    ),
  ])
}

pub fn the_stop_budget_rows_test() -> Nil {
  use <- owned_test.run(10_000)
  let stopping = fn(name, deadline_ms, within_ms) {
    Row(
      name,
      Playing(holder()),
      EndsFor(game_link.Stopping(deadline_ms:)),
      Ending(holder()),
      [stop_with(log: None, notice: Some(LostUserServer), within_ms:)],
    )
  }
  let at_ms = support.now_ms
  run([
    stopping("a deadline beyond the ask deadline", at_ms + 60_000, ask_ms()),
    stopping("a deadline at the ask deadline", at_ms + ask_ms(), ask_ms()),
    stopping("a deadline within the ask deadline", at_ms + 1500, 1500),
    stopping("a deadline exactly now leaves no time", at_ms, 0),
    stopping("a deadline past leaves less than no time", at_ms - 100, -100),
    Row(
      "the budget is the same with the claim made again",
      claiming_playing(0),
      EndsFor(game_link.Stopping(deadline_ms: at_ms + 1500)),
      Ending(holder()),
      [stop_with(log: None, notice: Some(LostUserServer), within_ms: 1500)],
    ),
  ])
}

/// The client's next frame is held (the frame loop takes none, `client_connection.drive`) while
/// the link has an intent unsettled or an ask out: the session key, the claim (out or waiting,
/// for character select or for the world), character select's own ask and the end. A link that
/// plays with no intent out, awaits the hello reply or rests in character select takes frames.
pub fn a_client_frame_is_held_while_an_intent_is_unsettled_or_an_ask_is_out_test() -> Nil {
  use <- owned_test.run(10_000)
  let intent =
    intent_character.ActionSetSaved(
      save: character_intent_support.action_set_save(body: limited.body(
        ids: limited.ids_a,
        set: 0,
      )),
    )
  let #(unsettled, _) =
    game_link.step(at(Playing(holder())), now(), IntentTaken(intent:))
  let rows = [
    // #(link, holds the client's next frame, reason)
    #(at(AwaitingHelloReply), False, "awaiting the hello reply"),
    #(at(TakingSessionKey(AccountId(7))), True, "the session key's ask is out"),
    #(at(claiming(0)), True, "the claim's ask is out"),
    #(at(waiting(0)), True, "the claim waits on its timer"),
    #(
      at(claiming_playing(0)),
      True,
      "the claim made again with a player is out",
    ),
    #(at(waiting_playing(0)), True, "the claim made again with a player waits"),
    #(at(selecting()), False, "character select at rest"),
    #(at(in_select_waiting()), True, "character select's ask is out"),
    #(at(Playing(holder())), False, "playing with no intent unsettled"),
    #(unsettled, True, "playing with an intent unsettled"),
    #(at(Ending(holder())), True, "the end is told to the character"),
  ]
  list.each(rows, fn(row) {
    let #(link, holds, reason) = row
    assert game_link.asking(link) == holds as reason
  })
}

pub fn a_link_that_has_told_the_character_to_stop_takes_no_client_frame_test() -> Nil {
  use <- owned_test.run(10_000)
  let ending = Ending(holder())
  // The host takes no frame while the link asks (client_connection.drive), so the frames
  // that arrive wait, as they do while the save of the place is out.
  assert game_link.asking(at(ending))
    as "an ending link counts as asking, so the client's frames wait"
  assert !game_link.asking(at(Playing(holder())))
    as "a playing link does not: the host takes the frames"
  run(
    list.map(
      [
        #("0x07E0", select_start_frame()),
        #("0x07DD", play_frame(42)),
        #("0x038C", world_frame(kind: 0x13, message_id: 0x082D)),
        #("0x058F", hello_frame()),
      ],
      fn(frame) {
        Row(
          "a frame "
            <> frame.0
            <> " while ending is told to the character as a stop",
          ending,
          ClientSent(frame.1),
          ending,
          stop_for("a frame was taken while an ask was out"),
        )
      },
    ),
  )
}

pub fn the_ended_rows_test() -> Nil {
  use <- owned_test.run(10_000)
  let told_19 = Some(AccountDisconnected)
  let ended_rows =
    list.flat_map(
      [
        Playing(holder()),
        claiming_playing(0),
        waiting_playing(0),
        Ending(holder()),
      ],
      fn(stage) {
        [
          Row(
            "Ended with a notice writes it and stops, " <> name_of(stage),
            stage,
            CharacterSent(link_message.Ended(notice: told_19)),
            Ending(holder()),
            [notice(AccountDisconnected, cipher_of(stage)), stop],
          ),
          Row(
            "Ended with no notice stops, " <> name_of(stage),
            stage,
            CharacterSent(link_message.Ended(notice: None)),
            Ending(holder()),
            [stop],
          ),
        ]
      },
    )
  // A character that holds no player ends the connection too, when it takes a stray timer
  // for a bug: the link ends it as at any stage.
  let stray_rows =
    list.map(stages_without_a_player(), fn(stage) {
      Row(
        "Ended while the link holds no player, " <> name_of(stage),
        stage,
        CharacterSent(link_message.Ended(notice: None)),
        stage,
        [stop],
      )
    })
  run(list.append(ended_rows, stray_rows))
}

/// A cause after the character's `Ended` ends the connection at once: nothing is left to tell, so
/// the link stops. A failed write of `Ended`'s notice skips its `Stop` and comes back as a cause
/// (genesis_prime/platform/socket/shell: a failed write skips the step's later effects), so a
/// cause told to the character there would leave the connection with no stop at all.
pub fn a_cause_after_the_character_ended_stops_the_link_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(ended, outs) =
    game_link.step(
      at(Ending(holder())),
      now(),
      CharacterSent(link_message.Ended(notice: Some(LostUserServer))),
    )
  assert outs == [notice(LostUserServer, connection_support.keyed()), stop]
    as "the character's Ended writes its notice and stops"
  let #(_, outs) = game_link.step(ended, now(), EndsFor(game_link.PeerClosed))
  assert outs == [stop]
    as "the closed socket the failed notice write gives stops the link, for no character is left to save"
}

pub fn the_sessions_rows_while_playing_test() -> Nil {
  use <- owned_test.run(10_000)
  let taken_over =
    stop_told(
      reason: AccountDisconnected,
      level: LogInfo,
      text: "a newer login of the account holds the session",
    )
  let without = fn(outcome) {
    stop_told(
      reason: LostUserServer,
      level: LogWarning,
      text: client_connection.without_answer(who: "Sessions", outcome:),
    )
  }
  let retry_rows =
    list.map([0, 1, 2, 3, 4], fn(retries) {
      Row(
        "NotRunning at retry "
          <> int.to_string(retries)
          <> " waits and retries with the character paused",
        claiming_playing(retries),
        AskAnswered(NotRunning),
        waiting_playing(retries + 1),
        the_claim_wait(),
      )
    })
  run(
    list.flatten([
      [
        Row(
          "the Sessions watch ends while playing: pause, wait and claim again",
          Playing(holder()),
          WatchEnded(WatchId(1)),
          waiting_playing(0),
          [
            Do(OwnEffect(StartTimer(TimerId(1), 100))),
            ToCharacter(character_message.Pause),
          ],
        ),
        Row(
          "the claim timer claims again, still for the player",
          waiting_playing(2),
          TimerDue(TimerId(1)),
          claiming_playing(2),
          the_claim(),
        ),
        Row(
          "Claimed resumes the character",
          claiming_playing(0),
          AskAnswered(step.Answer(FromSessions(Claimed))),
          Playing(holder()),
          [ToCharacter(character_message.Resume)],
        ),
        Row(
          "TakenOver while playing stops the character with reason 19",
          Playing(holder()),
          SessionsSent(TakenOver),
          Ending(holder()),
          taken_over,
        ),
        Row(
          "TakenOver while the claim is out stops the character with reason 19",
          claiming_playing(0),
          SessionsSent(TakenOver),
          Ending(holder()),
          taken_over,
        ),
        Row(
          "TakenOver while the claim waits stops the character with reason 19",
          waiting_playing(0),
          SessionsSent(TakenOver),
          Ending(holder()),
          taken_over,
        ),
        Row(
          "the claim answered TakenOver stops the character with reason 19",
          claiming_playing(0),
          AskAnswered(step.Answer(FromSessions(TakenOver))),
          Ending(holder()),
          taken_over,
        ),
        Row(
          "Claimed as a message while playing is the bug end, with the character told",
          Playing(holder()),
          SessionsSent(Claimed),
          Ending(holder()),
          stop_for("Sessions sent an answer as a message"),
        ),
      ],
      retry_rows,
      [
        Row(
          "NotRunning at the last retry tells the client the server failed",
          claiming_playing(5),
          AskAnswered(NotRunning),
          Ending(holder()),
          without(NotRunning),
        ),
        Row(
          "NoAnswerInTime is the failure at once",
          claiming_playing(0),
          AskAnswered(NoAnswerInTime),
          Ending(holder()),
          without(NoAnswerInTime),
        ),
        Row(
          "EndedBeforeAnswer is the failure at once",
          claiming_playing(0),
          AskAnswered(EndedBeforeAnswer),
          Ending(holder()),
          without(EndedBeforeAnswer),
        ),
        Row(
          "a store answer is none a claim gets",
          claiming_playing(0),
          AskAnswered(step.Answer(FromStore(Unavailable))),
          Ending(holder()),
          stop_told(
            reason: LostUserServer,
            level: LogError,
            text: "Sessions' answer is none a claim gets",
          ),
        ),
        Row(
          "StoppedWaiting leaves the stop to come as the next input, which saves the place",
          claiming_playing(0),
          AskAnswered(StoppedWaiting),
          claiming_playing(0),
          [],
        ),
        Row(
          "the claim timer while the claim is out is a bug",
          claiming_playing(0),
          TimerDue(TimerId(1)),
          Ending(holder()),
          stop_for("a timer the rule did not start fired"),
        ),
        Row(
          "an answer while the claim waits is a bug",
          waiting_playing(0),
          AskAnswered(NoAnswerInTime),
          Ending(holder()),
          stop_for("an answer came when no ask was out"),
        ),
        Row(
          "the Sessions watch ending again while the claim waits is a bug",
          waiting_playing(0),
          WatchEnded(WatchId(1)),
          Ending(holder()),
          stop_for("a watch the rule did not open ended"),
        ),
        Row(
          "the Sessions watch ending while the character ends the connection is dropped",
          Ending(holder()),
          WatchEnded(WatchId(1)),
          Ending(holder()),
          [],
        ),
        Row(
          "TakenOver while the character ends the connection is told to it as one more stop",
          Ending(holder()),
          SessionsSent(TakenOver),
          Ending(holder()),
          stop_told(
            reason: AccountDisconnected,
            level: LogInfo,
            text: "a newer login of the account holds the session",
          ),
        ),
      ],
    ]),
  )
}

pub fn the_character_messages_while_a_claim_or_an_end_is_pending_rows_test() -> Nil {
  use <- owned_test.run(10_000)
  let frames = [Frame(0x0594, <<>>)]
  let refused =
    character_select.play_refused(account_id: AccountId(7), character_id: 42)
  let warning = "world entry refused the play of character 42"
  let claim_with = fn(stage: Stage, resume) {
    case stage {
      ClaimingSession(holder:, retries:, ..) ->
        ClaimingSession(holder:, retries:, resume:)
      WaitingToClaim(holder:, retries:, ..) ->
        WaitingToClaim(holder:, retries:, resume:)
      Playing(..)
      | Ending(..)
      | InCharacterSelect(..)
      | AwaitingHelloReply
      | TakingSessionKey(..) -> stage
    }
  }
  let kept_rows =
    list.flat_map([claiming_playing(1), waiting_playing(1)], fn(stage) {
      [
        Row(
          "ToSelect while a claim is pending is kept for its answer, "
            <> name_of(stage),
          stage,
          CharacterSent(link_message.ToSelect(frames:)),
          claim_with(stage, ResumeSelect),
          [wrote(Frame(0x0594, <<>>), cipher_of(stage))],
        ),
        Row(
          "Refused while a claim is pending is kept for its answer, "
            <> name_of(stage),
          stage,
          CharacterSent(link_message.Refused(character_id: 42, warning:)),
          claim_with(stage, ResumeRefused(character_id: 42)),
          [line(LogWarning, warning)],
        ),
      ]
    })
  run(
    list.flatten([
      kept_rows,
      [
        Row(
          "Claimed after a kept ToSelect starts a new select",
          claim_with(claiming_playing(1), ResumeSelect),
          AskAnswered(step.Answer(FromSessions(Claimed))),
          selecting(),
          [],
        ),
        Row(
          "Claimed after a kept Refused writes 0x0162 and asks for the list again",
          claim_with(claiming_playing(1), ResumeRefused(character_id: 42)),
          AskAnswered(step.Answer(FromSessions(Claimed))),
          InCharacterSelect(holder: holder(), select: refused.0),
          list.flat_map(refused.1, select_out(_, selecting())),
        ),
        Row(
          "ToSelect while the connection ends is dropped: Ended follows",
          Ending(holder()),
          CharacterSent(link_message.ToSelect(frames:)),
          Ending(holder()),
          [],
        ),
        Row(
          "Refused while the connection ends is dropped: Ended follows",
          Ending(holder()),
          CharacterSent(link_message.Refused(character_id: 42, warning:)),
          Ending(holder()),
          [],
        ),
      ],
    ]),
  )
}

// ---- 6b: every legal order of the link's inbox ----
//
// OTP orders the signals of one sender to one receiver and no others (order_explorer), so
// the link's inbox from the character, from Sessions, from the shell and from its own
// timer and asks is taken in every interleaving of those queues. The host's nested call
// gives only one of them. The character is a stand-in that answers `Stop` with `Ended` and
// the answer to each ask is the one a working Sessions or store gives.
//
// A client frame while the link is `Playing` is not here: the host takes it until the link
// forwards frames to the character (part 8), so at that stage it is a bug row. Nor is
// the end of the Sessions watch while character select waits on the store, taken before the
// store's answer: that cell forgets the select, so the answer ends the connection, and the
// rule does not decide it yet.

type Sender {
  BySessions
  ByCharacter
  ByShell
  ByTimer
  ByAnswer
  ByUnit
}

type Mailed =
  order_explorer.Mail(Nil, Sender, Input)

type Scene {
  Scene(
    state: game_link.State,
    mail: List(Mailed),
    taken: List(order_explorer.Taken(Nil, Sender)),
    outs: List(Out),
    stopped: Bool,
  )
}

fn mail(from from: Sender, name name: String, input input: Input) -> Mailed {
  order_explorer.Mail(to: Nil, from:, input:, name:)
}

fn sender_name(sender: Sender) -> String {
  case sender {
    BySessions -> "sessions"
    ByCharacter -> "character"
    ByShell -> "shell"
    ByTimer -> "timer"
    ByAnswer -> "answer"
    ByUnit -> "unit"
  }
}

/// What the stand-ins send because of an output of the link.
fn sent_for(out: Out) -> List(Mailed) {
  case out {
    ToCharacter(character_message.Stop(ending:, ..)) -> [
      mail(
        from: ByCharacter,
        name: "Ended",
        input: CharacterSent(link_message.Ended(notice: ending.notice)),
      ),
    ]
    Do(OwnEffect(StartTimer(timer:, ..))) -> [
      mail(from: ByTimer, name: "the claim timer", input: TimerDue(timer)),
    ]
    game_link.Ask(AskSessions(..)) -> [
      mail(
        from: ByAnswer,
        name: "Claimed",
        input: AskAnswered(step.Answer(FromSessions(Claimed))),
      ),
    ]
    game_link.Ask(AskStore(..)) -> [
      mail(
        from: ByAnswer,
        name: "the list",
        input: AskAnswered(
          step.Answer(FromStore(store.ForSelect(Listed([], [])))),
        ),
      ),
    ]
    Do(..)
    | Log(..)
    | Unhandled(..)
    | ToCharacter(..)
    | ToUnit(..)
    | game_link.Ask(_) -> []
  }
}

fn scheduler() -> order_explorer.Scheduler(Scene, Nil, Sender, Input) {
  order_explorer.Scheduler(
    mail: fn(scene: Scene) {
      case scene.stopped {
        True -> []
        False -> scene.mail
      }
    },
    in_flight: fn(scene: Scene) {
      case scene.stopped {
        True -> []
        False -> scene.mail
      }
    },
    deliver: fn(scene: Scene, taken: Mailed) {
      let #(state, outs) = game_link.step(scene.state, now(), taken.input)
      Scene(
        state:,
        mail: list.append(
          order_explorer.remove_first(mail: scene.mail, taken:),
          list.flat_map(outs, sent_for),
        ),
        taken: list.append(scene.taken, [
          order_explorer.Taken(by: Nil, from: taken.from, name: taken.name),
        ]),
        outs: list.append(scene.outs, outs),
        stopped: list.contains(outs, stop),
      )
    },
    taken: fn(scene: Scene) { scene.taken },
    same_state: fn(first: Scene, second: Scene) {
      game_link.stage(first.state) == game_link.stage(second.state)
      && first.outs == second.outs
      && first.stopped == second.stopped
    },
    queue_name: fn(_, sender) { sender_name(sender) },
  )
}

/// What every order of a scene ends in: the link's end stage, and how many times it
/// stopped, logged an error, wrote the notice of `reason` and wrote `frame`.
type Ended {
  Ended(
    stage: Stage,
    stops: Int,
    errors: Int,
    notices_19: Int,
    frames_0594: Int,
    frames_0162: Int,
    lists_asked: Int,
  )
}

/// The 0x0162 that tells the client a play was refused, as character select makes it.
fn refusal_frame() -> Frame {
  let assert [character_select.Send(frame:), ..] =
    character_select.play_refused(account_id: AccountId(7), character_id: 42).1
    as "a refused play starts with 0x0162"
  frame
}

fn count(outs: List(Out), counted: fn(Out) -> Bool) -> Int {
  list.count(outs, counted)
}

fn ended_in(scene: Scene) -> Ended {
  let writes = fn(message_id) {
    fn(out: Out) {
      out == wrote(Frame(message_id, <<>>), connection_support.keyed())
    }
  }
  Ended(
    stage: game_link.stage(scene.state),
    stops: count(scene.outs, fn(out) { out == stop }),
    errors: count(scene.outs, fn(out) {
      case out {
        Log(level: LogError, ..) -> True
        _ -> False
      }
    }),
    notices_19: count(scene.outs, fn(out) {
      out == notice(AccountDisconnected, connection_support.keyed())
    }),
    frames_0594: count(scene.outs, writes(0x0594)),
    frames_0162: count(scene.outs, fn(out) {
      out == wrote(refusal_frame(), connection_support.keyed())
    }),
    lists_asked: count(scene.outs, fn(out) {
      case out {
        game_link.Ask(AskStore(..)) -> True
        _ -> False
      }
    }),
  )
}

/// A scene at `stage` with the mail the senders have queued, in order.
fn scene_at(stage: Stage, queued: List(Mailed)) -> Scene {
  let state = at(stage)
  let asked = case stage {
    ClaimingSession(..) -> [
      mail(
        from: ByAnswer,
        name: "Claimed",
        input: AskAnswered(step.Answer(FromSessions(Claimed))),
      ),
    ]
    _ -> []
  }
  Scene(
    state:,
    mail: list.append(queued, asked),
    taken: [],
    outs: [],
    stopped: False,
  )
}

pub fn the_links_inbox_in_every_legal_order_test() -> Nil {
  use <- owned_test.run(10_000)
  let to_select =
    mail(
      from: ByCharacter,
      name: "ToSelect",
      input: CharacterSent(link_message.ToSelect(frames: [Frame(0x0594, <<>>)])),
    )
  let refused =
    mail(
      from: ByCharacter,
      name: "Refused",
      input: CharacterSent(link_message.Refused(
        character_id: 42,
        warning: "world entry refused the play of character 42",
      )),
    )
  let ended_8 =
    mail(
      from: ByCharacter,
      name: "Ended",
      input: CharacterSent(link_message.Ended(notice: Some(LostUserServer))),
    )
  let ended_quiet =
    mail(
      from: ByCharacter,
      name: "Ended",
      input: CharacterSent(link_message.Ended(notice: None)),
    )
  let taken_over =
    mail(from: BySessions, name: "TakenOver", input: SessionsSent(TakenOver))
  let watch_ends =
    mail(
      from: BySessions,
      name: "the watch ends",
      input: WatchEnded(WatchId(1)),
    )
  let shell = fn(name, cause) {
    mail(from: ByShell, name: name, input: EndsFor(cause))
  }
  let claim_timer =
    mail(from: ByTimer, name: "the claim timer", input: TimerDue(TimerId(1)))
  let in_select = fn(ended: Ended) {
    case ended.stage {
      InCharacterSelect(..) -> True
      _ -> False
    }
  }
  // One end: it stopped once, with no error, and the stage says nothing.
  let one_stop = fn(ended: Ended) { ended.stops == 1 && ended.errors == 0 }
  let rows = [
    #(
      "ToSelect against a takeover",
      scene_at(Playing(holder()), [to_select, taken_over]),
      one_stop,
    ),
    #(
      "Refused against a takeover",
      scene_at(Playing(holder()), [refused, taken_over]),
      one_stop,
    ),
    #(
      "ToSelect against the end of the Sessions watch",
      scene_at(Playing(holder()), [to_select, watch_ends]),
      fn(ended: Ended) {
        in_select(ended)
        && ended.stops == 0
        && ended.errors == 0
        && ended.frames_0594 == 1
      },
    ),
    #(
      "ToSelect against the peer closing",
      scene_at(Playing(holder()), [
        to_select,
        shell("the peer closes", game_link.PeerClosed),
      ]),
      one_stop,
    ),
    #(
      "ToSelect against a failed socket",
      scene_at(Playing(holder()), [
        to_select,
        shell("the socket fails", game_link.SocketFailed("the socket failed")),
      ]),
      one_stop,
    ),
    #(
      "Refused against the server stopping",
      scene_at(Playing(holder()), [
        refused,
        shell(
          "the server stops",
          game_link.Stopping(deadline_ms: support.now_ms + 60_000),
        ),
      ]),
      one_stop,
    ),
    #(
      "the character's own end against a takeover",
      scene_at(Playing(holder()), [ended_8, taken_over]),
      fn(ended: Ended) { one_stop(ended) && ended.notices_19 <= 1 },
    ),
    #(
      "the character's own end against the server stopping",
      scene_at(Playing(holder()), [
        ended_8,
        shell(
          "the server stops",
          game_link.Stopping(deadline_ms: support.now_ms + 60_000),
        ),
      ]),
      one_stop,
    ),
    #(
      "ToSelect while the claim waits, against the claim timer",
      scene_at(waiting_playing(0), [to_select, claim_timer]),
      fn(ended: Ended) {
        in_select(ended)
        && ended.stops == 0
        && ended.errors == 0
        && ended.frames_0594 == 1
      },
    ),
    #(
      "Refused while the claim waits, against the claim timer",
      scene_at(waiting_playing(0), [refused, claim_timer]),
      fn(ended: Ended) {
        in_select(ended)
        && ended.errors == 0
        && ended.lists_asked == 1
        && ended.frames_0162 == 1
      },
    ),
    #(
      "the character's end while the claim waits, against the claim timer",
      scene_at(waiting_playing(0), [ended_quiet, claim_timer]),
      one_stop,
    ),
    #(
      "ToSelect while the claim is out, against Sessions' answer",
      scene_at(claiming_playing(0), [to_select]),
      fn(ended: Ended) {
        in_select(ended)
        && ended.errors == 0
        && ended.stops == 0
        && ended.frames_0594 == 1
      },
    ),
    #(
      "Refused while the claim is out, against Sessions' answer",
      scene_at(claiming_playing(0), [refused]),
      fn(ended: Ended) {
        in_select(ended)
        && ended.errors == 0
        && ended.lists_asked == 1
        && ended.frames_0162 == 1
      },
    ),
    #(
      "the character's end while the claim is out, against Sessions' answer",
      scene_at(claiming_playing(0), [ended_quiet]),
      one_stop,
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, scene, holds) = row
    let ends = order_explorer.orders(scheduler: scheduler(), scene:)
    assert ends != [] as { name <> ": the walk reaches an end" }
    list.each(ends, fn(end) {
      let ended = ended_in(end)
      assert holds(ended)
        as {
          name
          <> ": every order ends well, and this one did not: "
          <> string.inspect(#(order_explorer.outcome(taken: end.taken), ended))
        }
    })
  })
  // The walk is not vacuous: the two queues of a row are taken in both orders.
  let ends =
    order_explorer.orders(
      scheduler: scheduler(),
      scene: scene_at(Playing(holder()), [to_select, taken_over]),
    )
  assert list.length(ends) >= 2
    as "a ToSelect and a takeover are taken in more than one order"
}

// ---- the character's frames wait for the unit's first Entered (part 10a, Design 4.2, T21) ----

fn a_unit() -> unit_address.UnitAddress {
  map_support.address(number: 1)
}

fn another_unit() -> unit_address.UnitAddress {
  map_support.address(number: 2)
}

fn named(unit: unit_address.UnitAddress) -> Input {
  CharacterSent(link_message.UnitNamed(unit:))
}

fn entered(unit: unit_address.UnitAddress, frames: List(Frame)) -> Input {
  UnitSent(exchange.Entered(from: unit, frames:))
}

fn character_frames(frames: List(Frame)) -> Input {
  CharacterSent(link_message.Frames(frames:))
}

/// The link after the character named a unit and that unit entered with no frame.
fn attached_unit(state: game_link.State) -> game_link.State {
  let #(state, _) = game_link.step(state, now(), named(a_unit()))
  let #(state, _) = game_link.step(state, now(), entered(a_unit(), []))
  state
}

/// The outputs of each input, in order, of a playing link that takes them one after the other.
fn played(inputs: List(Input)) -> List(List(Out)) {
  let #(_, all) =
    list.fold(inputs, #(at(Playing(holder())), []), fn(so_far, input) {
      let #(state, all) = so_far
      let #(state, outs) = game_link.step(state, now(), input)
      #(state, list.append(all, [outs]))
    })
  all
}

fn written(frame: Frame) -> Out {
  wrote(frame, cipher_of(Playing(holder())))
}

pub fn a_character_frame_before_the_first_entered_is_written_after_it_test() -> Nil {
  use <- owned_test.run(10_000)
  let burst = Frame(0x00AD, <<1>>)
  let after_burst = Frame(0x01AC, <<2>>)
  let intent =
    intent_character.ActionSetSaved(
      save: character_intent_support.action_set_save(body: limited.body(
        ids: limited.ids_a,
        set: 0,
      )),
    )
  // #(row, inputs, the outputs of each input): the unit's first frames (0xAD first,
  // `world_entry` header) go before anything the character wrote before the unit entered.
  let rows = [
    #(
      "Frames before Entered",
      [
        named(a_unit()),
        character_frames([after_burst]),
        entered(a_unit(), [burst]),
      ],
      [[], [], [written(burst), written(after_burst)]],
    ),
    #(
      "Settled before Entered",
      [
        named(a_unit()),
        IntentTaken(intent:),
        CharacterSent(link_message.Settled(seq: 1, frames: [after_burst])),
        entered(a_unit(), [burst]),
      ],
      [
        [],
        [ToUnit(unit_message.Client(seq: 1, intent:))],
        [],
        [written(burst), written(after_burst)],
      ],
    ),
    #(
      "between a unit's end and the next Entered",
      [
        named(a_unit()),
        entered(a_unit(), [burst]),
        UnitSent(exchange.Gone(from: a_unit())),
        character_frames([after_burst]),
        named(another_unit()),
        entered(another_unit(), [burst]),
      ],
      [
        [],
        [written(burst)],
        [],
        [],
        [],
        [written(burst), written(after_burst)],
      ],
    ),
    #(
      "after Entered a character frame is written at once",
      [
        named(a_unit()),
        entered(a_unit(), [burst]),
        character_frames([after_burst]),
      ],
      [[], [written(burst)], [written(after_burst)]],
    ),
    #(
      "End drops the frames held for a unit that never entered",
      [
        named(a_unit()),
        character_frames([after_burst]),
        CharacterSent(link_message.Ended(notice: Some(LostUserServer))),
      ],
      [
        [],
        [],
        [notice(LostUserServer, cipher_of(Playing(holder()))), stop],
      ],
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, inputs, expected) = row
    assert played(inputs) == expected as name
  })
}

pub fn an_entered_from_an_address_the_character_did_not_name_is_dropped_test() -> Nil {
  use <- owned_test.run(10_000)
  let burst = Frame(0x00AD, <<1>>)
  let after_burst = Frame(0x01AC, <<2>>)
  let dropped = fn(outs: List(Out)) -> Bool {
    case outs {
      [Log(level: LogDebug, ..)] -> True
      _ -> False
    }
  }
  // Another address: dropped, and the character's frames still wait for the unit it named.
  let other =
    played([
      named(a_unit()),
      entered(another_unit(), [burst]),
      character_frames([after_burst]),
      entered(a_unit(), [burst]),
    ])
  let assert [[], dropped_entry, held, attached] = other
  assert dropped(dropped_entry) as "an Entered of another address is dropped"
  assert held == [] as "the character's frames still wait"
  assert attached == [written(burst), written(after_burst)]
    as "the named unit's Entered attaches and writes them"
  // The same address twice: the second is dropped.
  let twice =
    played([
      named(a_unit()),
      entered(a_unit(), [burst]),
      entered(a_unit(), [after_burst]),
    ])
  let assert [[], first, second] = twice
  assert first == [written(burst)]
  assert dropped(second)
    as "a second Entered of the attached address is dropped"
  // An Entered before the character named any unit is dropped too.
  let assert [unnamed] = played([entered(a_unit(), [burst])])
  assert dropped(unnamed)
    as "no unit is expected before the character names one"
}

pub fn a_message_the_unit_sends_is_taken_in_every_legal_order_with_the_hosts_own_inputs_test() -> Nil {
  use <- owned_test.run(10_000)
  // The unit is one sender (its messages keep their order), the character another, and the
  // shell and Sessions others: every interleaving of their queues is legal (Design 6.1, T1).
  // The link is named for the unit before they arrive: in the host the character names it in
  // the step that starts the unit.
  let burst = Frame(0x00AD, <<1>>)
  let wrote_later = Frame(0x0262, <<2>>)
  let character_line = Frame(0x01AC, <<3>>)
  let from_unit = fn(name, sent) {
    mail(from: ByUnit, name:, input: UnitSent(sent))
  }
  let entered_mail =
    from_unit("Entered", exchange.Entered(from: a_unit(), frames: [burst]))
  let wrote_mail =
    from_unit("Wrote", exchange.Wrote(from: a_unit(), frames: [wrote_later]))
  let gone_mail = from_unit("Gone", exchange.Gone(from: a_unit()))
  let character_frames_mail =
    mail(
      from: ByCharacter,
      name: "Frames",
      input: character_frames([character_line]),
    )
  let character_ends_mail =
    mail(
      from: ByCharacter,
      name: "Ended",
      input: CharacterSent(link_message.Ended(notice: None)),
    )
  let sessions_ends_mail =
    mail(
      from: BySessions,
      name: "the watch ends",
      input: WatchEnded(WatchId(1)),
    )
  let shell_ends_mail =
    mail(
      from: ByShell,
      name: "the peer closes",
      input: EndsFor(game_link.PeerClosed),
    )
  let named_scene = fn(queued) {
    let #(state, _) =
      game_link.step(at(Playing(holder())), now(), named(a_unit()))
    Scene(..scene_at(Playing(holder()), queued), state:)
  }
  let writes = fn(scene: Scene, frame: Frame) {
    list.count(scene.outs, fn(out) { out == written(frame) })
  }
  let position = fn(scene: Scene, frame: Frame) {
    scene.outs
    |> list.index_map(fn(out, index) { #(out, index) })
    |> list.find(fn(found) { found.0 == written(frame) })
  }
  let before = fn(scene: Scene, first: Frame, second: Frame) {
    case position(scene, first), position(scene, second) {
      Ok(one), Ok(other) -> one.1 < other.1
      _, _ -> False
    }
  }
  let rows = [
    #(
      "the unit's burst and its later frames against a frame of the character's",
      named_scene([entered_mail, wrote_mail, character_frames_mail]),
      fn(scene: Scene) {
        writes(scene, burst) == 1
        && writes(scene, wrote_later) == 1
        && writes(scene, character_line) == 1
        && before(scene, burst, wrote_later)
        && before(scene, burst, character_line)
      },
    ),
    #(
      "a unit that ends against a frame of the character's and the character's end",
      named_scene([
        entered_mail,
        gone_mail,
        character_frames_mail,
        character_ends_mail,
      ]),
      fn(scene: Scene) {
        // The character's frame is never lost, and the unit's burst, when the end did not come
        // first, goes before it.
        writes(scene, burst) <= 1
        && writes(scene, character_line) == 1
        && { writes(scene, burst) == 0 || before(scene, burst, character_line) }
        && list.contains(scene.outs, stop)
      },
    ),
    #(
      "the unit's frames against the end of the Sessions watch and the peer closing",
      named_scene([
        entered_mail,
        wrote_mail,
        sessions_ends_mail,
        shell_ends_mail,
      ]),
      fn(scene: Scene) {
        writes(scene, burst) <= 1
        && {
          writes(scene, wrote_later) == 0 || before(scene, burst, wrote_later)
        }
      },
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, scene, holds) = row
    let ends = order_explorer.orders(scheduler: scheduler(), scene:)
    assert ends != [] as { name <> ": the walk reaches an end" }
    list.each(ends, fn(end) {
      assert holds(end)
        as {
          name
          <> ": every order keeps the unit's frames in order and loses none of the character's, and this one did not: "
          <> string.inspect(#(
            order_explorer.outcome(taken: end.taken),
            end.outs,
          ))
        }
    })
  })
}

// ---- a client message told to a unit that leaves (the barrier's one unsettled intent) ----

/// The link after each input in order, from `state`.
fn after(state: game_link.State, inputs: List(Input)) -> game_link.State {
  list.fold(inputs, state, fn(state, input) {
    game_link.step(state, now(), input).0
  })
}

fn a_loot_vacuum() -> Input {
  IntentTaken(intent: intent_character.LootVacuum)
}

fn told_to_the_unit(seq seq: Int) -> List(Out) {
  [ToUnit(unit_message.Client(seq:, intent: intent_character.LootVacuum))]
}

fn gone() -> Input {
  UnitSent(exchange.Gone(from: a_unit()))
}

fn settles(seq: Int) -> Input {
  CharacterSent(link_message.Settled(seq:, frames: []))
}

pub fn a_message_told_to_a_unit_that_left_is_told_to_the_next_test() -> Nil {
  use <- owned_test.run(10_000)
  // The order of the connection in a map change: the map answers the leave, the client's next
  // message is taken and told to the unit, the unit's last message comes, the next unit is named.
  // #(row, what happens before the old unit ends, what the next unit is told as it enters, the
  // number of the last message)
  let rows = [
    #("not taken", [a_loot_vacuum()], told_to_the_unit(1), 1),
    #("taken and forwarded", [a_loot_vacuum(), IntentForwarded(seq: 1)], [], 1),
    #(
      "taken and settled",
      [a_loot_vacuum(), IntentForwarded(seq: 1), settles(1)],
      [],
      1,
    ),
    #("no message out", [], [], 0),
  ]
  list.each(rows, fn(row) {
    let #(name, before, tells, last) = row
    let link =
      after(attached_unit(at(Playing(holder()))), list.append(before, [gone()]))
    let #(link, outs) = game_link.step(link, now(), named(another_unit()))
    assert outs == [] as { name <> ": nothing is told before the unit enters" }
    let #(link, outs) = game_link.step(link, now(), entered(another_unit(), []))
    assert outs == tells as { name <> ": what the next unit is told" }
    // The next unit and the character settle what is still out; the next message is taken too.
    let link = after(link, [IntentForwarded(seq: last), settles(last)])
    assert !game_link.asking(link) as { name <> ": the client is heard again" }
    let #(_, outs) = game_link.step(link, now(), a_loot_vacuum())
    assert outs == told_to_the_unit(last + 1)
      as { name <> ": the next message goes to the unit" }
  })
}

pub fn a_message_taken_after_a_unit_left_is_the_next_units_test() -> Nil {
  use <- owned_test.run(10_000)
  // No unit is named after the last one's end: the message is told to none until one enters.
  let link = after(attached_unit(at(Playing(holder()))), [gone()])
  let #(link, outs) = game_link.step(link, now(), a_loot_vacuum())
  assert outs == [] as "no unit is there to be told"
  let link = after(link, [named(another_unit())])
  let #(_, outs) = game_link.step(link, now(), entered(another_unit(), []))
  assert outs == told_to_the_unit(1) as "the next unit is told as it enters"
}

pub fn a_message_the_character_holds_is_not_told_twice_test() -> Nil {
  use <- owned_test.run(10_000)
  // The unit forwarded the message before the leave, and the character waits on the unit to
  // apply a copy it made of it: the next unit meets the wait (`barrier.reattached`).
  let answer = Frame(0x0001, <<1>>)
  let revisions =
    copy.Revisions(
      bars: 0,
      level: 0,
      quests: 0,
      items: 0,
      gear: 0,
      path: 0,
      title: 0,
      body: 0,
      guild: 0,
      tradeskills: 0,
      achievements: 0,
      group: 0,
      pvp_flag: 0,
    )
  let #(held, revision) =
    barrier.sent(barrier: barrier.new(revisions:), kind: copy.BarsKind)
  let #(held, release) =
    barrier.intent_decided(
      barrier: held,
      seq: 1,
      waits: [barrier.Wait(kind: copy.BarsKind, revision:, before: [])],
      frames: [answer],
    )
  assert release.settled == None as "the character holds the message"

  let link =
    after(attached_unit(at(Playing(holder()))), [
      a_loot_vacuum(),
      IntentForwarded(seq: 1),
      gone(),
    ])
  let link = after(link, [named(another_unit())])
  let #(link, outs) = game_link.step(link, now(), entered(another_unit(), []))
  assert outs == [] as "the next unit is not told the message"

  let #(_, release) = barrier.reattached(barrier: held, revisions:)
  let assert Some(barrier.Settled(seq:, frames:)) = release.settled
    as "the next unit meets the character's wait"
  let #(link, outs) =
    game_link.step(
      link,
      now(),
      CharacterSent(link_message.Settled(seq:, frames:)),
    )
  assert outs == [written(answer)] as "the message is answered once"
  assert !game_link.asking(link) as "and the client is heard again"
}

pub fn a_stay_that_ends_in_character_select_drops_the_message_test() -> Nil {
  use <- owned_test.run(10_000)
  // #(row, what happens to the message before the play ends)
  let rows = [
    #("never taken by a unit that left", [a_loot_vacuum(), gone()]),
    #("with the character", [a_loot_vacuum(), IntentForwarded(seq: 1), gone()]),
  ]
  list.each(rows, fn(row) {
    let #(name, before) = row
    let link = after(attached_unit(at(Playing(holder()))), before)
    let link = after(link, [CharacterSent(link_message.ToSelect(frames: []))])
    assert !game_link.unsettled(link) as { name <> ": it ends with the stay" }
    let link = after(link, [ClientSent(play_frame(42)), named(another_unit())])
    let #(link, outs) = game_link.step(link, now(), entered(another_unit(), []))
    assert outs == [] as { name <> ": the next play's unit is not told it" }
    let #(_, outs) = game_link.step(link, now(), a_loot_vacuum())
    assert outs == told_to_the_unit(2)
      as { name <> ": the next play's message goes to its unit" }
  })
  // A join refused at a map change hands the client back to character select too.
  let refused =
    after(attached_unit(at(Playing(holder()))), [
      a_loot_vacuum(),
      gone(),
      CharacterSent(link_message.Refused(character_id: 42, warning: "refused")),
    ])
  assert !game_link.unsettled(refused) as "a refused join drops the message"
  // A connection that is ending tells no unit.
  let ending =
    after(attached_unit(at(Playing(holder()))), [
      a_loot_vacuum(),
      gone(),
      EndsFor(game_link.PeerClosed),
      named(another_unit()),
    ])
  let #(_, outs) = game_link.step(ending, now(), entered(another_unit(), []))
  assert outs == [] as "an ending connection tells the next unit nothing"
}
