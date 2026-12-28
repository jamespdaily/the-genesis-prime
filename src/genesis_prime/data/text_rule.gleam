//// The client's text rules over a text's UTF-16 units (`InitTextRules 0x1403e0b60`,
//// `CheckTextRule 0x1403e1170`): a rule gives the fewest and the most units a text may hold and
//// whether line breaks are allowed, and the units `IsTextRuleCharacterAllowed` refuses are
//// refused in every rule.

import genesis_prime/data/ascii
import genesis_prime/data/message/bit_stream
import gleam/list
import gleam/string

/// Whether `IsTextRuleCharacterAllowed` refuses the UTF-16 unit (`0x1403e0ae0`): 0x00 to 0x1e,
/// 0x7f to 0x9f, the no-break space 0xa0, 0xad, 0xd0a, 0x2028, 0x2029, 0xfdd0 to 0xfdef, 0xfeff
/// and 0xfffe and above.
pub fn refused_unit(unit: Int) -> Bool {
  unit < 0x1f
  || unit == 0xa0
  || { unit >= 0x7f && unit <= 0x9f }
  || unit == 0xad
  || unit == 0x2028
  || unit == 0x2029
  || unit == 0xd0a
  || unit == 0xfeff
  || { unit >= 0xfdd0 && unit <= 0xfdef }
  || unit >= 0xfffe
}

/// Whether a text passes a rule of `least` to `most` UTF-16 units, none refused: the line breaks
/// 0x0a and 0x0d are let through when `line_breaks_allowed` (the rule's flag 0x40).
pub fn fits(
  text text: String,
  least least: Int,
  most most: Int,
  line_breaks_allowed line_breaks_allowed: Bool,
) -> Bool {
  let units = bit_stream.utf16_units(text)
  let count = list.length(units)
  count >= least
  && count <= most
  && !list.any(units, fn(unit) {
    refused_unit(unit) && !{ line_breaks_allowed && is_line_break(unit) }
  })
}

/// A character's full name (text rule 0, CheckTextRule 0x1403e1170): 5 to 30 characters, each
/// a letter of A to Z, a to z or one of the client's listed letters, or the one space, which is
/// neither first nor last.
pub fn character_name_fits(name: String) -> Bool {
  let characters = string.to_graphemes(name)
  let count = list.length(characters)
  let spaces = list.count(characters, fn(character) { character == " " })
  count >= 5
  && count <= 30
  && spaces == 1
  && !string.starts_with(name, " ")
  && !string.ends_with(name, " ")
  && list.all(characters, fn(character) {
    character == " " || ascii.is_text_rule_letter(character)
  })
}

/// Whether `name` is `least` to `most` of the text rules' letters and the digits, with no space:
/// the client's flags 0x30, as its text rules 10 (`0x1403e0b60.rule_10`) and 18
/// (`0x1403e0b60.account_rules`) have them (`0x1403e1170`).
pub fn letters_and_digits_fit(
  name name: String,
  least least: Int,
  most most: Int,
) -> Bool {
  let characters = string.to_graphemes(name)
  let count = list.length(characters)
  count >= least
  && count <= most
  && list.all(characters, fn(character) {
    ascii.is_digit(character) || ascii.is_text_rule_letter(character)
  })
}

/// A guild rank's name (text rule 4): 1 to 16 units the client lets through, with no space
/// first or last.
pub fn rank_name_fits(name: String) -> Bool {
  one_line_name_fits(name, most: 16)
}

/// A guild bank tab's name (text rule 5): 1 to 20 units the client lets through, with no space
/// first or last.
pub fn bank_tab_name_fits(name: String) -> Bool {
  one_line_name_fits(name, most: 20)
}

fn one_line_name_fits(name: String, most most: Int) -> Bool {
  fits(text: name, least: 1, most:, line_breaks_allowed: False)
  && !string.starts_with(name, " ")
  && !string.ends_with(name, " ")
}

fn is_line_break(unit: Int) -> Bool {
  unit == 0x0a || unit == 0x0d
}
