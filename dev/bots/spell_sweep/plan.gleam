//// What the server's spell plans say about each row the sweep presses: planned, or left out and
//// listed with the sentence that says why. A row that is neither contradicts the plans and fails
//// the part. The raw rows say what the server must do (`expect`); this says what the server
//// built, so the sweep can tell a refusal the plans explain from one they do not.

import bots/spell_sweep/expect.{type Expected}
import genesis_prime/data/table/loader/store as table_store

/// What the plans hold of one row.
pub type Status {
  /// A plan is built for the row: the server casts it.
  Planned
  /// The plans leave the row out, with the sentence that says what the server does not build.
  Unplanned(sentence: String)
  /// The row is neither planned nor listed: the plans contradict themselves.
  Unlisted
}

/// The plans and the lists of what they leave out, read from the tables once.
pub opaque type Plan {
  Plan
}

/// The plan of the tables.
pub fn of_tables(tables _tables: table_store.Tables) -> Plan {
  Plan
}

/// The status of the row, which is `tier` of its ability: tier 1 is the ability's own row.
pub fn status(plan _plan: Plan, row _row: Expected, tier _tier: Int) -> Status {
  Unlisted
}

/// Whether the plans hold the row.
pub fn is_planned(plan plan: Plan, row row: Expected, tier tier: Int) -> Bool {
  status(plan:, row:, tier:) == Planned
}
