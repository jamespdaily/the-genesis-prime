//// The pong-barrier rule. Not built yet.

import code_rule/source.{type Breach, type SourceFile}

/// A function on the list, with its row's line of the list file (from 1).
pub type Listed {
  Listed(module: String, function: String, line: Int)
}

/// The list of functions that may read a pong.
pub const list_path = "test/code_rule/pong_barriers.txt"

/// The most rows the list may hold.
pub const most_rows = 0

/// The list as its file writes it.
pub fn parse_list(text _text: String) -> List(Listed) {
  panic as "the pong-barrier rule is not built"
}

/// The breaches of the rule.
pub fn breaches(
  files _files: List(SourceFile),
  listed _listed: List(Listed),
  most_rows _most_rows: Int,
) -> List(Breach) {
  panic as "the pong-barrier rule is not built"
}
