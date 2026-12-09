//// A scripted NC platform client for the login flow tests: the requests the
//// library writes, the replies it reads and its side of the SRP exchange,
//// written from the fact file's records (StsConnLib64.MT.dll!0x180022cb0,
//// 0x180023290, 0x180023550, 0x180029470 for the text; 0x18002d4e0 and
//// 0x18002d3b0 for the exchange) and not from the server's code, so a login
//// run against the server is checked by a second reading of the records. It
//// shares only the group's constants, the number bytes, the session-key
//// derivation and the RC4 stream with the server, each tested against the
//// library's own vectors.

import bots/frame_reader
import genesis_prime/data/message/login_request.{type LoginRequest, LoginRequest}
import genesis_prime/platform/login/guid
import genesis_prime/platform/login/srp
import genesis_prime/platform/login/sts_xml.{type Element}
import genesis_prime/platform/socket/cipher
import genesis_prime/platform/socket/encrypted_frame.{ClientWrapper}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import gleam/bit_array
import gleam/bool
import gleam/crypto
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import xmlm

/// The bytes of a request as the library writes it.
pub fn request(
  sequence sequence: Option(Int),
  protocol protocol: String,
  command command: String,
  body body: String,
) -> BitArray {
  request_with_headers(sequence:, protocol:, command:, body:, headers: [])
}

/// The same with more headers after `l`, each written as `name:value`, as the
/// library's LoginStart on a reconnect carries a `p` header.
fn request_with_headers(
  sequence sequence: Option(Int),
  protocol protocol: String,
  command command: String,
  body body: String,
  headers headers: List(#(String, String)),
) -> BitArray {
  let length = bit_array.byte_size(<<body:utf8>>)
  let sequence_header = case sequence {
    Some(number) -> "s:" <> int.to_string(number) <> "\r\n"
    None -> ""
  }
  let more_headers =
    list.map(headers, fn(header) { header.0 <> ":" <> header.1 <> "\r\n" })
    |> string.concat
  <<
    "POST /":utf8,
    protocol:utf8,
    "/":utf8,
    command:utf8,
    " STS/1.0\r\n":utf8,
    sequence_header:utf8,
    "l:":utf8,
    int.to_string(length):utf8,
    "\r\n":utf8,
    more_headers:utf8,
    "\r\n":utf8,
    body:utf8,
  >>
}

/// The sequence the library's LoginStart carries on a reconnect: its numbers
/// go on from the login the stopped server was running.
pub const reconnect_sequence = 30

/// What a client whose server restarted writes in its first read after the
/// reconnect, as the recorded retries show it: LoginStart for the name, with
/// its `p` header, and then the one-way Connect, in one read. Everything but
/// the name is as recorded.
pub fn reconnect_read(name name: String) -> BitArray {
  let login_start =
    request_with_headers(
      sequence: Some(reconnect_sequence),
      protocol: "Auth",
      command: "LoginStart",
      body: sts_xml.render(
        sts_xml.Parent("Request", [
          sts_xml.Text("LoginName", name),
          sts_xml.Text("NetAddress", "100.88.52.85"),
        ]),
      ),
      headers: [#("p", "*100.88.52.85 0 1 0 816635237")],
    )
  let connect =
    request(
      sequence: None,
      protocol: "Sts",
      command: "Connect",
      body: sts_xml.render(
        sts_xml.Parent("Connect", [
          sts_xml.Text("ConnType", "400"),
          sts_xml.Text("Address", "100.88.52.85"),
          sts_xml.Text("ProductType", "0"),
          sts_xml.Text("AppIndex", "1"),
          sts_xml.Text("Epoch", "816635237"),
          sts_xml.Text("Program", "902"),
          sts_xml.Text("Build", "1001"),
          sts_xml.Text("Process", "16596"),
        ]),
      ),
    )
  <<login_start:bits, connect:bits>>
}

/// A reply the library reads: its status, the sequence it answers, its root element and, when
/// the root is an Error element with a numeric `code` attribute, that code (the library reads
/// the attributes of an Error element and `sts_xml.Element` keeps none).
pub type Reply {
  Reply(status: Int, sequence: Int, root: Element, error_code: Option(Int))
}

/// The reply in the bytes: `STS/1.0 <code> <text>`, the `s` header with R, the
/// `l` header, a blank line and the body (StsConnLib64.MT.dll!0x180024dd0,
/// 0x1800277f0).
pub fn read_reply(bytes: BitArray) -> Result(Reply, Nil) {
  use text <- result.try(bit_array.to_string(bytes))
  use #(head, body) <- result.try(string.split_once(text, "\r\n\r\n"))
  case string.split(head, "\r\n") {
    [status_line, sequence_line, length_line] -> {
      use status <- result.try(status_of(status_line))
      use sequence <- result.try(sequence_of(sequence_line))
      use length <- result.try(length_of(length_line))
      use <- bool.guard(
        when: bit_array.byte_size(<<body:utf8>>) != length,
        return: Error(Nil),
      )
      use root <- result.try(
        sts_xml.parse(<<body:utf8>>) |> result.replace_error(Nil),
      )
      use error_code <- result.map(error_code_of(root:, body:))
      Reply(status:, sequence:, root:, error_code:)
    }
    _ -> Error(Nil)
  }
}

/// The `code` of an error reply's root element, named Error with a numeric `code`
/// attribute (StsConnLib64.MT.dll!0x18002de60); nothing for any other root. A body the reader
/// cannot read is `Error(Nil)`.
fn error_code_of(
  root root: Element,
  body body: String,
) -> Result(Option(Int), Nil) {
  use <- bool.guard(when: root.name != "Error", return: Ok(None))
  xmlm.from_string(body)
  |> xmlm.with_namespace_callback(fn(prefix) { Some(prefix) })
  |> xmlm.document_tree(code_of_tag, fn(_text) { None })
  |> result.map(fn(parsed) {
    let #(_dtd, code, _input) = parsed
    code
  })
  |> result.replace_error(Nil)
}

/// The code an element's tag names when it is the Error element; the document tree's
/// root is the one element that matters, so what lies in it is left.
fn code_of_tag(tag: xmlm.Tag, _contents: List(Option(Int))) -> Option(Int) {
  list.find_map(tag.attributes, fn(attribute) {
    case attribute.name.local {
      "code" -> int.parse(attribute.value)
      _ -> Error(Nil)
    }
  })
  |> option.from_result
}

fn status_of(line: String) -> Result(Int, Nil) {
  case string.split(line, " ") {
    ["STS/1.0", code, ..] -> int.parse(code)
    _ -> Error(Nil)
  }
}

fn sequence_of(line: String) -> Result(Int, Nil) {
  use <- bool.guard(
    when: !{ string.starts_with(line, "s:") && string.ends_with(line, "R") },
    return: Error(Nil),
  )
  int.parse(string.slice(line, 2, string.length(line) - 3))
}

fn length_of(line: String) -> Result(Int, Nil) {
  use <- bool.guard(when: !string.starts_with(line, "l:"), return: Error(Nil))
  int.parse(string.drop_start(line, 2))
}

/// The text of a named child of a reply's root.
pub fn child_text(
  reply reply: Reply,
  name name: String,
) -> Result(String, Nil) {
  sts_xml.child(reply.root, name) |> result.map(fn(found) { found.text })
}

/// What the client computes in the SRP exchange once it has the server's first
/// key data: its key data to send, the session key and the M2 it expects.
pub type Exchange {
  Exchange(key_data: BitArray, session_key: BitArray, expected_m2: BitArray)
}

@external(erlang, "genesis_prime_login_ffi", "mod_pow")
fn mod_pow(base: Int, exponent: Int, modulus: Int) -> Int

fn hash(parts: List(BitArray)) -> BitArray {
  crypto.hash(crypto.Sha256, bit_array.concat(parts))
}

fn number_from(bytes: BitArray) -> Int {
  let bits = bit_array.bit_size(bytes)
  let assert <<number:size(bits)-little>> = bytes as "whole bytes"
  number
}

/// A digest as the library reads it: eight 4-byte groups, the first the most
/// significant, each a little-endian word (StsConnLib64.MT.dll!0x18002d0f0).
fn digest_number(digest: BitArray) -> Int {
  digest_words(digest, 0)
}

fn digest_words(digest: BitArray, built: Int) -> Int {
  case digest {
    <<word:size(32)-little, rest:bytes>> ->
      digest_words(rest, built * 4_294_967_296 + word)
    _ -> built
  }
}

/// The client's side of the exchange for a name and password, with `secret` the
/// 32 random bytes of its value a, answering the server's key data
/// (StsConnLib64.MT.dll!0x18002d4e0).
pub fn exchange(
  name name: String,
  password password: String,
  secret secret: BitArray,
  server_key_data server_key_data: BitArray,
) -> Result(Exchange, Nil) {
  case server_key_data {
    <<
      salt_length:size(32)-little,
      salt:bytes-size(salt_length),
      server_length:size(32)-little,
      server_bytes:bytes-size(server_length),
    >> -> {
      let prime = srp.group_prime()
      let multiplier = srp.multiplier()
      let private_a = number_from(secret)
      let server_value = number_from(server_bytes)
      let client_value = mod_pow(2, private_a, prime)
      let client_bytes = srp.number_bytes(client_value)
      let scrambler =
        digest_number(hash([client_bytes, srp.number_bytes(server_value)]))
      let password_hash = hash([<<name:utf8>>, <<":":utf8>>, <<password:utf8>>])
      let private_x =
        digest_number(
          hash([srp.number_bytes(number_from(salt)), password_hash]),
        )
      let base =
        { server_value - multiplier * mod_pow(2, private_x, prime) % prime }
        |> add_until_not_negative(prime)
      let shared =
        mod_pow(base, { private_a + scrambler * private_x } % prime, prime)
      let key = srp.session_key(srp.number_bytes(shared))
      let proof =
        hash([
          xor(hash([srp.number_bytes(prime)]), hash([srp.number_bytes(2)])),
          hash([<<name:utf8>>]),
          srp.number_bytes(number_from(salt)),
          client_bytes,
          srp.number_bytes(server_value),
          key,
        ])
      Ok(Exchange(
        key_data: <<
          { bit_array.byte_size(client_bytes) }:size(32)-little,
          client_bytes:bits,
          32:size(32)-little,
          proof:bits,
        >>,
        session_key: key,
        expected_m2: hash([client_bytes, proof, key]),
      ))
    }
    _ -> Error(Nil)
  }
}

fn add_until_not_negative(value: Int, prime: Int) -> Int {
  use <- bool.guard(when: value >= 0, return: value)
  add_until_not_negative(value + prime, prime)
}

fn xor(left: BitArray, right: BitArray) -> BitArray {
  case left, right {
    <<first, left_rest:bytes>>, <<second, right_rest:bytes>> -> <<
      int.bitwise_exclusive_or(first, second),
      xor(left_rest, right_rest):bits,
    >>
    _, _ -> <<>>
  }
}

/// What a completed STS login gives the client: the UserId and the game token
/// as their texts.
pub type StsLogin {
  StsLogin(user_id: String, token: String, name: String)
}

/// The client's side of the auth connection for an STS login: the login
/// request the client writes, with its UserId and its game token parsed from
/// their texts as UuidFromStringA does, in a 0x244 wrapper under the base key.
pub fn login_request_frame(login login: StsLogin, build build: Int) -> Frame {
  framed_login_request(request: login_request_of(login:, build:))
}

/// The login request the client writes for an STS login.
pub fn login_request_of(
  login login: StsLogin,
  build build: Int,
) -> LoginRequest {
  let assert Ok(user_id) = guid.from_text(login.user_id)
    as "the UserId is a GUID text"
  let assert Ok(token) = guid.from_text(login.token)
    as "the token is a GUID text"
  LoginRequest(
    build:,
    files_digest: 0x0807060504030201,
    account_name: login.name,
    user_id: guid.to_wire(user_id),
    game_token: guid.to_wire(token),
    client_address: 0,
    language: 0,
    premium_system: 0,
    unset_word: 0,
    processor_manufacturer: "a",
    processor_name: "bc",
    processor_description: "",
    processor_family: 0,
    processor_level: 0,
    processor_revision: 0,
    processor_clock_speed: 0,
    processor_core_count: 0,
    memory_mebibytes: 0,
    video_adapter_description: "d",
    video_adapter_vendor_id: 0,
    video_adapter_device_id: 0,
    video_adapter_subsystem_id: 0,
    video_adapter_revision: 0,
    video_adapter_memory_mebibytes: 0,
    processor_architecture: 0,
    windows_version: 0,
    service_pack: 0,
    os_flags: 0,
    realm_data_center_id: 0,
  )
}

/// A login request in a 0x244 wrapper under the base key.
pub fn framed_login_request(request request: LoginRequest) -> Frame {
  let assert Ok(body) = login_request.encode(request) as "the request encodes"
  let assert Ok(base) = cipher.new(cipher.base_key) as "the base key"
  let assert Ok(bytes) =
    encrypted_frame.wrap(ClientWrapper, Frame(0x0592, body), base)
    as "the frame wraps"
  let assert Ok(#([outer], <<>>)) = frame_reader.decode(bytes) as "one frame"
  outer
}
