//// The window of a tradeskill trainer: the tradeskills it lists, and the check that a learn
//// comes from an open window that lists the tradeskill. Stub: it lists nothing and admits
//// every learn.

import genesis_prime/data/table/id.{type TradeskillId}
import genesis_prime/data/table/loader/store as table_store
import gleam/option.{type Option}

/// The window a character holds open: the unit it is open on and what it lists, in the order
/// the client's window shows it.
pub type Opened {
  Opened(unit_id: Int, listed: List(TradeskillId))
}

/// Why a learn is not taken from the window the character holds.
pub type NotTaken {
  /// The character holds no trainer window.
  NoTrainerWindow
  /// The window does not list the tradeskill.
  NotListed
}

/// The tradeskills a trainer lists, for the value of its Creature2 row's `tradeSkillIdTrainer`.
pub fn listed(
  tables _tables: table_store.Tables,
  trainer_column _trainer_column: Int,
) -> List(TradeskillId) {
  []
}

/// Whether a learn of `learn` is taken from the window `opened`.
pub fn admits(
  opened _opened: Option(Opened),
  learn _learn: TradeskillId,
) -> Result(Nil, NotTaken) {
  Ok(Nil)
}
