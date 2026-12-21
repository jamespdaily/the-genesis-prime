//// The press-advance rule: a test that writes to a game connection and then advances the
//// driven clock, with no read of that connection between, lets the server's answer race
//// the clock.

import code_rule/source.{type Breach, type SourceFile}

/// The most sites the real tree may hold.
pub const most_rows = 0

/// Every place a test advances the clock while a connection it wrote to is unread.
pub fn breaches(files _files: List(SourceFile)) -> List(Breach) {
  panic as "the press-advance rule is not built"
}
