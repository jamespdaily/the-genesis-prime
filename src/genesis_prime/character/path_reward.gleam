//// What a path's levels, missions and finished episodes give a character.

import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/path_reward.{type PathReward}
import genesis_prime/platform/store/store.{
  type HeldItem, type HeldPathMission, type HeldTitle, type PathExperience,
}
import gleam/set.{type Set}

/// One item a PathReward row gives.
pub type ItemReward {
  ItemReward(path_reward_id: Int, item2_id: Int)
}

/// What is owed: titles by CharacterTitle id, items by PathReward row.
pub type Due {
  Due(titles: List(Int), items: List(ItemReward))
}

/// Whether the character has something to work out.
pub type Waiting {
  Looked
  ToLook
  NoRoom(items: List(HeldItem))
}

/// The item rows already given, what is left to work out, and whether the full bags were told.
pub type Owing {
  Owing(paid: Set(Int), waiting: Waiting, told_full: Bool)
}

/// How a row is paid.
pub type Payment {
  Pays(item: Result(Int, Nil), title: Result(Int, Nil))
  NamesNoRow
  SpellOnly
  ScanBotOnly
  QuestOnly
  Empty
}

/// The state of a character whose item rows `paid` are given, with all the rest to look at.
pub fn starting(paid paid: List(Int)) -> Owing {
  Owing(paid: set.from_list(paid), waiting: Looked, told_full: False)
}

pub fn due(
  tables _tables: table_store.Tables,
  experience _experience: PathExperience,
  rows _rows: List(HeldPathMission),
  faction _faction: Int,
  paid _paid: Set(Int),
  owned _owned: List(HeldTitle),
  holds _holds: fn(Int) -> Bool,
) -> Due {
  Due(titles: [], items: [])
}

pub fn payment(
  tables _tables: table_store.Tables,
  row _row: PathReward,
) -> Payment {
  Empty
}
