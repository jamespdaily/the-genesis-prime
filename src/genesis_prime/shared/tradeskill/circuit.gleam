//// The arithmetic of a circuit craft, the craft that makes a weapon or armor with a power
//// core: what a crafted item's values (`store.Crafted`) give.
////
//// ```
//// one socket's charge (clicks) ─▶ clicks x step, held within ±limit ─▶ x 1/512 ─▶ + 1
////                                 (at least 1/512): the multiplier of its stat
//// each socket's property       ─▶ byte property + 1 of the item's property word,
////                                 with the Assault and Support split in byte 6
//// ```
////
//// The step, the limit and the unit 1/512 come from GameFormula 1229 (`0x140591bd0`).

import genesis_prime/data/message/float32
import genesis_prime/data/table/game_formula.{type GameFormula}
import genesis_prime/data/table/loader/formula_requirement
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store
import genesis_prime/shared/item/random_stat_word
import gleam/float
import gleam/int
import gleam/list

/// The GameFormula row of a circuit craft's charges: dataint0 the step of one click with no
/// talent, dataint01 the limit of the charge with no talent, dataint03 the most the limit
/// ever is, and datafloat0 which with dataint01 gives the unit of a multiplier
/// (`0x140591bd0`).
const charging_formula = 1229

/// The bit the split byte of the property word starts at
/// (`opcode.0x111.shared_item_random_stats`).
const split_bit = 48

/// The load's check that the row of the charges exists.
pub fn requirements() -> List(table_store.Requirement) {
  [
    formula_requirement.row_present(
      from_table: "the circuit craft's charges",
      id: charging_formula,
    ),
  ]
}

/// The multiplier a socket's `charge` clicks give its stat, the clicks times `charge_step`
/// held between minus and plus `limit` (`0x140591bd0`).
pub fn multiplier(
  tables tables: table_store.Tables,
  charge charge: Int,
  charge_step charge_step: Int,
  limit limit: Int,
) -> Float {
  multiplier_of(row: charging_row(tables:), charge:, charge_step:, limit:)
}

/// The five multipliers of a crafted item. A craft refuses a charge past its own limit, so a
/// stored charge is held by the most a limit ever is.
pub fn multipliers(
  tables tables: table_store.Tables,
  crafted crafted: store.Crafted,
) -> List(Float) {
  let row = charging_row(tables:)
  list.map(crafted.charges, fn(charge) {
    multiplier_of(
      row:,
      charge:,
      charge_step: crafted.charge_step,
      limit: row.dataint03,
    )
  })
}

fn charging_row(tables tables: table_store.Tables) -> GameFormula {
  formula_requirement.required_row(tables:, id: charging_formula)
}

fn multiplier_of(
  row row: GameFormula,
  charge charge: Int,
  charge_step charge_step: Int,
  limit limit: Int,
) -> Float {
  let unit =
    float32.quotient(
      1.0,
      float32.product(int.to_float(row.dataint01), row.datafloat0),
    )
  let held = int.clamp(charge * charge_step, min: int.negate(limit), max: limit)
  float.max(float32.sum(float32.product(int.to_float(held), unit), 1.0), unit)
}

/// The property word of the chosen `property_ids`, one for each ItemStat entry and 0 for
/// none, and the `split` byte: what a crafted item is read by and sent with in place of a
/// rolled word (`opcode.0x111.shared_item_random_stats`).
pub fn property_word(
  property_ids property_ids: List(Int),
  split split: Int,
) -> Int {
  let choices =
    list.map(property_ids, fn(property_id) {
      case property_id {
        0 -> 0
        _ -> property_id + 1
      }
    })
  random_stat_word.versioned(word: random_stat_word.of_choices(choices:))
  |> int.bitwise_or(int.bitwise_shift_left(split, split_bit))
}
