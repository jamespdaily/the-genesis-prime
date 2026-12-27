//// The server's message that tells the client one tradeskill's entry, 0x860. Expected values come
//// from these places.
//// - `opcode.0x860`, reader `0x1400a3850`: three 32-bit words (the tradeskill id, the experience,
////   the active word), two more 32-bit words, then 40 raw bytes (ten 32-bit words), in that order,
////   60 bytes in all. The bit stream puts each field from the lowest bit up
////   (`message_support.packed`), so the body is the widths of the client's code in its order, and
////   the bytes owe nothing to the codec under test. Worked by hand for tradeskill 1, 300
////   experience, active: 1, 300, 1, then 0, 0 and 40 zero bytes.
//// - Handler `0x1405e52f0` stores the active word as `& 1`, measures the tier itself from the
////   experience, and stores the fourth and fifth word and the 40 bytes with the entry. What those
////   do was not traced (a talent screen, a tier display), so the schema marks all three fields
////   open with their question (client question C3), and the server writes 0 in each. Eldan's lead
////   names them `property_proficiency_flags`, `talent_points` and `tradeskill_talent_tier_ids`
////   times ten; the client does not confirm the names.
////
//// Gap: no vector holds a 0x860 body on its own. The client's run of the 0x856 reader
//// (`vector.opcode.0x856.body`) calls the same record reader 0x1400a3850 on two records, and
//// `professions_list_message_test` checks that record's fields against this message's. The live
//// sitting of this step shows the client taking the 0x860.

import genesis_prime/character/tradeskill/tradeskill_book
import genesis_prime/data/message/profession_entry.{ProfessionEntry}
import genesis_prime/data/message/tradeskill_update.{TradeskillUpdate}
import genesis_prime/platform/socket/frame.{Frame}
import genesis_prime/platform/store/store.{HeldTradeskill}
import gleam/bit_array
import gleam/list
import gleam/option.{None}
import qcheck
import support/committed_schema
import support/message_support
import support/tradeskill_learn_support
import tools/owned_test

const largest_32_bit_value = 4_294_967_295

/// The 40 raw bytes at the end of the body, every one 0.
const zero_words = <<0:size(320)>>

/// The body of the entry the server writes: the three words it knows, then 0 in every open word.
fn body_of(
  id id: Int,
  experience experience: Int,
  active active: Int,
) -> BitArray {
  bit_array.append(
    message_support.packed([
      #(32, id),
      #(32, experience),
      #(32, active),
      #(32, 0),
      #(32, 0),
    ]),
    zero_words,
  )
}

pub fn tradeskill_update_0x860_round_trips_test() -> Nil {
  use <- owned_test.run(60_000)
  let body = body_of(id: 1, experience: 300, active: 1)
  assert bit_array.byte_size(body) == 60
    as "the frame is five 32-bit words and 40 raw bytes: 60 bytes"
  assert bit_array.slice(body, 0, 12)
    == Ok(<<1, 0, 0, 0, 0x2C, 0x01, 0, 0, 1, 0, 0, 0>>)
    as "the hand-worked words: id 1, experience 300, active 1, the low byte first"
  message_support.assert_codec(
    name: "0x860 (opcode.0x860)",
    body:,
    value: TradeskillUpdate(entry: ProfessionEntry(
      tradeskill_id: 1,
      experience: 300,
      active: 1,
      property_proficiency_mask: 0,
      talent_points: 0,
      talent_bonus_ids: zero_words,
    )),
    encode: tradeskill_update.encode,
    decode: tradeskill_update.decode,
  )
  // The book writes the frame through the codec: an active entry says 1, an inactive one 0.
  assert tradeskill_book.frame(
      entry: HeldTradeskill(tradeskill_id: 1, experience: 300, active: True),
      talents: tradeskill_learn_support.no_talents(),
    )
    == Frame(message_id: 0x0860, body:)
    as "the book's frame for an active entry is the hand-worked body"
  assert tradeskill_book.frame(
      entry: HeldTradeskill(tradeskill_id: 13, experience: 700, active: False),
      talents: tradeskill_learn_support.no_talents(),
    )
    == Frame(
      message_id: 0x0860,
      body: body_of(id: 13, experience: 700, active: 0),
    )
    as "the frame for a dropped entry keeps its experience and says active 0"
  let schema = committed_schema.read()
  let assert [message] =
    list.filter(schema.messages, fn(message) { message.id == 0x0860 })
    as "the schema holds 0x860 once"
  assert list.map(message.fields, fn(field) { field.name }) == ["entry"]
    as "the message is the one record the login list's professions hold too"
  let assert [record] =
    list.filter(schema.records, fn(record) { record.name == "profession_entry" })
    as "the schema holds the profession entry record once"
  let named_fields = list.drop(record.fields, 3)
  assert list.map(named_fields, fn(field) { field.name })
    == ["property_proficiency_mask", "talent_points", "talent_bonus_ids"]
    as "words 4 and 5 and the ten raw words are named for what the client's code reads in them"
  list.each(named_fields, fn(field) {
    assert field.open == None
      as {
        field.name <> " is settled by the client's reader, so it asks nothing"
      }
  })
  let word = fn() { qcheck.bounded_int(from: 0, to: largest_32_bit_value) }
  use #(tradeskill_id, experience, active) <- qcheck.given(qcheck.tuple3(
    word(),
    word(),
    qcheck.bounded_int(from: 0, to: 1),
  ))
  message_support.assert_codec(
    name: "0x860 over any id, any experience and either active word",
    body: body_of(id: tradeskill_id, experience:, active:),
    value: TradeskillUpdate(entry: ProfessionEntry(
      tradeskill_id:,
      experience:,
      active:,
      property_proficiency_mask: 0,
      talent_points: 0,
      talent_bonus_ids: zero_words,
    )),
    encode: tradeskill_update.encode,
    decode: tradeskill_update.decode,
  )
}
