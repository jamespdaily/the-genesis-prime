//// The random values a rule draws, all from one connection's seed
//// (`genesis_prime/platform/random`). Expected values come from the module's own
//// definition: block n is HMAC-SHA256(key: seed, data: n as a 64-bit
//// big-endian counter), each draw takes whole 32-byte blocks and drops the
//// bytes it does not use (RFC 2104 for HMAC; `gleam/crypto` computes it in
//// `connection_rule_support.block`).

import genesis_prime/platform/random
import gleam/bit_array
import support/connection_rule_support as support
import tools/owned_test

/// The first `count` bytes of a block of the seed's random stream.
fn start_of_block(
  seed seed: BitArray,
  counter counter: Int,
  count count: Int,
) -> BitArray {
  let assert Ok(start) =
    bit_array.slice(support.block(seed:, counter:), 0, count)
    as "a block is 32 bytes"
  start
}

pub fn the_first_draw_is_block_0_of_the_seed_test() -> Nil {
  use <- owned_test.run(5000)
  let seed = support.seed(first: 1)
  let #(_, drawn) = random.bytes(random: random.new(seed:), count: 32)
  assert drawn == support.block(seed:, counter: 0)
    as "block 0 = HMAC-SHA256(key: seed, data: 0 as 64 bits big-endian)"
}

pub fn a_draw_takes_whole_blocks_and_the_next_draw_starts_at_the_next_block_test() -> Nil {
  use <- owned_test.run(5000)
  let seed = support.seed(first: 1)
  let #(source, sixteen) = random.bytes(random: random.new(seed:), count: 16)
  let #(source, forty) = random.bytes(random: source, count: 40)
  let #(_, one) = random.bytes(random: source, count: 1)
  assert sixteen == start_of_block(seed:, counter: 0, count: 16)
    as "16 bytes are the first 16 of block 0; the other 16 are dropped"
  assert forty
    == bit_array.concat([
      support.block(seed:, counter: 1),
      start_of_block(seed:, counter: 2, count: 8),
    ])
    as "40 bytes are block 1 and the first 8 of block 2"
  assert one == start_of_block(seed:, counter: 3, count: 1)
    as "40 bytes take blocks 1 and 2, so the next draw starts at block 3"
}

pub fn the_same_seed_gives_the_same_values_and_two_seeds_give_different_ones_test() -> Nil {
  use <- owned_test.run(5000)
  let draw = fn(seed) { random.bytes(random: random.new(seed:), count: 32).1 }
  assert draw(support.seed(first: 1)) == draw(support.seed(first: 1))
    as "a recording that holds the seed replays every value"
  assert draw(support.seed(first: 1)) != draw(support.seed(first: 9))
    as "a different seed gives different bytes"
}

pub fn words_are_the_big_endian_32_bit_numbers_of_the_bytes_and_leftover_bytes_are_dropped_test() -> Nil {
  use <- owned_test.run(5000)
  assert random.words(bytes: <<1:size(32), 4_294_967_295:size(32), 9, 9>>)
    == [1, 4_294_967_295]
    as "4 bytes are one number, the high byte first; the 2 bytes left over are no number"
  assert random.words(bytes: <<>>) == [] as "no bytes, no number"
}

pub fn a_word_is_scaled_over_a_count_by_its_share_of_2_to_the_32_test() -> Nil {
  use <- owned_test.run(5000)
  assert random.word_bytes == 4 as "a word is 4 bytes"
  assert random.scaled(word: 0, count: 100) == 0
    as "the lowest word gives the first number"
  assert random.scaled(word: 0xFFFFFFFF, count: 100) == 99
    as "the highest word gives the last number, count - 1"
  assert random.scaled(word: 0x80000000, count: 100) == 50
    as "the middle word gives the middle number"
  assert random.scaled(word: 0xFFFFFFFF, count: 0) == 0 as "no numbers gives 0"
}

/// The unit's stream starts from a seed made of the connection's seed and a label: the HMAC of
/// the seed under a key longer than a block's counter, so it is a pure function of the recorded
/// seed, and the connection's own stream goes on at the block it was at.
pub fn a_sub_seed_is_a_pure_function_of_the_seed_and_the_label_and_draws_no_block_test() -> Nil {
  use <- owned_test.run(5000)
  let source = random.new(seed: support.seed(first: 1))
  let #(source, _) = random.bytes(random: source, count: 32)
  let first = random.sub_seed(random: source, label: <<1, 2>>)
  assert first == random.sub_seed(random: source, label: <<1, 2>>)
    as "the same seed and label give the same seed"
  assert first != random.sub_seed(random: source, label: <<1, 3>>)
    as "another label gives another seed"
  assert first
    != random.sub_seed(random: random.new(seed: support.seed(first: 9)), label: <<
      1,
      2,
    >>)
    as "another seed gives another seed"
  let #(_, next) = random.bytes(random: source, count: 32)
  assert next == support.block(seed: support.seed(first: 1), counter: 1)
    as "taking a sub-seed left the stream at block 1, where its one draw left it"
}
