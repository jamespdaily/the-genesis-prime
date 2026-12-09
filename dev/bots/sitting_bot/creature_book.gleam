//// The creatures a sitting bot has been shown.

/// The creatures the bot is shown: each unit id with its Creature2 id.
pub opaque type Book {
  Book
}

/// What a book did with a creature it was shown.
pub type Shown {
  Added
  Repeated(kept: Int)
}

/// A book of no creatures.
pub fn new() -> Book {
  Book
}

pub fn shown(
  book book: Book,
  unit_id _unit_id: Int,
  creature_id _creature_id: Int,
) -> #(Book, Shown) {
  #(book, Added)
}

pub fn gone(book book: Book, unit_id _unit_id: Int) -> Book {
  book
}

pub fn creature_of(book _book: Book, unit_id _unit_id: Int) -> Result(Int, Nil) {
  Error(Nil)
}

pub fn line(
  unit_id _unit_id: Int,
  creature_id _creature_id: Int,
  shown _shown: Shown,
) -> String {
  ""
}
