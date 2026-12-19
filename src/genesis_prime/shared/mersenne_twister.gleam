//// The client's random number generator (`0x1401ae3c0`, the MT19937 the periodic quest
//// manager makes at start): seeded from a 32-bit word and read one 32-bit word at a time.
//// The seed function `0x1401ae490` is the generator's `init_genrand`, the word is its
//// `genrand_int32`, and the fraction `0x1401ae210` is that word over 2 to the 32.

import gleam/dict.{type Dict}
import gleam/int

const size = 624

const shift = 397

const mask = 0xffffffff

const upper_bit = 0x80000000

const lower_bits = 0x7fffffff

const matrix = 0x9908b0df

/// The generator's state: its 624 words by place, and the place of the next word. A next
/// place of 624 means the words are used up and the next word twists them first.
pub opaque type Generator {
  Generator(words: Dict(Int, Int), next: Int)
}

/// The generator the client's seed function `0x1401ae490` makes from a seed: each word is
/// 1812433253 times the one before it xor its top 2 bits moved down, plus its place.
pub fn seeded(seed seed: Int) -> Generator {
  let first = int.bitwise_and(seed, mask)
  let #(words, _) =
    int.range(
      from: 1,
      to: size,
      with: #(dict.from_list([#(0, first)]), first),
      run: fn(state, place) {
        let #(words, before) = state
        let word =
          int.bitwise_and(
            1_812_433_253
              * int.bitwise_exclusive_or(
              before,
              int.bitwise_shift_right(before, 30),
            )
              + place,
            mask,
          )
        #(dict.insert(words, place, word), word)
      },
    )
  Generator(words:, next: size)
}

/// The next 32-bit word, and the generator after it.
pub fn next_word(generator generator: Generator) -> #(Int, Generator) {
  let Generator(words:, next:) = case generator.next >= size {
    True -> Generator(words: twisted(generator.words), next: 0)
    False -> generator
  }
  #(tempered(word_at(words:, place: next)), Generator(words:, next: next + 1))
}

/// The next word over 2 to the 32, a fraction below 1 (`0x1401ae210`), and the generator
/// after it.
pub fn next_fraction(generator generator: Generator) -> #(Float, Generator) {
  let #(word, generator) = next_word(generator:)
  #(int.to_float(word) /. 4_294_967_296.0, generator)
}

/// The words after the standard in-place step: each takes the word 397 places on (a word
/// already stepped once the place passes 227), and the next word's low 31 bits with its own
/// top bit.
fn twisted(words: Dict(Int, Int)) -> Dict(Int, Int) {
  int.range(from: 0, to: size, with: words, run: fn(words, place) {
    let at = fn(place) { word_at(words:, place: place % size) }
    let mixed =
      int.bitwise_or(
        int.bitwise_and(at(place), upper_bit),
        int.bitwise_and(at(place + 1), lower_bits),
      )
    let half = int.bitwise_shift_right(mixed, 1)
    let word =
      int.bitwise_exclusive_or(at(place + shift), case mixed % 2 {
        0 -> half
        _ -> int.bitwise_exclusive_or(half, matrix)
      })
    dict.insert(words, place, word)
  })
}

/// The word at a place: the generator holds every place below 624.
fn word_at(words words: Dict(Int, Int), place place: Int) -> Int {
  case dict.get(words, place) {
    Ok(word) -> word
    Error(Nil) -> panic as "the generator holds a word at each of its 624 places"
  }
}

/// The tempering of a word: four xor steps that spread its bits.
fn tempered(word: Int) -> Int {
  let step1 = int.bitwise_exclusive_or(word, int.bitwise_shift_right(word, 11))
  let step2 =
    int.bitwise_exclusive_or(
      step1,
      int.bitwise_and(int.bitwise_shift_left(step1, 7), 0x9d2c5680),
    )
  let step3 =
    int.bitwise_exclusive_or(
      step2,
      int.bitwise_and(int.bitwise_shift_left(step2, 15), 0xefc60000),
    )
  int.bitwise_exclusive_or(step3, int.bitwise_shift_right(step3, 18))
}
