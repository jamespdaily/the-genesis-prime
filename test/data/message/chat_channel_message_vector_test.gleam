//// The custom chat channel messages. The bodies of the server's messages are ones the client's
//// own reader took whole (`client_oracle.py check`), so each row is what the client accepts for
//// those values; the client's requests are round-tripped over any values of their fields.

import genesis_prime/data/message/chat_channel_action
import genesis_prime/data/message/chat_channel_action_taken.{
  ChatChannelActionTaken,
}
import genesis_prime/data/message/chat_channel_flags.{ChatChannelFlags}
import genesis_prime/data/message/chat_channel_join_failed.{
  ChatChannelJoinFailed,
}
import genesis_prime/data/message/chat_channel_join_request.{
  ChatChannelJoinRequest,
}
import genesis_prime/data/message/chat_channel_joined.{ChatChannelJoined}
import genesis_prime/data/message/chat_channel_leave_request.{
  ChatChannelLeaveRequest,
}
import genesis_prime/data/message/chat_channel_left.{ChatChannelLeft}
import genesis_prime/data/message/chat_channel_list_request.{
  ChatChannelListRequest,
}
import genesis_prime/data/message/chat_channel_members.{ChatChannelMembers}
import genesis_prime/data/message/chat_channel_result
import qcheck
import support/message_support
import tools/owned_test

pub fn channel_messages_encode_to_the_bytes_the_client_accepts_test() -> Nil {
  use <- owned_test.run(5000)
  message_support.assert_codec(
    name: "0x1bc: Custom (18), id 77, 'Prime', flags 1, command number 3",
    body: message_support.hex(
      "12 40 13 00 00 00 00 00 00 80 02 14 80 1c 40 1a 40 1b 40 19 00 00 00 00 40 00 00 00 c0 00 00 00 00",
    ),
    value: ChatChannelJoined(
      channel_type: 18,
      channel_id: 77,
      name: "Prime",
      unread_4: 0,
      flags: 1,
      command_number: 3,
    ),
    encode: chat_channel_joined.encode,
    decode: chat_channel_joined.decode,
  )
  message_support.assert_codec(
    name: "0x1bb: Custom, 'Prime', result 12 AlreadyMember",
    body: message_support.hex("12 80 02 14 80 1c 40 1a 40 1b 40 19 00 03"),
    value: ChatChannelJoinFailed(
      channel_type: 18,
      name: "Prime",
      result: chat_channel_result.AlreadyMember,
    ),
    encode: chat_channel_join_failed.encode,
    decode: chat_channel_join_failed.decode,
  )
  message_support.assert_codec(
    name: "0x1bf: Custom, id 77, reason 0",
    body: message_support.hex("12 40 13 00 00 00 00 00 00 00"),
    value: ChatChannelLeft(channel_type: 18, channel_id: 77, reason: 0),
    encode: chat_channel_left.encode,
    decode: chat_channel_left.decode,
  )
  message_support.assert_codec(
    name: "0x1c0: Custom, id 77, 'Aa Bb' flags 1 and 'Cc Dd' flags 0",
    body: message_support.hex(
      "12 40 13 00 00 00 00 00 00 80 00 00 00 80 42 10 40 18 00 08 80 10 80 18 80 c2 10 c0 18 00 08 00 11 00 19 40 00 00 00 00 00 00 00 00",
    ),
    value: ChatChannelMembers(
      channel_type: 18,
      channel_id: 77,
      names: ["Aa Bb", "Cc Dd"],
      member_flags: [1, 0],
      trailing_bit: 0,
    ),
    encode: chat_channel_members.encode,
    decode: chat_channel_members.decode,
  )
  message_support.assert_codec(
    name: "0x1b5: Custom, id 77, 'Aa Bb' passed ownership to 'Cc Dd'",
    body: message_support.hex(
      "12 40 13 00 00 00 00 00 00 80 42 10 40 18 00 08 80 10 80 18 80 c2 10 c0 18 00 08 00 11 00 19 40 00",
    ),
    value: ChatChannelActionTaken(
      channel_type: 18,
      channel_id: 77,
      actor_name: "Aa Bb",
      acted_on_name: "Cc Dd",
      action: chat_channel_action.PassOwner,
    ),
    encode: chat_channel_action_taken.encode,
    decode: chat_channel_action_taken.decode,
  )
  message_support.assert_codec(
    name: "0x1b7: Custom, id 77, flags 1",
    body: message_support.hex("12 40 13 00 00 00 00 00 00 40 00 00 00 00"),
    value: ChatChannelFlags(channel_type: 18, channel_id: 77, flags: 1),
    encode: chat_channel_flags.encode,
    decode: chat_channel_flags.decode,
  )
}

pub fn channel_requests_round_trip_test() -> Nil {
  use <- owned_test.run(60_000)
  let text = qcheck.string_from(qcheck.alphanumeric_ascii_codepoint())
  let type_ = message_support.unsigned_of(14)
  use #(channel_type, name, password, number, channel_id) <- qcheck.given(
    qcheck.tuple5(
      type_,
      text,
      text,
      message_support.unsigned_of(32),
      message_support.unsigned_of(64),
    ),
  )
  let join =
    ChatChannelJoinRequest(
      channel_type:,
      name:,
      password:,
      command_number: number,
    )
  assert message_support.result_decode(
      chat_channel_join_request.encode(join),
      chat_channel_join_request.decode,
    )
    == Ok(join)
    as "0x1ba over any type, name, password and number"
  let leave = ChatChannelLeaveRequest(channel_type:, channel_id:)
  let members = ChatChannelListRequest(channel_type:, channel_id:)
  assert message_support.result_decode(
      chat_channel_leave_request.encode(leave),
      chat_channel_leave_request.decode,
    )
    == Ok(leave)
    as "0x1be over any type and id"
  assert message_support.result_decode(
      chat_channel_list_request.encode(members),
      chat_channel_list_request.decode,
    )
    == Ok(members)
    as "0x1d2 over any type and id"
}
