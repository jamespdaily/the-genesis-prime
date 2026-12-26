//// The active prop of a placed decor: which class of creature it is, and whether the server
//// stands a unit for it.

import genesis_prime/data/table/housing_decor_info.{type HousingDecorInfo}
import genesis_prime/data/table/loader/store as table_store

/// What the client can do with a decor's active prop, from its Creature2 row.
pub type Class {
  LooksOnly
  InstantActivate
  Chair
  Mailbox
  HouseDoor
  PathLocked
  NoClickOffered
  OtherActivateSpell
  Mannequin
  TargetDummy
}

/// The class of the decor's active prop, `Error(Nil)` for a decor whose row names no
/// creature.
pub fn class_of(
  tables _tables: table_store.Tables,
  row _row: HousingDecorInfo,
) -> Result(Class, Nil) {
  Error(Nil)
}

/// Whether the server stands a unit for a prop of the class.
pub fn served(class _class: Class) -> Bool {
  False
}
