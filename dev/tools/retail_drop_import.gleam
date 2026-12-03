//// The drop import's run over a database: reads the record's text, plans each creature's
//// list and writes them in one transaction. Stub.

import gleam/option.{type Option, None}
import pog
import tools/dev_database
import tools/jabbithole_drops
import tools/retail_creature_drops.{type Inputs, type Outcome}

/// What the run does with the lists it counted.
pub type Mode {
  /// Writes, but refuses a read under half of the active lists unless `accept_smaller`.
  Write(accept_smaller: Bool)
  /// Counts and writes nothing.
  DryRun
}

/// How the active retail-record lists stood against the import's lists.
pub type Counts {
  Counts(inserted: Int, changed: Int, retired: Int, unchanged: Int)
}

/// What a run did.
pub type Done {
  Done(
    outcomes: List(Outcome),
    counts: Counts,
    variants_skipped: Int,
    run: Option(Int),
  )
}

/// Why a run did not finish; nothing was written.
pub type Failure {
  RecordRefused(refusal: jabbithole_drops.Refusal)
  NoSpawns(groups_read: Int)
  ReadTooSmall(writing: Int, active: Int)
  RowRefused(constraint: String)
  Database(failure: dev_database.Failure)
}

/// Runs the import of the file's text over the client's `context`.
pub fn run(
  db _db: pog.Connection,
  text _text: String,
  context _context: Inputs,
  mode _mode: Mode,
) -> Result(Done, Failure) {
  Ok(Done(
    outcomes: [],
    counts: Counts(inserted: 0, changed: 0, retired: 0, unchanged: 0),
    variants_skipped: 0,
    run: None,
  ))
}
