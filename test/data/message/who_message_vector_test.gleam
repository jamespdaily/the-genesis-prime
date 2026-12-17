//// The /who messages against bytes packed by hand from the layouts in the fact
//// file: `opcode.0x959` (the request, its writer 0x14007f270 with the term
//// writers of `0x140c1ed80`), `0x140646ff0` (the group values) and
//// `opcode.0x95a` (the answer, its reader 0x14007f660 and entry reader
//// 0x14007f410). A wide text is as `vector.0x140336040.wide_text` writes it
//// ('Ab' is 04 41 00 62 00). Each request is packed field by field from the
//// widths the facts give, the least significant bit of the first byte first,
//// and shares no code with the codec. The answer's two vectors are the bytes
//// the client's own reader accepted whole (`client_oracle.py check 0x95a`).
//// The bytes decode to the values, the values encode back to them, and every
//// shorter run of the bytes ends inside a field.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/who_entry.{type WhoEntry, WhoEntry}
import genesis_prime/data/message/who_request.{type WhoRequest, WhoRequest}
import genesis_prime/data/message/who_response.{WhoResponse}
import genesis_prime/data/message/who_term.{
  type WhoTerm, Class, Faction, Guild, Level, Path, Player, Race, Word, Zone,
}
import genesis_prime/data/message/who_term_class.{WhoTermClass}
import genesis_prime/data/message/who_term_faction.{WhoTermFaction}
import genesis_prime/data/message/who_term_guild.{WhoTermGuild}
import genesis_prime/data/message/who_term_level.{WhoTermLevel}
import genesis_prime/data/message/who_term_path.{WhoTermPath}
import genesis_prime/data/message/who_term_player.{WhoTermPlayer}
import genesis_prime/data/message/who_term_race.{WhoTermRace}
import genesis_prime/data/message/who_term_word.{WhoTermWord}
import genesis_prime/data/message/who_term_zone.{WhoTermZone}
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import qcheck
import support/message_support
import support/number_support
import tools/owned_test

/// The bytes of a request as the client's writer lays them out (0x14007f270): the term count in
/// 32 bits, each term's bits, the group count in 32 bits, then each group value in 32 bits.
fn request_bytes(
  terms terms: List(List(#(Int, Int))),
  groups groups: List(Int),
) -> BitArray {
  message_support.packed(
    list.flatten([
      [#(32, list.length(terms))],
      list.flatten(terms),
      [#(32, list.length(groups))],
      list.map(groups, fn(value) { #(32, value) }),
    ]),
  )
}

/// A request of terms, none of its groups; the vector's value.
fn request_of(terms terms: List(WhoTerm)) -> WhoRequest {
  WhoRequest(terms:, group_values: [])
}

fn assert_request(
  name name: String,
  body body: BitArray,
  value value: WhoRequest,
) -> Nil {
  message_support.assert_codec(
    name:,
    body:,
    value:,
    encode: who_request.encode,
    decode: who_request.decode,
  )
}

pub fn the_who_message_numbers_are_the_clients_test() -> Nil {
  use <- owned_test.run(5000)
  assert who_request.message_id == 2393 as "opcode.0x959: message 0x959 (2393)"
  assert who_response.message_id == 2394 as "opcode.0x95a: message 0x95a (2394)"
}

pub fn a_who_request_with_no_terms_and_no_groups_decodes_test() -> Nil {
  use <- owned_test.run(5000)
  assert_request(
    name: "0x140409b60: a /who with no words sends term count 0 and group count 0 (8 zero bytes)",
    body: request_bytes(terms: [], groups: []),
    value: WhoRequest(terms: [], group_values: []),
  )
}

pub fn a_who_request_term_decodes_as_its_kind_test() -> Nil {
  use <- owned_test.run(5000)
  // One row per kind: the kind in 4 bits, then the widths of the writer 0x140c1ed80 holds for it.
  let rows = [
    #(
      "kind 0 level: lowest and highest plus 1, two 32-bit values",
      [#(4, 0), #(32, 10), #(32, 13)],
      Level(WhoTermLevel(lowest: 10, top: 13)),
    ),
    #(
      "kind 1 race: 14 bits",
      [#(4, 1), #(14, 0x2abc)],
      Race(WhoTermRace(race_id: 0x2abc)),
    ),
    #(
      "kind 2 path: 3 bits (3 is Explorer)",
      [#(4, 2), #(3, 3)],
      Path(WhoTermPath(path: 3)),
    ),
    #(
      "kind 3 class: 14 bits",
      [#(4, 3), #(14, 7)],
      Class(WhoTermClass(class_id: 7)),
    ),
    #(
      "kind 4 zone: 15 bits",
      [#(4, 4), #(15, 0x7ffe)],
      Zone(WhoTermZone(world_zone_id: 0x7ffe)),
    ),
    #(
      "kind 5 guild: a wide text",
      list.flatten([[#(4, 5)], message_support.basic_text_bits("Ab")]),
      Guild(WhoTermGuild(text: "Ab")),
    ),
    #(
      "kind 6 player: a wide text",
      list.flatten([[#(4, 6)], message_support.basic_text_bits("Zed Moe")]),
      Player(WhoTermPlayer(text: "Zed Moe")),
    ),
    #(
      "kind 7 bare word: a wide text, then race 14, path 3, class 14, zone 15, second zone 14",
      list.flatten([
        [#(4, 7)],
        message_support.basic_text_bits("Hi"),
        [#(14, 3), #(3, 4), #(14, 2), #(15, 463), #(14, 12)],
      ]),
      Word(WhoTermWord(
        text: "Hi",
        race_id: 3,
        path: 4,
        class_id: 2,
        world_zone_id: 463,
        second_world_zone_id: 12,
      )),
    ),
    #(
      "kind 8 faction: 14 bits (167 is Exile)",
      [#(4, 8), #(14, 167)],
      Faction(WhoTermFaction(faction_id: 167)),
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, term_bits, term) = row
    assert_request(
      name: "opcode.0x959, " <> name,
      body: request_bytes(terms: [term_bits], groups: []),
      value: request_of(terms: [term]),
    )
  })
}

pub fn a_who_request_with_groups_decodes_the_group_values_test() -> Nil {
  use <- owned_test.run(5000)
  // Three terms (race 1, class 2, path 0), as the client sends 'race 1 or class 2 and path 0'
  // or 'race 1 or class 2 or path 0': each 'or' is the number of terms before it (0x140646ff0).
  let terms = [
    #([#(4, 1), #(14, 1)], Race(WhoTermRace(race_id: 1))),
    #([#(4, 3), #(14, 2)], Class(WhoTermClass(class_id: 2))),
    #([#(4, 2), #(3, 0)], Path(WhoTermPath(path: 0))),
  ]
  let term_bits = list.map(terms, fn(pair) { pair.0 })
  let values = list.map(terms, fn(pair) { pair.1 })
  assert_request(
    name: "0x140646ff0: one 'or' after the first term is the group value 1",
    body: request_bytes(terms: term_bits, groups: [1]),
    value: WhoRequest(terms: values, group_values: [1]),
  )
  assert_request(
    name: "0x140646ff0: an 'or' after the first and after the second term is [1, 2], as the client wrote them",
    body: request_bytes(terms: term_bits, groups: [1, 2]),
    value: WhoRequest(terms: values, group_values: [1, 2]),
  )
}

pub fn a_who_request_with_a_term_kind_above_eight_is_refused_test() -> Nil {
  use <- owned_test.run(5000)
  // The client's writer fails on a kind of 9 or more (0x14007f0c0 under 0x14007f270), so it never
  // sends one; the reader refuses it, and the connection ends.
  list.each(number_support.counting(from: 9, count: 7), fn(kind) {
    assert who_request.decode(
        request_bytes(terms: [[#(4, kind), #(32, 0), #(32, 0)]], groups: []),
      )
      == Error(bit_stream.UnexpectedValue(field: "who_term", value: kind))
      as {
        "opcode.0x959: a term of kind " <> int.to_string(kind) <> " is refused"
      }
  })
}

pub fn a_who_request_cut_short_is_refused_test() -> Nil {
  use <- owned_test.run(5000)
  // Every shorter run of each vector above ends inside a field (`assert_codec`); the rows here are
  // the counts the bytes after them cannot hold, which the decoder refuses before it reads one.
  let rows = [
    #("a term count of 1 with no term after it", [#(32, 1)]),
    #("a term count of 5 with one term after it", [
      #(32, 5),
      #(4, 1),
      #(14, 1),
    ]),
    #("the largest term count with nothing after it", [#(32, 0xFFFFFFFF)]),
    #("no terms and a group count of 3 with one value after it", [
      #(32, 0),
      #(32, 3),
      #(32, 1),
    ]),
    #("no terms and the largest group count", [#(32, 0), #(32, 0xFFFFFFFF)]),
  ]
  list.each(rows, fn(row) {
    let #(name, bits) = row
    assert who_request.decode(message_support.packed(bits))
      == Error(bit_stream.EndOfData)
      as { "a reader that runs out of bytes refuses: " <> name }
  })
}

pub fn a_who_request_player_name_round_trips_test() -> Nil {
  use <- owned_test.run(60_000)
  let text =
    qcheck.generic_string(
      qcheck.uniform_codepoint(),
      qcheck.bounded_int(from: 0, to: 40),
    )
  let term = who_term_generator(text)
  let request = {
    use terms <- qcheck.bind(qcheck.generic_list(
      term,
      qcheck.bounded_int(from: 0, to: 6),
    ))
    use group_values <- qcheck.map(qcheck.generic_list(
      message_support.unsigned_of(32),
      qcheck.bounded_int(from: 0, to: 4),
    ))
    WhoRequest(terms:, group_values:)
  }
  use value <- qcheck.given(request)
  let assert Ok(bytes) = who_request.encode(value) as "the value encodes"
  assert who_request.decode(bytes) == Ok(value)
    as "opcode.0x959: a request decodes to the value it was encoded from"
}

/// A term of any kind, its numbers at their widths and its text from `text`.
fn who_term_generator(
  text: qcheck.Generator(String),
) -> qcheck.Generator(WhoTerm) {
  let bits = message_support.unsigned_of
  qcheck.from_generators(
    qcheck.map2(bits(32), bits(32), fn(lowest, top) {
      Level(WhoTermLevel(lowest:, top:))
    }),
    [
      qcheck.map(bits(14), fn(race_id) { Race(WhoTermRace(race_id:)) }),
      qcheck.map(bits(3), fn(path) { Path(WhoTermPath(path:)) }),
      qcheck.map(bits(14), fn(class_id) { Class(WhoTermClass(class_id:)) }),
      qcheck.map(bits(15), fn(world_zone_id) {
        Zone(WhoTermZone(world_zone_id:))
      }),
      qcheck.map(text, fn(text) { Guild(WhoTermGuild(text:)) }),
      qcheck.map(text, fn(text) { Player(WhoTermPlayer(text:)) }),
      qcheck.map(
        qcheck.tuple6(text, bits(14), bits(3), bits(14), bits(15), bits(14)),
        fn(parts) {
          let #(text, race_id, path, class_id, world_zone_id, second) = parts
          Word(WhoTermWord(
            text:,
            race_id:,
            path:,
            class_id:,
            world_zone_id:,
            second_world_zone_id: second,
          ))
        },
      ),
      qcheck.map(bits(14), fn(faction_id) {
        Faction(WhoTermFaction(faction_id:))
      }),
    ],
  )
}

/// The one-entry answer the client's own reader accepted whole.
fn oracle_entry() -> WhoEntry {
  WhoEntry(
    name: "",
    realm_name: "",
    level: 50,
    race_id: 1,
    class_id: 1,
    sex: 1,
    faction_id: 166,
    path: 3,
    world_zone_id: 1,
  )
}

pub fn a_who_answer_with_one_entry_matches_the_oracle_bytes_test() -> Nil {
  use <- owned_test.run(5000)
  message_support.assert_codec(
    name: "opcode.0x95a, client_oracle.py check 0x95a: one entry (empty name and realm, level 50, race 1, class 1, sex 1, faction 166, path 3, zone 1) and result 1, 126 of 128 bits read",
    body: message_support.hex("01 00 00 00 00 00 32 00 00 00 21 64 0a 2c 00 10"),
    value: WhoResponse(entries: [oracle_entry()], result: 1),
    encode: who_response.encode,
    decode: who_response.decode,
  )
}

pub fn a_who_answer_with_no_entry_is_34_bits_test() -> Nil {
  use <- owned_test.run(5000)
  message_support.assert_codec(
    name: "opcode.0x95a, client_oracle.py check 0x95a: no entry and result 1 read 34 bits (5 bytes)",
    body: message_support.hex("00 00 00 00 01"),
    value: WhoResponse(entries: [], result: 1),
    encode: who_response.encode,
    decode: who_response.decode,
  )
}

pub fn a_who_answer_field_wider_than_its_bits_is_refused_by_the_encoder_test() -> Nil {
  use <- owned_test.run(5000)
  // One row per field of the entry: the value just over the width the reader takes (0x14007f410).
  let entry = oracle_entry()
  let rows = [
    #("race", 5, 32, WhoEntry(..entry, race_id: 32)),
    #("class", 5, 32, WhoEntry(..entry, class_id: 32)),
    #("sex", 2, 4, WhoEntry(..entry, sex: 4)),
    #("faction", 14, 16_384, WhoEntry(..entry, faction_id: 16_384)),
    #("path", 3, 8, WhoEntry(..entry, path: 8)),
    #("zone", 15, 32_768, WhoEntry(..entry, world_zone_id: 32_768)),
  ]
  list.each(rows, fn(row) {
    let #(name, bits, value, entry) = row
    let encoded = who_response.encode(WhoResponse(entries: [entry], result: 0))
    assert result.is_error(encoded)
      as {
        "opcode.0x95a: the "
        <> name
        <> " of "
        <> int.to_string(value)
        <> " does not fit "
        <> int.to_string(bits)
        <> " bits, so the encoder refuses it"
      }
    assert string.contains(
      case encoded {
        Error(error) -> bit_stream.describe_encode(error)
        Ok(_) -> ""
      },
      int.to_string(value),
    )
      as { "the refusal names the value " <> int.to_string(value) }
  })
}

pub fn a_who_answer_round_trips_test() -> Nil {
  use <- owned_test.run(60_000)
  let bits = message_support.unsigned_of
  let text =
    qcheck.generic_string(
      qcheck.uniform_codepoint(),
      qcheck.bounded_int(from: 0, to: 30),
    )
  let entry =
    qcheck.map2(
      qcheck.tuple4(text, text, bits(32), bits(5)),
      qcheck.tuple5(bits(5), bits(2), bits(14), bits(3), bits(15)),
      fn(first, second) {
        let #(name, realm_name, level, race_id) = first
        let #(class_id, sex, faction_id, path, world_zone_id) = second
        WhoEntry(
          name:,
          realm_name:,
          level:,
          race_id:,
          class_id:,
          sex:,
          faction_id:,
          path:,
          world_zone_id:,
        )
      },
    )
  let answer = {
    use entries <- qcheck.bind(qcheck.generic_list(
      entry,
      qcheck.bounded_int(from: 0, to: 5),
    ))
    // The three result values the rule sends are 0, 1 and 2, in the 2 bits.
    use result <- qcheck.map(qcheck.bounded_int(from: 0, to: 2))
    WhoResponse(entries:, result:)
  }
  use value <- qcheck.given(answer)
  let assert Ok(bytes) = who_response.encode(value) as "the value encodes"
  assert who_response.decode(bytes) == Ok(value)
    as "opcode.0x95a: an answer decodes to the value it was encoded from"
}
