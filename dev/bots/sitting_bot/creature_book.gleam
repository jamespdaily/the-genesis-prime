//// The creatures a sitting bot has been shown: the Creature2 id of each unit a
//// 0x0262 made a creature of, kept until the unit's 0x0355, and the time each
//// Creature2 id was first shown.
////
//// ```
//// creature 0x0262 ─▶ shown ─▶ Added | Repeated(kept)  ─▶ line
////                 └▶ sighted (an Added creature) ─▶ first_sighting
//// unit's 0x0355   ─▶ gone
//// ```
////
//// - A unit id the book holds, shown again, changes nothing: the client's
////   HandleMessage0262 (0x1403d9760) builds no second unit for a known id and
////   the old unit stays (fairly sure, from the trace), so the first creature
////   stays here too.
//// - A removal frees the id: the client removes the unit at its 0x0355
////   (opcode.0x355), so a later 0x0262 of that id is a new unit.
//// - The type data of a creature's 0x0262 is its Creature2 id in 18 bits
////   (opcode.0x262.creature), and 0 builds a unit with no creature.
//// - The first time a Creature2 id was shown stays, as the first creature of a unit
////   does: a removal does not take it back, and another unit that shows the id
////   again does not move it. It is the bot's own tooling, kept by the Creature2 id
////   and not by the unit, so that a check that counts from the first sight reads one
////   place; the client keeps no such time.

import genesis_prime/data/gap
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int

/// The creatures the bot has been shown, by unit id, and the time each Creature2 id
/// was first shown, by Creature2 id.
pub opaque type Book {
  Book(creatures: Dict(Int, Int), first_shown: Dict(Int, Int))
}

/// What the book did with a creature it was shown.
pub type Shown {
  /// The unit was not in the book, and now is.
  Added
  /// The unit was in the book: the book is as it was, and keeps this Creature2 id.
  Repeated(kept: Int)
}

/// A book of no creature.
pub fn new() -> Book {
  Book(creatures: dict.new(), first_shown: dict.new())
}

/// The book after a creature is shown for a unit, and what it did. The first
/// creature of a unit stays.
pub fn shown(
  book book: Book,
  unit_id unit_id: Int,
  creature_id creature_id: Int,
) -> #(Book, Shown) {
  case dict.get(book.creatures, unit_id) {
    Ok(kept) -> #(book, Repeated(kept:))
    Error(Nil) -> #(
      Book(..book, creatures: dict.insert(book.creatures, unit_id, creature_id)),
      Added,
    )
  }
}

/// The book after the unit is removed: nothing changes for a unit it does not hold.
pub fn gone(book book: Book, unit_id unit_id: Int) -> Book {
  Book(..book, creatures: dict.delete(book.creatures, unit_id))
}

/// The book after a creature of this Creature2 id is shown at `at_ms`, a time on the
/// caller's clock. The first time stays: a later one for the same Creature2 id, from
/// the same unit or another, changes nothing.
pub fn sighted(
  book book: Book,
  creature_id creature_id: Int,
  at_ms at_ms: Int,
) -> Book {
  use <- bool.guard(dict.has_key(book.first_shown, creature_id), book)
  Book(..book, first_shown: dict.insert(book.first_shown, creature_id, at_ms))
}

/// The time the Creature2 id was first shown, as the caller of `sighted` gave it, or
/// none for an id never shown. A unit's removal does not take it back.
pub fn first_sighting(
  book book: Book,
  creature_id creature_id: Int,
) -> Result(Int, Nil) {
  dict.get(book.first_shown, creature_id)
}

/// A unit the book holds as this Creature2 id: the lowest unit id when it holds several,
/// so the choice does not depend on the order of the dictionary.
pub fn unit_of(
  book book: Book,
  creature_id creature_id: Int,
) -> Result(Int, Nil) {
  unit_where(book:, creature_id:, keep: fn(_) { True })
}

/// The lowest unit id the book holds as this Creature2 id among those `keep` accepts.
pub fn unit_where(
  book book: Book,
  creature_id creature_id: Int,
  keep keep: fn(Int) -> Bool,
) -> Result(Int, Nil) {
  dict.fold(book.creatures, Error(Nil), fn(lowest, unit_id, held) {
    case held == creature_id && keep(unit_id), lowest {
      True, Ok(known) -> Ok(int.min(known, unit_id))
      True, Error(Nil) -> Ok(unit_id)
      False, _ -> lowest
    }
  })
}

/// The Creature2 id the book holds for the unit.
pub fn creature_of(book book: Book, unit_id unit_id: Int) -> Result(Int, Nil) {
  dict.get(book.creatures, unit_id)
}

/// The line a person reads for a creature shown: this project's own wording
/// (a marked guess), naming the unit and the Creature2 id, and for a repeat the
/// id kept as well.
pub fn line(
  unit_id unit_id: Int,
  creature_id creature_id: Int,
  shown shown: Shown,
) -> String {
  let unit = "creature unit " <> int.to_string(unit_id)
  case shown {
    Added -> unit <> " is " <> creature_name(creature_id)
    Repeated(kept:) ->
      unit
      <> " shown again as "
      <> creature_name(creature_id)
      <> ", kept as "
      <> creature_name(kept)
  }
}

/// How a line names a creature: its Creature2 id, or none for id 0, which the
/// client builds as a unit with no creature.
fn creature_name(creature_id: Int) -> String {
  case creature_id {
    0 -> "no creature"
    _ -> "Creature2 " <> int.to_string(creature_id)
  }
}

/// What the sitting bot's book leaves undone.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Sitting bot creatures",
      missing: "a unit that a player, a ghost or a static object holds: the book models creatures only, so a creature shown under an id one of them holds is booked, where the client keeps the first unit",
    ),
    gap.Entry(
      area: "Sitting bot creatures",
      missing: "a creature whose Creature2 id has no row in the Creature2 table: the bot reads no table and books it, where the client refuses the unit and builds none",
    ),
    gap.Entry(
      area: "Sitting bot creatures",
      missing: "a change of world: what the client does with its known units then is not traced, and the bot sends no teleport, so the book is cleared by nothing but the end of the connection",
    ),
    gap.Entry(
      area: "Sitting bot creatures",
      missing: "the creature's name: a line gives its Creature2 id only",
    ),
  ]
}
