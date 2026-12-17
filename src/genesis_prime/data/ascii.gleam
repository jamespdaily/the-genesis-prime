//// The ASCII character tests of the server's text: a digit, a letter, a letter or digit and
//// a hexadecimal digit, each on one grapheme. A text that is empty or longer than one grapheme
//// is none of them, and so is a letter or digit of another script: the names, links and
//// numbers the server reads are written in ASCII, and the client's own text holds no letter
//// of another script beside them.

import gleam/list
import gleam/string

/// Whether the grapheme is one of `0` to `9`.
pub fn is_digit(grapheme: String) -> Bool {
  in_ranges(grapheme, [#(0x30, 0x39)])
}

/// Whether the grapheme is one of `a` to `z` or `A` to `Z`.
pub fn is_letter(grapheme: String) -> Bool {
  in_ranges(grapheme, [#(0x41, 0x5A), #(0x61, 0x7A)])
}

/// The Latin-1 and Latin Extended letters of the client's text rules, beyond A to Z and a to z
/// (`IsTextRuleLetter 0x1403e09d0`).
pub const text_rule_letters =
  "ÀÁÂÄÆÇÈÉÊËÌÍÎÏÑÒÓÔÖÙÚÛÜÝßàáâäæçèéêëìíîïñòóôöùúûüýÿŒœŸ"

/// Whether the grapheme is a letter of the client's text rules (`InitTextRules 0x1403e0b60`,
/// `CheckTextRule 0x1403e1170`): A to Z, a to z or one of `text_rule_letters`.
pub fn is_text_rule_letter(grapheme: String) -> Bool {
  is_letter(grapheme) || string.contains(text_rule_letters, grapheme)
}

/// Whether the grapheme is an ASCII letter or digit.
pub fn is_alphanumeric(grapheme: String) -> Bool {
  in_ranges(grapheme, [#(0x30, 0x39), #(0x41, 0x5A), #(0x61, 0x7A)])
}

/// Whether the grapheme is a digit or one of `a` to `f` or `A` to `F`.
pub fn is_hex_digit(grapheme: String) -> Bool {
  in_ranges(grapheme, [#(0x30, 0x39), #(0x41, 0x46), #(0x61, 0x66)])
}

/// Whether the grapheme is a digit or one of `a` to `f`, the hex digits of a lower-case
/// text such as a digest.
pub fn is_lowercase_hex_digit(grapheme: String) -> Bool {
  in_ranges(grapheme, [#(0x30, 0x39), #(0x61, 0x66)])
}

/// Whether the text is one code point and it lies within one of the ranges, ends included.
fn in_ranges(text: String, ranges: List(#(Int, Int))) -> Bool {
  case string.to_utf_codepoints(text) {
    [codepoint] -> {
      let point = string.utf_codepoint_to_int(codepoint)
      list.any(ranges, fn(range) { range.0 <= point && point <= range.1 })
    }
    _ -> False
  }
}

/// Whether the grapheme is one of `A` to `Z`.
pub fn is_capital_letter(grapheme: String) -> Bool {
  in_ranges(grapheme, [#(0x41, 0x5A)])
}

/// Whether the grapheme is a digit or one of `A` to `F`, the hex digits of an upper-case
/// text such as a seed.
pub fn is_uppercase_hex_digit(grapheme: String) -> Bool {
  in_ranges(grapheme, [#(0x30, 0x39), #(0x41, 0x46)])
}

/// Whether the grapheme is an ASCII letter, a digit or an underscore, the characters of a
/// Gleam name.
pub fn is_identifier_character(grapheme: String) -> Bool {
  is_alphanumeric(grapheme) || grapheme == "_"
}
