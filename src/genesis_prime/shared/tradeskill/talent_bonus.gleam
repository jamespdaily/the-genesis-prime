//// The bonuses a character's picked crafting talents give.

import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store

/// A bonus kind that adds up.
pub type Amount {
  MismatchCut
  HighestChanceAdded
  ChargeSteps
  MaterialSaved
  FailureCut
  FinerSteps
  SplitGranularity
}

/// A bonus kind that holds or does not.
pub type Flag {
  ElementBlocked
  MakersMark
}

pub opaque type Bonuses {
  Bonuses
}

pub const unbuilt_kinds: List(Int) = []

pub fn none() -> Bonuses {
  Bonuses
}

pub fn of(
  picks _picks: List(store.HeldTalent),
  tables _tables: table_store.Tables,
) -> Bonuses {
  Bonuses
}

pub fn applied(kind _kind: Int) -> Bool {
  False
}

pub fn sum(
  bonuses _bonuses: Bonuses,
  amount _amount: Amount,
  tradeskill_id _tradeskill_id: Int,
  output_type_id _output_type_id: Int,
  material_type_id _material_type_id: Int,
) -> Int {
  0
}

pub fn held(
  bonuses _bonuses: Bonuses,
  flag _flag: Flag,
  tradeskill_id _tradeskill_id: Int,
  output_type_id _output_type_id: Int,
) -> Bool {
  False
}

pub fn frame(bonuses _bonuses: Bonuses) -> Frame {
  Frame(message_id: 0x084C, body: <<>>)
}
