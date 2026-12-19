//// The client's random number generator, MT19937 (`0x1401ae3c0`, record `0x1401ae3c0`).
//// Expected values come from these places.
//// - The generator's published vectors: the seed 5489 gives 3499211612, 581869302,
////   3890346734, 3586334585, 545404204, 4161255391, 3922919429, 949333985, 2715962298 and
////   1323567403, and the 10000th word is 4123659995 (the C++ standard's value for its
////   `mt19937`, whose seed function is the same `init_genrand` as the client's
////   `0x1401ae490`).
//// - The words of the seeds 0, 1, 12345 and 4294967295 come from an independent
////   implementation of the algorithm.
//// - `0x1401ae210`: the next fraction is the next word over 2 to the 32.

import genesis_prime/shared/mersenne_twister
import gleam/int
import gleam/list
import tools/owned_test

/// The first words of a seed, and the generator after them.
fn words(seed seed: Int, count count: Int) -> List(Int) {
  int.range(
    from: 0,
    to: count,
    with: #([], mersenne_twister.seeded(seed:)),
    run: fn(state, _) {
      let #(found, generator) = state
      let #(word, generator) = mersenne_twister.next_word(generator:)
      #([word, ..found], generator)
    },
  ).0
  |> list.reverse
}

pub fn the_mersenne_twister_gives_the_standard_vector_for_seed_5489_test() -> Nil {
  use <- owned_test.run(10_000)
  assert words(seed: 5489, count: 10)
    == [
      3_499_211_612, 581_869_302, 3_890_346_734, 3_586_334_585, 545_404_204,
      4_161_255_391, 3_922_919_429, 949_333_985, 2_715_962_298, 1_323_567_403,
    ]
    as "the first ten words of the seed 5489"
  let assert Ok(tenthousandth) = list.last(words(seed: 5489, count: 10_000))
    as "10000 words"
  assert tenthousandth == 4_123_659_995
    as "the 10000th word, after the generator has twisted its 624 words 16 times"
  // Seeds with a high bit and a zero seed take the same recurrence.
  list.each(
    [
      #(0, [2_357_136_044, 2_546_248_239, 3_071_714_933]),
      #(1, [1_791_095_845, 4_282_876_139, 3_093_770_124]),
      #(12_345, [3_992_670_690, 3_823_185_381, 1_358_822_685]),
      #(4_294_967_295, [419_326_371, 479_346_978, 3_918_654_476]),
    ],
    fn(row) {
      assert words(seed: row.0, count: 3) == row.1
        as "the first three words of this seed"
    },
  )
}

pub fn the_mersenne_twister_next_fraction_is_the_next_word_over_two_to_the_32_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(fraction, generator) =
    mersenne_twister.next_fraction(generator: mersenne_twister.seeded(
      seed: 5489,
    ))
  assert fraction == 3_499_211_612.0 /. 4_294_967_296.0
    as "the first word of the seed 5489 over 2 to the 32"
  let #(next, _) = mersenne_twister.next_fraction(generator:)
  assert next == 581_869_302.0 /. 4_294_967_296.0
    as "the second fraction is the second word over 2 to the 32"
}
