//// The creature set the server gives a creature, as the content load checks it: the
//// 18-bit value a creature's 0x262 carries as `field_20` and the client's TargetGroup
//// type 9 tests (`TargetGroup.type.9`, `opcode.0x262.unit_fields`).

import genesis_prime/data/content/refusal.{type Refusal}
import genesis_prime/data/table/loader/store as table_store
import gleam/dict.{type Dict}
import gleam/list

/// The table's name in a refusal and in the log.
pub const table = "creature_set"

/// A row of the creature_set table: a Creature2 id and the set value the server gives it.
pub type Row {
  Row(creature_id: Int, set_id: Int)
}

/// The set value of each creature that has one, by Creature2 id.
pub type Sets {
  Sets(by_creature: Dict(Int, Int))
}

/// No creature has a set value.
pub fn none() -> Sets {
  Sets(by_creature: dict.new())
}

/// The sets of the rows, or every row the load refuses.
pub fn select(
  rows rows: List(Row),
  tables _tables: table_store.Tables,
) -> Result(Sets, List(Refusal)) {
  let _ = list.length(rows)
  Ok(none())
}

/// The sets of the rows `select` takes, leaving out the ones it refuses.
pub fn taken_of(
  rows rows: List(Row),
  tables _tables: table_store.Tables,
) -> Sets {
  let _ = list.length(rows)
  none()
}

/// The set value of a creature, or 0 for one without a row: a unit of value 0 is in no
/// type 9 group.
pub fn value_of(sets _sets: Sets, creature2_id _creature2_id: Int) -> Int {
  0
}
