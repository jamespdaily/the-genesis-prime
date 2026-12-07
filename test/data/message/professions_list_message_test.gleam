//// The server's message that gives the client the character's tradeskills at login, 0x856.
//// Expected values come from these places.
//// - `opcode.0x856`, reader `0x1400a3900`: five fields in this order, each count 32 bits. A count n
////   and n profession records (`0x1400a3850`: five 32-bit words, then 40 raw bytes, 60 bytes in all,
////   the record of 0x860); a count m and m learned TradeskillSchematic2 ids taken raw; a count k
////   and k discovered entries of 12 bytes (`0x140081df0`: an id and two floats); a count w and w
////   32-bit words taken raw; one 32-bit time in seconds. The bit stream puts each field from the
////   lowest bit up (`message_support.packed`), so the bodies below are the widths of the client's
////   code in its order, and the bytes owe nothing to the codec under test.
//// - `vector.opcode.0x856.body` (graded sure): the 164 bytes the client's reader took back to every
////   planted value when it was run on the emulator over them: two profession records, the learned
////   ids 1001 and 1002, one discovered entry (0x1234, 1.5, -2.25), one flag word 0x2 and 3600
////   seconds. The record states the bytes, which `message_support.assert_vector` reads from it.
////
//// Gap: the vector's stream had 72 zero bytes after it, so the reader's failure on a short stream
//// was not run: the cut body below shows only that this codec refuses it.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/discovered_schematic.{DiscoveredSchematic}
import genesis_prime/data/message/float32
import genesis_prime/data/message/profession_entry.{ProfessionEntry}
import genesis_prime/data/message/professions_list.{ProfessionsList}
import gleam/bit_array
import gleam/int
import gleam/list
import qcheck
import simplifile
import support/message_support
import tools/message_schema
import tools/owned_test

const schema_path = "src/genesis_prime/data/message/schema.toml"

const largest_32_bit_value = 4_294_967_295

/// The 164-byte body of `vector.opcode.0x856.body`, as its statement writes it.
const vector_hex =
  "020000000d000000f40100000200000010000000a4a3a2a1404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f606162636465666716000000070000000100000020000000b4b3b2b1808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9fa0a1a2a3a4a5a6a702000000e9030000ea03000001000000341200000000c03f000010c00100000002000000100e0000"

/// The bytes first to last, each one byte.
fn bytes_from(first first: Int, last last: Int) -> BitArray {
  int.range(from: first, to: last + 1, with: <<>>, run: fn(bytes, byte) {
    <<bytes:bits, byte>>
  })
}

/// Zero to three of the items, for the counts the property draws.
fn few(item: qcheck.Generator(a)) -> qcheck.Generator(List(a)) {
  qcheck.generic_list(item, qcheck.bounded_int(from: 0, to: 3))
}

/// Words written as raw bytes, the first word's low byte first.
fn words_as_bytes(words words: List(Int)) -> BitArray {
  list.fold(words, <<>>, fn(bytes, word) {
    <<bytes:bits, word:size(32)-little>>
  })
}

/// The widths of the client's reader for the five fields: each count, then its items.
fn body_of(
  professions professions: List(#(Int, Int, Int, Int, Int, List(Int))),
  learned learned: List(Int),
  discovered discovered: List(#(Int, Int, Int)),
  flag_words flag_words: List(Int),
  relearn_seconds relearn_seconds: Int,
) -> BitArray {
  let word = fn(value) { #(32, value) }
  message_support.packed(
    list.flatten([
      [word(list.length(professions))],
      list.flat_map(professions, fn(record) {
        let #(id, experience, active, word_4, word_5, raw) = record
        list.map(
          list.flatten([[id, experience, active, word_4, word_5], raw]),
          word,
        )
      }),
      [word(list.length(learned))],
      list.map(learned, word),
      [word(list.length(discovered))],
      list.flat_map(discovered, fn(entry) {
        let #(id, first, second) = entry
        list.map([id, first, second], word)
      }),
      [word(list.length(flag_words))],
      list.map(flag_words, word),
      [word(relearn_seconds)],
    ]),
  )
}

pub fn the_professions_list_0x856_round_trips_test() -> Nil {
  use <- owned_test.run(60_000)
  // The client's vector: the 164 bytes its reader took back to these values.
  let vector = message_support.hex(vector_hex)
  assert bit_array.byte_size(vector) == 164
    as "the vector is two 60-byte records, three arrays and the counts: 164 bytes"
  assert float32.to_bits(value: 1.5) == 0x3FC00000
  assert float32.to_bits(value: -2.25) == 0xC0100000
  let expected =
    ProfessionsList(
      professions: [
        ProfessionEntry(
          tradeskill_id: 13,
          experience: 500,
          active: 2,
          field_4: 0x10,
          field_5: 0xA1A2A3A4,
          field_6: bytes_from(first: 0x40, last: 0x67),
        ),
        ProfessionEntry(
          tradeskill_id: 22,
          experience: 7,
          active: 1,
          field_4: 0x20,
          field_5: 0xB1B2B3B4,
          field_6: bytes_from(first: 0x80, last: 0xA7),
        ),
      ],
      learned_schematic2_ids: [1001, 1002],
      discovered: [
        DiscoveredSchematic(
          tradeskill_schematic2_id: 0x1234,
          field_2: float32.to_bits(value: 1.5),
          field_3: float32.to_bits(value: -2.25),
        ),
      ],
      flag_words: [2],
      relearn_seconds: 3600,
    )
  message_support.assert_vector(
    name: "vector.opcode.0x856.body",
    body: vector,
    value: expected,
    encode: professions_list.encode,
    decode: professions_list.decode,
  )
  // A body cut inside its last field, and one with a byte after the last, are no message.
  let assert Ok(cut) = bit_array.slice(vector, 0, 163)
    as "the vector has 164 bytes"
  assert professions_list.decode(cut) == Error(bit_stream.EndOfData)
    as "the time is cut: the reader fails inside it"
  assert professions_list.decode(<<vector:bits, 0>>)
    == Error(bit_stream.TrailingBytes(1))
    as "a byte after the time is left unread"
  // The record is the whole body of 0x860 (reader 0x1400a3850 serves both): the schema gives that
  // message the one record field, so the two layouts cannot differ.
  let assert Ok(text) = simplifile.read(schema_path)
    as "the schema is committed"
  let assert Ok(schema) = message_schema.parse(text) as "the schema parses"
  let assert [_] =
    list.filter(schema.records, fn(record) { record.name == "profession_entry" })
    as "the schema holds the profession record once"
  let assert [update] =
    list.filter(schema.messages, fn(message) { message.id == 0x0860 })
    as "the schema holds 0x860 once"
  assert list.map(update.fields, fn(field) { #(field.name, field.kind) })
    == [#("entry", message_schema.OneRecord(record: "profession_entry"))]
    as "0x860's body is the profession record and nothing else"
  // Any counts and any words, in the client's order, read back as written.
  let word = fn() { qcheck.bounded_int(from: 0, to: largest_32_bit_value) }
  let record_generator =
    qcheck.tuple6(
      word(),
      word(),
      word(),
      word(),
      word(),
      qcheck.generic_list(word(), qcheck.return(10)),
    )
  use #(professions, learned, discovered, flag_words, relearn_seconds) <- qcheck.given(
    qcheck.tuple5(
      few(record_generator),
      few(word()),
      few(qcheck.tuple3(word(), word(), word())),
      few(word()),
      word(),
    ),
  )
  message_support.assert_codec(
    name: "0x856 over any counts and words",
    body: body_of(
      professions:,
      learned:,
      discovered:,
      flag_words:,
      relearn_seconds:,
    ),
    value: ProfessionsList(
      professions: list.map(professions, fn(record) {
        let #(id, experience, active, word_4, word_5, raw) = record
        ProfessionEntry(
          tradeskill_id: id,
          experience:,
          active:,
          field_4: word_4,
          field_5: word_5,
          field_6: words_as_bytes(words: raw),
        )
      }),
      learned_schematic2_ids: learned,
      discovered: list.map(discovered, fn(entry) {
        let #(id, first, second) = entry
        DiscoveredSchematic(
          tradeskill_schematic2_id: id,
          field_2: first,
          field_3: second,
        )
      }),
      flag_words:,
      relearn_seconds:,
    ),
    encode: professions_list.encode,
    decode: professions_list.decode,
  )
}
