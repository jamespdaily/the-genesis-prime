//// The four messages of a character's titles against the client's own readers and writer: the
//// owned titles 0x018B, one owned title 0x018A, the title shown on a unit 0x0189 and the client's
//// request to show a title 0x078E. Expected values come from these places.
//// - `opcode.0x18b`, handler 0x140615f20, entry reader 0x14008e970, reader 0x14008e9f0: a 32-bit
////   count, then per entry the title id in 14 bits, a revoked bit, a scheduled bit and 32 bits of
////   remaining time. An entry is 14 + 1 + 1 + 32 = 48 bits, 6 bytes.
//// - `opcode.0x18a`, reader 0x14008e900: the title id in 14 bits, then the bit 'already owned',
////   then the bit 'revoked': 16 bits, 2 bytes.
//// - `opcode.0x189`, reader 0x14007ad00 (`0x14007ad00` says it reads a 32-bit unit id then a 14-bit
////   value): the unit id in 32 bits, then the title in 14 bits: 46 bits, 6 bytes.
//// - `opcode.0x78e`, writer 0x14007a610: the title in 14 bits, masked 0x3fff, so the client writes
////   every value from 0 to 16383 (0 is no title): 14 bits, 2 bytes.
//// None of the four has a vector in the fact file, the repository or the recordings of this
//// server (the fact file's `vector.opcode.*` records name none of them, and the sittings that hold
//// a game connection were read with the recording dump), so the bytes below are the widths of the
//// client's code in its order (`message_support.packed`), and a few bodies are written out byte
//// by byte, so their bytes owe nothing to the codec under test.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/owned_title_entry.{OwnedTitleEntry}
import genesis_prime/data/message/owned_title_update.{OwnedTitleUpdate}
import genesis_prime/data/message/owned_titles.{OwnedTitles}
import genesis_prime/data/message/title_show_request.{TitleShowRequest}
import genesis_prime/data/message/unit_title.{UnitTitle}
import gleam/int
import gleam/list
import qcheck
import support/message_support
import tools/owned_test

const largest_14_bit_value = 16_383

const largest_32_bit_value = 4_294_967_295

/// The widths of the client's entry reader (0x14008e970) in its order: the title id, the revoked
/// bit, the scheduled bit and the remaining time.
fn entry_bits(
  title_id title_id: Int,
  revoked revoked: Int,
  scheduled scheduled: Int,
  remaining_time remaining_time: Int,
) -> List(#(Int, Int)) {
  [#(14, title_id), #(1, revoked), #(1, scheduled), #(32, remaining_time)]
}

/// The body of 0x18B: the 32-bit count, then each entry's bits.
fn titles_body(entries entries: List(List(#(Int, Int)))) -> BitArray {
  message_support.packed([#(32, list.length(entries)), ..list.flatten(entries)])
}

pub fn owned_titles_match_the_clients_reader_test() -> Nil {
  use <- owned_test.run(5000)
  // The empty set is the count alone: 4 bytes of zero.
  message_support.assert_codec(
    name: "0x18b with no entry",
    body: titles_body(entries: []),
    value: OwnedTitles(entries: []),
    encode: owned_titles.encode,
    decode: owned_titles.decode,
  )
  assert titles_body(entries: []) == <<0, 0, 0, 0>>
    as "a count of 0 in 32 bits is four zero bytes"
  // One entry: title 7, revoked, not scheduled, 3600 remaining.
  message_support.assert_codec(
    name: "0x18b with one entry",
    body: titles_body(entries: [
      entry_bits(title_id: 7, revoked: 1, scheduled: 0, remaining_time: 3600),
    ]),
    value: OwnedTitles(entries: [
      OwnedTitleEntry(
        title_id: 7,
        revoked: 1,
        scheduled: 0,
        remaining_time: 3600,
      ),
    ]),
    encode: owned_titles.encode,
    decode: owned_titles.decode,
  )
  // Several entries, in the order of the list, each a different mix of the two bits.
  message_support.assert_codec(
    name: "0x18b with three entries",
    body: titles_body(entries: [
      entry_bits(title_id: 1, revoked: 0, scheduled: 0, remaining_time: 0),
      entry_bits(title_id: 300, revoked: 1, scheduled: 0, remaining_time: 5),
      entry_bits(title_id: 12_000, revoked: 0, scheduled: 1, remaining_time: 99),
    ]),
    value: OwnedTitles(entries: [
      OwnedTitleEntry(title_id: 1, revoked: 0, scheduled: 0, remaining_time: 0),
      OwnedTitleEntry(
        title_id: 300,
        revoked: 1,
        scheduled: 0,
        remaining_time: 5,
      ),
      OwnedTitleEntry(
        title_id: 12_000,
        revoked: 0,
        scheduled: 1,
        remaining_time: 99,
      ),
    ]),
    encode: owned_titles.encode,
    decode: owned_titles.decode,
  )
  // Written out byte by byte, so the order of the fields owes nothing to the helper above: a
  // count of 2 (02 00 00 00); then title 5 with the revoked bit (bit 14) set and the scheduled bit
  // (bit 15) clear, which is 0x4005 (05 40), and the time 0x01020304 (04 03 02 01); then title
  // 0x1234 with the revoked bit clear and the scheduled bit set, which is 0x9234 (34 92), and a
  // time of 0.
  message_support.assert_codec(
    name: "0x18b written byte by byte",
    body: <<
      2,
      0,
      0,
      0,
      0x05,
      0x40,
      0x04,
      0x03,
      0x02,
      0x01,
      0x34,
      0x92,
      0,
      0,
      0,
      0,
    >>,
    value: OwnedTitles(entries: [
      OwnedTitleEntry(
        title_id: 5,
        revoked: 1,
        scheduled: 0,
        remaining_time: 0x01020304,
      ),
      OwnedTitleEntry(
        title_id: 0x1234,
        revoked: 0,
        scheduled: 1,
        remaining_time: 0,
      ),
    ]),
    encode: owned_titles.encode,
    decode: owned_titles.decode,
  )
  // A byte after the last entry is left unread.
  assert owned_titles.decode(<<0, 0, 0, 0, 0>>)
    == Error(bit_stream.TrailingBytes(1))
    as "a byte after the list is left unread"
}

pub fn owned_title_fields_use_their_full_width_test() -> Nil {
  use <- owned_test.run(60_000)
  // Each field at the ends of its width, and each bit set and clear: the title id at 0 and
  // 16383 (14 bits), the remaining time at 0 and 4294967295 (32 bits).
  list.each([0, largest_14_bit_value], fn(title_id) {
    list.each([0, 1], fn(revoked) {
      list.each([0, 1], fn(scheduled) {
        list.each([0, largest_32_bit_value], fn(remaining_time) {
          message_support.assert_codec(
            name: "0x18b with the title "
              <> int.to_string(title_id)
              <> ", revoked "
              <> int.to_string(revoked)
              <> ", scheduled "
              <> int.to_string(scheduled)
              <> " and the time "
              <> int.to_string(remaining_time),
            body: titles_body(entries: [
              entry_bits(title_id:, revoked:, scheduled:, remaining_time:),
            ]),
            value: OwnedTitles(entries: [
              OwnedTitleEntry(title_id:, revoked:, scheduled:, remaining_time:),
            ]),
            encode: owned_titles.encode,
            decode: owned_titles.decode,
          )
        })
      })
    })
  })
  // Past the width of a field is an error, never a wrapped value.
  let entry = fn(title_id, remaining_time) {
    OwnedTitles(entries: [
      OwnedTitleEntry(title_id:, revoked: 0, scheduled: 0, remaining_time:),
    ])
  }
  assert owned_titles.encode(entry(largest_14_bit_value + 1, 0))
    == Error(bit_stream.ValueDoesNotFit(
      field: "title_id",
      bits: 14,
      value: 16_384,
    ))
    as "a title id of 15 bits does not fit the client's 14"
  assert owned_titles.encode(entry(0, largest_32_bit_value + 1))
    == Error(bit_stream.ValueDoesNotFit(
      field: "remaining_time",
      bits: 32,
      value: 4_294_967_296,
    ))
    as "a remaining time of 33 bits does not fit the client's 32"
  // Entries of any title id, bits and time, edges drawn now and then.
  let title_id =
    qcheck.from_weighted_generators(
      #(6, qcheck.bounded_int(from: 0, to: largest_14_bit_value)),
      [#(1, qcheck.return(0)), #(1, qcheck.return(largest_14_bit_value))],
    )
  let remaining_time =
    qcheck.from_weighted_generators(
      #(6, qcheck.bounded_int(from: 0, to: largest_32_bit_value)),
      [#(1, qcheck.return(0)), #(1, qcheck.return(largest_32_bit_value))],
    )
  let entry_generator =
    qcheck.tuple4(
      title_id,
      qcheck.bounded_int(from: 0, to: 1),
      qcheck.bounded_int(from: 0, to: 1),
      remaining_time,
    )
  use entries <- qcheck.given(message_support.few(entry_generator))
  message_support.assert_codec(
    name: "0x18b over any entries",
    body: titles_body(
      entries: list.map(entries, fn(entry) {
        let #(title_id, revoked, scheduled, remaining_time) = entry
        entry_bits(title_id:, revoked:, scheduled:, remaining_time:)
      }),
    ),
    value: OwnedTitles(
      entries: list.map(entries, fn(entry) {
        let #(title_id, revoked, scheduled, remaining_time) = entry
        OwnedTitleEntry(title_id:, revoked:, scheduled:, remaining_time:)
      }),
    ),
    encode: owned_titles.encode,
    decode: owned_titles.decode,
  )
}

pub fn owned_title_update_matches_the_clients_reader_test() -> Nil {
  use <- owned_test.run(5000)
  // The id then the bit 'already owned' then the bit 'revoked', in all four combinations of the
  // two bits, with the id at each end of its 14 bits and one between.
  list.each([0, 1234, largest_14_bit_value], fn(title_id) {
    list.each([0, 1], fn(already_owned) {
      list.each([0, 1], fn(revoked) {
        message_support.assert_codec(
          name: "0x18a with the title "
            <> int.to_string(title_id)
            <> ", already owned "
            <> int.to_string(already_owned)
            <> " and revoked "
            <> int.to_string(revoked),
          body: message_support.packed([
            #(14, title_id),
            #(1, already_owned),
            #(1, revoked),
          ]),
          value: OwnedTitleUpdate(title_id:, already_owned:, revoked:),
          encode: owned_title_update.encode,
          decode: owned_title_update.decode,
        )
      })
    })
  })
  // Written out byte by byte: the bit 'already owned' is bit 14 and the bit 'revoked' is bit 15,
  // so title 0 with only the first set is 0x4000 (00 40), with only the second set is 0x8000
  // (00 80), and title 16383 with both set is 0xFFFF.
  [
    #(<<0x00, 0x40>>, OwnedTitleUpdate(0, 1, 0)),
    #(<<0x00, 0x80>>, OwnedTitleUpdate(0, 0, 1)),
    #(<<0xFF, 0xFF>>, OwnedTitleUpdate(largest_14_bit_value, 1, 1)),
    #(<<0x05, 0x00>>, OwnedTitleUpdate(5, 0, 0)),
  ]
  |> list.each(fn(case_) {
    let #(body, value) = case_
    message_support.assert_codec(
      name: "0x18a written byte by byte",
      body:,
      value:,
      encode: owned_title_update.encode,
      decode: owned_title_update.decode,
    )
  })
  assert owned_title_update.encode(OwnedTitleUpdate(
      title_id: largest_14_bit_value + 1,
      already_owned: 0,
      revoked: 0,
    ))
    == Error(bit_stream.ValueDoesNotFit(
      field: "title_id",
      bits: 14,
      value: 16_384,
    ))
    as "a title id of 15 bits does not fit the client's 14"
}

pub fn unit_title_matches_the_clients_reader_test() -> Nil {
  use <- owned_test.run(5000)
  // The unit id in 32 bits, then the title in 14 bits, each at both ends of its width.
  list.each([0, 1234, largest_32_bit_value], fn(unit_id) {
    list.each([0, largest_14_bit_value], fn(title_id) {
      message_support.assert_codec(
        name: "0x189 with the unit "
          <> int.to_string(unit_id)
          <> " and the title "
          <> int.to_string(title_id),
        body: message_support.packed([#(32, unit_id), #(14, title_id)]),
        value: UnitTitle(unit_id:, title_id:),
        encode: unit_title.encode,
        decode: unit_title.decode,
      )
    })
  })
  // Written out byte by byte: the unit 0x01020304 first (04 03 02 01), then the title 0x3FFF
  // (FF 3F).
  message_support.assert_codec(
    name: "0x189 written byte by byte",
    body: <<0x04, 0x03, 0x02, 0x01, 0xFF, 0x3F>>,
    value: UnitTitle(unit_id: 0x01020304, title_id: largest_14_bit_value),
    encode: unit_title.encode,
    decode: unit_title.decode,
  )
  assert unit_title.encode(UnitTitle(
      unit_id: 0,
      title_id: largest_14_bit_value + 1,
    ))
    == Error(bit_stream.ValueDoesNotFit(
      field: "title_id",
      bits: 14,
      value: 16_384,
    ))
    as "a title of 15 bits does not fit the client's 14"
  assert unit_title.encode(UnitTitle(
      unit_id: largest_32_bit_value + 1,
      title_id: 0,
    ))
    == Error(bit_stream.ValueDoesNotFit(
      field: "unit_id",
      bits: 32,
      value: 4_294_967_296,
    ))
    as "a unit id of 33 bits does not fit the client's 32"
}

pub fn title_show_request_decodes_every_value_the_clients_writer_can_send_test() -> Nil {
  use <- owned_test.run(30_000)
  // The writer (0x14007a610) masks the title to 14 bits, so it writes every value of 0 to 16383,
  // and 0 (no title) is a value like any other here.
  int.range(
    from: 0,
    to: largest_14_bit_value + 1,
    with: Nil,
    run: fn(_, title_id) {
      message_support.assert_codec(
        name: "0x78e with the title " <> int.to_string(title_id),
        body: message_support.packed([#(14, title_id)]),
        value: TitleShowRequest(title_id:),
        encode: title_show_request.encode,
        decode: title_show_request.decode,
      )
    },
  )
  // Written out byte by byte: the title 0x3FFF is FF 3F, and 5 is 05 00.
  message_support.assert_codec(
    name: "0x78e written byte by byte",
    body: <<0xFF, 0x3F>>,
    value: TitleShowRequest(title_id: largest_14_bit_value),
    encode: title_show_request.encode,
    decode: title_show_request.decode,
  )
  message_support.assert_codec(
    name: "0x78e with the title 5 written byte by byte",
    body: <<0x05, 0x00>>,
    value: TitleShowRequest(title_id: 5),
    encode: title_show_request.encode,
    decode: title_show_request.decode,
  )
  assert title_show_request.encode(TitleShowRequest(
      title_id: largest_14_bit_value + 1,
    ))
    == Error(bit_stream.ValueDoesNotFit(
      field: "title_id",
      bits: 14,
      value: 16_384,
    ))
    as "a title of 15 bits does not fit the client's 14"
}
