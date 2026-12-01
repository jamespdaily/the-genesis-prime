//// A value wider than its field is refused when the message is encoded,
//// whichever message it is in (issue test 3). The client's own writers mask a
//// wide value to the field's low bits (vector.0x140336380.fields `(0xFF, 4)`
//// -> `0f`, and vector.opcode.0x3.body, where a 5-bit field given 0x3F writes
//// the same bytes as 0x1F), so a value that does not fit is a mistake the
//// server would otherwise hide. The widths are each field's in the schema.

import genesis_prime/data/message/bit_stream.{Endpoint}
import genesis_prime/data/message/client_wrapper.{ClientWrapper}
import genesis_prime/data/message/enter_world.{EnterWorld}
import genesis_prime/data/message/game_hello_reply.{GameHelloReply}
import genesis_prime/data/message/game_server_handoff.{GameServerHandoff}
import genesis_prime/data/message/login_accepted.{LoginAccepted}
import genesis_prime/data/message/login_request.{LoginRequest}
import genesis_prime/data/message/movement_send_interval.{MovementSendInterval}
import genesis_prime/data/message/ping.{Ping}
import genesis_prime/data/message/pong
import genesis_prime/data/message/realm_entry.{RealmEntry}
import genesis_prime/data/message/realm_handoff.{RealmHandoff}
import genesis_prime/data/message/realm_list.{RealmList}
import genesis_prime/data/message/server_hello.{ServerHello}
import genesis_prime/data/message/text_group.{TextGroup}
import genesis_prime/data/message/world_message.{WorldMessage}
import gleam/list
import support/message_support
import tools/owned_test

pub fn a_server_hello_field_wider_than_5_bits_is_refused_test() -> Nil {
  use <- owned_test.run(5000)
  let hello =
    ServerHello(
      build: 16_042,
      realm_id: 0,
      unread_3: 0,
      unread_4: 0,
      unread_5: 0,
      unread_6: 0,
      unread_7: 0x1F,
      message_table_checksum: 0x097998A0,
      unread_9: 0,
      unread_10: 0,
      unread_11: 0,
    )
  assert server_hello.encode(ServerHello(..hello, unread_7: 0x20))
    == Error(bit_stream.ValueDoesNotFit("unread_7", 5, 0x20))
    as "vector.opcode.0x3.body: the 5-bit field holds up to 0x1F"
  assert server_hello.encode(ServerHello(..hello, build: 0x1_0000_0000))
    == Error(bit_stream.ValueDoesNotFit("build", 32, 0x1_0000_0000))
    as "ReadMessage0003Body 0x1400a9140: the build is 32 bits"
  assert server_hello.encode(ServerHello(..hello, unread_10: -1))
    == Error(bit_stream.ValueDoesNotFit("unread_10", 64, -1))
    as "the client's fields are unsigned"
}

pub fn a_login_request_with_a_wide_value_or_a_wrong_sized_key_is_refused_test() -> Nil {
  use <- owned_test.run(5000)
  let assert Ok(request) =
    login_request.decode(message_support.hex(
      "aa3e0000 0102030405060708 0400 4a00 6900 6d00 0000 101112131415161718191a1b1c1d1e1f 202122232425262728292a2b2c2d2e2f 41000000 42000000 43000000 44000000 02 6100 04 6200 6300 00 51000000 52000000 53000000 54000000 55000000 60000000 02 6400 71000000 72000000 73000000 74000000 75000000 81000000 82000000 83000000 84000000 99000000",
    ))
    as "vector.opcode.0x592.body decodes"
  assert login_request.encode(
      LoginRequest(..request, realm_data_center_id: 0x1_0000_0000),
    )
    == Error(bit_stream.ValueDoesNotFit(
      "realm_data_center_id",
      32,
      0x1_0000_0000,
    ))
    as "WriteMessage0592Body 0x14007dd40 writes the data center id in 32 bits"
  assert login_request.encode(
      LoginRequest(..request, files_digest: 0x1_0000_0000_0000_0000),
    )
    == Error(bit_stream.ValueDoesNotFit(
      "files_digest",
      64,
      0x1_0000_0000_0000_0000,
    ))
    as "the digest is 64 bits"
  assert login_request.encode(LoginRequest(..request, user_id: <<1, 2, 3>>))
    == Error(bit_stream.WrongByteCount("user_id", 16, 3))
    as "WriteGuid 0x1400a8780: a GUID is 16 bytes"
}

pub fn a_login_accepted_value_wider_than_32_bits_is_refused_test() -> Nil {
  use <- owned_test.run(5000)
  assert login_accepted.encode(LoginAccepted(
      disconnected_for_lag: 0x1_0000_0000,
    ))
    == Error(bit_stream.ValueDoesNotFit(
      "disconnected_for_lag",
      32,
      0x1_0000_0000,
    ))
    as "ReadMessage0591Body 0x14007ab50: one 32-bit value"
}

pub fn a_game_server_handoff_with_a_wide_value_or_port_is_refused_test() -> Nil {
  use <- owned_test.run(5000)
  let handoff =
    GameServerHandoff(
      game_server: Endpoint(address: 0x7F000001, port: 24_000),
      session_key: message_support.session_key(),
      account_id: 0,
      realm_name: "Nexus",
      realm_flags: 0,
      realm_pvp_type: 3,
      realm_note_text_id: 0x1ABCDE,
    )
  assert game_server_handoff.encode(
      GameServerHandoff(..handoff, realm_pvp_type: 4),
    )
    == Error(bit_stream.ValueDoesNotFit("realm_pvp_type", 2, 4))
    as "ReadMessage03DBBody 0x14007d6a0: a 2-bit value"
  assert game_server_handoff.encode(
      GameServerHandoff(..handoff, realm_note_text_id: 0x200000),
    )
    == Error(bit_stream.ValueDoesNotFit("realm_note_text_id", 21, 0x200000))
    as "ReadMessage03DBBody 0x14007d6a0: a 21-bit value"
  assert game_server_handoff.encode(
      GameServerHandoff(
        ..handoff,
        game_server: Endpoint(address: 0x7F000001, port: 65_536),
      ),
    )
    == Error(bit_stream.ValueDoesNotFit("game_server", 16, 65_536))
    as "ReadIpv4Endpoint 0x1400a8980: the port is 16 bits"
  assert game_server_handoff.encode(
      GameServerHandoff(
        ..handoff,
        game_server: Endpoint(address: 0x1_0000_0000, port: 1),
      ),
    )
    == Error(bit_stream.ValueDoesNotFit("game_server", 32, 0x1_0000_0000))
    as "ReadIpv4Endpoint 0x1400a8980: the address is 32 bits"
}

pub fn a_game_hello_reply_with_a_wide_value_is_refused_test() -> Nil {
  use <- owned_test.run(5000)
  let reply =
    GameHelloReply(
      account_id: 0xA1B2C3D4,
      session_key: message_support.session_key(),
      zero: 0,
      account_name: "jim",
      three: 3,
    )
  assert game_hello_reply.encode(
      GameHelloReply(..reply, zero: 0x1_0000_0000_0000_0000),
    )
    == Error(bit_stream.ValueDoesNotFit("zero", 64, 0x1_0000_0000_0000_0000))
    as "WriteMessage058FBody 0x14007e320: a 64-bit value"
  assert game_hello_reply.encode(GameHelloReply(..reply, session_key: <<>>))
    == Error(bit_stream.WrongByteCount("session_key", 16, 0))
    as "opcode.0x58f: the session key is 16 bytes"
}

pub fn an_enter_world_value_wider_than_15_bits_is_refused_test() -> Nil {
  use <- owned_test.run(5000)
  let world =
    EnterWorld(
      world_id: 0x1234,
      position_x: 0,
      position_y: 0,
      position_z: 0,
      unread_5: 0,
      unread_6: 0,
    )
  assert enter_world.encode(EnterWorld(..world, world_id: 0x8000))
    == Error(bit_stream.ValueDoesNotFit("world_id", 15, 0x8000))
    as "ReadMessage00ADBody 0x14007e9e0: a 15-bit value, the World id (opcode.0xad)"
  assert enter_world.encode(EnterWorld(..world, position_z: 0x1_0000_0000))
    == Error(bit_stream.ValueDoesNotFit("position_z", 32, 0x1_0000_0000))
    as "ReadFloat 0x14006c1c0: a float is 32 bits"
}

pub fn a_realm_list_with_a_wide_entry_value_or_too_many_texts_is_refused_test() -> Nil {
  use <- owned_test.run(5000)
  let entry =
    RealmEntry(
      realm_id: 7,
      name: "bc",
      note_text_id: 0,
      flags: 0,
      pvp_type: 2,
      status: 5,
      population: 3,
      field_8: 0,
      field_9: message_support.hex("a0a1a2a3a4a5a6a7a8a9aaabacadaeaf"),
      unread_10: 0x3FFF,
      count: 0,
      last_played: "",
      field_13: 0,
      unread_14: 0,
      unread_15: 0,
      unread_16: 0,
      unread_17: 0,
    )
  let list_of = fn(entry) {
    RealmList(field_1: 0, realms: [entry], text_groups: [])
  }
  assert realm_list.encode(list_of(RealmEntry(..entry, pvp_type: 4)))
    == Error(bit_stream.ValueDoesNotFit("pvp_type", 2, 4))
    as "ReadRealmListEntry 0x1400ac130: PvP type is 2 bits"
  assert realm_list.encode(list_of(RealmEntry(..entry, status: 8)))
    == Error(bit_stream.ValueDoesNotFit("status", 3, 8))
    as "ReadRealmListEntry 0x1400ac130: status is 3 bits"
  assert realm_list.encode(list_of(RealmEntry(..entry, unread_10: 0x4000)))
    == Error(bit_stream.ValueDoesNotFit("unread_10", 14, 0x4000))
    as "ReadRealmListEntry 0x1400ac130: a 14-bit value"
  assert realm_list.encode(list_of(RealmEntry(..entry, field_9: <<1>>)))
    == Error(bit_stream.WrongByteCount("field_9", 16, 1))
    as "ReadRealmListEntry 0x1400ac130: 16 raw bytes"
  let too_many =
    RealmList(field_1: 0, realms: [], text_groups: [
      TextGroup(field_1: 0, texts: list.repeat("a", 256)),
    ])
  assert realm_list.encode(too_many)
    == Error(bit_stream.ValueDoesNotFit("texts", 8, 256))
    as "ReadRealmListTextGroup 0x1400ac590: the text count is 8 bits"
}

pub fn a_realm_handoff_with_a_wide_value_is_refused_test() -> Nil {
  use <- owned_test.run(5000)
  let handoff =
    RealmHandoff(
      unread_1: 0x99,
      session_key: message_support.session_key(),
      realm_server: Endpoint(address: 0x7F000001, port: 24_001),
      unread_4: 1,
      realm_name: "Nexus",
      field_6: 0x1234,
      field_7: 2,
      field_8: 0x0BCDEF,
    )
  assert realm_handoff.encode(RealmHandoff(..handoff, unread_4: 2))
    == Error(bit_stream.ValueDoesNotFit("unread_4", 1, 2))
    as "ReadMessage07A1Body 0x1400a2110: a 1-bit flag"
  assert realm_handoff.encode(RealmHandoff(..handoff, field_8: 0x200000))
    == Error(bit_stream.ValueDoesNotFit("field_8", 21, 0x200000))
    as "ReadMessage07A1Body 0x1400a2110: a 21-bit value"
}

pub fn a_movement_send_interval_with_a_wide_value_is_refused_test() -> Nil {
  use <- owned_test.run(5000)
  let interval =
    MovementSendInterval(
      world_difficulty: 3,
      world_prime_level: 0,
      world_flags: 0xAB,
      interval_milliseconds: 500,
    )
  assert movement_send_interval.encode(
      MovementSendInterval(..interval, world_difficulty: 4),
    )
    == Error(bit_stream.ValueDoesNotFit("world_difficulty", 2, 4))
    as "ReadMessage00F1Body 0x1400a37d0: a 2-bit value first"
  assert movement_send_interval.encode(
      MovementSendInterval(..interval, world_flags: 0x100),
    )
    == Error(bit_stream.ValueDoesNotFit("world_flags", 8, 0x100))
    as "ReadMessage00F1Body 0x1400a37d0: an 8-bit value third"
}

pub fn a_wrapper_whose_inner_frame_length_is_not_its_size_is_refused_test() -> Nil {
  use <- owned_test.run(5000)
  assert client_wrapper.encode(
      ClientWrapper(inner_frame: message_support.hex("09 00 00 00 03 89")),
    )
    == Error(bit_stream.InnerFrameDisagrees("inner_frame"))
    as "WriteWholeFrameBody 0x140079f30 copies from the frame to the end its first dword gives"
  assert world_message.encode(WorldMessage(
      send_kind: 0x20,
      inner_frame: message_support.hex("06 00 00 00 e0 07"),
    ))
    == Error(bit_stream.ValueDoesNotFit("send_kind", 5, 0x20))
    as "WriteMessage038CBody 0x14007e1c0 writes the value in 5 bits"
  assert world_message.encode(WorldMessage(
      send_kind: 3,
      inner_frame: message_support.hex("09 00 00 00 e0 07"),
    ))
    == Error(bit_stream.InnerFrameDisagrees("inner_frame"))
    as "WriteMessage038CBody 0x14007e1c0 copies the inner frame by its length"
}

pub fn a_ping_number_of_20_or_more_is_refused_in_both_directions_test() -> Nil {
  use <- owned_test.run(5000)
  assert ping.encode(Ping(sequence_number: 20))
    == Error(bit_stream.ValueAtOrAboveLimit("sequence_number", 20, 20))
    as "opcode.0x0: a ping's number is 0 to 19 (SendNetworkPings takes it mod 20), so 20 is not one the server writes"
  assert ping.decode(<<20>>)
    == Error(bit_stream.UnexpectedValue("sequence_number", 20))
    as "opcode.0x0: the client never sends 20, so a ping with it does not decode"
  assert ping.decode(<<19>>) == Ok(Ping(sequence_number: 19))
    as "opcode.0x0: 19 is the largest number a ping holds"
  assert pong.decode(<<20>>) == Ok(pong.Pong(sequence_number: 20))
    as "opcode.0x1: the client's pong handler ignores a number of 20 or more, so a pong with one is accepted"
}
