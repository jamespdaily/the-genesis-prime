//// The random values a rule draws, all from one seed. A rule takes no random
//// value from anywhere else, so a recording that holds the seed replays every
//// value. The seed comes from the operating system's strong random source
//// when a connection is accepted (`step.Accepted`); each block is
//// HMAC-SHA256(seed, counter), the counter rising by one per block, so no
//// two draws repeat and none tells anything of the seed.

import gleam/bit_array
import gleam/bool
import gleam/crypto
import gleam/int

/// A source of random bytes: the seed and the next block's counter.
pub opaque type Random {
  Random(seed: BitArray, counter: Int)
}

/// A source whose first block is the seed's block 0.
pub fn new(seed seed: BitArray) -> Random {
  Random(seed:, counter: 0)
}

/// The seed this source was made from, for the stream a unit derives from it for its address
/// (`sub_seed`): it is the connection's recorded seed, so the unit's draws replay.
pub fn base_seed(random random: Random) -> BitArray {
  random.seed
}

/// The next `count` bytes and the source after them. A draw takes whole
/// blocks of 32 bytes and drops what it does not use, so the bytes of two
/// draws never overlap.
pub fn bytes(random random: Random, count count: Int) -> #(Random, BitArray) {
  use <- bool.guard(when: count <= 0, return: #(random, <<>>))
  let blocks = { count + block_size - 1 } / block_size
  let drawn = draw(random:, remaining: blocks, built: <<>>)
  let assert Ok(wanted) = bit_array.slice(drawn, 0, count)
    as "the blocks drawn hold at least `count` bytes"
  #(Random(..random, counter: random.counter + blocks), wanted)
}

/// The seed of another stream, made from this source's seed and `label` and drawing no block
/// from this source, so a unit's stream starts without changing what the connection's own
/// stream gives next. The key is this source's seed, as for a block; the message is `sub-seed`
/// and the label (16 bytes for a unit's label), where a block's is its 8-byte counter, so no block is a
/// seed's message and two labels give two seeds.
pub fn sub_seed(random random: Random, label label: BitArray) -> BitArray {
  crypto.hmac(<<"sub-seed":utf8, label:bits>>, crypto.Sha256, random.seed)
}

/// The fraction below 1 that a 32-bit number is, a multiple of 2^-32.
pub fn fraction(number: Int) -> Float {
  int.to_float(number) /. 4_294_967_296.0
}

/// The bytes of one 32-bit number a draw gives (`words`).
pub const word_bytes = 4

/// The place a 32-bit word has among `count` numbers: the word's share of 2^32, spread over
/// `count`, so 0 gives 0 and the highest word gives `count - 1`.
pub fn scaled(word word: Int, count count: Int) -> Int {
  word * count / 4_294_967_296
}

/// The two fractions below 1 that the first 8 bytes make, for a draw that takes two, as a point
/// in an area does. Fewer bytes are no draw.
pub fn fraction_pair(bytes bytes: BitArray) -> #(Float, Float) {
  case words(bytes:) {
    [first, second, ..] -> #(fraction(first), fraction(second))
    _ -> panic as "a pair of fractions takes 8 bytes"
  }
}

/// The 32-bit numbers the bytes make, big-endian, one for each 4 bytes; bytes left over
/// after the last whole number are dropped. A draw is such a number (`fraction`).
pub fn words(bytes bytes: BitArray) -> List(Int) {
  case bytes {
    <<word:size(32), rest:bytes>> -> [word, ..words(bytes: rest)]
    _ -> []
  }
}

/// The first 32-bit number of a draw of at least `word_bytes`, for a roll that takes one.
pub fn first_word(bytes bytes: BitArray) -> Int {
  case words(bytes:) {
    [word, ..] -> word
    [] -> panic as "a roll of a word takes 4 bytes"
  }
}

/// HMAC-SHA256's output is 32 bytes.
const block_size = 32

fn draw(
  random random: Random,
  remaining remaining: Int,
  built built: BitArray,
) -> BitArray {
  case remaining {
    0 -> built
    _ ->
      draw(
        random: Random(..random, counter: random.counter + 1),
        remaining: remaining - 1,
        built: <<
          built:bits,
          {
            crypto.hmac(
              <<random.counter:size(64)-big>>,
              crypto.Sha256,
              random.seed,
            )
          }:bits,
        >>,
      )
  }
}
