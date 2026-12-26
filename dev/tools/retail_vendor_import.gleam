//// The vendor import's run over a database.

import pog
import tools/dev_database
import tools/jabbithole_page
import tools/retail_creature_vendor.{type Inputs, type Outcome}
import tools/retail_drop_import.{type Mode}

/// What a run did.
pub type Done {
  Done(outcomes: List(Outcome), vendors: Int, items: Int)
}

/// Why a run did not finish; nothing was written.
pub type Failure {
  RecordRefused(refusal: jabbithole_page.Refusal)
  ItemRefused(refusal: retail_creature_vendor.Refusal)
  ReadTooSmall(writing: Int, active: Int)
  Database(failure: dev_database.Failure)
}

/// Runs the import of the file's text over the client's `context`.
pub fn run(
  db _db: pog.Connection,
  text _text: String,
  context _context: Inputs,
  mode _mode: Mode,
) -> Result(Done, Failure) {
  Ok(Done(outcomes: [], vendors: 0, items: 0))
}
