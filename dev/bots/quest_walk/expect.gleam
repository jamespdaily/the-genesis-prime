//// What the quest walker expects of each Quest2 row, from the client's raw columns alone:
//// the plan that prepares a player for the quest, or the reason the walker does not walk it.
//// The server's own accept rule is never read here (a check on its own rule would make the
//// walk agree with itself); the checks are the client's `CanAcceptQuest` (`0x140552550`).
////
//// ```
//// Quest2 row ─ of_tables ─▶ Walkable(Plan) | Unwalkable(reason)
//// Plan ─ rules ─▶ the client's check codes it passes, for a refused accept's line
//// ```
////
//// A row is left unwalked, with its reason, where the walker cannot make a player the
//// client's checks pass without a rule the walker does not read: a faction standing, a
//// Prerequisite row (the walker reads no prerequisite type), a contract, a periodic quest, or
//// a quest whose giver or receiver stands in no world of the data.

import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2.{type Quest2}
import gleam/dict.{type Dict}
import gleam/option.{type Option}
import gleam/set.{type Set}

/// How the quest begins: the player accepts it, or (Quest2 flags bit 0) it completes
/// without being taken and the player only turns it in.
pub type Start {
  Accepts
  TurnsInUntaken
}

/// What a player must be, hold and have completed for the client's checks to pass, and where
/// the quest's creatures stand.
pub type Plan {
  Plan(
    quest_id: Int,
    faction_id: Int,
    /// The race the quest asks of the player (check 4), 0 where it asks none.
    race_id: Int,
    class_id: Int,
    /// The path the quest asks of the player (0 Soldier, 1 Settler, 2 Scientist, 3 Explorer),
    /// None where it asks none.
    path: Option(Int),
    level: Int,
    /// The quests the player completes first.
    completed: List(Int),
    /// The item the player holds, 0 for none.
    item: Int,
    mention: Bool,
    start: Start,
    /// The world the walk plays in: the lowest where a giver (or, for a quest that completes
    /// untaken, a receiver) and a receiver stand.
    world_id: Int,
    givers: List(Int),
    receivers: List(Int),
  )
}

/// Why a quest is not walked.
pub type Reason {
  /// No Creature2 row gives it.
  NoGiver
  /// No Creature2 row receives it.
  NoReceiver
  /// No giver has a spawn in any world of the data.
  GiverNotSpawned
  /// No receiver has a spawn in any world of the data.
  ReceiverNotSpawned
  /// Givers and receivers stand only in different worlds.
  NoCommonWorld
  /// It asks a standing toward a faction (factionIdPreq0..02), which a fresh player has not.
  Reputation(faction_id: Int)
  /// It names a Prerequisite row, whose conditions the walker does not read.
  Prerequisite(prerequisite_id: Int)
  /// A contract (flags 0x80000), which check 17 refuses while no contract is open.
  Contract
  /// A periodic quest (periodicQuestGroupId), which check 16 limits by a group the walker
  /// does not read.
  Periodic(group_id: Int)
  /// `questPlayerFactionEnum` names no faction a player has (check 14 refuses 3 and above).
  NoFaction(faction_enum: Int)
}

/// A row's expectation.
pub type Expectation {
  Walkable(plan: Plan)
  Unwalkable(quest_id: Int, reason: Reason)
}

/// One expectation for each Quest2 row, in the table's order. `spawned` holds, for each world
/// id, the Creature2 ids that have a spawn in it.
pub fn of_tables(
  tables _tables: table_store.Tables,
  spawned _spawned: Dict(Int, Set(Int)),
) -> List(Expectation) {
  panic as "the walker is not built yet"
}

/// The words for a reason.
pub fn describe(reason _reason: Reason) -> String {
  panic as "the walker is not built yet"
}

/// The client's checks the plan must pass, each as its `CanAcceptQuest` code and what the
/// check asks, in the client's order, for the checks the plan makes a demand of.
pub fn rules(plan _plan: Plan) -> List(#(Int, String)) {
  panic as "the walker is not built yet"
}

/// The Quest2 row of an id, for the walker's own reading of a plan's quest.
pub fn row_of(
  tables _tables: table_store.Tables,
  quest_id _quest_id: Int,
) -> Result(Quest2, Nil) {
  panic as "the walker is not built yet"
}
