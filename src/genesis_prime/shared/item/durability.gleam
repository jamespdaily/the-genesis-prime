//// The durability of gear: the most an item holds, what a death leaves of it and what the
//// client is told. Only the points an item has lost are kept (`ItemWords.durability_lost`);
//// the most comes from the client's tables.
////
//// ```
//// Item2 family 1 armor, 2 weapon ─▶ most = power level + GameFormula 559 dataint01
//// a death                        ─▶ lost = min(most, lost + max(1, round(most x percent / 100)))
//// the client                     ─▶ 32-bit fraction left = (most - lost) / most
//// ```

import genesis_prime/data/message/float32
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/formula_requirement
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store
import genesis_prime/shared/item/item_property
import gleam/bool
import gleam/int
import gleam/option.{type Option}
import gleam/result

/// The GameFormula row whose dataint01 is what an item holds above its power level
/// (`0x1403b5400`) and whose datafloat03 is the share of its price a repair of all its
/// durability costs (`0x1403b54a0`).
pub const formula = 559

/// The most durability of the Item2 `item2_id`: for armor and weapons its power level plus
/// GameFormula 559's dataint01, and 0 for any other item and for an id with no row
/// (`0x1403b5400`). A proxy item's power level is its proxy row's
/// (`0x1404445d0.proxy`), and a crafted item's its core's (`item_property.level_row`).
pub fn most(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
  crafted crafted: Option(store.Crafted),
) -> Int {
  case item2.get(tables:, id: Item2Id(item2_id)) {
    Error(Nil) -> 0
    Ok(item) -> {
      use <- bool.guard(
        !item_property.is_armor_or_weapon(family: item.item2_family_id),
        0,
      )
      // The client builds no proxy item whose source row it cannot read, so such an item
      // holds none (`0x1404445d0.proxy`).
      item_property.proxy_source(tables:, item:)
      |> result.replace_error(Nil)
      |> result.try(fn(source) {
        item_property.level_row(tables:, item: source, crafted:)
        |> result.replace_error(Nil)
      })
      |> result.map(fn(source) {
        source.power_level + required(tables:).dataint01
      })
      |> result.unwrap(0)
    }
  }
}

/// `most` of a held item's Item2, with the values it keeps when someone crafted it.
pub fn most_of(
  tables tables: table_store.Tables,
  item item: store.HeldItem,
) -> Int {
  most(tables:, item2_id: item.item2_id.value, crafted: item.words.crafted)
}

/// The GameFormula row of durability, which `requirements` names.
pub fn required(tables tables: table_store.Tables) -> game_formula.GameFormula {
  formula_requirement.required_row(tables:, id: formula)
}

/// What the tables must hold at load for durability.
pub fn requirements() -> List(table_store.Requirement) {
  [
    formula_requirement.row_present(
      from_table: "the server's gear durability",
      id: formula,
    ),
  ]
}

/// The fraction of its most durability an item that has lost `lost` points has left, in the
/// client's single precision: 1.0 for an item that holds none, 0.0 for a broken one. The
/// client shows round(most x fraction) points (`0x1403b5360`).
pub fn fraction(most most: Int, lost lost: Int) -> Float {
  use <- bool.guard(most <= 0, 1.0)
  float32.quotient(
    left: int.to_float(int.max(0, most - lost)),
    right: int.to_float(most),
  )
}

/// The points an item has lost after a death that takes `percent` of its most: at least one
/// more point, and never more than the most. An item that holds no durability loses none.
pub fn after_death(
  most most: Int,
  lost lost: Int,
  percent percent: Int,
) -> Int {
  use <- bool.guard(most <= 0, lost)
  let loss = int.max(1, { most * percent + 50 } / 100)
  int.min(most, lost + loss)
}

/// Whether a held item is broken: it holds durability and has none left.
pub fn is_broken(
  tables tables: table_store.Tables,
  item item: store.HeldItem,
) -> Bool {
  // An item that lost nothing is whole, so most items need no row read.
  let lost = item.words.durability_lost
  lost > 0 && lost >= most_of(tables:, item:)
}
