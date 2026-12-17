//// The charges a player holds of each ability that uses them: how many it holds, when
//// one comes back, and what the client is told.
////
//// Not built yet: each function gives the wrong answer for every case, so a test of the
//// rule fails at it.

import genesis_prime/data/table/id.{type Spell4BaseId}
import genesis_prime/data/table/spell4.{type Spell4}
import gleam/dict.{type Dict}
import gleam/option.{type Option, None}

/// The charge data of one Spell4 row: the most the player holds, the time of one
/// recharge step and the charges a step gives back.
pub type Charges {
  Charges(most: Int, recharge_ms: Int, recharge_count: Int)
}

/// What the connection does for the rule, in order.
pub type Effect {
  /// Tell the client the charges held of the base (message 0x914).
  Tell(base: Spell4BaseId, held: Int)
  /// Start a recharge step of the base that ends after this long.
  StartStep(base: Spell4BaseId, after_ms: Int)
}

/// The charges held of each ability, by Spell4Base id, and whether a step runs.
pub opaque type Book {
  Book(entries: Dict(Int, Entry))
}

type Entry {
  Entry(held: Int, running: Bool)
}

/// The charge data of a Spell4 row, none when the row has none.
pub fn of_row(row _row: Spell4) -> Option(Charges) {
  None
}

/// A player who has just entered: every ability holds its most.
pub fn new() -> Book {
  Book(entries: dict.new())
}

/// The charges held of the base under this row's data.
pub fn held(
  book _book: Book,
  base _base: Spell4BaseId,
  charges _charges: Charges,
) -> Int {
  let Entry(held:, running: _) = Entry(held: 0, running: False)
  held
}

/// Whether a press of the ability may go on: it uses no charges, or holds one.
pub fn pressable(
  book _book: Book,
  base _base: Spell4BaseId,
  charges charges: Option(Charges),
) -> Bool {
  option.is_some(charges)
}

/// A cast spends one charge.
pub fn spend(
  book book: Book,
  base _base: Spell4BaseId,
  charges _charges: Charges,
) -> #(Book, List(Effect)) {
  #(book, [])
}

/// A recharge step of the base ends.
pub fn step_ended(
  book book: Book,
  base _base: Spell4BaseId,
  charges _charges: Charges,
) -> #(Book, List(Effect)) {
  #(book, [])
}
