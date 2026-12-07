//// The three character info messages: 0x597 (the client asks for the info of a
//// character), 0x598 (the short answer) and 0x599 (the full answer). Expected
//// values come from these places.
//// - `opcode.0x597`, writer 0x1400a2990: the kind in 4 bits, the realm in 14,
////   the character id in 64, 82 bits (`opcode.0x597.kinds`: the writer masks the
////   kind to 4 bits, so all 16 values are valid).
//// - `opcode.0x598`, reader 0x1400a2eb0: the result in 3 bits, the realm in 14,
////   the character id in 64, the count of the name's UTF-16 units in 16, the
////   units in 16 bits each with no terminator, the faction in 14. The client's
////   name buffer holds 32 units.
//// - `opcode.0x599`, reader 0x1400a2f90: the 0x598 body, then online in 1 bit,
////   path in 3, class in 14, level in 32, the offline flag in 1 and the
////   last-online float in 32 (`opcode.0x599.last_online`: a float of -1.0 has
////   the image bytes 000080bf).
//// The bit stream puts each field from the lowest bit up
//// (`message_support.packed`), so a body is the widths of the client's reader in
//// the reader's order, and the bytes owe nothing to the codec under test.
////
//// Gap: no vector is a client's or a recording's bytes. None of the three
//// messages has one in the fact file, the repository or the server's log, and
//// the recordings were not decoded.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/character_info_full_answer.{
  CharacterInfoFullAnswer,
}
import genesis_prime/data/message/character_info_request.{CharacterInfoRequest}
import genesis_prime/data/message/character_info_short_answer.{
  CharacterInfoShortAnswer,
}
import gleam/bit_array
import gleam/int
import gleam/list
import gleam/string
import support/message_support
import tools/owned_test

/// The client's name buffer: 32 UTF-16 units (`opcode.0x598`, reader 0x1400a2eb0).
const name_units = 32

/// The 82 bits of a request, as the client's writer lays them out.
fn request_fields(
  kind kind: Int,
  realm realm: Int,
  character_id character_id: Int,
) -> List(#(Int, Int)) {
  [#(4, kind), #(14, realm), #(64, character_id)]
}

/// The fields of a 0x598 body up to and with the name, as the client's reader
/// takes them: the result, the realm, the id, the count of units, the units.
fn answer_start(
  result result: Int,
  realm realm: Int,
  character_id character_id: Int,
  units units: List(Int),
) -> List(#(Int, Int)) {
  list.flatten([
    [#(3, result), #(14, realm), #(64, character_id), #(16, list.length(units))],
    list.map(units, fn(unit) { #(16, unit) }),
  ])
}

/// The tail the full answer adds to the short one, after the faction: online,
/// path, class, level, the offline flag and the float's 32 bits.
fn full_tail(
  online online: Int,
  path path: Int,
  class class: Int,
  level level: Int,
  offline_flag offline_flag: Int,
  last_online_bits last_online_bits: Int,
) -> List(#(Int, Int)) {
  [
    #(1, online),
    #(3, path),
    #(14, class),
    #(32, level),
    #(1, offline_flag),
    #(32, last_online_bits),
  ]
}

pub fn character_info_request_decodes_the_clients_layout_test() -> Nil {
  use <- owned_test.run(5000)
  // Worked by hand: kind 2 in bits 0 to 3, realm 0x3FFF in bits 4 to 17 (so
  // 0xF0 in byte 0 and 0xFF in byte 1, and 0x03 in byte 2), the id 1 in bit
  // 18 (0x04 in byte 2): 82 bits are 11 bytes.
  let by_hand = <<0xF2, 0xFF, 0x07, 0:size(64)>>
  assert message_support.packed(request_fields(
      kind: 2,
      realm: 0x3FFF,
      character_id: 1,
    ))
    == by_hand
    as "the hand-worked bytes are the widths of the client's writer: 4, 14 and 64 bits"
  assert bit_array.byte_size(by_hand) == 11
    as "82 bits end in the eleventh byte"
  message_support.assert_codec(
    name: "0x597 (opcode.0x597) for kind 2, realm 0x3FFF, id 1",
    body: by_hand,
    value: CharacterInfoRequest(kind: 2, realm: 0x3FFF, character_id: 1),
    encode: character_info_request.encode,
    decode: character_info_request.decode,
  )
  // The writer masks the kind to 4 bits, so every kind of 0 to 15 is a request.
  int.range(from: 0, to: 16, with: Nil, run: fn(_, kind) {
    let character_id = 0xFEDC_BA98_7654_3210 + kind
    let body =
      message_support.packed(request_fields(kind:, realm: 1234, character_id:))
    assert bit_array.byte_size(body) == 11
      as "every request is 82 bits, 11 bytes"
    message_support.assert_codec(
      name: "0x597 (opcode.0x597.kinds) for kind " <> int.to_string(kind),
      body:,
      value: CharacterInfoRequest(kind:, realm: 1234, character_id:),
      encode: character_info_request.encode,
      decode: character_info_request.decode,
    )
  })
  let largest_id = 0xFFFF_FFFF_FFFF_FFFF
  message_support.assert_codec(
    name: "0x597 with the largest id of 64 bits",
    body: message_support.packed(request_fields(
      kind: 15,
      realm: 0x3FFF,
      character_id: largest_id,
    )),
    value: CharacterInfoRequest(
      kind: 15,
      realm: 0x3FFF,
      character_id: largest_id,
    ),
    encode: character_info_request.encode,
    decode: character_info_request.decode,
  )
  assert character_info_request.encode(CharacterInfoRequest(
      kind: 16,
      realm: 0,
      character_id: 0,
    ))
    == Error(bit_stream.ValueDoesNotFit(field: "kind", bits: 4, value: 16))
    as "a kind of 5 bits does not fit the client's 4"
  assert character_info_request.encode(CharacterInfoRequest(
      kind: 0,
      realm: 0x4000,
      character_id: 0,
    ))
    == Error(bit_stream.ValueDoesNotFit(field: "realm", bits: 14, value: 0x4000))
    as "a realm of 15 bits does not fit the client's 14"
}

pub fn character_info_short_answer_matches_the_clients_reader_test() -> Nil {
  use <- owned_test.run(5000)
  // No client vector exists for 0x598: the bytes below are the widths of the
  // client's reader (0x1400a2eb0, `opcode.0x598`) in its field order.
  // Worked by hand for a found body with an empty name: result 1 in bit 0, the
  // rest zero. 3 + 14 + 64 + 16 + 14 = 111 bits are 14 bytes.
  let empty_by_hand = <<1, 0:size(104)>>
  assert message_support.packed(
      list.append(
        answer_start(result: 1, realm: 0, character_id: 0, units: []),
        [#(14, 0)],
      ),
    )
    == empty_by_hand
    as "the hand-worked bytes are the widths of the reader: 3, 14, 64, 16 and 14 bits"
  message_support.assert_codec(
    name: "0x598 (opcode.0x598) with result 1 and an empty name",
    body: empty_by_hand,
    value: CharacterInfoShortAnswer(
      result: 1,
      realm: 0,
      character_id: 0,
      name: "",
      faction: 0,
    ),
    encode: character_info_short_answer.encode,
    decode: character_info_short_answer.decode,
  )
  // A found body: the name's units are 16 bits each, so a character above the
  // basic plane (U+1F600, the units D83D and DE00) counts as two.
  let found =
    message_support.packed(
      list.append(
        answer_start(
          result: 0,
          realm: 1234,
          character_id: 0x0102_0304_0506_0708,
          units: [0x41, 0xD83D, 0xDE00],
        ),
        [#(14, 167)],
      ),
    )
  assert bit_array.byte_size(found) == 20
    as "3 + 14 + 64 + 16 + 3 * 16 + 14 = 159 bits end in the twentieth byte"
  message_support.assert_codec(
    name: "0x598 (opcode.0x598) for a name of three units",
    body: found,
    value: CharacterInfoShortAnswer(
      result: 0,
      realm: 1234,
      character_id: 0x0102_0304_0506_0708,
      name: "A😀",
      faction: 167,
    ),
    encode: character_info_short_answer.encode,
    decode: character_info_short_answer.decode,
  )
  // The result has 3 bits: 0 is found, 1 to 7 are not (`opcode.0x598.result`).
  int.range(from: 0, to: 8, with: Nil, run: fn(_, result) {
    message_support.assert_codec(
      name: "0x598 (opcode.0x598.result) with result " <> int.to_string(result),
      body: message_support.packed(
        list.append(
          answer_start(result:, realm: 5, character_id: 77, units: [0x62]),
          [#(14, 0x3FFF)],
        ),
      ),
      value: CharacterInfoShortAnswer(
        result:,
        realm: 5,
        character_id: 77,
        name: "b",
        faction: 0x3FFF,
      ),
      encode: character_info_short_answer.encode,
      decode: character_info_short_answer.decode,
    )
  })
  assert character_info_short_answer.encode(CharacterInfoShortAnswer(
      result: 8,
      realm: 0,
      character_id: 0,
      name: "",
      faction: 0,
    ))
    == Error(bit_stream.ValueDoesNotFit(field: "result", bits: 3, value: 8))
    as "a result of 4 bits does not fit the client's 3"
}

pub fn character_info_full_answer_matches_the_clients_reader_test() -> Nil {
  use <- owned_test.run(5000)
  // No client vector exists for 0x599: the bytes below are the widths of the
  // client's reader (0x1400a2f90, `opcode.0x599`) in its field order.
  // A found body: -1.0 as the 32 bits of its image, 000080bf in the file
  // (`opcode.0x599.last_online`).
  assert <<-1.0:float-size(32)-little>> == <<0x00, 0x00, 0x80, 0xBF>>
    as "the image bytes of -1.0 are 000080bf, the bits 0xBF800000"
  let found =
    message_support.packed(
      list.flatten([
        answer_start(
          result: 0,
          realm: 1234,
          character_id: 0x0102_0304_0506_0708,
          units: [0x41, 0x62],
        ),
        [#(14, 167)],
        full_tail(
          online: 1,
          path: 2,
          class: 4,
          level: 50,
          offline_flag: 1,
          last_online_bits: 0xBF80_0000,
        ),
      ]),
    )
  message_support.assert_codec(
    name: "0x599 (opcode.0x599) for a found character that was last online one day ago",
    body: found,
    value: CharacterInfoFullAnswer(
      result: 0,
      realm: 1234,
      character_id: 0x0102_0304_0506_0708,
      name: "Ab",
      faction: 167,
      online: 1,
      path: 2,
      class: 4,
      level: 50,
      offline_flag: 1,
      last_online_days: 0xBF80_0000,
    ),
    encode: character_info_full_answer.encode,
    decode: character_info_full_answer.decode,
  )
  // A not-found body keeps the full length: result 1, an empty name and every
  // other field zero. Worked by hand: 3 + 14 + 64 + 16 + 14 + 1 + 3 + 14 + 32 + 1
  // + 32 = 194 bits are 25 bytes, and only bit 0 (the result) is set.
  let not_found_by_hand = <<1, 0:size(192)>>
  assert message_support.packed(
      list.flatten([
        answer_start(result: 1, realm: 0, character_id: 0, units: []),
        [#(14, 0)],
        full_tail(
          online: 0,
          path: 0,
          class: 0,
          level: 0,
          offline_flag: 0,
          last_online_bits: 0,
        ),
      ]),
    )
    == not_found_by_hand
    as "the hand-worked bytes are the widths of the reader, 194 bits"
  message_support.assert_codec(
    name: "0x599 (opcode.0x599) for a not-found body at full length",
    body: not_found_by_hand,
    value: CharacterInfoFullAnswer(
      result: 1,
      realm: 0,
      character_id: 0,
      name: "",
      faction: 0,
      online: 0,
      path: 0,
      class: 0,
      level: 0,
      offline_flag: 0,
      last_online_days: 0,
    ),
    encode: character_info_full_answer.encode,
    decode: character_info_full_answer.decode,
  )
  // The widest value of each tail field fits and reads back.
  message_support.assert_codec(
    name: "0x599 with the widest value of each field of its tail",
    body: message_support.packed(
      list.flatten([
        answer_start(result: 7, realm: 0x3FFF, character_id: 9, units: []),
        [#(14, 0x3FFF)],
        full_tail(
          online: 1,
          path: 7,
          class: 0x3FFF,
          level: 0xFFFF_FFFF,
          offline_flag: 1,
          last_online_bits: 0xFFFF_FFFF,
        ),
      ]),
    ),
    value: CharacterInfoFullAnswer(
      result: 7,
      realm: 0x3FFF,
      character_id: 9,
      name: "",
      faction: 0x3FFF,
      online: 1,
      path: 7,
      class: 0x3FFF,
      level: 0xFFFF_FFFF,
      offline_flag: 1,
      last_online_days: 0xFFFF_FFFF,
    ),
    encode: character_info_full_answer.encode,
    decode: character_info_full_answer.decode,
  )
}

pub fn character_info_name_has_no_terminator_and_at_most_32_units_test() -> Nil {
  use <- owned_test.run(5000)
  // `opcode.0x598`: the client's buffer holds 32 units. Its reader (0x1400a2eb0)
  // reads the count, then that many units, and nothing after them.
  let longest = string.repeat("x", name_units)
  let body =
    message_support.packed(
      list.append(
        answer_start(
          result: 0,
          realm: 1,
          character_id: 2,
          units: list.repeat(0x78, name_units),
        ),
        [#(14, 3)],
      ),
    )
  assert bit_array.byte_size(body) == 78
    as "3 + 14 + 64 + 16 + 32 * 16 + 14 = 623 bits are 78 bytes, where a terminator unit would make 80"
  let short_answer =
    CharacterInfoShortAnswer(
      result: 0,
      realm: 1,
      character_id: 2,
      name: longest,
      faction: 3,
    )
  assert character_info_short_answer.encode(short_answer) == Ok(body)
    as "a name of 32 units writes the count 32, its 32 units and no zero unit"
  message_support.assert_codec(
    name: "0x598 (opcode.0x598) with a name of 32 units",
    body:,
    value: short_answer,
    encode: character_info_short_answer.encode,
    decode: character_info_short_answer.decode,
  )
  // The limit counts UTF-16 units, not characters: 16 characters above the
  // basic plane are 32 units, and 17 are 34.
  let sixteen_pairs = string.repeat("😀", 16)
  assert character_info_short_answer.encode(
      CharacterInfoShortAnswer(..short_answer, name: sixteen_pairs),
    )
    == Ok(
      message_support.packed(
        list.append(
          answer_start(
            result: 0,
            realm: 1,
            character_id: 2,
            units: list.flatten(list.repeat([0xD83D, 0xDE00], 16)),
          ),
          [#(14, 3)],
        ),
      ),
    )
    as "16 characters of 2 units each are 32 units, within the limit"
  assert character_info_short_answer.encode(
      CharacterInfoShortAnswer(..short_answer, name: string.repeat("😀", 17)),
    )
    == Error(bit_stream.TextTooLong(field: "name", units: 34, limit: 32))
    as "17 characters of 2 units each are 34 units, over the limit"
  assert character_info_short_answer.encode(
      CharacterInfoShortAnswer(
        ..short_answer,
        name: string.repeat("x", name_units + 1),
      ),
    )
    == Error(bit_stream.TextTooLong(field: "name", units: 33, limit: 32))
    as "a name of 33 units is over the client's buffer"
  assert character_info_short_answer.encode(
      CharacterInfoShortAnswer(..short_answer, name: "A\u{0}B"),
    )
    == Error(bit_stream.TextHoldsZero(field: "name"))
    as "a zero unit in the name is refused: the client ends the name at the first zero (KeepCharacterName 0x1403f8590)"
  // The full answer holds the same name field.
  let full_answer =
    CharacterInfoFullAnswer(
      result: 0,
      realm: 1,
      character_id: 2,
      name: string.repeat("x", name_units + 1),
      faction: 3,
      online: 0,
      path: 0,
      class: 0,
      level: 0,
      offline_flag: 0,
      last_online_days: 0,
    )
  assert character_info_full_answer.encode(full_answer)
    == Error(bit_stream.TextTooLong(field: "name", units: 33, limit: 32))
    as "the full answer refuses a name of 33 units too"
  assert character_info_full_answer.encode(
      CharacterInfoFullAnswer(..full_answer, name: "A\u{0}B"),
    )
    == Error(bit_stream.TextHoldsZero(field: "name"))
    as "the full answer refuses a zero unit in the name too"
  // A body that promises 33 units, or holds a zero unit in the name, is not
  // one the writer makes.
  let over =
    message_support.packed(
      list.append(
        answer_start(
          result: 0,
          realm: 1,
          character_id: 2,
          units: list.repeat(0x78, name_units + 1),
        ),
        [#(14, 3)],
      ),
    )
  assert character_info_short_answer.decode(over)
    == Error(bit_stream.InvalidCountedText)
    as "a count of 33 is over the cap the schema states"
  let with_zero =
    message_support.packed(
      list.append(
        answer_start(result: 0, realm: 1, character_id: 2, units: [
          0x41,
          0,
          0x42,
        ]),
        [#(14, 3)],
      ),
    )
  assert character_info_short_answer.decode(with_zero)
    == Error(bit_stream.InvalidCountedText)
    as "a zero unit inside the name is not text the client keeps"
}
