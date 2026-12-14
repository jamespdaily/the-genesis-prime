//// The daily login window's messages. Expected values come from these places.
//// - 0x96E, game server to client (`opcode.0x96e`, reader `0x140080810`, stores and timer
////   `0x140005540`): five 32-bit words (login days total, the second day count, the last day
////   already rewarded, a fourth word no reader was found for, milliseconds until the next day),
////   a 32-bit float (days until the next premium lockbox key), then 3 bits of key status. That is
////   195 bits, 25 bytes. `message_support.packed` lays the widths of the client's code in its
////   order, so the bytes owe nothing to the codec under test.
//// - 0x970, game server to client (`opcode.0x970`, reader `0x14007a040`): the operation then the
////   result, two 32-bit words.
//// - 0x78F, client to game server (`opcode.0x78f`): an empty body.

import genesis_prime/data/message/account_operation_result.{
  AccountOperationResult,
}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/daily_login_rewards_request.{
  DailyLoginRewardsRequest,
}
import genesis_prime/data/message/daily_login_update.{DailyLoginUpdate}
import gleam/bit_array
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/string
import qcheck
import simplifile
import support/message_support
import tools/message_schema
import tools/owned_test

const schema_path = "src/genesis_prime/data/message/schema.toml"

const largest_32_bit_value = 4_294_967_295

/// 1.5 as the 32 bits of an IEEE float.
const one_and_a_half_bits = 0x3FC00000

fn float_bits(value: Float) -> Int {
  let assert <<bits:size(32)-little>> = <<value:float-size(32)-little>>
  bits
}

pub fn daily_login_update_encodes_client_layout_test() -> Nil {
  use <- owned_test.run(10_000)
  let body =
    message_support.packed([
      #(32, 3),
      #(32, 2),
      #(32, 1),
      #(32, 0),
      #(32, 12_800_000),
      #(32, one_and_a_half_bits),
      #(3, 5),
    ])
  assert bit_array.byte_size(body) == 25
    as "the body is 195 bits, padded to 25 bytes"
  message_support.assert_codec(
    name: "0x96E (opcode.0x96e)",
    body:,
    value: DailyLoginUpdate(
      login_days_total: 3,
      field_2: 2,
      last_rewarded_day: 1,
      field_4: 0,
      ms_until_next_day: 12_800_000,
      days_until_next_key: one_and_a_half_bits,
      key_status: 5,
    ),
    encode: daily_login_update.encode,
    decode: daily_login_update.decode,
  )
  assert daily_login_update.message_id == 0x096E
}

pub fn daily_login_update_roundtrips_test() -> Nil {
  use <- owned_test.run(60_000)
  let word = fn() { qcheck.bounded_int(from: 0, to: largest_32_bit_value) }
  // Eighths are exact in a 32-bit float, so the value reads back as written.
  let eighths = qcheck.bounded_int(from: 0, to: 4096)
  use #(#(total, second, last, fourth), #(ms, eighth, status)) <- qcheck.given(
    qcheck.tuple2(
      qcheck.tuple4(word(), word(), word(), word()),
      qcheck.tuple3(word(), eighths, qcheck.bounded_int(from: 0, to: 7)),
    ),
  )
  let days = int.to_float(eighth) /. 8.0
  message_support.assert_codec(
    name: "0x96E over any words, any exact float and any key status",
    body: message_support.packed([
      #(32, total),
      #(32, second),
      #(32, last),
      #(32, fourth),
      #(32, ms),
      #(32, float_bits(days)),
      #(3, status),
    ]),
    value: DailyLoginUpdate(
      login_days_total: total,
      field_2: second,
      last_rewarded_day: last,
      field_4: fourth,
      ms_until_next_day: ms,
      days_until_next_key: float_bits(days),
      key_status: status,
    ),
    encode: daily_login_update.encode,
    decode: daily_login_update.decode,
  )
}

pub fn account_operation_result_encodes_operation_then_result_test() -> Nil {
  use <- owned_test.run(10_000)
  // Operation 16 (RequestDailyLoginRewards) with result 13 (AlreadyClaimed), then operation 17
  // (RequestPremiumLockboxKey) with result 27 (AlreadyClaimedMultiRedeem).
  list.each([#(16, 13), #(17, 27), #(16, 0), #(16, 1)], fn(pair) {
    let #(operation, result) = pair
    message_support.assert_codec(
      name: "0x970 (opcode.0x970)",
      body: message_support.packed([#(32, operation), #(32, result)]),
      value: AccountOperationResult(operation:, result:),
      encode: account_operation_result.encode,
      decode: account_operation_result.decode,
    )
  })
  assert account_operation_result.message_id == 0x0970
}

pub fn daily_login_rewards_request_has_empty_body_test() -> Nil {
  use <- owned_test.run(10_000)
  // The writer is WriteEmptyBody (`opcode.0x78f`): the value is bare and writes no byte.
  message_support.assert_codec(
    name: "0x78F with its empty body",
    body: <<>>,
    value: DailyLoginRewardsRequest,
    encode: daily_login_rewards_request.encode,
    decode: daily_login_rewards_request.decode,
  )
  assert daily_login_rewards_request.decode(<<0>>)
    == Error(bit_stream.TrailingBytes(1))
    as "one byte after the empty body is refused"
  assert daily_login_rewards_request.message_id == 0x078F
}

pub fn update_fields_with_an_open_question_are_marked_test() -> Nil {
  use <- owned_test.run(10_000)
  let assert Ok(text) = simplifile.read(schema_path)
    as "the schema is committed"
  let assert Ok(schema) = message_schema.parse(text) as "the schema parses"
  let assert [message] =
    list.filter(schema.messages, fn(message) { message.id == 0x096E })
    as "the schema holds 0x96E once"
  assert list.map(message.fields, fn(field) { field.name })
    == [
      "login_days_total",
      "field_2",
      "last_rewarded_day",
      "field_4",
      "ms_until_next_day",
      "days_until_next_key",
      "key_status",
    ]
    as "the fields are the client's reader's, in its order"
  let assert [_, second, _, fourth, ..] = message.fields
  let assert Some(second_question) = second.open
    as "field [1] is marked open: what the second count stands for"
  assert string.contains(second_question, "consecutive")
    as "field [1]'s question names the streak the server writes"
  let assert Some(second_safe) = second.safe_by
    as "field [1] names the fact that shows the value is safe"
  assert string.contains(second_safe, "0x1404a1750")
    as "field [1] is safe because its only reader is the type 287 prerequisite check"
  let assert Some(_) = fourth.open as "field [3] is marked open: no reader"
  let assert Some(fourth_safe) = fourth.safe_by
    as "field [3] names the fact that shows the value is safe"
  assert string.contains(fourth_safe, "0x140005540.unread_fourth_value")
    as "field [3] is safe because the client stores it and never reads it"
}
