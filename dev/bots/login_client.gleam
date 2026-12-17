//// A scripted client's side of the login, over TCP against the server's real
//// listeners: the STS login to the game token and the auth login that hands the
//// client to the game listener. It is written from the fact file's records
//// (`scripted_client` holds the library's requests and the SRP exchange) and
//// shared by the tests that log a player in before they play.
////
//// Every wait is for bytes the server writes or for the socket to close, never
//// a pause. A test's wait has no limit of its own: the test's deadline warns, names the
//// wait still open and the wait goes on (`socket_read.Open`). A load client gives the wait a bound,
//// and a server that does not answer within it stops the client
//// (`socket_read.Within`).

import bots/frame_reader
import bots/scripted_client.{type Reply}
import bots/socket_failure
import bots/socket_read.{type Limit}
import genesis_prime/data/message/server_hello
import genesis_prime/platform/login/rc4
import genesis_prime/platform/login/sts_xml
import genesis_prime/platform/socket/cipher
import genesis_prime/platform/socket/encrypted_frame.{AuthWrapper}
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/bit_array
import gleam/bool
import gleam/crypto
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import mug
import tools/open_wait

/// The ports the tree's three listeners opened.
pub type Ports {
  Ports(sts_port: Int, auth_port: Int, game_port: Int)
}

/// The three ports of `--ports`, STS, auth and game in that order.
pub fn read_ports(text: String) -> Result(Ports, Nil) {
  case list.map(string.split(text, ","), int.parse) {
    [Ok(sts_port), Ok(auth_port), Ok(game_port)] ->
      case list.all([sts_port, auth_port, game_port], is_port) {
        True -> Ok(Ports(sts_port:, auth_port:, game_port:))
        False -> Error(Nil)
      }
    _ -> Error(Nil)
  }
}

/// A TCP port: from 1 to 65535.
fn is_port(number: Int) -> Bool {
  number >= 1 && number <= 65_535
}

/// How long the client waits to connect to a listener on this machine, in
/// milliseconds.
const connect_ms = 5000

/// How the client connects to a listener on this machine.
fn to_listener(port: Int) -> mug.ConnectionOptions {
  mug.new("127.0.0.1", port:)
  |> mug.ip_version_preference(mug.Ipv4Only)
  |> mug.timeout(connect_ms)
}

/// Connects to the listener on `port`, or raises `socket_failure.ConnectFailed`.
pub fn connect(port: Int) -> mug.Socket {
  case mug.connect(to_listener(port)) {
    Ok(client) -> client
    Error(error) -> socket_failure.connect_failed(port:, error:)
  }
}

/// Whether a connect to the port is refused, as for a port nothing listens on.
/// A connect that the closing listener resets, which it does for a connection
/// still waiting to be accepted when its socket closes, is refused too. A
/// connect that succeeds is closed again and is not refused; any other failure
/// is no answer to the question and raises `socket_failure.ConnectFailed`.
pub fn refused(port: Int) -> Bool {
  case mug.connect(to_listener(port)) {
    Ok(client) -> {
      let _closed = mug.shutdown(client)
      False
    }
    Error(mug.ConnectFailedIpv4(mug.Econnrefused))
    | Error(mug.ConnectFailedIpv4(mug.Econnreset)) -> True
    Error(error) -> socket_failure.connect_failed(port:, error:)
  }
}

/// Writes the bytes, or raises `socket_failure.SendFailed`.
pub fn send(client client: mug.Socket, bytes bytes: BitArray) -> Nil {
  socket_failure.sent(
    mug.send(client, bytes),
    during: "a send to the login server",
  )
}

/// The two RC4 streams of an STS connection once the exchange is done: one
/// for what the client sends and one for what it receives, which the library
/// starts together from the session key.
pub type Ciphers {
  Ciphers(sending: rc4.Stream, receiving: rc4.Stream)
}

/// The client's side of an STS connection: its socket, its ciphers once the
/// exchange is done (`None` before), the next sequence number, and the limit its
/// reads wait by.
pub type StsClient {
  StsClient(
    socket: mug.Socket,
    ciphers: Option(Ciphers),
    next_sequence: Int,
    limit: Limit,
  )
}

/// What the server answered, or that it closed the connection first.
pub type Heard {
  Heard(client: StsClient, reply: Reply)
}

/// The client with both RC4 streams started from the session key, as the
/// library does once the proof is accepted.
pub fn ciphering(
  client client: StsClient,
  session_key session_key: BitArray,
) -> StsClient {
  let assert Ok(receiving) = rc4.start(session_key) as "this OTP has RC4"
  let assert Ok(sending) = rc4.start(session_key) as "this OTP has RC4"
  StsClient(..client, ciphers: Some(Ciphers(sending:, receiving:)))
}

/// Writes a request the way the library does, through RC4 once it is on, and
/// reads the reply: bytes are deciphered as they arrive, in order, until they
/// make one whole reply.
pub fn ask(
  client client: StsClient,
  protocol protocol: String,
  command command: String,
  body body: sts_xml.Node,
) -> Heard {
  let plain =
    scripted_client.request(
      sequence: Some(client.next_sequence),
      protocol:,
      command:,
      body: sts_xml.render(body),
    )
  let #(ciphers, wire) = send_through(ciphers: client.ciphers, bytes: plain)
  send(client: client.socket, bytes: wire)
  let client = StsClient(..client, ciphers:)
  let #(ciphers, reply) = read_reply(client, <<>>)
  Heard(
    client: StsClient(
      ..client,
      ciphers:,
      next_sequence: client.next_sequence + 1,
    ),
    reply:,
  )
}

/// The bytes through the sending stream when the ciphers are on, and the
/// ciphers after them; plain bytes while they are off.
pub fn send_through(
  ciphers ciphers: Option(Ciphers),
  bytes bytes: BitArray,
) -> #(Option(Ciphers), BitArray) {
  case ciphers {
    Some(Ciphers(sending:, receiving:)) -> {
      let #(sending, crypted) = rc4.crypt(sending, bytes)
      #(Some(Ciphers(sending:, receiving:)), crypted)
    }
    None -> #(None, bytes)
  }
}

/// The bytes through the receiving stream when the ciphers are on, and the
/// ciphers after them; the bytes as they are while the ciphers are off.
pub fn receive_through(
  ciphers ciphers: Option(Ciphers),
  bytes bytes: BitArray,
) -> #(Option(Ciphers), BitArray) {
  case ciphers {
    Some(Ciphers(sending:, receiving:)) -> {
      let #(receiving, plain) = rc4.crypt(receiving, bytes)
      #(Some(Ciphers(sending:, receiving:)), plain)
    }
    None -> #(None, bytes)
  }
}

/// Reads bytes, deciphering each as it arrives and in order, until they make
/// one whole reply; gives the ciphers after them and the reply.
fn read_reply(client: StsClient, have: BitArray) -> #(Option(Ciphers), Reply) {
  let waiting_for = "the server's reply to the request"
  let bytes =
    socket_failure.received(
      socket_read.receive(
        socket: client.socket,
        limit: client.limit,
        what: waiting_for,
      ),
      waiting_for:,
      limit: client.limit,
    )
  let #(ciphers, plain) = receive_through(ciphers: client.ciphers, bytes:)
  let all = <<have:bits, plain:bits>>
  let client = StsClient(..client, ciphers:)
  case scripted_client.read_reply(all) {
    Ok(reply) -> #(ciphers, reply)
    Error(Nil) -> read_reply(client, all)
  }
}

pub fn child(reply reply: Reply, name name: String) -> String {
  let assert Ok(text) = scripted_client.child_text(reply, name)
    as { "the reply has no " <> name }
  text
}

/// The reply when the server accepted the request `request`, and else raises
/// `socket_failure.Refused` for a whole reply of status 400 or more, whatever its Error
/// element holds: the library reads such a reply as an error reply
/// (StsConnLib64.MT.dll!0x1800328f0), and its Error element's code is what the client's
/// handlers act on, except that a code of -1 becomes error 4 there (0x18002de60). `during`
/// names the request and the code as the reply wrote it, or says the code is unknown (no Error
/// element with a numeric `code`). A reply whose body `scripted_client.read_reply` cannot read
/// is read as not whole yet and never reaches this function. `replies_read` is the replies of the connection already read before this one, a
/// marked guess for the frames the refusal came after: the STS connection has no frame count
/// of its own.
pub fn accepted(
  reply reply: Reply,
  request request: String,
  replies_read replies_read: Int,
) -> Reply {
  use <- bool.guard(when: reply.status < 400, return: reply)
  let code = case reply.error_code {
    Some(code) -> "Error " <> int.to_string(code)
    None -> "an error whose code is unknown"
  }
  socket_failure.fail(socket_failure.Refused(
    during: "the STS "
      <> request
      <> " request, which the server answered with status "
      <> int.to_string(reply.status)
      <> " and "
      <> code,
    frames_seen: replies_read,
  ))
}

/// Starts an STS connection with the one-way Connect the library sends first,
/// whose reads wait without a limit of their own.
pub fn sts_connect(ports: Ports) -> StsClient {
  let socket = connect(ports.sts_port)
  send(
    client: socket,
    bytes: scripted_client.request(
      sequence: None,
      protocol: "Sts",
      command: "Connect",
      body: sts_xml.render(
        sts_xml.Parent("Connect", [sts_xml.Text("ConnType", "1281")]),
      ),
    ),
  )
  StsClient(socket:, ciphers: None, next_sequence: 1, limit: socket_read.Open)
}

/// LoginStart and the SRP answer: the reply to the answer, and what the client
/// computed, for a password the client chooses. A server that refuses LoginStart or the
/// answer ends it with `socket_failure.Refused`.
pub fn srp_exchange(
  client client: StsClient,
  name name: String,
  password password: String,
  seed seed: Int,
) -> #(Heard, scripted_client.Exchange) {
  let started =
    ask(
      client: client,
      protocol: "Auth",
      command: "LoginStart",
      body: sts_xml.Parent("Request", [
        sts_xml.Text("LoginName", name),
        sts_xml.Text("NetAddress", "192.168.1.5"),
      ]),
    )
  srp_answer(started:, name:, password:, seed:)
}

/// The SRP answer to a LoginStart reply: the reply to the answer, and what the
/// client computed, for a password the client chooses.
fn srp_answer(
  started started: Heard,
  name name: String,
  password password: String,
  seed seed: Int,
) -> #(Heard, scripted_client.Exchange) {
  let assert Ok(server_key_data) =
    bit_array.base64_decode(child(
      reply: accepted(
        reply: started.reply,
        request: "LoginStart",
        replies_read: 0,
      ),
      name: "KeyData",
    ))
    as "KeyData is base64"
  let secret = crypto.hash(crypto.Sha256, <<seed:size(64)>>)
  let assert Ok(exchange) =
    scripted_client.exchange(name:, password:, secret:, server_key_data:)
    as "the server's key data is the salt and B"
  let answered =
    ask(
      client: started.client,
      protocol: "Auth",
      command: "KeyData",
      body: sts_xml.Parent("Request", [
        sts_xml.Text(
          "KeyData",
          bit_array.base64_encode(exchange.key_data, True),
        ),
      ]),
    )
  #(
    Heard(
      ..answered,
      reply: accepted(
        reply: answered.reply,
        request: "KeyData",
        replies_read: 1,
      ),
    ),
    exchange,
  )
}

/// The order in which a client writes its first two requests.
pub type StartOrder {
  /// The one-way Connect, then LoginStart.
  ConnectThenLoginStart
  /// LoginStart and then Connect in one write, as a client whose server
  /// restarted writes them (`scripted_client.reconnect_read`).
  LoginStartThenConnect
}

/// Connects to the STS listener and writes a reconnecting client's first read,
/// LoginStart then Connect in one write, and reads the reply to LoginStart.
fn reconnect_login_start(
  ports ports: Ports,
  name name: String,
  limit limit: Limit,
) -> Heard {
  let client =
    StsClient(
      socket: connect(ports.sts_port),
      ciphers: None,
      next_sequence: scripted_client.reconnect_sequence,
      limit:,
    )
  send(client: client.socket, bytes: scripted_client.reconnect_read(name:))
  let #(ciphers, reply) = read_reply(client, <<>>)
  Heard(
    client: StsClient(
      ..client,
      ciphers:,
      next_sequence: client.next_sequence + 1,
    ),
    reply:,
  )
}

/// The client's whole STS login to the game token, as the library goes, its
/// reads waiting by `limit`.
pub fn sts_login(
  ports ports: Ports,
  name name: String,
  password password: String,
  seed seed: Int,
  limit limit: Limit,
) -> scripted_client.StsLogin {
  sts_login_in_order(
    ports:,
    name:,
    password:,
    seed:,
    limit:,
    order: ConnectThenLoginStart,
  )
}

/// The same with the order the client writes its first two requests in.
pub fn sts_login_in_order(
  ports ports: Ports,
  name name: String,
  password password: String,
  seed seed: Int,
  limit limit: Limit,
  order order: StartOrder,
) -> scripted_client.StsLogin {
  let lowercase = string.lowercase(name)
  let #(answered, exchange) = case order {
    ConnectThenLoginStart ->
      srp_exchange(
        client: StsClient(..sts_connect(ports), limit:),
        name: lowercase,
        password:,
        seed:,
      )
    LoginStartThenConnect ->
      srp_answer(
        started: reconnect_login_start(ports:, name: lowercase, limit:),
        name: lowercase,
        password:,
        seed:,
      )
  }
  assert answered.reply.status == 200
    as "StsConnLib64.MT.dll!0x18002d3b0: the client accepts the server's M2"
  assert child(reply: answered.reply, name: "KeyData")
    == bit_array.base64_encode(
      <<32:size(32)-little, exchange.expected_m2:bits>>,
      True,
    )
    as "StsConnLib64.MT.dll!0x18002d3b0: M2 = SHA-256(A | M1 | K)"
  let client =
    ciphering(client: answered.client, session_key: exchange.session_key)
  let finished =
    ask(
      client: client,
      protocol: "Auth",
      command: "LoginFinish",
      body: sts_xml.Empty("Request"),
    )
  let finished_reply =
    accepted(reply: finished.reply, request: "LoginFinish", replies_read: 2)
  let user_id = child(reply: finished_reply, name: "UserId")
  assert child(reply: finished_reply, name: "AuthType") == "0"
    as "StsConnLib64.MT.dll!0x1800043d0: AuthType 0 is a finished login"
  let listed =
    ask(
      client: finished.client,
      protocol: "GameAccount",
      command: "ListMyAccounts",
      body: sts_xml.Parent("Request", [
        sts_xml.Text("UserId", user_id),
        sts_xml.Text("GameCode", "wildstar"),
      ]),
    )
  let assert Ok(game_account) = sts_xml.child(listed.reply.root, "GameAccount")
    as "exactly one GameAccount (HandleListMyAccountsResult 0x1400b36c0)"
  let assert Ok(alias) = sts_xml.child(game_account, "Alias")
    as "GameAccount has an Alias"
  let token =
    ask(
      client: listed.client,
      protocol: "Auth",
      command: "RequestGameToken",
      body: sts_xml.Parent("Request", [
        sts_xml.Text("UserId", user_id),
        sts_xml.Text("GameCode", "wildstar"),
        sts_xml.Text("AccountAlias", alias.text),
      ]),
    )
  scripted_client.StsLogin(
    user_id:,
    token: child(reply: token.reply, name: "Token"),
    name:,
  )
}

/// Reads frames from the auth connection until there are `count` of them,
/// waiting for each write by `limit`.
pub fn read_frames(
  client client: mug.Socket,
  have have: BitArray,
  count count: Int,
  limit limit: Limit,
) -> List(Frame) {
  let waiting_for =
    "the auth server to write " <> int.to_string(count) <> " frame(s)"
  socket_failure.received(
    frame_reader.read(have:, count:, next: fn() {
      socket_read.receive(socket: client, limit:, what: waiting_for)
    }),
    waiting_for:,
    limit:,
  )
}

/// Reads everything the server writes until it closes the connection, and
/// gives those bytes. A reset counts as a close. A server that never closes keeps
/// the test waiting past its deadline, which warns with this wait named.
pub fn read_until_closed(client client: mug.Socket) -> BitArray {
  open_wait.named(closing_connection, fn() {
    collect_until_closed(client:, heard: <<>>)
  })
}

/// What `read_until_closed` waits for, as the wait names it.
const closing_connection = "the server to close the connection"

fn collect_until_closed(
  client client: mug.Socket,
  heard heard: BitArray,
) -> BitArray {
  case socket_read.looking(client) {
    Ok(bytes) ->
      collect_until_closed(client:, heard: <<heard:bits, bytes:bits>>)
    Error(mug.Closed) | Error(mug.Econnreset) | Error(mug.Econnaborted) -> heard
    Error(error) ->
      socket_failure.read_failed(
        error:,
        waiting_for: closing_connection,
        limit: socket_read.Open,
      )
  }
}

/// A frame the auth server sent in its 0x76 wrapper, as the client reads it:
/// opened under the base key. Every auth frame but the hello and the pong
/// travels so, so a frame that is not a 0x76 fails here.
pub fn in_the_auth_wrapper(sent: Frame) -> Frame {
  let assert True = sent.message_id == encrypted_frame.message_id(AuthWrapper)
    as {
      "the auth server sent message "
      <> int.to_string(sent.message_id)
      <> " bare; the client reads it only inside 0x76"
    }
  let assert Ok(inner) = encrypted_frame.unwrap(sent, cipher.base())
    as "the client reads 0x76 under the base key"
  inner
}

/// Connects to the auth listener, reads the hello and sends the login request
/// of an STS login with the given build, its reads waiting by `limit`.
pub fn auth_login(
  ports ports: Ports,
  login login: scripted_client.StsLogin,
  build build: Int,
  limit limit: Limit,
) -> mug.Socket {
  let socket = connect(ports.auth_port)
  let assert [hello] = read_frames(client: socket, have: <<>>, count: 1, limit:)
    as "the auth server did not greet the client"
  assert hello.message_id == 0x0003
    as "opcode.0x3: the server's hello is message 3"
  let assert Ok(decoded) = server_hello.decode(hello.body)
    as "the hello decodes"
  assert decoded.build == 16_042 && decoded.message_table_checksum == 0x097998A0
    as "CheckAuthServerVersion 0x140037b70: the client checks build 16042 and checksum 0x097998A0"
  let assert Ok(request_bytes) =
    frame.encode(
      scripted_client.login_request_frame(login:, build:).message_id,
      scripted_client.login_request_frame(login:, build:).body,
    )
    as "the request frame encodes"
  send(client: socket, bytes: request_bytes)
  socket
}
