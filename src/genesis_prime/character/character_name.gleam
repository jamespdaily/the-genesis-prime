//// A character's full name as the game uses it. The client checks a name by its
//// text rule 0 before it sends a create or a rename request (CheckTextRule
//// 0x1403e1170, rule 0): letters and exactly one space, the space neither first
//// nor last, 5 to 30 characters in all, case free. A letter is A to Z, a to z or
//// one of the 53 Latin-1 and Latin Extended letters the client lists
//// (IsTextRuleLetter 0x1403e09d0, `listed_letters`). The client finally gives a
//// text that passed to Windows' IsTextUnicode, which finds no illegal character
//// in a text of letters and one space; the rule does not ask it.
////
//// The server holds the rule in the database: the `character` table's
//// `character_name_follows_rule_0` check (migration 0014) refuses a name that
//// breaks it, and the store answers the create or the rename with the client's
//// name-length result (genesis_prime/platform/store/store). This module holds the letters the
//// check's pattern is written from, which a test reads against the table, the fold of a
//// name and `follows_rule_0`, which a request that names a character is checked by before
//// the store is asked.

import gleam/list
import gleam/string

/// The Latin-1 and Latin Extended letters of the client's list, beyond A to Z
/// and a to z (IsTextRuleLetter 0x1403e09d0).
pub const listed_letters =
  "ÀÁÂÄÆÇÈÉÊËÌÍÎÏÑÒÓÔÖÙÚÛÜÝßàáâäæçèéêëìíîïñòóôöùúûüýÿŒœŸ"

/// The name folded as the database's unique index folds it (migration 0005,
/// ICU's `lower`), which is how two names that differ only in case are one name.
/// A test compares it with the database's fold for every letter the rule takes.
pub fn fold(name name: String) -> String {
  string.lowercase(name)
}

/// Whether a name follows text rule 0 (CheckTextRule 0x1403e1170): 5 to 30 characters, each a
/// letter of A to Z, a to z or `listed_letters` or the one space, which is neither first nor
/// last. The table's check holds the same rule.
pub fn follows_rule_0(name name: String) -> Bool {
  let characters = string.to_graphemes(name)
  let count = list.length(characters)
  let spaces = list.count(characters, fn(character) { character == " " })
  count >= 5
  && count <= 30
  && spaces == 1
  && !string.starts_with(name, " ")
  && !string.ends_with(name, " ")
  && list.all(characters, fn(character) {
    character == " " || is_letter(character:)
  })
}

fn is_letter(character character: String) -> Bool {
  case string.to_utf_codepoints(character) {
    [codepoint] -> {
      let value = string.utf_codepoint_to_int(codepoint)
      { value >= 0x41 && value <= 0x5a }
      || { value >= 0x61 && value <= 0x7a }
      || string.contains(listed_letters, character)
    }
    _ -> False
  }
}
