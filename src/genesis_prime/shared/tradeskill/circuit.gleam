//// The arithmetic of a circuit craft, the craft that makes a weapon or armor with a power
//// core, and what a crafted item keeps of it.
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
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{type Item2Id, GameFormulaId}
import genesis_prime/data/table/loader/formula_requirement
import genesis_prime/data/table/loader/store as table_store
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

/// What a crafted item keeps beside its other words. `property_ids` and `charges` hold one
/// value for each of the five ItemStat entries: the UnitProperty2 id the player chose, 0 on an
/// entry that is no crafting socket, and the clicks of the socket's charge. `charge_step` is
/// what one click of charge was worth when the item was made, `split` the Assault and Support
/// byte, and `crafter_character_id` the maker.
pub type Crafted {
  Crafted(
    core_item2_id: Item2Id,
    property_ids: List(Int),
    charges: List(Int),
    charge_step: Int,
    split: Int,
    crafter_character_id: Int,
  )
}

/// The load's check that the row of the charges exists.
pub fn requirements() -> List(table_store.Requirement) {
  [
    formula_requirement.row_present(
      from_table: "the circuit craft's charges",
      id: charging_formula,
    ),
  ]
}

fn charging(tables tables: table_store.Tables) -> game_formula.GameFormula {
  case game_formula.get(tables:, id: GameFormulaId(charging_formula)) {
    Ok(row) -> row
    Error(Nil) ->
      panic as "the load requires the GameFormula row of a circuit craft's charges"
  }
}

/// The multiplier a socket's `charge` clicks give its stat, the clicks times `charge_step`
/// held between minus and plus `limit` (`0x140591bd0`).
pub fn multiplier(
  tables tables: table_store.Tables,
  charge charge: Int,
  charge_step charge_step: Int,
  limit limit: Int,
) -> Float {
  let row = charging(tables:)
  let unit =
    float32.quotient(
      1.0,
      float32.product(int.to_float(row.dataint01), row.datafloat0),
    )
  let held = int.clamp(charge * charge_step, min: int.negate(limit), max: limit)
  float.max(float32.sum(float32.product(int.to_float(held), unit), 1.0), unit)
}

/// The five multipliers of a crafted item. A craft refuses a charge past its own limit, so a
/// stored charge is held by the most a limit ever is.
pub fn multipliers(
  tables tables: table_store.Tables,
  crafted crafted: Crafted,
) -> List(Float) {
  let limit = charging(tables:).dataint03
  list.map(crafted.charges, fn(charge) {
    multiplier(tables:, charge:, charge_step: crafted.charge_step, limit:)
  })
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
