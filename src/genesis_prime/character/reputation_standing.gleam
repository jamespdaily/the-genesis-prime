//// A character's standings with factions and what a quest turn-in adds to them.

import genesis_prime/data/message/reputation_list.{type ReputationList}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2.{type Quest2}
import genesis_prime/data/table/quest2_reward.{type Quest2Reward}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store
import gleam/dict.{type Dict}
import gleam/list

/// What a faction with no saved standing stands at.
pub const start_value = 0.0

/// The standings a character holds, by Faction2 id.
pub opaque type Standings {
  Standings(values: Dict(Int, Float))
}

/// One faction's change by a turn-in.
pub type Gain {
  Gain(faction2_id: Int, amount: Int, after: Float)
}

/// What a turn-in gives in reputation: the gains, and the Faction2 ids with no row.
pub type Rewarded {
  Rewarded(gains: List(Gain), without_row: List(Int))
}

/// No standing held.
pub fn none() -> Standings {
  Standings(values: dict.new())
}

/// The standings the saved rows give.
pub fn from_held(held held: List(store.HeldReputation)) -> Standings {
  Standings(
    values: dict.from_list(
      list.map(held, fn(row) { #(row.faction2_id, row.value) }),
    ),
  )
}

/// The standing with a faction.
pub fn standing(
  standings standings: Standings,
  faction2_id faction2_id: Int,
) -> Float {
  case dict.get(standings.values, faction2_id) {
    Ok(value) -> value
    Error(Nil) -> start_value
  }
}

/// The reputation a turn-in gives.
pub fn rewarded(
  tables _tables: table_store.Tables,
  row _row: Quest2,
  given _given: List(Quest2Reward),
  standings _standings: Standings,
) -> Rewarded {
  Rewarded(gains: [], without_row: [])
}

/// The standings after the gains.
pub fn gained(
  standings standings: Standings,
  gains _gains: List(Gain),
) -> Standings {
  standings
}

/// The totals the store saves for the gains.
pub fn saved(gains gains: List(Gain)) -> List(store.HeldReputation) {
  list.map(gains, fn(gain) {
    store.HeldReputation(faction2_id: gain.faction2_id, value: gain.after)
  })
}

/// The 0x1A5 frames that tell the client of the gains.
pub fn frames(gains _gains: List(Gain)) -> List(Frame) {
  []
}

/// The 0x25E list of the standings.
pub fn list_of(standings _standings: Standings) -> ReputationList {
  reputation_list.ReputationList(unread_1: 0, reputations: [])
}
