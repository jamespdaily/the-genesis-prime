//// What the saved state of a character already proves to the achievements, as the subjects the
//// earn rule reads (`achievement_earn.earned_by`): the level, the standings, the tiers of the
//// active tradeskills, each quest completed, recipe known, achievement completed and item held
//// that a row of the index names, the completed path missions of the path and of each mission
//// type, a friend and the open taxi nodes. A play judges them once
//// (`owed_step.achievements_started`), so a row whose need the character met without the
//// server counting it, or whose save was lost, is earned then; a reward recipe a slot names and
//// an event after a judging with no answer have them judged in play. A kill, a craft and a use leave
//// no state that names them, so none is judged; a guild and a group are judged when their service
//// tells them. `gained` is what one input added to such state, which each step is judged for.
//// That the server judges at a play is its own choice: the client holds no rule for what raises an
//// achievement's progress. An event that changes a standing or a tradeskill makes its subjects the
//// same way (`standing_reached`, `tiers_reached`).

import genesis_prime/character/achievement_earn
import genesis_prime/character/challenge/challenge
import genesis_prime/character/character.{type State}
import genesis_prime/character/friendship/friendship
import genesis_prime/character/group/group
import genesis_prime/character/guild/guild
import genesis_prime/character/quest/quest_log
import genesis_prime/character/reputation_standing
import genesis_prime/character/taxi_unlock
import genesis_prime/character/tradeskill/tradeskill_book
import genesis_prime/data/kind/guild_kind
import genesis_prime/data/table/id.{PathMissionId, TaxiNodeId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/path_mission
import genesis_prime/data/table/taxi_node
import genesis_prime/platform/store/store
import genesis_prime/shared/unit/faction_level
import gleam/bool
import gleam/dict
import gleam/int
import gleam/list
import gleam/result
import gleam/set

/// The subjects the state proves. It reads the index's subjects once against the sets of what
/// the character holds, so its work grows with the index and not with the quests completed; one
/// completed quest stands for them all to the rows that count every quest.
pub fn subjects(
  state state: State,
  tables tables: table_store.Tables,
) -> List(achievement_earn.Subject) {
  let quests = quest_log.completed_ids(state.quests)
  let completed = set.from_list(quests)
  let achieved =
    list.filter_map(state.achievements, fn(entry) {
      case entry.completed_filetime {
        0 -> Error(Nil)
        _ -> Ok(entry.achievement_id)
      }
    })
    |> set.from_list
  let held =
    list.map(state.items, fn(item) { item.item2_id.value }) |> set.from_list
  let named =
    list.filter(achievement_earn.indexed_subjects(tables:), fn(subject) {
      case subject {
        achievement_earn.Quest(quest_id:) -> set.contains(completed, quest_id)
        achievement_earn.Schematic(tradeskill_schematic2_id:) ->
          set.contains(state.schematics, tradeskill_schematic2_id)
        achievement_earn.Achievement(achievement_id:) ->
          set.contains(achieved, achievement_id)
        achievement_earn.ItemGained(item2_id:) -> set.contains(held, item2_id)
        // A level, a standing, a tier, a path total, a friend, a neighbour and an open taxi
        // node are read from the state below; the rest are events.
        achievement_earn.Creature(..)
        | achievement_earn.Zone(..)
        | achievement_earn.UsedCreature(..)
        | achievement_earn.KilledUnit(..)
        | achievement_earn.LevelReached(..)
        | achievement_earn.ReputationLevel(..)
        | achievement_earn.ItemUsed(..)
        | achievement_earn.ItemCrafted(..)
        | achievement_earn.TierReached(..)
        | achievement_earn.ContractCompleted(..)
        | achievement_earn.ChallengeCompleted
        | achievement_earn.EventWon(..)
        | achievement_earn.DecorBought
        | achievement_earn.GuildJoined(..)
        | achievement_earn.GroupJoined
        | achievement_earn.FriendAdded
        | achievement_earn.NeighbourGained
        | achievement_earn.PathMissionsCompleted(..)
        | achievement_earn.MissionKindCompleted(..)
        | achievement_earn.TaxiNodeOpen(..)
        | achievement_earn.EmotedAt(..) -> False
      }
    })
  let standings =
    list.map(reputation_standing.rows(standings: state.standings), fn(row) {
      standing_reached(faction2_id: row.faction2_id, reputation: row.value)
    })
  let tiers =
    tiers_reached(book: state.tradeskills, changes: state.tradeskills, tables:)
  list.flatten([
    [achievement_earn.LevelReached(level: state.loaded.level)],
    standings,
    tiers,
    list.take(quests, 1) |> list.map(achievement_earn.Quest),
    named,
    path_totals(state:, tables:),
    case has_friend(state:) {
      True -> [achievement_earn.FriendAdded]
      False -> []
    },
    case has_neighbour(state:) {
      True -> [achievement_earn.NeighbourGained]
      False -> []
    },
    open_taxis(state:, tables:),
  ])
}

/// What an input added to the state that only the state shows: a first group, guild, friend or
/// neighbour, the path totals once a mission more is completed or the path changed, the open taxi
/// nodes once the level or the nodes unlocked changed, and one subject for each challenge
/// completed. Every step is judged for it (`event_step.progress_gained`), so each comparison
/// is skipped where the state it reads did not change.
pub fn gained(
  before before: State,
  after after: State,
  tables tables: table_store.Tables,
) -> List(achievement_earn.Subject) {
  let grouped = case
    group.held_id(group: before.group),
    group.held_id(group: after.group)
  {
    0, id if id != 0 -> [achievement_earn.GroupJoined]
    _, _ -> []
  }
  // Each kind apart: a first circle and a first guild are each a joining.
  let guilded = case before.guild != after.guild {
    True ->
      guild_kind.all
      |> list.filter(fn(kind) {
        !guild.holds(state: before.guild, kind:)
        && guild.holds(state: after.guild, kind:)
      })
      |> list.map(fn(kind) { achievement_earn.GuildJoined(kind.guild_type) })
    False -> []
  }
  let befriended = case
    before.friendships != after.friendships
    && !has_friend(state: before)
    && has_friend(state: after)
  {
    True -> [achievement_earn.FriendAdded]
    False -> []
  }
  let neighboured = case
    before.neighbouring != after.neighbouring
    && !has_neighbour(state: before)
    && has_neighbour(state: after)
  {
    True -> [achievement_earn.NeighbourGained]
    False -> []
  }
  let missions = case
    before.loaded.path != after.loaded.path
    || before.path_book.rows != after.path_book.rows
    && completed_missions(state: after) > completed_missions(state: before)
  {
    True -> path_totals(state: after, tables:)
    False -> []
  }
  let taxis = case
    before.loaded.level != after.loaded.level
    || before.taxi_nodes != after.taxi_nodes
  {
    True -> open_taxis(state: after, tables:)
    False -> []
  }
  let challenges = case
    before.challenges.completions == after.challenges.completions
  {
    True -> []
    False ->
      list.repeat(
        achievement_earn.ChallengeCompleted,
        challenge.completed_since(
          before: before.challenges,
          after: after.challenges,
        ),
      )
  }
  list.flatten([
    grouped,
    guilded,
    befriended,
    neighboured,
    missions,
    taxis,
    challenges,
  ])
}

fn has_friend(state state: State) -> Bool {
  list.any(state.friendships, friendship.is_friend)
}

fn has_neighbour(state state: State) -> Bool {
  !list.is_empty(state.neighbouring.neighbours)
}

fn completed_missions(state state: State) -> Int {
  list.count(state.path_book.rows, fn(row) { row.completed })
}

/// The completed path missions of the character's path, all of them and those of each mission
/// type that has one.
fn path_totals(
  state state: State,
  tables tables: table_store.Tables,
) -> List(achievement_earn.Subject) {
  let kinds =
    list.filter_map(state.path_book.rows, fn(row) {
      use <- bool.guard(when: !row.completed, return: Error(Nil))
      use mission <- result.try(path_mission.get(
        tables:,
        id: PathMissionId(row.path_mission_id),
      ))
      use <- bool.guard(
        when: mission.path_type_enum != state.loaded.path,
        return: Error(Nil),
      )
      Ok(mission.path_mission_type_enum)
    })
  case kinds {
    [] -> []
    _ -> [
      achievement_earn.PathMissionsCompleted(completed: list.length(kinds)),
      ..list.group(kinds, fn(kind) { kind })
      |> dict.to_list
      |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
      |> list.map(fn(entry) {
        achievement_earn.MissionKindCompleted(
          mission_type: entry.0,
          completed: list.length(entry.1),
        )
      })
    ]
  }
}

/// The taxi nodes a slot names that the client shows open (`taxi_unlock.is_open`).
fn open_taxis(
  state state: State,
  tables tables: table_store.Tables,
) -> List(achievement_earn.Subject) {
  achievement_earn.indexed(tables:, kind: achievement_earn.TaxiNodeOpen)
  |> list.filter(fn(node_id) {
    case taxi_node.get(tables:, id: TaxiNodeId(node_id)) {
      Ok(node) ->
        taxi_unlock.is_open(
          node:,
          level: state.loaded.level,
          held: state.taxi_nodes,
        )
      Error(Nil) -> False
    }
  })
  |> list.map(achievement_earn.TaxiNodeOpen)
}

/// The subject of a standing of `reputation` with a faction: the reputation level it is.
pub fn standing_reached(
  faction2_id faction2_id: Int,
  reputation reputation: Float,
) -> achievement_earn.Subject {
  achievement_earn.ReputationLevel(
    faction2_id:,
    level: faction_level.of_reputation(reputation:),
  )
}

/// The tier each tradeskill of `changes` holds in the book, when it is active there, as the
/// achievements read it.
pub fn tiers_reached(
  book book: List(store.HeldTradeskill),
  changes changes: List(store.HeldTradeskill),
  tables tables: table_store.Tables,
) -> List(achievement_earn.Subject) {
  use <- bool.guard(when: list.is_empty(changes), return: [])
  let tiers = tradeskill_book.tiers(book:, tables:)
  list.filter_map(changes, fn(entry) {
    dict.get(tiers, entry.tradeskill_id)
    |> result.map(achievement_earn.TierReached(
      trade_skill_id: entry.tradeskill_id,
      tier: _,
    ))
  })
}
