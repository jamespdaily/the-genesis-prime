//// The client's random number generator (`0x1401ae3c0`, the MT19937 the periodic quest
//// manager makes at start): seeded from a 32-bit word and read one 32-bit word at a time.

/// The generator's state: its 624 words and the place of the next word.
pub type Generator {
  Generator(words: List(Int), next: Int)
}

/// The generator the client's seed function `0x1401ae490` makes from a seed.
pub fn seeded(seed _seed: Int) -> Generator {
  panic as "the generator is not written"
}

/// The next 32-bit word, and the generator after it.
pub fn next_word(generator _generator: Generator) -> #(Int, Generator) {
  panic as "the generator is not written"
}

/// The next word over 2 to the 32, a fraction below 1 (`0x1401ae210`), and the generator
/// after it.
pub fn next_fraction(generator _generator: Generator) -> #(Float, Generator) {
  panic as "the generator is not written"
}
