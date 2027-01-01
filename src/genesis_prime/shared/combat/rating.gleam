//// A rating turned into a chance, as the client does for every rating: the
//// critical hit chance and severity, the multi-hit chance and size, the deflect chance,
//// the strikethrough, the critical deflect, the glance chance and amount and the
//// mitigation of a unit.
//// The hit rule (genesis_prime/shared/combat/hit) reads them.
////
//// ```
//// GameFormula 1230, 1231, 1232, 1234, 1235, 1236, 1240, 1245, 1270, 1271 ─▶ Formulas, once, when the tables load
//// to_fraction(formula, level, base, rating) ─▶ the chance, as a fraction
//// ```
////
//// - **The curve** is RatingToPercent, in 32-bit floats as the client computes it (`float32`),
////   each step rounded in the client's order: with per = f0 / L x f01 and knee =
////   (f02 - int0) / per, a rating below the knee gives p = per x R + int0, and
////   any other rating p = f02 + per x (R - knee) x cos(pi / 2 x (R - knee) /
////   (R - knee + f03)); the chance is the smaller of p / 100 + base and int01 /
////   100 (`0x140453b60`). A formula whose per is not positive gives p = int0.
//// - **The rows.** Critical hit chance is row 1231 (`0x140463700`), critical hit
////   severity 1232 (`0x140463e80`), deflect chance 1235 (`0x140463340`),
////   strikethrough 1230 (`0x140462ef0`), critical deflect 1236 (`0x140463ac0`),
////   glance chance 1245 and glance amount 1271 (`0x140453b60.callers`), multi-hit chance
////   1240 (`0x140460670`) and multi-hit size 1270 (`0x140460a30`) and
////   mitigation 1234, never below 0 (`0x140464240`).
//// - **A player's bases** are the player's own properties
////   (genesis_prime/shared/unit/unit_properties): BaseCritChance (102),
////   CriticalHitSeverityMultiplier (127) and BaseAvoidReduceChance (104), which the
////   callers hand to `to_fraction` as `base`; a Novice's ratings for each are 0
////   (`player.level1_gear_properties`).

import genesis_prime/data/message/float32
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{GameFormulaId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/unit/unit_properties.{type Properties}
import gleam/bool
import gleam/float
import gleam/int
import gleam/result
import gleam_community/maths

/// One GameFormula row as RatingToPercent reads it.
pub type Formula {
  Formula(f0: Float, f01: Float, f02: Float, f03: Float, int0: Int, int01: Int)
}

/// The formulas of the hit rule, built once when the tables load.
pub type Formulas {
  Formulas(
    crit_chance: Formula,
    crit_severity: Formula,
    deflect_chance: Formula,
    strikethrough: Formula,
    crit_deflect: Formula,
    glance_chance: Formula,
    glance_amount: Formula,
    mitigation: Formula,
    multi_hit_chance: Formula,
    multi_hit_amount: Formula,
  )
}

/// Why the formulas cannot be built from the tables.
pub type FormulasError {
  /// A table row the formulas name is missing: the table, and the id.
  NoRow(table: String, id: Int)
}

/// The chance, as a fraction, that the formula gives a unit of `level` with the
/// base `base` and the rating `rating` (`0x140453b60`). The client works in 32-bit
/// floats (`movss`, `mulss`, the single-precision `cosf`), each step rounded to 32 bits in
/// the client's order, so a crit severity of 1.75 is exactly 1.75 and not 1.7499999944.
pub fn to_fraction(
  formula formula: Formula,
  level level: Int,
  base base: Float,
  rating rating: Float,
) -> Float {
  let per =
    float32.product(
      left: float32.quotient(
        left: formula.f0,
        right: int.to_float(int.max(level, 1)),
      ),
      right: formula.f01,
    )
  let percent =
    percent_of(formula:, per:, rating: float32.rounded(value: rating))
  let chance =
    float32.sum(
      left: float32.product(left: percent, right: one_hundredth),
      right: float32.rounded(value: base),
    )
  let cap =
    float32.product(left: int.to_float(formula.int01), right: one_hundredth)
  float.min(chance, cap)
}

/// The 32-bit 0.01 the client multiplies a percentage by (`0x140453c07`, `0x140b79d3c`).
const one_hundredth = 0.009999999776482582

/// The 32-bit pi the cosine's argument is built from (`0x140c45858`).
const single_pi = 3.1415927410125732

/// The 32-bit 0.5 the cosine's argument is halved by (`0x140b79e48`).
const half = 0.5

/// The percentage of the curve: linear below the knee, then the cosine tail
/// (`0x140453b60`), each step in 32 bits in the client's order; the formula's intercept
/// when its slope is not positive.
fn percent_of(
  formula formula: Formula,
  per per: Float,
  rating rating: Float,
) -> Float {
  let intercept = int.to_float(formula.int0)
  use <- bool.guard(when: per <=. 0.0, return: intercept)
  let knee =
    float32.quotient(
      left: float32.difference(left: formula.f02, right: intercept),
      right: per,
    )
  use <- bool.guard(
    when: rating <. knee,
    return: float32.sum(
      left: float32.product(left: per, right: rating),
      right: intercept,
    ),
  )
  let beyond = float32.difference(left: rating, right: knee)
  let angle =
    float32.product(
      left: float32.product(
        left: float32.quotient(
          left: beyond,
          right: float32.sum(left: beyond, right: formula.f03),
        ),
        right: single_pi,
      ),
      right: half,
    )
  let cosine = float32.rounded(value: maths.cos(angle))
  float32.sum(
    left: float32.product(
      left: float32.product(left: cosine, right: beyond),
      right: per,
    ),
    right: formula.f02,
  )
}

/// A mitigation as a fraction, never below 0 (`0x140464240`).
pub fn mitigation_fraction(
  formulas formulas: Formulas,
  level level: Int,
  base base: Float,
  rating rating: Float,
) -> Float {
  float.max(
    0.0,
    to_fraction(formula: formulas.mitigation, level:, base:, rating:),
  )
}

/// The formulas as a value the tables' load builds once, under the tables' key
/// (genesis_prime/data/table/loader/store `derived`): the GameFormula rows. A missing
/// row fails the load.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: formulas_key, build: fn(tables) {
    build(tables:) |> result.map_error(fn(error) { describe(error:) })
  })
}

const formulas_key: table_store.DerivedKey(Formulas) =
  table_store.DerivedKey("RatingFormulas")

/// Builds the formulas from the loaded tables, or why they cannot be built; the
/// derivation's body.
pub fn build(
  tables tables: table_store.Tables,
) -> Result(Formulas, FormulasError) {
  let formula = fn(number: Int) {
    game_formula.get(tables:, id: GameFormulaId(number))
    |> result.map(fn(row) {
      Formula(
        f0: row.datafloat0,
        f01: row.datafloat01,
        f02: row.datafloat02,
        f03: row.datafloat03,
        int0: row.dataint0,
        int01: row.dataint01,
      )
    })
    |> result.replace_error(NoRow(table: "GameFormula", id: number))
  }
  use strikethrough <- result.try(formula(1230))
  use crit_chance <- result.try(formula(1231))
  use crit_severity <- result.try(formula(1232))
  use mitigation <- result.try(formula(1234))
  use deflect_chance <- result.try(formula(1235))
  use crit_deflect <- result.try(formula(1236))
  use glance_chance <- result.try(formula(1245))
  use glance_amount <- result.try(formula(1271))
  use multi_hit_chance <- result.try(formula(1240))
  use multi_hit_amount <- result.map(formula(1270))
  Formulas(
    crit_chance:,
    crit_severity:,
    deflect_chance:,
    strikethrough:,
    crit_deflect:,
    glance_chance:,
    glance_amount:,
    mitigation:,
    multi_hit_chance:,
    multi_hit_amount:,
  )
}

/// A unit's chance of a critical hit or heal and the severity it multiplies by, as fractions
/// (1.5 is a half again).
pub type Critical {
  Critical(chance: Float, severity: Float)
}

/// The chance and the severity of a unit of `level` that holds `properties`: the chance
/// from the crit chance rating (text 449461, GameFormula 1231, UnitProperty2 102 base and 34
/// rating) and the severity from the severity rating (text 449466, GameFormula 1232,
/// UnitProperty2 127 base and 47 rating).
pub fn critical_of(
  formulas formulas: Formulas,
  level level: Int,
  properties properties: Properties,
) -> Critical {
  Critical(
    chance: to_fraction(
      formula: formulas.crit_chance,
      level:,
      base: unit_properties.value(
        properties:,
        property: unit_properties.base_crit_chance,
      ),
      rating: unit_properties.value(
        properties:,
        property: unit_properties.crit_chance_rating,
      ),
    ),
    severity: to_fraction(
      formula: formulas.crit_severity,
      level:,
      base: unit_properties.value(
        properties:,
        property: unit_properties.critical_hit_severity_multiplier,
      ),
      rating: unit_properties.value(
        properties:,
        property: unit_properties.crit_severity_rating,
      ),
    ),
  )
}

/// A unit's chance of a multi-hit and the size of the extra hit, as fractions of 1.
pub type MultiHit {
  MultiHit(chance: Float, size: Float)
}

/// The multi-hit chance and size of a unit of `level` that holds `properties`: GameFormula
/// 1240 on BaseMultiHitChance (154) and Rating_MultiHitChance (29) (`0x140460670`), and
/// GameFormula 1270 on BaseMultiHitAmount (112) and Rating_MultiHitAmount (60)
/// (`0x140460a30`). The size is the share of a blow's damage its extra hit has.
pub fn multi_hit_of(
  formulas formulas: Formulas,
  level level: Int,
  properties properties: Properties,
) -> MultiHit {
  let value = fn(property) { unit_properties.value(properties:, property:) }
  MultiHit(
    chance: to_fraction(
      formula: formulas.multi_hit_chance,
      level:,
      base: value(unit_properties.base_multi_hit_chance),
      rating: value(unit_properties.multi_hit_chance_rating),
    ),
    size: to_fraction(
      formula: formulas.multi_hit_amount,
      level:,
      base: value(unit_properties.base_multi_hit_amount),
      rating: value(unit_properties.multi_hit_amount_rating),
    ),
  )
}

/// A player's chances of a critical and of a multi-hit or multi-heal.
pub type Chances {
  Chances(critical: Critical, multi: MultiHit)
}

/// The chances of a player of `level` that holds `properties`.
pub fn chances_of(
  formulas formulas: Formulas,
  level level: Int,
  properties properties: Properties,
) -> Chances {
  Chances(
    critical: critical_of(formulas:, level:, properties:),
    multi: multi_hit_of(formulas:, level:, properties:),
  )
}

/// The formulas the tables' load built.
pub fn formulas(tables tables: table_store.Tables) -> Formulas {
  table_store.derived(tables:, key: formulas_key)
}

/// A sentence that says why the formulas cannot be built, for the message the
/// server stops with.
pub fn describe(error error: FormulasError) -> String {
  let NoRow(table:, id:) = error
  "the table "
  <> table
  <> " has no row "
  <> int.to_string(id)
  <> ", which the hit rule's rating formulas name"
}
