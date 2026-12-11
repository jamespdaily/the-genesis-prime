//// The book a sitting bot keeps of the creatures it is shown
//// (`bots/sitting_bot/creature_book`), and the line it prints for each. Expected
//// values come from these places.
//// - The client's HandleMessage0262 (0x1403d9760): a 0x0262 for a unit id the
////   client already holds changes nothing, so the first unit stays (fairly sure,
////   from the trace).
//// - `opcode.0x355`: the client raises UnitDestroyed and removes the unit, so a
////   later 0x0262 of that id builds a new unit.
//// - `opcode.0x262.creature`: a creature's type data is its Creature2 id in 18 bits
////   (0 to 262143), and 0 builds a unit with no creature.
//// - The wording of the lines is this project's own, a marked guess.

import bots/sitting_bot/creature_book.{Added, Repeated}
import gleam/list
import qcheck
import tools/owned_test

pub fn the_creature_book_adds_ignores_a_repeat_and_forgets_a_removed_unit_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(book, first) =
    creature_book.shown(
      book: creature_book.new(),
      unit_id: 7,
      creature_id: 24_099,
    )
  assert first == Added as "a creature of an unbooked unit is added"
  assert creature_book.creature_of(book:, unit_id: 7) == Ok(24_099)
    as "the book holds the creature under its unit"
  let #(same, repeat) =
    creature_book.shown(book:, unit_id: 7, creature_id: 24_099)
  assert repeat == Repeated(kept: 24_099)
    as "the same unit shown again with the same creature is a repeat"
  assert same == book as "a repeat leaves the book as it was"
  let #(other, other_repeat) =
    creature_book.shown(book:, unit_id: 7, creature_id: 25_676)
  assert other_repeat == Repeated(kept: 24_099)
    as "the same unit shown again with another creature is a repeat that names the one kept"
  assert creature_book.creature_of(book: other, unit_id: 7) == Ok(24_099)
    as "the first creature stays, as the client's first unit stays"
  let gone = creature_book.gone(book:, unit_id: 7)
  assert creature_book.creature_of(book: gone, unit_id: 7) == Error(Nil)
    as "a removed unit leaves the book"
  assert creature_book.gone(book:, unit_id: 9) == book
    as "a removal of an unbooked unit changes nothing"
  let #(reused, reused_added) =
    creature_book.shown(book: gone, unit_id: 7, creature_id: 25_676)
  assert reused_added == Added
    as "a unit id shown again after its removal is a new creature"
  assert creature_book.creature_of(book: reused, unit_id: 7) == Ok(25_676)
    as "the reused id holds the new creature, not the old one"
  let #(none, none_added) =
    creature_book.shown(book:, unit_id: 8, creature_id: 0)
  assert none_added == Added as "creature id 0 is booked"
  assert creature_book.creature_of(book: none, unit_id: 8) == Ok(0)
    as "id 0 is held as it came: the client builds a unit with no creature"
  let #(largest, largest_added) =
    creature_book.shown(book:, unit_id: 10, creature_id: 262_143)
  assert largest_added == Added as "the largest 18-bit id is booked"
  assert creature_book.creature_of(book: largest, unit_id: 10) == Ok(262_143)
    as "the largest 18-bit id is held whole"
  holds_the_first_creature_shown_since_each_units_last_removal()
}

pub fn a_creature_keeps_the_time_it_was_first_shown_after_its_unit_leaves_and_another_unit_shows_it_again_test() -> Nil {
  use <- owned_test.run(5000)
  // The book's own rule: the first creature of a unit stays (the header of
  // `creature_book`). The time is kept for the Creature2 id, not for the unit, so a
  // unit's removal does not lose it.
  let guard = 30_280
  let first_unit = 7
  let other_unit = 8
  let shown_at = fn(book, unit_id, at_ms) {
    let #(book, _added) =
      creature_book.shown(book:, unit_id:, creature_id: guard)
    creature_book.sighted(book:, creature_id: guard, at_ms:)
  }
  let book = shown_at(creature_book.new(), first_unit, 5000)
  assert creature_book.first_sighting(book:, creature_id: guard) == Ok(5000)
    as "a creature shown at 5000 ms was first sighted at 5000"
  let book = shown_at(book, other_unit, 9000)
  assert creature_book.creature_of(book:, unit_id: other_unit) == Ok(guard)
    as "another unit shows the same Creature2 id and the book holds it"
  assert creature_book.first_sighting(book:, creature_id: guard) == Ok(5000)
    as "the same Creature2 id shown again by another unit at 9000 ms keeps 5000"
  let book = creature_book.gone(book:, unit_id: first_unit)
  let book = creature_book.gone(book:, unit_id: other_unit)
  assert creature_book.creature_of(book:, unit_id: first_unit) == Error(Nil)
    as "the units are out of the book"
  assert creature_book.first_sighting(book:, creature_id: guard) == Ok(5000)
    as "a removal of its units keeps the first sighting"
  let book = shown_at(book, first_unit, 12_000)
  assert creature_book.first_sighting(book:, creature_id: guard) == Ok(5000)
    as "a unit shown again after the removal does not reset the first sighting"
  assert creature_book.first_sighting(book:, creature_id: 25_676) == Error(Nil)
    as "a Creature2 id never shown has no first sighting"
}

/// One thing that happens to the book: a creature shown for a unit, or a unit
/// removed.
type Happening {
  Show(unit_id: Int, creature_id: Int)
  Remove(unit_id: Int)
}

/// The creature the book must hold for the unit after the happenings, read from
/// them and not by running the book: the creature of the first show after the
/// unit's last removal, and none when the last happening of the unit is a removal
/// or there is none.
fn expected(happenings: List(Happening), unit_id: Int) -> Result(Int, Nil) {
  let since_last_removal =
    list.reverse(happenings)
    |> list.take_while(fn(happening) { happening != Remove(unit_id) })
    |> list.reverse
  list.find_map(since_last_removal, fn(happening) {
    case happening {
      Show(unit_id: shown, creature_id:) if shown == unit_id -> Ok(creature_id)
      Show(..) | Remove(..) -> Error(Nil)
    }
  })
}

/// Over any list of shows and removals of three units, the book holds for each
/// unit what `expected` reads from the list.
fn holds_the_first_creature_shown_since_each_units_last_removal() -> Nil {
  qcheck.given(
    qcheck.list_from(qcheck.tuple3(
      qcheck.bool(),
      qcheck.bounded_int(from: 1, to: 3),
      qcheck.bounded_int(from: 0, to: 5),
    )),
    fn(drawn) {
      let happenings =
        list.map(drawn, fn(one) {
          let #(removal, unit_id, creature_id) = one
          case removal {
            True -> Remove(unit_id:)
            False -> Show(unit_id:, creature_id:)
          }
        })
      let book =
        list.fold(happenings, creature_book.new(), fn(book, happening) {
          case happening {
            Show(unit_id:, creature_id:) ->
              creature_book.shown(book:, unit_id:, creature_id:).0
            Remove(unit_id:) -> creature_book.gone(book:, unit_id:)
          }
        })
      list.each([1, 2, 3], fn(unit_id) {
        assert creature_book.creature_of(book:, unit_id:)
          == expected(happenings, unit_id)
          as "the book holds the first creature shown since the unit's last removal"
      })
    },
  )
}

pub fn the_line_for_a_creature_names_its_unit_and_its_creature2_id_test() -> Nil {
  use <- owned_test.run(5000)
  assert creature_book.line(unit_id: 449, creature_id: 24_099, shown: Added)
    == "creature unit 449 is Creature2 24099"
    as "an added creature names its unit and its Creature2 id"
  assert creature_book.line(
      unit_id: 449,
      creature_id: 24_099,
      shown: Repeated(kept: 24_099),
    )
    == "creature unit 449 shown again as Creature2 24099, kept as Creature2 24099"
    as "a repeat of the same creature says it was shown again"
  assert creature_book.line(
      unit_id: 449,
      creature_id: 25_676,
      shown: Repeated(kept: 24_099),
    )
    == "creature unit 449 shown again as Creature2 25676, kept as Creature2 24099"
    as "a repeat of another creature names both ids"
  assert creature_book.line(unit_id: 449, creature_id: 0, shown: Added)
    == "creature unit 449 is no creature"
    as "id 0 reads as no creature, since the client builds a unit with none"
}

pub fn the_book_names_the_lowest_unit_it_holds_as_a_creature_and_none_after_its_removal_test() -> Nil {
  use <- owned_test.run(10_000)
  let book =
    list.fold(
      [#(9, 36_167), #(4, 36_167), #(6, 71_172)],
      creature_book.new(),
      fn(book, unit) {
        let #(book, _) =
          creature_book.shown(book:, unit_id: unit.0, creature_id: unit.1)
        book
      },
    )
  assert creature_book.unit_of(book:, creature_id: 36_167) == Ok(4)
    as "two units of one creature: the lowest unit id, whatever the dictionary's order"
  assert creature_book.unit_of(book:, creature_id: 71_172) == Ok(6)
    as "one unit of the creature"
  assert creature_book.unit_of(book:, creature_id: 41_107) == Error(Nil)
    as "a creature never shown has no unit"
  let book = creature_book.gone(book:, unit_id: 4)
  assert creature_book.unit_of(book:, creature_id: 36_167) == Ok(9)
    as "after the lowest unit is removed, the other one"
}
