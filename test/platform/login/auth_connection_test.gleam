//// The auth login's rule (`genesis_prime/platform/login/auth_connection`), run as the
//// pure function it is: inputs in, new state and effects out, with the
//// client's login request built by `scripted_client`. Expected values come
//// from these places.
//// - The hello: build 16042 and message table checksum 0x097998A0, which the
////   client checks (CheckAuthServerVersion 0x140037b70), the realm's id, and
////   0 in every field the client never reads (opcode.0x3).
//// - 0x592 and its UserId, game token and build (opcode.0x592); 0x591, whose
////   one value is not disconnected-for-lag when 0 (opcode.0x591); 0x3db, whose
////   fields are the game server's address, the session key, the account id,
////   the realm's name, flags, PvP type (0 is PvE) and note text id (0 is no
////   note) (opcode.0x3db).
//// - 0x63d reasons: 16 "Invalid Login Token", 19 "Client version does not
////   match the game server version", 12 "NCSoft login service finish
////   timeout" (opcode.0x63d).
//// - The ping and its pong, bare, with the same number (opcode.0x0 and
////   opcode.0x1: 07 00 00 00 00 00 n and 07 00 00 00 01 00 n).
//// - The random bytes: block n = HMAC-SHA256(key: seed, data: n as 64 bits
////   big-endian); the session key is the first 16 bytes of block 0.
//// - The rule's doc comment, as approved on the login card.

import bots/frame_reader
import bots/game_client
import bots/login_client
import bots/scripted_client.{StsLogin}
import genesis_prime/data/message/bit_stream.{Endpoint}
import genesis_prime/data/message/game_server_handoff.{GameServerHandoff}
import genesis_prime/data/message/login_accepted.{LoginAccepted}
import genesis_prime/data/message/login_refused
import genesis_prime/data/message/login_request.{LoginRequest}
import genesis_prime/data/message/server_hello.{ServerHello}
import genesis_prime/platform/hand_off.{
  AlreadyHeld, GameToken, Holder, Kept, NoHolder, Put, SessionKey, Take, Taken,
}
import genesis_prime/platform/login/auth_connection.{Settings}
import genesis_prime/platform/login/guid
import genesis_prime/platform/socket/cipher
import genesis_prime/platform/socket/exchange.{AskHandOff, FromHandOff} as _
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{
  type ConnectionEvent, type ConnectionStep, type Event, type Outcome,
  ConnectionId, EndedBeforeAnswer, LogError, LogWarning, NoAnswerInTime,
  NotRunning, StoppedWaiting,
}
import genesis_prime/platform/store/store.{AccountId}
import genesis_prime/unit/exchange.{type Answer, type Request}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import support/connection_rule_support as support
import support/login_settings_support
import tools/coverage/sent_message
import tools/owned_test
import unitest

fn settings(planted planted: Option(Frame)) -> auth_connection.Settings {
  Settings(..login_settings_support.auth_settings(), planted:)
}

fn holder() -> hand_off.Holder {
  Holder(
    account_id: AccountId(7),
    login_name: "jim",
    game_account_id: support.guid_of(1),
  )
}

fn token() -> guid.Guid {
  support.guid_of(17)
}

fn feed(
  state: auth_connection.State,
  event: Event(ConnectionEvent(Nil, Answer)),
) -> #(auth_connection.State, ConnectionStep(Request)) {
  auth_connection.step(state, support.input(event))
}

/// A connection the server has accepted with this seed and these settings;
/// the step is the hello.
fn accepted(
  seed seed: BitArray,
  settings settings: auth_connection.Settings,
) -> #(auth_connection.State, ConnectionStep(Request)) {
  feed(
    auth_connection.new(settings),
    step.OwnEvent(step.Accepted(ConnectionId(1), support.peer, seed, 1)),
  )
}

fn connected(seed seed: BitArray) -> auth_connection.State {
  accepted(seed:, settings: settings(planted: None)).0
}

/// The bytes of the client's login request for a UserId and a build, in its
/// 0x244 wrapper under the base key.
fn login_request(user_id user_id: guid.Guid, build build: Int) -> BitArray {
  login_request_with_word(user_id:, build:, unset_word: 0)
}

/// The bytes of a login request whose fourth 32-bit value, the client's global
/// no code writes, is `unset_word`.
fn login_request_with_word(
  user_id user_id: guid.Guid,
  build build: Int,
  unset_word unset_word: Int,
) -> BitArray {
  let request =
    scripted_client.login_request_of(
      login: StsLogin(
        user_id: guid.to_text(user_id),
        token: guid.to_text(token()),
        name: "jim",
      ),
      build:,
    )
  let outer =
    scripted_client.framed_login_request(
      request: LoginRequest(..request, unset_word:),
    )
  let assert Ok(bytes) = frame.encode(outer.message_id, outer.body)
    as "the request frame encodes"
  bytes
}

fn read(
  state: auth_connection.State,
  bytes: BitArray,
) -> #(auth_connection.State, ConnectionStep(Request)) {
  feed(state, step.OwnEvent(step.Read(bytes)))
}

fn answer(
  state state: auth_connection.State,
  taken taken: ConnectionStep(Request),
  outcome outcome: Outcome(Answer),
) -> #(auth_connection.State, ConnectionStep(Request)) {
  let assert Some(ask) = support.asked(taken) as "the step ends in an ask"
  feed(state, step.OwnEvent(step.Answered(ask: ask.ask, outcome:)))
}

/// Every frame the step writes, as the client reads it: each must be in a
/// 0x76 wrapper, which is opened under the base key.
fn heard(taken: ConnectionStep(Request)) -> List(Frame) {
  list.map(support.written_frames(taken), login_client.in_the_auth_wrapper)
}

/// The one refusal the step writes, whole, with the connection ended.
fn refusal(taken: ConnectionStep(Request)) -> login_refused.LoginRefused {
  let assert [Frame(message_id: 0x063D, body:)] = heard(taken)
    as "one 0x63d in its wrapper"
  let assert Ok(refused) = login_refused.decode(body) as "0x63d decodes"
  assert support.stops(taken) as "a refusal ends the connection"
  refused
}

/// The connection after a login request for a UserId and a build, with its
/// Take ask.
fn asking_as(
  seed seed: BitArray,
  user_id user_id: guid.Guid,
  build build: Int,
) -> #(auth_connection.State, ConnectionStep(Request)) {
  read(connected(seed:), login_request(user_id:, build:))
}

/// The connection after a login request for the holder's UserId and the
/// build the client is, with its Take ask.
fn asking(
  seed seed: BitArray,
) -> #(auth_connection.State, ConnectionStep(Request)) {
  asking_as(seed:, user_id: holder().game_account_id, build: 16_042)
}

/// The connection after the hand-off gave the holder for the token, with the
/// ask to keep the session key.
fn token_taken(
  seed seed: BitArray,
) -> #(auth_connection.State, ConnectionStep(Request)) {
  let #(state, taken) = asking(seed:)
  answer(
    state:,
    taken:,
    outcome: step.Answer(FromHandOff(Taken(holder: holder()))),
  )
}

// ---- the tests, in the order of the card's list ----

pub fn on_connect_the_server_sends_the_hello_with_build_16042_the_checksum_and_the_realm_id_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(_, taken) =
    accepted(seed: support.seed(first: 1), settings: settings(planted: None))
  let assert [Frame(message_id: 0x0003, body:)] = support.written_frames(taken)
    as "one bare frame, message 3, and nothing else"
  let assert [written] = support.writes(taken)
  let assert Ok(#([bare], <<>>)) = frame_reader.decode(written)
  assert bare.message_id == 0x0003 as "the hello travels bare, not in 0x76"
  let assert Ok(hello) = server_hello.decode(body) as "opcode.0x3: the hello"
  assert hello
    == ServerHello(
      build: 16_042,
      realm_id: 1,
      unread_3: 0,
      unread_4: 0,
      unread_5: 0,
      unread_6: 0,
      unread_7: 0,
      message_table_checksum: 0x097998A0,
      unread_9: 0,
      unread_10: 0,
      unread_11: 0,
    )
    as "CheckAuthServerVersion 0x140037b70: build 16042 and checksum 0x097998A0; the realm's id; every field the client never reads is 0 (opcode.0x3)"
  // A planted frame follows the hello in the wrapper, and only when set.
  let planted = Frame(message_id: 0x0914, body: <<>>)
  let #(_, taken) =
    accepted(
      seed: support.seed(first: 1),
      settings: settings(planted: Some(planted)),
    )
  let assert [first, second] = support.written_frames(taken)
    as "the hello, then the planted frame"
  assert first.message_id == 0x0003
  assert login_client.in_the_auth_wrapper(second) == planted
    as "the planted frame arrives in the 0x76 wrapper, as the client reads it"
  let assert [_, wrapped] = support.writes(taken)
  let assert Ok(#([outer], <<>>)) = frame_reader.decode(wrapped)
  assert outer.message_id == 0x0076 as "it travels in 0x76"
}

pub fn a_login_request_with_a_live_game_token_gets_0x591_then_0x3db_with_a_session_key_the_hand_off_keeps_test() -> Nil {
  use <- owned_test.run(10_000)
  let seed = support.seed(first: 1)
  let #(state, taken) = asking(seed:)
  let assert Some(ask) = support.asked(taken) as "the token is taken"
  assert ask.request == AskHandOff(Take(GameToken(token: token())))
    as "the game token the client showed"
  assert ask.deadline_ms == support.now_ms + 5000
  assert support.writes(taken) == [] as "nothing is written before the answer"
  let #(state, taken) =
    answer(
      state:,
      taken:,
      outcome: step.Answer(FromHandOff(Taken(holder: holder()))),
    )
  let assert Ok(session_key) =
    guid.from_wire(support.sixteen(seed:, counter: 0))
  let assert Some(ask) = support.asked(taken) as "the session key is kept"
  assert ask.request
    == AskHandOff(Put(
      key: SessionKey(key: session_key),
      holder: holder(),
      lifetime_ms: 60_000,
    ))
    as "the seed's first draw, kept for the account for the settings' lifetime"
  assert support.writes(taken) == []
  let #(_, taken) =
    answer(state:, taken:, outcome: step.Answer(FromHandOff(Kept)))
  let assert [accepted, handoff] = heard(taken) as "0x591, then 0x3db"
  assert accepted.message_id == 0x0591 && handoff.message_id == 0x03DB
  assert login_accepted.decode(accepted.body)
    == Ok(LoginAccepted(disconnected_for_lag: 0))
    as "opcode.0x591: not disconnected for lag"
  assert game_server_handoff.decode(handoff.body)
    == Ok(GameServerHandoff(
      game_server: Endpoint(address: 0x7F000001, port: 24_000),
      session_key: guid.to_wire(session_key),
      account_id: 7,
      realm_name: "Nexus",
      realm_flags: 0,
      realm_pvp_type: 0,
      realm_note_text_id: 0,
    ))
    as "opcode.0x3db: the game server's address, the session key, the account's id, the realm's name, flags 0, PvE and no note"
  assert !support.stops(taken) as "the client goes on to the game server"
}

pub fn a_token_never_kept_already_taken_or_expired_gets_0x63d_reason_16_and_the_connection_ends_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, taken) = asking(seed: support.seed(first: 1))
  let #(_, taken) =
    answer(state:, taken:, outcome: step.Answer(FromHandOff(NoHolder)))
  let refused = refusal(taken)
  assert refused.reason == 16 && refused.value == 0
    as "opcode.0x63d: 16 is 'Invalid Login Token'"
  assert support.asked(taken) == None
    as "no session key is made for a refused login"
}

pub fn a_user_id_other_than_the_tokens_account_gets_0x63d_reason_16_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, taken) =
    asking_as(
      seed: support.seed(first: 1),
      user_id: support.guid_of(33),
      build: 16_042,
    )
  let #(_, taken) =
    answer(
      state:,
      taken:,
      outcome: step.Answer(FromHandOff(Taken(holder: holder()))),
    )
  assert refusal(taken).reason == 16
    as "the UserId the client showed is not the token's account: opcode.0x63d 16"
  assert support.asked(taken) == None as "no session key is made"
}

pub fn a_build_other_than_16042_gets_0x63d_reason_19_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(_, taken) =
    asking_as(
      seed: support.seed(first: 1),
      user_id: holder().game_account_id,
      build: 16_043,
    )
  assert refusal(taken).reason == 19
    as "opcode.0x63d: 19 is 'Client version does not match the game server version'"
  assert support.asked(taken) == None
    as "the token is not taken for a client of another build"
}

pub fn a_login_request_with_a_word_no_client_writes_ends_the_connection_test() -> Nil {
  use <- owned_test.run(10_000)
  // `opcode.0x592.unset_word`: the word is a global no client code writes, 0
  // in every recorded login.
  list.each([1, 0xFFFF_FFFF], fn(word) {
    let #(_, taken) =
      read(
        connected(seed: support.seed(first: 1)),
        login_request_with_word(
          user_id: holder().game_account_id,
          build: 16_042,
          unset_word: word,
        ),
      )
    let assert [line] = support.logs_of(step: taken, level: LogError)
      as "one error line says the client sent a value it never writes"
    assert support.says(line, "0x0592")
      && support.says(line, int.to_string(word))
    assert support.writes(taken) == []
      as "a client that writes such a word is no client: it is told nothing"
    assert support.asked(taken) == None as "the token is not taken"
    assert support.stops(taken)
  })
  // The build is checked first: a client of another build is told to update.
  let #(_, taken) =
    read(
      connected(seed: support.seed(first: 1)),
      login_request_with_word(
        user_id: holder().game_account_id,
        build: 16_041,
        unset_word: 1,
      ),
    )
  assert refusal(taken).reason == 19
    as "opcode.0x63d: 19, whatever its word, because the word's evidence is of build 16042"
}

pub fn a_hand_off_that_does_not_answer_gets_0x63d_reason_12_and_a_warning_log_test() -> Nil {
  use <- owned_test.run(10_000)
  let outcomes = [
    NoAnswerInTime,
    NotRunning,
    EndedBeforeAnswer,
    StoppedWaiting,
  ]
  list.each(outcomes, fn(outcome) {
    // At the Take.
    let #(state, taken) = asking(seed: support.seed(first: 1))
    let #(_, taken) = answer(state:, taken:, outcome:)
    assert refusal(taken).reason == 12
      as "opcode.0x63d: 12 is 'NCSoft login service finish timeout'"
    let assert [line] = support.logs_of(step: taken, level: LogWarning)
      as "the failure is the server's: a warning"
    assert line.about.connection == Some(ConnectionId(1))
      && line.about.peer == Some(support.peer)
    // At the Put of the session key.
    let #(state, taken) = token_taken(seed: support.seed(first: 1))
    let #(_, taken) = answer(state:, taken:, outcome:)
    assert refusal(taken).reason == 12
    assert list.length(support.logs_of(step: taken, level: LogWarning)) == 1
  })
  // A session key that is already held is the server's failure too.
  let #(state, taken) = token_taken(seed: support.seed(first: 1))
  let #(_, taken) =
    answer(state:, taken:, outcome: step.Answer(FromHandOff(AlreadyHeld)))
  assert refusal(taken).reason == 12
}

pub fn a_ping_gets_its_pong_test() -> Nil {
  use <- owned_test.run(10_000)
  let state = connected(seed: support.seed(first: 1))
  let #(state, taken) = read(state, support.ping(9))
  assert support.writes(taken) == [<<7, 0, 0, 0, 1, 0, 9>>]
    as "opcode.0x1: the pong carries the ping's number, bare"
  assert !support.stops(taken)
  // After the hand-off too.
  let #(state, taken) =
    read(state, login_request(user_id: holder().game_account_id, build: 16_042))
  let #(state, taken) =
    answer(
      state:,
      taken:,
      outcome: step.Answer(FromHandOff(Taken(holder: holder()))),
    )
  let #(state, _taken) =
    answer(state:, taken:, outcome: step.Answer(FromHandOff(Kept)))
  let #(_, taken) = read(state, support.ping(3))
  assert support.writes(taken) == [<<7, 0, 0, 0, 1, 0, 3>>]
    as "the client's pings go on while it moves to the game server"
}

pub fn a_frame_one_byte_over_131070_ends_the_connection_with_an_error_and_writes_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  // The length field counts the whole frame, little-endian: 131,070 is fe ff
  // 01 00 and 131,071 ff ff 01 00 (MessageSizeLimit 0x140335ec0).
  let state = connected(seed: support.seed(first: 1))
  let #(_, taken) = read(state, <<0xFE, 0xFF, 0x01, 0x00, 0, 0>>)
  assert !support.stops(taken)
    as "a frame of 131,070 bytes is the biggest the client's reader takes, so the connection waits for the rest"
  let #(_, taken) = read(state, <<0xFF, 0xFF, 0x01, 0x00, 0, 0>>)
  assert support.stops(taken)
  assert list.length(support.logs_of(step: taken, level: LogError)) == 1
  assert support.writes(taken) == []
    as "a client whose frame the client's own reader would refuse is told nothing"
}

pub fn bytes_past_the_hold_limit_while_the_hand_off_is_asked_end_the_connection_with_an_error_and_nothing_written_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, taken) =
    read(
      connected(seed: support.seed(first: 1)),
      login_request(user_id: holder().game_account_id, build: 16_042),
    )
  assert option.is_some(support.asked(taken)) as "the hand-off is asked"
  let #(state, taken) = read(state, <<0:size(support.held_limit * 8)>>)
  assert !support.stops(taken)
    as "bytes up to the limit are kept for after the answer"
  let #(_, taken) = read(state, <<0>>)
  assert support.stops(taken)
    as "one byte past the limit is more than a whole frame and a read can hold"
  assert list.length(support.logs_of(step: taken, level: LogError)) == 1
  assert support.writes(taken) == []
}

pub fn a_full_burst_of_frames_is_taken_and_one_more_in_the_same_millisecond_ends_the_connection_with_a_warning_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _) =
    accepted(
      seed: support.seed(first: 1),
      settings: Settings(
        ..settings(planted: None),
        rate: support.bucket(burst: 3, per_second: 1),
      ),
    )
  let #(state, taken) = read(state, support.pings(count: 3))
  assert support.writes(taken)
    == [support.pong(0), support.pong(1), support.pong(2)]
    as "a full bucket of 3 frames, each answered"
  assert !support.stops(taken)
  let #(_, taken) = read(state, support.ping(3))
  assert support.stops(taken)
  assert support.writes(taken) == []
  let assert [line] = support.logs_of(step: taken, level: LogWarning)
  assert support.says(line:, words: "faster")
}

pub fn the_session_key_comes_from_the_connections_seed_only_test() -> Nil {
  use <- owned_test.run(10_000)
  let session_key_for = fn(seed) {
    let #(_, taken) = token_taken(seed:)
    let assert Some(ask) = support.asked(taken)
    let assert AskHandOff(Put(key: SessionKey(key:), ..)) = ask.request
    key
  }
  let first = session_key_for(support.seed(first: 1))
  assert first == session_key_for(support.seed(first: 1))
    as "the same seed gives the same session key"
  assert first != session_key_for(support.seed(first: 40))
    as "two seeds give different session keys"
}

pub fn the_auth_rule_names_the_client_messages_it_takes_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("registry")
  assert auth_connection.taken_message_ids() == [0x0592]
    as "opcode.0x592: the login request is the one message the auth rule takes"
}

pub fn the_auth_rule_takes_exactly_the_ids_it_names_and_logs_every_other_client_id_as_unhandled_test() -> Nil {
  use <- owned_test.run(60_000)
  let state = connected(seed: support.seed(first: 1))
  let named = auth_connection.taken_message_ids()
  list.each(sent_message.all(), fn(id) {
    let #(_, taken) =
      read(
        state,
        game_client.client_bytes(
          message_id: id,
          body: <<>>,
          cipher: cipher.base(),
        ),
      )
    let logged_unhandled =
      support.unhandled_ids(taken) == [Some(#("unhandled", id))]
    assert logged_unhandled == !list.contains(named, id)
      as {
        "id "
        <> int.to_string(id)
        <> ": logged as unhandled exactly when the rule's list does not name it"
      }
  })
}
