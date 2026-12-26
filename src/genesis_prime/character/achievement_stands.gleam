//// What the saved state of a character already proves to the achievements, as the subjects the
//// earn rule reads (`achievement_earn.earned_by`): the level, the standings, the tiers of the
//// active tradeskills, and each quest completed, recipe known, achievement completed and item
//// held that a row of the index names. A play judges them once
//// (`character_rule.achievements_started`), so a row whose need the character met without the
//// server counting it, or whose save was lost, is earned then. A kill, a craft and a use leave
//// no state that names them, so none is judged. That the server judges at a play is its own
//// choice: the client holds no rule for what raises an achievement's progress.

import genesis_prime/character/achievement_earn
import genesis_prime/character/character.{type State}
import genesis_prime/character/quest/quest_log
import genesis_prime/character/reputation_standing
import genesis_prime/character/tradeskill/tradeskill_book
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/unit/faction_level
import gleam/dict
import gleam/list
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
        // A level, a standing and a tier are read from the state below; the rest are events.
        achievement_earn.Creature(..)
        | achievement_earn.Zone(..)
        | achievement_earn.UsedCreature(..)
        | achievement_earn.KilledUnit(..)
        | achievement_earn.LevelReached(..)
        | achievement_earn.ReputationLevel(..)
        | achievement_earn.ItemUsed(..)
        | achievement_earn.ItemCrafted(..)
        | achievement_earn.TierReached(..) -> False
      }
    })
  let standings =
    list.map(reputation_standing.rows(standings: state.standings), fn(row) {
      achievement_earn.ReputationLevel(
        faction2_id: row.faction2_id,
        level: faction_level.of_reputation(reputation: row.value),
      )
    })
  let tiers =
    tradeskill_book.tiers(book: state.tradeskills, tables:)
    |> dict.to_list
    |> list.map(fn(found) {
      achievement_earn.TierReached(trade_skill_id: found.0, tier: found.1)
    })
  list.flatten([
    [achievement_earn.LevelReached(level: state.loaded.level)],
    standings,
    tiers,
    list.take(quests, 1) |> list.map(achievement_earn.Quest),
    named,
  ])
}
