//// The texts the load's work-order rows are joined by (`derivation.texts_of`): the texts of
//// the ids asked for from the client's text file, or the sentence for why the file cannot be
//// read.

import genesis_prime/root/table_loader/derivation
import gleam/dict
import support/language_file_support
import tools/owned_test

pub fn the_texts_are_those_of_the_ids_the_file_has_test() -> Nil {
  use <- owned_test.run(60_000)
  use file <- language_file_support.with_texts(texts: [#(10, "first")])
  assert derivation.texts_of(file:)([10, 99])
    == Ok(dict.from_list([#(10, "first")]))
}

pub fn a_missing_file_is_a_sentence_that_names_it_test() -> Nil {
  use <- owned_test.run(60_000)
  assert derivation.texts_of(file: "/nonexistent/folder/en-US.bin")([10])
    == Error(
      "the client's text file /nonexistent/folder/en-US.bin is unreadable: No such file or directory",
    )
}

pub fn a_refused_file_and_a_text_that_is_not_utf_16_are_sentences_that_say_why_test() -> Nil {
  use <- owned_test.run(60_000)
  assert {
      use file <- language_file_support.with_bytes(bytes: <<"not a text file">>)
      derivation.texts_of(file:)([10])
    }
    == Error("the language file is shorter than its header")
  assert {
      use file <- language_file_support.with_bytes(
        bytes: language_file_support.bytes_of_units(texts: [#(10, [0xD800])]),
      )
      derivation.texts_of(file:)([10])
    }
    == Error("text 10 is not UTF-16")
}
