//// The random roll messages against bytes packed by hand from the client's layouts: the
//// request 0x071B and the result 0x071C (`opcode.0x71b`, `opcode.0x71c`). Both lay out as
//// the writer 0x1400a2a60 writes them and the reader 0x1400a35a0 reads them: a realm of 14
//// bits, a character id of 64 bits, then a minimum, a maximum and a result of 32 bits each
//// (174 bits, 22 bytes). Each vector was packed by a script that follows the bit stream's
//// rule, the least significant bit of the first byte first, field by field, and shares no
//// code with the codec. The bytes decode to the values, the values encode back to them,
//// every shorter run of the bytes ends inside a field, and a random value of each field
//// width goes through the codec and back.

import genesis_prime/data/message/random_roll_request.{RandomRollRequest}
import genesis_prime/data/message/random_roll_result.{RandomRollResult}
import gleam/list
import qcheck
import support/message_support
import tools/owned_test

pub fn the_message_numbers_are_the_clients_test() -> Nil {
  use <- owned_test.run(5000)
  assert random_roll_request.message_id == 0x071B
    as "opcode.0x71b: the request is message 0x71b"
  assert random_roll_result.message_id == 0x071C
    as "opcode.0x71c: the result is message 0x71c"
}

/// The vectors: each the bytes, then the values they hold in field order.
fn vectors() -> List(#(String, BitArray, #(Int, Int, Int, Int, Int))) {
  [
    #(
      "the bytes the client sends for the slash command with no argument",
      message_support.hex(
        "00 00 00 00 00 00 00 00 00 40 00 00 00 00 19 00 00 00 00 00 00 00",
      ),
      #(0, 0, 1, 100, 0),
    ),
    #(
      "every field with a distinct value",
      message_support.hex(
        "01 c0 7b f3 6a e2 59 d1 48 40 00 00 00 00 19 00 00 40 0e 00 00 00",
      ),
      #(1, 0x0123456789ABCDEF, 1, 100, 57),
    ),
    #(
      "the realm and the id full, the minimum 0, the maximum 1,000,000, the result full",
      message_support.hex(
        "ff ff ff ff ff ff ff ff ff 3f 00 00 00 00 90 d0 03 c0 ff ff ff 3f",
      ),
      #(0x3FFF, 0xFFFFFFFFFFFFFFFF, 0, 1_000_000, 0xFFFFFFFF),
    ),
  ]
}

pub fn roll_codec_round_trips_and_matches_client_reader_test() -> Nil {
  use <- owned_test.run(20_000)
  list.each(vectors(), fn(vector) {
    let #(name, body, #(realm, character_id, min, max, result)) = vector
    message_support.assert_codec(
      name: "opcode.0x71b, " <> name,
      body:,
      value: RandomRollRequest(realm:, character_id:, min:, max:, result:),
      encode: random_roll_request.encode,
      decode: random_roll_request.decode,
    )
    message_support.assert_codec(
      name: "opcode.0x71c, " <> name,
      body:,
      value: RandomRollResult(realm:, character_id:, min:, max:, result:),
      encode: random_roll_result.encode,
      decode: random_roll_result.decode,
    )
  })
  use #(realm, character_id, min, max, result) <- qcheck.given(qcheck.tuple5(
    message_support.unsigned_of(14),
    message_support.unsigned_of(64),
    message_support.unsigned_of(32),
    message_support.unsigned_of(32),
    message_support.unsigned_of(32),
  ))
  let request = RandomRollRequest(realm:, character_id:, min:, max:, result:)
  assert random_roll_request.encode(request)
    |> message_support.result_decode(random_roll_request.decode)
    == Ok(request)
    as "a request goes through the codec and back"
  let answer = RandomRollResult(realm:, character_id:, min:, max:, result:)
  assert random_roll_result.encode(answer)
    |> message_support.result_decode(random_roll_result.decode)
    == Ok(answer)
    as "a result goes through the codec and back"
}
