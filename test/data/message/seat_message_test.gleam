//// The chair messages against bytes packed by hand from the client's layouts: the sit request
//// 0x014E (writer 0x14007aea0, `opcode.0x14e`: a unit id of 32 bits and one flag bit, 33 bits,
//// 5 bytes), the seat set 0x08CF (reader 0x14007ea30, `opcode.0x8cf`: two unit ids of 32 bits and
//// one wait bit, 65 bits, 9 bytes) and the emote message 0x037E (writer 0x140087270,
//// `opcode.0x37e`: an emote of 14 bits, a seed and a target unit of 32 bits each, and two bits,
//// 80 bits, 10 bytes). Each vector was packed by a script that follows the bit stream's rule,
//// the least significant bit of the first byte first, field by field, and shares no code with
//// the codec. The bytes decode to the values, the values encode back to them, and every
//// shorter run of the bytes ends inside a field.

import genesis_prime/data/message/chair_sit_request.{ChairSitRequest}
import genesis_prime/data/message/emote_request.{EmoteRequest}
import genesis_prime/data/message/unit_seat_set.{UnitSeatSet}
import gleam/list
import support/message_support
import tools/owned_test

pub fn message_0x14e_codec_matches_client_writer_test() -> Nil {
  use <- owned_test.run(20_000)
  assert chair_sit_request.message_id == 0x014E
    as "opcode.0x14e: the sit request is message 0x14e"
  list.each(
    [
      #("unit 7, flag bit 0", "07 00 00 00 00", #(7, 0)),
      #(
        "every bit of the unit id and the flag bit set",
        "ff ff ff ff 01",
        #(0xFFFFFFFF, 1),
      ),
      #("the unit id's bytes in order", "04 03 02 01 00", #(0x01020304, 0)),
    ],
    fn(vector) {
      let #(name, bytes, #(chair_unit_id, always_zero)) = vector
      message_support.assert_codec(
        name: "opcode.0x14e, " <> name,
        body: message_support.hex(bytes),
        value: ChairSitRequest(chair_unit_id:, always_zero:),
        encode: chair_sit_request.encode,
        decode: chair_sit_request.decode,
      )
    },
  )
}

pub fn message_0x8cf_codec_matches_client_reader_test() -> Nil {
  use <- owned_test.run(20_000)
  assert unit_seat_set.message_id == 0x08CF
    as "opcode.0x8cf: the seat set is message 0x8cf"
  list.each(
    [
      #(
        "unit 1 in the chair of unit 2 with the wait bit, the bytes the client's reader accepts",
        "01 00 00 00 02 00 00 00 01",
        #(1, 2, 1),
      ),
      #(
        "unit 1 stands up, no wait bit",
        "01 00 00 00 00 00 00 00 00",
        #(1, 0, 0),
      ),
      #(
        "every bit set",
        "ff ff ff ff ff ff ff ff 01",
        #(0xFFFFFFFF, 0xFFFFFFFF, 1),
      ),
      #(
        "the tests' player 4001 in a chair, no wait bit",
        "a1 0f 00 00 10 9d 00 00 00",
        #(0x0FA1, 0x9D10, 0),
      ),
    ],
    fn(vector) {
      let #(name, bytes, #(unit_id, chair_unit_id, wait_for_unit)) = vector
      message_support.assert_codec(
        name: "opcode.0x8cf, " <> name,
        body: message_support.hex(bytes),
        value: UnitSeatSet(unit_id:, chair_unit_id:, wait_for_unit:),
        encode: unit_seat_set.encode,
        decode: unit_seat_set.decode,
      )
    },
  )
}

pub fn message_0x37e_codec_matches_client_writer_test() -> Nil {
  use <- owned_test.run(20_000)
  assert emote_request.message_id == 0x037E
    as "opcode.0x37e: the emote message is message 0x37e"
  list.each(
    [
      #(
        "every field 0, what ends an emote",
        "00 00 00 00 00 00 00 00 00 00",
        EmoteRequest(
          emote_id: 0,
          seed: 0,
          target_unit_id: 0,
          has_target: 0,
          silent: 0,
        ),
      ),
      #(
        "the sit emote 366 with seed 5, silent, as SetUnitSeat sends it",
        "6e 41 01 00 00 00 00 00 00 80",
        EmoteRequest(
          emote_id: 366,
          seed: 5,
          target_unit_id: 0,
          has_target: 0,
          silent: 1,
        ),
      ),
      #(
        "emote 16 of the sit and stand toggle",
        "10 00 00 00 00 00 00 00 00 00",
        EmoteRequest(
          emote_id: 16,
          seed: 0,
          target_unit_id: 0,
          has_target: 0,
          silent: 0,
        ),
      ),
      #(
        "every bit set",
        "ff ff ff ff ff ff ff ff ff ff",
        EmoteRequest(
          emote_id: 0x3FFF,
          seed: 0xFFFFFFFF,
          target_unit_id: 0xFFFFFFFF,
          has_target: 1,
          silent: 1,
        ),
      ),
    ],
    fn(vector) {
      let #(name, bytes, value) = vector
      message_support.assert_codec(
        name: "opcode.0x37e, " <> name,
        body: message_support.hex(bytes),
        value:,
        encode: emote_request.encode,
        decode: emote_request.decode,
      )
    },
  )
}
