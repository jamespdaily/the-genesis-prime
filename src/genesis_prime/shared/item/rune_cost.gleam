//// What the client shows a rune slot request costs, in credits: its own arithmetic, each
//// step in 32-bit floats, so the server takes the number the player is told.
////
//// ```
//// base    = ceil(e^(f01 x e^(f02 / f03 x level)) x f0 x runeCostMultiplier / 100) x 100
////           (0x140513cc0, GameFormula 1327)
//// add     = ceil(base x f01 of 962 / 100) x 100     (0x140513f30)
//// recover = ceil(add x f0 of 963 / 100) x 100       (0x1405143c0)
//// reroll  = ceil(base x f01 of 964 / 100) x 100     (0x140514170)
//// ```
////
//// The client has a service token price for each too, which the server does not take.

import genesis_prime/data/message/float32
import genesis_prime/data/table/game_formula.{type GameFormula}
import genesis_prime/data/table/id.{GameFormulaId, ItemQualityId}
import genesis_prime/data/table/item_quality
import genesis_prime/data/table/loader/formula_requirement
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/item/item_property
import gleam/float
import gleam/int
import gleam/list

/// The GameFormula row of the base cost.
const base_formula = 1327

/// The GameFormula rows that take the add, the recovery and the reroll from the cost before.
const add_formula = 962

const recover_formula = 963

const reroll_formula = 964

/// The costs of an item's rune slots: add one, recover a rune, reroll a slot.
pub type Costs {
  Costs(add: Int, recover: Int, reroll: Int)
}

/// The load's checks that the GameFormula rows exist.
pub fn requirements() -> List(table_store.Requirement) {
  list.map([base_formula, add_formula, recover_formula, reroll_formula], fn(id) {
    formula_requirement.row_present(from_table: "the rune slot costs", id:)
  })
}

/// The costs for an item of the ItemQuality `quality` at the power level `level`.
pub fn of(
  tables tables: table_store.Tables,
  quality quality: Int,
  level level: Int,
) -> Costs {
  let multiplier = case item_quality.get(tables:, id: ItemQualityId(quality)) {
    Ok(row) -> row.rune_cost_multiplier
    Error(Nil) ->
      panic as "the load requires the ItemQuality row of each armor and weapon"
  }
  let base = base(tables:, multiplier:, level:)
  let add =
    share(of: base, share: formula(tables:, id: add_formula).datafloat01)
  Costs(
    add:,
    recover: share(
      of: add,
      share: formula(tables:, id: recover_formula).datafloat0,
    ),
    reroll: share(
      of: base,
      share: formula(tables:, id: reroll_formula).datafloat01,
    ),
  )
}

fn formula(tables tables: table_store.Tables, id id: Int) -> GameFormula {
  case game_formula.get(tables:, id: GameFormulaId(id)) {
    Ok(row) -> row
    Error(Nil) -> panic as "the load requires the rune cost GameFormula rows"
  }
}

fn base(
  tables tables: table_store.Tables,
  multiplier multiplier: Float,
  level level: Int,
) -> Int {
  let row = formula(tables:, id: base_formula)
  let factor =
    float32.quotient(float32.product(row.datafloat0, multiplier), 100.0)
  let exponent =
    float32.product(
      float32.quotient(row.datafloat02, row.datafloat03),
      int.to_float(level),
    )
  let growth =
    power_of_e(float32.product(power_of_e(exponent), row.datafloat01))
  hundreds(float32.product(growth, factor))
}

fn power_of_e(exponent: Float) -> Float {
  case item_property.power_of_e(exponent) {
    Ok(value) -> value
    Error(Nil) -> panic as "e to any finite power is a float"
  }
}

/// `share` in hundredths of the cost `of`, as the client takes it.
fn share(of cost: Int, share share: Float) -> Int {
  hundreds(float32.quotient(
    float32.product(float32.rounded(int.to_float(cost)), share),
    100.0,
  ))
}

/// `value` rounded up to a whole number, times 100.
fn hundreds(value: Float) -> Int {
  float.truncate(float.ceiling(value)) * 100
}
