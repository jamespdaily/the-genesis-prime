//// The arithmetic of a circuit craft, the craft that makes a weapon or armor with a power
//// core: what a crafted item's values (`store.Crafted`) give, and what the finish window shows
//// before the craft is made.
////
//// ```
//// one socket's charge (clicks) ─▶ clicks x step, held within ±limit ─▶ x 1/512 ─▶ + 1
////                                 (at least 1/512): the multiplier of its stat
//// each socket's property       ─▶ byte property + 1 of the item's property word,
////                                 with the Assault and Support split in byte 6
//// ```
////
//// The step, the limit and the unit 1/512 come from GameFormula 1229 (`0x140591bd0`).
////
//// ```
//// used     = the points of the five entries, plus 0.25 of its points for each socket whose
////            property is not of the socket's element
//// chance   = (used / scale - 1) x 5.0 x core factor x (1 - cut), held to 0..1,
////            x (1 - risk reduction)
//// highest  = min(0.8, 0.3 + added) x (1 - cut) x (1 - risk reduction)
//// cost     = the item's buy price at the core's level x 0.125, cut to a whole number
//// ```
////
//// `cut` and `added` are talents', 0 with none; `Values` holds them and the other figures a
//// talent changes, the mismatch share of `used` among them.
////
//// GameFormula 1246 holds 0.25, 0.3 and 5.0, 1247 the core factor's quality 3 and 0.05 a step,
//// 1257 the 0.125 and 1316 the 0.15 of Entitlement 22 (`0x140592020`, `0x140592140`,
//// `0x140591f30`, `0x1405a0660.cost`, `0x1405e6480`). Each step is in 32 bits, as the client's
//// is.

import genesis_prime/data/message/float32
import genesis_prime/data/table/game_formula.{type GameFormula}
import genesis_prime/data/table/loader/formula_requirement
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store
import genesis_prime/shared/item/random_stat_word
import genesis_prime/shared/tradeskill/talent_bonus
import gleam/float
import gleam/int
import gleam/list

/// The GameFormula row of a circuit craft's charges: dataint0 the step of one click with no
/// talent, dataint01 the limit of the charge with no talent, dataint02 what each step of a
/// talent adds to the limit, dataint03 the most the limit ever is, and datafloat0 which with dataint01 gives the unit of a multiplier
/// (`0x140591bd0`).
const charging_formula = 1229

/// The GameFormula row of the failure chance: datafloat0 the share of its points a property
/// outside its socket's element adds again, datafloat03 the least that share is, datafloat01 the
/// highest chance with no talent, datafloat02 the most a talent raises it to, datafloat04 the chance a whole scale of
/// points over the budget gives (`0x140592020`, `0x140591f30`, `0x140592140`).
const chance_formula = 1246

/// The GameFormula row of a core's quality: from dataint0 on, each step of quality takes
/// datafloat0 off the chance (`0x140592140`).
const core_quality_formula = 1247

/// The GameFormula row whose datafloat0 is the share of the item's price a craft costs
/// (`0x1405a0660.cost`).
const cost_formula = 1257

/// The GameFormula row whose datafloat0 is the risk reduction of Entitlement 22
/// (`0x1405e6480`).
const risk_formula = 1316

/// The 32-bit 0.01 the client multiplies a talent's cut sum by (`0x1405a3e60`), and the risk
/// reduction of one count of Entitlement 39 (`0x1405e6480`).
const hundredth = 0.01

/// The most elements' group, Fusion: a socket of it takes every group's property
/// (`0x14040f160`).
const fusion_bit = 0x40

/// The bit the split byte of the property word starts at
/// (`opcode.0x111.shared_item_random_stats`).
const split_bit = 48

/// The load's check that the rows of a circuit craft exist.
pub fn requirements() -> List(table_store.Requirement) {
  [
    #("the circuit craft's charges", charging_formula),
    #("the circuit craft's failure chance", chance_formula),
    #("the circuit craft's core quality", core_quality_formula),
    #("the circuit craft's cost", cost_formula),
    #("the circuit craft's risk reduction", risk_formula),
  ]
  |> list.map(fn(row) {
    formula_requirement.row_present(from_table: row.0, id: row.1)
  })
}

/// The figures of a circuit craft that talents change (`0x1405a3e60`): the charge one click of
/// a socket adds, the most either side of 0 it may hold, the steps the Assault and Support split
/// is divided into, the share of its points a property outside its socket's element adds again,
/// the share taken off the failure chance and the chance added to the highest allowed.
pub type Values {
  Values(
    charge_step: Int,
    charge_limit: Int,
    split_steps: Int,
    mismatch_share: Float,
    failure_cut: Float,
    highest_added: Float,
  )
}

/// The figures of a craft of the tradeskill, of an output of the item type, with the bonuses
/// (`0x1405a3e60`, `0x1405918a0`, `0x140591e40`, `0x140591d80`). The client asks each with no
/// material type.
pub fn values(
  tables tables: table_store.Tables,
  bonuses bonuses: talent_bonus.Bonuses,
  tradeskill_id tradeskill_id: Int,
  output_type_id output_type_id: Int,
) -> Values {
  let charging = charging_row(tables:)
  let chance = formula_requirement.required_row(tables:, id: chance_formula)
  let whole = fn(amount) {
    talent_bonus.sum(
      bonuses:,
      amount:,
      tradeskill_id:,
      output_type_id:,
      material_type_id: 0,
    )
  }
  let hundredths = fn(amount) { hundredths_of(count: whole(amount)) }
  Values(
    charge_step: int.max(
      1,
      int.bitwise_shift_right(charging.dataint0, whole(talent_bonus.FinerSteps)),
    ),
    charge_limit: int.min(
      charging.dataint01 + charging.dataint02 * whole(talent_bonus.ChargeSteps),
      charging.dataint03,
    ),
    split_steps: int.bitwise_shift_left(1, whole(talent_bonus.SplitGranularity)),
    mismatch_share: float.max(
      chance.datafloat03,
      float32.difference(
        chance.datafloat0,
        hundredths(talent_bonus.MismatchCut),
      ),
    ),
    failure_cut: hundredths(talent_bonus.FailureCut),
    highest_added: hundredths(talent_bonus.HighestChanceAdded),
  )
}

/// `count` hundredths as the client makes them: it multiplies by the 32-bit 0.01, and a
/// division would round another way.
fn hundredths_of(count count: Int) -> Float {
  float32.product(int.to_float(count), float32.rounded(hundredth))
}

/// The split byte of an Assault and Support split of `step` of the split's steps (`0x1405917b0`).
pub fn split_byte(values values: Values, step step: Int) -> Int {
  float32.quotient(int.to_float(step), int.to_float(values.split_steps))
  |> float.clamp(min: 0.0, max: 1.0)
  |> float32.product(255.0)
  |> float32.sum(0.5)
  |> float.truncate
}

/// What a socket of the element group `group` adds again to the points of a property of the
/// crafting groups `mask`: nothing when the property is of the element, else the share of
/// `points` (`0x140592020`, `0x14040f160`). Group 1 is Air to 6 Life; 7, Fusion, takes all.
pub fn mismatch(
  values values: Values,
  group group: Int,
  mask mask: Int,
  points points: Float,
) -> Float {
  let element = int.bitwise_shift_left(1, group - 1)
  case
    int.bitwise_and(element, fusion_bit) != 0
    || int.bitwise_and(element, mask) != 0
  {
    True -> 0.0
    False -> float32.product(values.mismatch_share, points)
  }
}

/// The share of the failure chance a player's entitlements take off: 0.01 for each count of
/// `overcharge_count` (Entitlement 39) and more when `bonus` (Entitlement 22) is held.
pub fn risk_reduction(
  tables tables: table_store.Tables,
  overcharge_count overcharge_count: Int,
  bonus bonus: Bool,
) -> Float {
  let counted = float.min(hundredths_of(count: overcharge_count), 1.0)
  let extra = case bonus {
    True ->
      formula_requirement.required_row(tables:, id: risk_formula).datafloat0
    False -> 0.0
  }
  float.clamp(float32.sum(counted, extra), min: 0.0, max: 1.0)
}

/// The chance that a craft whose entries hold `used` points of a budget of `scale` fails, with a
/// core of the quality `quality`, the talents' cut and `risk` taken off (`0x140592140`).
pub fn failure_chance(
  tables tables: table_store.Tables,
  values values: Values,
  used used: Float,
  scale scale: Float,
  quality quality: Int,
  risk risk: Float,
) -> Float {
  let chance = formula_requirement.required_row(tables:, id: chance_formula)
  let core = formula_requirement.required_row(tables:, id: core_quality_formula)
  let factor = case quality >= core.dataint0 {
    True ->
      float32.difference(
        1.0,
        float32.product(
          core.datafloat0,
          int.to_float(quality - core.dataint0 + 1),
        ),
      )
    False -> 1.0
  }
  float32.difference(float32.quotient(used, scale), 1.0)
  |> float32.product(chance.datafloat04)
  |> float32.product(factor)
  |> float32.product(float32.difference(1.0, values.failure_cut))
  |> float.clamp(min: 0.0, max: 1.0)
  |> float32.product(float32.difference(1.0, risk))
  |> float.clamp(min: 0.0, max: 1.0)
}

/// The highest chance a craft may be made at, with the talents' addition and cut and `risk`
/// taken off (`0x140591f30`).
pub fn highest_chance(
  tables tables: table_store.Tables,
  values values: Values,
  risk risk: Float,
) -> Float {
  let row = formula_requirement.required_row(tables:, id: chance_formula)
  float.min(row.datafloat02, float32.sum(row.datafloat01, values.highest_added))
  |> float32.product(float32.difference(1.0, values.failure_cut))
  |> float32.product(float32.difference(1.0, risk))
}

/// The credits a craft of an item of the buy price `price` costs (`0x1405a0660.cost`).
pub fn cost(tables tables: table_store.Tables, price price: Int) -> Int {
  let row = formula_requirement.required_row(tables:, id: cost_formula)
  float.truncate(float32.product(
    float32.rounded(int.to_float(price)),
    row.datafloat0,
  ))
}

/// The second circuit word of 0x854 for a craft whose sockets hold the element groups
/// `socket_groups`, three bits for each entry: the version 1 in the low byte and the groups from
/// bit 8 (`opcode.0x854.circuit_words`). 0 for a craft with no socket.
pub fn rune_word(socket_groups socket_groups: Int) -> Int {
  case socket_groups {
    0 -> 0
    _ -> 1 + int.bitwise_shift_left(socket_groups, 8)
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
