//// A rating turned into a chance (`genesis_prime/shared/combat/rating`). Expected values come
//// from these places.
//// - RatingToPercent emulated by the decode on GameFormula 1231 at level 1: rating 0,
////   100 and 300 give 0, 0.125 and 0.374993; at level 8 with base 0.05 rating 50
////   gives 0.0578125; at level 50 rating 2000 gives 0.05 (`0x140453b60`).
//// - The cap: the chance never exceeds the row's int01 / 100 (`0x140453b60`).
//// - Mitigation is the same curve from GameFormula 1234 (cap 75), never below 0
////   (`0x140464240`).
//// - The offence rows 1230, 1231 and 1232 at levels 1 and 50: each expected value is the
////   32-bit float `0x140453b60` returns for the row's words (the fixture's GameFormula
////   rows), the level, the base and the rating, run on the client's code with the query
////   process's `emulate` request (arguments as the caller `0x140463700` passes them: f01,
////   f0, the level and f02 in registers, then int0, the base, the rating, f03 and int01 on
////   the stack). A negative rating gives a negative chance: the function floors nothing
////   below, it only takes the smaller of the sum and the cap.
//// - The rows of the client's tables: 1231 holds 50, 0.0025, 30, 7000, 0 and a cap of
////   100 (`0x140463700`); 1234 holds 50, 0.008, 0, 7250, 0 and a cap of 75
////   (`0x140464240`); a player's BaseCritChance default is read from UnitProperty2 102
////   and the severity default is 1.5 (`0x140463e80`).

import genesis_prime/data/message/float32
import genesis_prime/data/table/id.{UnitProperty2Id}
import genesis_prime/shared/combat/rating.{Formula}
import genesis_prime/shared/item/gear
import genesis_prime/shared/unit/unit_properties
import gleam/float
import gleam/int
import gleam/list
import shared/combat/rating_support
import support/client_tables
import support/fixture_tables
import support/properties_support
import tools/owned_test
import unitest

fn crit_formula() -> rating.Formula {
  Formula(f0: 50.0, f01: 0.0025, f02: 30.0, f03: 7000.0, int0: 0, int01: 100)
}

pub fn a_rating_below_the_knee_is_linear_test() -> Nil {
  use <- owned_test.run(5000)
  assert float.loosely_equals(
    rating.to_fraction(
      formula: crit_formula(),
      level: 1,
      base: 0.0,
      rating: 0.0,
    ),
    with: 0.0,
    tolerating: 0.000001,
  )
  assert float.loosely_equals(
    rating.to_fraction(
      formula: crit_formula(),
      level: 1,
      base: 0.0,
      rating: 100.0,
    ),
    with: 0.125,
    tolerating: 0.000001,
  )
    as "the decode's emulation: per 0.125 below the knee of 240"
}

pub fn a_rating_past_the_knee_follows_the_cosine_curve_test() -> Nil {
  use <- owned_test.run(5000)
  assert float.loosely_equals(
    rating.to_fraction(
      formula: crit_formula(),
      level: 1,
      base: 0.0,
      rating: 300.0,
    ),
    with: 0.374993,
    tolerating: 0.000001,
  )
}

pub fn the_level_and_the_base_enter_the_curve_test() -> Nil {
  use <- owned_test.run(5000)
  assert float.loosely_equals(
    rating.to_fraction(
      formula: crit_formula(),
      level: 8,
      base: 0.05,
      rating: 50.0,
    ),
    with: 0.0578125,
    tolerating: 0.000001,
  )
  assert float.loosely_equals(
    rating.to_fraction(
      formula: crit_formula(),
      level: 50,
      base: 0.0,
      rating: 2000.0,
    ),
    with: 0.05,
    tolerating: 0.000001,
  )
}

pub fn a_chance_never_exceeds_the_rows_cap_test() -> Nil {
  use <- owned_test.run(5000)
  assert rating.to_fraction(
      formula: crit_formula(),
      level: 1,
      base: 2.0,
      rating: 0.0,
    )
    == 1.0
    as "int01 100 caps the chance at 1"
}

pub fn mitigation_is_never_below_zero_test() -> Nil {
  use <- owned_test.run(5000)
  let formulas =
    rating.Formulas(
      crit_chance: crit_formula(),
      crit_severity: crit_formula(),
      deflect_chance: crit_formula(),
      strikethrough: crit_formula(),
      crit_deflect: crit_formula(),
      glance_chance: crit_formula(),
      glance_amount: crit_formula(),
      mitigation: Formula(
        f0: 50.0,
        f01: 0.008,
        f02: 0.0,
        f03: 7250.0,
        int0: 0,
        int01: 75,
      ),
      multi_hit_chance: crit_formula(),
      multi_hit_amount: crit_formula(),
    )
  assert rating.mitigation_fraction(
      formulas:,
      level: 1,
      base: -0.5,
      rating: 0.0,
    )
    == 0.0
    as "0x140464240 returns max(0, result)"
}

pub fn the_clients_rows_build_the_formulas_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let formulas = rating.formulas(tables: client_tables.shared())
  let crit = formulas.crit_chance
  assert float.loosely_equals(crit.f0, with: 50.0, tolerating: 0.000001)
    && float.loosely_equals(crit.f01, with: 0.0025, tolerating: 0.000001)
    && float.loosely_equals(crit.f02, with: 30.0, tolerating: 0.000001)
    && float.loosely_equals(crit.f03, with: 7000.0, tolerating: 0.000001)
    && crit.int0 == 0
    && crit.int01 == 100
    as "GameFormula 1231 (0x140463700)"
  let mitigation = formulas.mitigation
  assert float.loosely_equals(mitigation.f01, with: 0.008, tolerating: 0.000001)
    && float.loosely_equals(mitigation.f03, with: 7250.0, tolerating: 0.000001)
    && mitigation.int01 == 75
    as "GameFormula 1234 (0x140464240)"
}

/// Each offence formula's row, level, base and rating, with the chance the client's
/// `0x140453b60` returns for them (emulated, see the top of this file), as a 32-bit float.
const offence_rows = [
  #(1230, 1, 0.0, 0.0, 0.0, "no rating"),
  #(1230, 1, 0.0, 100.0, 0.15000000596046448, "below the knee"),
  #(1230, 1, 0.0, 200.0, 0.30000001192092896, "at the knee"),
  #(
    1230,
    1,
    0.0,
    600.0,
    0.8959429860115051,
    "past the knee, on the cosine tail",
  ),
  #(1230, 1, 0.0, -50.0, -0.07500000298023224, "a negative rating"),
  #(1230, 1, 0.9, 200.0, 1.0, "at the cap"),
  #(
    1230,
    1,
    0.05,
    64.125,
    0.14618749916553497,
    "a rating of 64.125 on a base of 0.05",
  ),
  #(1230, 50, 0.0, 0.0, 0.0, "no rating"),
  #(1230, 50, 0.0, 5000.0, 0.14999999105930328, "below the knee"),
  #(1230, 50, 0.0, 10_000.0, 0.29999998211860657, "at the knee"),
  #(
    1230,
    50,
    0.0,
    30_000.0,
    0.4854101538658142,
    "past the knee, on the cosine tail",
  ),
  #(1230, 50, 0.0, -50.0, -0.001500000013038516, "a negative rating"),
  #(1230, 50, 0.9, 10_000.0, 1.0, "at the cap"),
  #(
    1230,
    50,
    0.05,
    64.125,
    0.05192375183105469,
    "a rating of 64.125 on a base of 0.05",
  ),
  #(1231, 1, 0.0, 0.0, 0.0, "no rating"),
  #(1231, 1, 0.0, 120.0, 0.14999999105930328, "below the knee"),
  #(1231, 1, 0.0, 240.0, 0.29999998211860657, "at the knee"),
  #(
    1231,
    1,
    0.0,
    720.0,
    0.8969544172286987,
    "past the knee, on the cosine tail",
  ),
  #(1231, 1, 0.0, -50.0, -0.0625, "a negative rating"),
  #(1231, 1, 0.9, 240.0, 1.0, "at the cap"),
  #(
    1231,
    1,
    0.05,
    64.125,
    0.1301562488079071,
    "a rating of 64.125 on a base of 0.05",
  ),
  #(1231, 50, 0.0, 0.0, 0.0, "no rating"),
  #(1231, 50, 0.0, 6000.0, 0.14999999105930328, "below the knee"),
  #(1231, 50, 0.0, 12_000.0, 0.29999998211860657, "at the knee"),
  #(
    1231,
    50,
    0.0,
    36_000.0,
    0.5083831548690796,
    "past the knee, on the cosine tail",
  ),
  #(1231, 50, 0.0, -50.0, -0.0012499999720603228, "a negative rating"),
  #(1231, 50, 0.9, 12_000.0, 1.0, "at the cap"),
  #(
    1231,
    50,
    0.05,
    64.125,
    0.051603127270936966,
    "a rating of 64.125 on a base of 0.05",
  ),
  #(1232, 1, 0.0, 0.0, 0.0, "no rating"),
  #(1232, 1, 0.0, 250.0, 1.25, "below the knee"),
  #(1232, 1, 0.0, 500.0, 2.5, "at the knee"),
  #(
    1232,
    1,
    0.0,
    600.0,
    2.999803304672241,
    "past the knee, on the cosine tail below the cap",
  ),
  #(1232, 1, 0.0, -50.0, -0.25, "a negative rating"),
  #(1232, 1, 2.9, 500.0, 3.0, "at the cap"),
  #(
    1232,
    1,
    0.05,
    64.125,
    0.37062501907348633,
    "a rating of 64.125 on a base of 0.05",
  ),
  #(1232, 50, 0.0, 0.0, 0.0, "no rating"),
  #(1232, 50, 0.0, 12_500.0, 1.25, "below the knee"),
  #(1232, 50, 0.0, 25_000.0, 2.5, "at the knee"),
  #(
    1232,
    50,
    0.0,
    30_000.0,
    2.866525888442993,
    "past the knee, on the cosine tail below the cap",
  ),
  #(1232, 50, 0.0, -50.0, -0.004999999888241291, "a negative rating"),
  #(1232, 50, 2.9, 25_000.0, 3.0, "at the cap"),
  #(
    1232,
    50,
    0.05,
    64.125,
    0.05641249939799309,
    "a rating of 64.125 on a base of 0.05",
  ),
]

fn row_formula(row row: Int) -> rating.Formula {
  let formulas = rating_support.formulas()
  case row {
    1230 -> formulas.strikethrough
    1231 -> formulas.crit_chance
    1232 -> formulas.crit_severity
    _ -> panic as "an offence row of the table is 1230, 1231 or 1232"
  }
}

pub fn each_offence_formula_gives_the_clients_chance_for_its_rating_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(offence_rows, fn(case_) {
    let #(row, level, base, rating, expected, reason) = case_
    let chance =
      rating.to_fraction(formula: row_formula(row:), level:, base:, rating:)
    assert float.loosely_equals(chance, with: expected, tolerating: 0.000001)
      as {
        "GameFormula "
        <> int.to_string(row)
        <> " at level "
        <> int.to_string(level)
        <> " with base "
        <> float.to_string(base)
        <> " and rating "
        <> float.to_string(rating)
        <> " ("
        <> reason
        <> ") gives "
        <> float.to_string(expected)
        <> " but the rule gave "
        <> float.to_string(chance)
      }
  })
}

/// The client's `0x140453b60` works in 32-bit floats (`movss`, `mulss`, the single-precision
/// `cosf` `0x1408fc950`, the percentage times the 32-bit 0.01 `0x140b79d3c`), so each row's
/// chance equals the emulated one exactly. The one exception is the cosine-tail row of
/// formula 1231 at level 50 and rating 36,000: the server's cosine is the 64-bit one rounded
/// to 32 bits, the client's is its own single-precision routine, and they differ by one unit
/// in the last place there.
pub fn the_rating_formula_gives_the_clients_32_bit_value_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(offence_rows, fn(case_) {
    let #(row, level, base, rating, expected, reason) = case_
    let chance =
      rating.to_fraction(formula: row_formula(row:), level:, base:, rating:)
    let off_by = case row, level, rating {
      1231, 50, 36_000.0 -> 1
      _, _, _ -> 0
    }
    assert int.absolute_value(
        float32.to_bits(value: chance) - float32.to_bits(value: expected),
      )
      <= off_by
      as {
        "GameFormula "
        <> int.to_string(row)
        <> " at level "
        <> int.to_string(level)
        <> " with base "
        <> float.to_string(base)
        <> " and rating "
        <> float.to_string(rating)
        <> " ("
        <> reason
        <> ") gives the client's "
        <> float.to_string(expected)
        <> " but the rule gave "
        <> float.to_string(chance)
      }
  })
}

pub fn a_players_crit_chance_and_severity_read_its_base_and_rating_properties_test() -> Nil {
  use <- owned_test.run(5000)
  let formulas = rating_support.formulas()
  let critical_of = fn(
    base_chance,
    chance_rating,
    base_severity,
    severity_rating,
  ) {
    rating.critical_of(
      formulas:,
      level: 1,
      properties: unit_properties.new(
        defaults: [
          #(UnitProperty2Id(102), base_chance),
          #(UnitProperty2Id(34), chance_rating),
          #(UnitProperty2Id(127), base_severity),
          #(UnitProperty2Id(47), severity_rating),
        ],
        listed: [],
        level: 1,
      ),
    )
  }
  let close = fn(got, want) {
    float.loosely_equals(got, with: want, tolerating: 0.000001)
  }
  let first = critical_of(0.05, 64.125, 1.5, 250.0)
  assert close(first.chance, 0.1301562488079071)
    as "GameFormula 1231 on base 0.05 and rating 64.125 (UnitProperty2 102 and 34)"
  assert close(first.severity, 2.75)
    as "GameFormula 1232 on base 1.5 and rating 250 gives 1.5 + 1.25 (UnitProperty2 127 and 47)"
  let second = critical_of(0.0, 120.0, 1.0, 250.0)
  assert close(second.chance, 0.15)
    as "the chance follows the base and the rating, not the severity's"
  assert close(second.severity, 2.25)
    as "the severity follows its own base and rating"
  let third = critical_of(0.05, 0.0, 1.5, 0.0)
  assert close(third.chance, 0.05) as "no rating leaves the base chance"
  assert close(third.severity, 1.5) as "no rating leaves the base severity"
}

/// A player of `level` whose properties hold these for the multi-hit: the base chance
/// (154), the chance rating (29), the base size (112) and the size rating (60).
fn multi_hit_for(
  level level: Int,
  base_chance base_chance: Float,
  chance_rating chance_rating: Float,
  base_size base_size: Float,
  size_rating size_rating: Float,
) -> rating.MultiHit {
  rating.multi_hit_of(
    formulas: rating_support.formulas(),
    level:,
    properties: unit_properties.new(
      defaults: [
        #(UnitProperty2Id(154), base_chance),
        #(UnitProperty2Id(29), chance_rating),
        #(UnitProperty2Id(112), base_size),
        #(UnitProperty2Id(60), size_rating),
      ],
      listed: [],
      level:,
    ),
  )
}

fn gives(
  got got: rating.MultiHit,
  chance chance: Float,
  size size: Float,
) -> Bool {
  float.loosely_equals(got.chance, with: chance, tolerating: 0.000001)
  && float.loosely_equals(got.size, with: size, tolerating: 0.000001)
}

pub fn a_players_multi_hit_chance_and_size_are_the_clients_formulas_test() -> Nil {
  use <- owned_test.run(5000)
  assert gives(
    multi_hit_for(
      level: 50,
      base_chance: 0.0,
      chance_rating: 1000.0,
      base_size: 0.0,
      size_rating: 1000.0,
    ),
    chance: 0.06,
    size: 0.04,
  )
    as "at level 50, 1000 rating is 6 percent of chance and 4 percent of size"
  assert gives(
    multi_hit_for(
      level: 1,
      base_chance: 0.05,
      chance_rating: 100.0,
      base_size: 0.3,
      size_rating: 100.0,
    ),
    chance: 0.35,
    size: 0.5,
  )
    as "30 percent and 20 percent from the ratings, each on top of its base"
  assert gives(
    multi_hit_for(
      level: 1,
      base_chance: 0.0,
      chance_rating: 300.0,
      base_size: 0.0,
      size_rating: 300.0,
    ),
    chance: 0.899858,
    size: 0.6,
  )
    as "past the chance's knee of 200 it follows the cosine curve; the size is still linear"
  assert gives(
    multi_hit_for(
      level: 1,
      base_chance: 0.05,
      chance_rating: 10_000.0,
      base_size: 0.3,
      size_rating: 10_000.0,
    ),
    chance: 1.0,
    size: 1.0,
  )
    as "each is capped at its row's 100 percent, base included"
}

pub fn a_player_with_no_rating_has_the_guessed_base_chance_and_size_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let properties =
    properties_support.entered(
      worn: gear.of_items(tables:, items: [], level: 1),
      level: 1,
    )
  assert gives(
    rating.multi_hit_of(
      formulas: rating_support.formulas(),
      level: 1,
      properties:,
    ),
    chance: 0.05,
    size: 0.3,
  )
    as "the guessed bases of a player with nothing worn"
}
