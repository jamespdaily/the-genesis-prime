//// The client's text file as the server reads it (`genesis_prime/data/language_file`), by the
//// layout of the fact file's `language_file.layout` and the client's lookup
//// (`GetLocalizedText`, 0x14034bdd0):
//// - each text is found by its id, and an id the file lacks gives none;
//// - a file the client's reader would not take is refused, by its magic, its entries, its
////   text, its ids' order or an offset past the text; a text that is not UTF-16 or has no
////   terminating zero is refused when it is asked for.

import genesis_prime/data/language_file
import gleam/bit_array
import gleam/dict
import gleam/option.{None, Some}
import support/language_file_support
import tools/owned_test

fn read(bytes bytes: BitArray) -> language_file.LanguageFile {
  let assert Ok(file) = language_file.read(bytes:) as "the file is read"
  file
}

pub fn each_text_is_found_by_its_id_test() -> Nil {
  use <- owned_test.run(5000)
  let file =
    read(
      bytes: language_file_support.bytes(texts: [
        #(30, "third"),
        #(10, "first"),
        #(20, "Outbreak Squirg{p:Outbreak Squirg}"),
        #(40, "naïve 😀"),
      ]),
    )
  assert language_file.text(file:, text_id: 10) == Ok(Some("first"))
  assert language_file.text(file:, text_id: 20)
    == Ok(Some("Outbreak Squirg{p:Outbreak Squirg}"))
  assert language_file.text(file:, text_id: 30) == Ok(Some("third"))
  assert language_file.text(file:, text_id: 40) == Ok(Some("naïve 😀"))
    as "a text of two-byte units and a surrogate pair is decoded"
}

pub fn an_id_the_file_lacks_gives_no_text_test() -> Nil {
  use <- owned_test.run(5000)
  let file =
    read(bytes: language_file_support.bytes(texts: [#(10, "a"), #(20, "b")]))
  assert language_file.text(file:, text_id: 5) == Ok(None)
    as "before the first id"
  assert language_file.text(file:, text_id: 15) == Ok(None) as "between two ids"
  assert language_file.text(file:, text_id: 25) == Ok(None)
    as "after the last id"
  let empty = read(bytes: language_file_support.bytes(texts: []))
  assert language_file.text(file: empty, text_id: 1) == Ok(None)
    as "a file with no entries holds no text"
}

pub fn a_file_the_clients_reader_would_not_take_is_refused_test() -> Nil {
  use <- owned_test.run(5000)
  let good = language_file_support.bytes(texts: [#(10, "a"), #(20, "b")])
  assert language_file.read(bytes: <<"XETL":utf8>>)
    == Error(language_file.TooShort)
    as "a file shorter than the header"
  let assert Ok(after_the_magic) =
    bit_array.slice(good, 4, bit_array.byte_size(good) - 4)
    as "the bytes after the magic"
  assert language_file.read(bytes: bit_array.append(
      <<"XETX":utf8>>,
      after_the_magic,
    ))
    == Error(language_file.WrongMagic)
  let assert Ok(without_the_text) =
    bit_array.slice(good, 0, bit_array.byte_size(good) - 6)
    as "the file without its last text"
  assert language_file.read(bytes: without_the_text)
    == Error(language_file.TextPastTheEnd(length: 4))
    as "the header says 4 characters and the file ends before them"
  let assert Ok(without_the_entries) = bit_array.slice(good, 0, 0x60 + 8)
    as "the file ends inside its two entries"
  assert language_file.read(bytes: without_the_entries)
    == Error(language_file.EntriesPastTheEnd(count: 2))
}

pub fn ids_out_of_order_and_an_offset_past_the_text_are_refused_test() -> Nil {
  use <- owned_test.run(5000)
  let header = fn(count, length) {
    <<
      "XETL":utf8,
      0:size(480),
      count:32-little,
      0:32,
      0:64-little,
      length:64-little,
      { 8 * count }:64-little,
    >>
  }
  let unit = <<0x61:16-little, 0:16-little>>
  assert language_file.read(
      bytes: bit_array.concat([
        header(2, 2),
        <<20:32-little, 0:32-little, 10:32-little, 0:32-little>>,
        unit,
      ]),
    )
    == Error(language_file.IdsOutOfOrder(before: 20, after: 10))
    as "the entries are sorted by id, as the client's binary search needs"
  assert language_file.read(
      bytes: bit_array.concat([
        header(1, 2),
        <<10:32-little, 2:32-little>>,
        unit,
      ]),
    )
    == Error(language_file.OffsetPastTheText(text_id: 10, offset: 2))
    as "a text starts inside the text block"
}

pub fn a_text_with_no_terminating_zero_or_no_utf_16_is_refused_when_asked_for_test() -> Nil {
  use <- owned_test.run(5000)
  let file =
    read(
      bytes: language_file_support.bytes_of_units(texts: [
        #(10, [0xD800]),
        #(20, [0x61, 0x62]),
      ]),
    )
  assert language_file.text(file:, text_id: 10)
    == Error(language_file.NotUtf16(text_id: 10))
    as "a lone high surrogate"
  assert language_file.text(file:, text_id: 20) == Ok(Some("ab"))
    as "the other text is not affected"
  let unterminated =
    read(
      bytes: bit_array.concat([
        <<
          "XETL":utf8,
          0:size(480),
          1:32-little,
          0:32,
          0:64-little,
          2:64-little,
          8:64-little,
        >>,
        <<10:32-little, 0:32-little>>,
        <<0x61:16-little, 0x62:16-little>>,
      ]),
    )
  assert language_file.text(file: unterminated, text_id: 10)
    == Error(language_file.NoTerminatingZero(text_id: 10))
    as "the text runs to the end of the text block with no zero"
}

pub fn texts_gives_the_texts_of_the_ids_the_file_has_and_refuses_the_first_bad_one_test() -> Nil {
  use <- owned_test.run(5000)
  let file =
    read(
      bytes: language_file_support.bytes(texts: [
        #(10, "first"),
        #(20, "second"),
      ]),
    )
  assert language_file.texts(file:, ids: [20, 15, 10])
    == Ok(dict.from_list([#(10, "first"), #(20, "second")]))
    as "the id the file lacks is left out"
  assert language_file.texts(file:, ids: []) == Ok(dict.new())
  let broken =
    read(
      bytes: language_file_support.bytes_of_units(texts: [
        #(10, [0xD800]),
        #(20, [0x61]),
      ]),
    )
  assert language_file.texts(file: broken, ids: [20, 10])
    == Error(language_file.NotUtf16(text_id: 10))
    as "a text that is not UTF-16 refuses the whole ask"
}
