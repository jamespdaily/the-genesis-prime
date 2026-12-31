//// The passive each class starts with, its "On Start" spell.

import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/spell/innate

/// The start passive of the class; a stub that gives none.
pub fn passive(
  tables _tables: table_store.Tables,
  class_id _class_id: Int,
) -> Result(innate.Passive, Nil) {
  Error(Nil)
}
