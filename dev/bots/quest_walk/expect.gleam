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

import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Quest2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2.{type Quest2}
import genesis_prime/shared/creature/creature_quest
import genesis_prime/shared/quest/quest_row
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}
import gleam/string

/// The Quest2 flag of a quest that completes without being taken (`0x140553030` offers its
/// turn-in from no log entry).
const completes_untaken_flag = 1

/// The Quest2 flag of a quest the client refuses until it was mentioned (check 11).
const mention_flag = 0x400

/// The Exile faction (Faction2 167) and the Dominion's (166): `questPlayerFactionEnum` 0 is
/// the Exile only, 1 the Dominion only, 2 both (check 14).
const exile = 167

const dominion = 166

/// The class a quest that names none is walked as: the Warrior.
const default_class = 1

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
  tables tables: table_store.Tables,
  spawned spawned: Dict(Int, Set(Int)),
) -> List(Expectation) {
  let creatures = creature2.all(tables)
  let givers = index_of(creatures, creature_quest.given_quest_ids)
  let receivers = index_of(creatures, creature_quest.received_quest_ids)
  list.map(quest2.all(tables), expectation(
    givers:,
    receivers:,
    spawned:,
    row: _,
  ))
}

/// The creatures that list each quest, by Quest2 id, each list in Creature2 id order.
fn index_of(
  creatures: List(creature2.Creature2),
  listed: fn(creature2.Creature2) -> List(Int),
) -> Dict(Int, List(Int)) {
  list.fold(list.reverse(creatures), dict.new(), fn(index, creature) {
    let creature_id = { creature2.id(creature) }.value
    list.fold(listed(creature), index, fn(index, quest_id) {
      dict.upsert(index, quest_id, fn(held) {
        [creature_id, ..option.unwrap(held, [])]
      })
    })
  })
}

fn expectation(
  givers givers: Dict(Int, List(Int)),
  receivers receivers: Dict(Int, List(Int)),
  spawned spawned: Dict(Int, Set(Int)),
  row row: Quest2,
) -> Expectation {
  let id = row.id
  let start = case quest_row.has_flag(row.flags, completes_untaken_flag) {
    True -> TurnsInUntaken
    False -> Accepts
  }
  let givers = dict.get(givers, row.id) |> result.unwrap([])
  let receivers = dict.get(receivers, row.id) |> result.unwrap([])
  let refused =
    first_reason([
      #(
        row.quest_player_faction_enum > 2,
        NoFaction(row.quest_player_faction_enum),
      ),
      #(quest_row.is_contract(row), Contract),
      #(row.periodic_quest_group_id != 0, Periodic(row.periodic_quest_group_id)),
      #(row.prerequisite_id != 0, Prerequisite(row.prerequisite_id)),
      #(reputation_of(row) != 0, Reputation(reputation_of(row))),
      #(start == Accepts && givers == [], NoGiver),
      #(receivers == [], NoReceiver),
    ])
  case refused {
    Some(reason) -> Unwalkable(quest_id: id, reason:)
    None ->
      case world_of(start:, givers:, receivers:, spawned:) {
        Ok(world_id) ->
          Walkable(plan: planned(row:, start:, world_id:, givers:, receivers:))
        Error(reason) -> Unwalkable(quest_id: id, reason:)
      }
  }
}

fn first_reason(checks: List(#(Bool, Reason))) -> Option(Reason) {
  case list.find(checks, fn(check) { check.0 }) {
    Ok(#(_, reason)) -> Some(reason)
    Error(Nil) -> None
  }
}

fn reputation_of(row: Quest2) -> Int {
  [row.faction_id_preq0, row.faction_id_preq01, row.faction_id_preq02]
  |> list.find(fn(faction) { faction != 0 })
  |> option.from_result
  |> option.unwrap(0)
}

/// The lowest world where the creatures the quest needs stand, or why there is none.
fn world_of(
  start start: Start,
  givers givers: List(Int),
  receivers receivers: List(Int),
  spawned spawned: Dict(Int, Set(Int)),
) -> Result(Int, Reason) {
  let worlds = dict.keys(spawned) |> list.sort(int.compare)
  let stands = fn(world, creatures) {
    case dict.get(spawned, world) {
      Ok(here) -> list.any(creatures, set.contains(here, _))
      Error(Nil) -> False
    }
  }
  let giving = case start {
    Accepts -> givers
    TurnsInUntaken -> receivers
  }
  case
    list.any(worlds, stands(_, giving)),
    list.any(worlds, stands(_, receivers))
  {
    False, _ -> Error(GiverNotSpawned)
    _, False -> Error(ReceiverNotSpawned)
    True, True ->
      case
        list.find(worlds, fn(world) {
          stands(world, giving) && stands(world, receivers)
        })
      {
        Ok(world) -> Ok(world)
        Error(Nil) -> Error(NoCommonWorld)
      }
  }
}

/// The plan the row's raw columns make: the faction the quest's enum names (both: the Exile),
/// the class it names (none: the Warrior), the path, the level, the quests it asks completed
/// (all of them, or the first when preq_flags bit 1 lets any one suffice) and the item.
fn planned(
  row row: Quest2,
  start start: Start,
  world_id world_id: Int,
  givers givers: List(Int),
  receivers receivers: List(Int),
) -> Plan {
  let asked =
    [row.preq_quest0, row.preq_quest01, row.preq_quest02]
    |> list.filter(fn(quest_id) { quest_id != 0 })
  let any_one = int.bitwise_and(row.preq_flags, 2) != 0
  Plan(
    quest_id: row.id,
    faction_id: case row.quest_player_faction_enum {
      1 -> dominion
      _ -> exile
    },
    race_id: row.preq_race,
    class_id: case row.preq_class {
      0 -> default_class
      class_id -> class_id
    },
    path: case row.sub_mission_path_type {
      path if path >= 0 && path <= 3 -> Some(path)
      _ -> None
    },
    level: row.preq_level,
    completed: case any_one, asked {
      True, [first, ..] -> [first]
      _, _ -> asked
    },
    item: row.preq_item,
    mention: quest_row.has_flag(row.flags, mention_flag),
    start:,
    world_id:,
    givers:,
    receivers:,
  )
}

/// The words for a reason.
pub fn describe(reason reason: Reason) -> String {
  case reason {
    NoGiver -> "no creature gives it"
    NoReceiver -> "no creature receives it"
    GiverNotSpawned -> "no creature that gives it has a spawn in the data"
    ReceiverNotSpawned -> "no creature that receives it has a spawn in the data"
    NoCommonWorld ->
      "its givers and its receivers stand in different worlds of the data"
    Reputation(faction_id:) ->
      "it asks a standing toward faction " <> int.to_string(faction_id)
    Prerequisite(prerequisite_id:) ->
      "it names Prerequisite row " <> int.to_string(prerequisite_id)
    Contract -> "a contract"
    Periodic(group_id:) ->
      "a periodic quest of group " <> int.to_string(group_id)
    NoFaction(faction_enum:) ->
      "its faction enum " <> int.to_string(faction_enum) <> " names no faction"
  }
}

/// The client's checks the plan must pass, each as its `CanAcceptQuest` code and what the
/// check asks, in the client's order, for the checks the plan makes a demand of.
pub fn rules(plan plan: Plan) -> List(#(Int, String)) {
  list.flatten([
    case plan.mention {
      True -> [#(11, "the quest was mentioned")]
      False -> []
    },
    [#(14, "the player is of faction " <> int.to_string(plan.faction_id))],
    case plan.race_id {
      0 -> []
      race -> [#(4, "the player's race is " <> int.to_string(race))]
    },
    [#(5, "the player's class is " <> int.to_string(plan.class_id))],
    [#(3, "the player's level is at least " <> int.to_string(plan.level))],
    case plan.completed {
      [] -> []
      quests -> [
        #(
          8,
          "the player completed quest "
            <> string.join(list.map(quests, int.to_string), " and "),
        ),
      ]
    },
    case plan.item {
      0 -> []
      item -> [#(7, "the player holds item " <> int.to_string(item))]
    },
    case plan.path {
      Some(path) -> [#(13, "the player's path is " <> int.to_string(path))]
      None -> []
    },
  ])
}

/// The Quest2 row of an id, for the walker's own reading of a plan's quest.
pub fn row_of(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
) -> Result(Quest2, Nil) {
  quest2.get(tables:, id: Quest2Id(quest_id))
}
