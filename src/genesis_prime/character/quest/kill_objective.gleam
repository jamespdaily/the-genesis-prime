//// The visible scripted objectives that ask only to kill: the rows of the `kill_objective`
//// content table the load checks. A QuestObjective of type 5 is done only by the server's
//// 0x361 (`QuestObjective.type.5`), and the client counts a unit of the objective's reward
//// pane TargetGroup for an objective of any type (`0x140550c50`), so the server counts a
//// kill of a pane creature for a row of this table (`objective.counts`). The creatures of
//// a marked objective stand at its marker (`objective_spawn.place`). No client table or
//// code says which type 5 objectives ask only for a kill: each is a row the table states
//// as a server choice.
////
//// ```
//// content.load: ids ─▶ select(ids, tables) ─▶ Set(objective id) | refusals (the load stops)
//// each connection's settings ─▶ the set ─▶ objective.advance(Killed) ─▶ a pane kill counts one
//// ```
////
//// - **A row must be a kill the server can see done.** The objective is a visible,
////   required script no creature links (`objective.visible_script_broken` is empty in
////   every quest that lists it), its reward pane lists a creature of creation type 0,
////   which the server fights, and no spell effect or item names it
////   (`objective_action.named`), but for the goals Spell4 66449 alone advances: an
////   objective a cast advances stays open until the cast counts, not when a creature dies.
//// - **One spell is a kill credit.** An objective that no item names and whose rows on the
////   caster come from Spell4 66449 alone (`objective_action.advancing_spells`) may be a row:
////   the goals 14232 and 14583 of "I Shall Call Her..." (Spell4Effects 166924 and 166943).
////   No row of the gun's spells (Spell4 41085 and 41925) starts 66449, so the server counts
////   the kill, and a kill goal takes no advance from a spell (`quest_advance`).
////
//// - **A pane creature's start and fight** are not checked by the load, which has no spawn
////   table; the world-data check of `./check` does. A goal with no marker has nothing
////   placed for it, so its creature stands by a row of a place file or an import. A row
////   added for a creature that never starts loads, and stops a quest that completes on accept from completing until that
////   check runs.
////
//// The failure points are those of `objective_row`.

import genesis_prime/character/quest/objective
import genesis_prime/character/quest/objective_row
import genesis_prime/data/content/refusal.{type Refusal}
import genesis_prime/data/gap
import genesis_prime/data/kind/creation_type
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/quest/objective_action
import gleam/list
import gleam/set.{type Set}

/// The table's name in the log and in a refusal.
pub const table = "kill_objective"

/// Spell4 66449 "Big Mama Blaster - Q7668/Q8058 Advance Obj", whose rows 166924 and 166943
/// advance objectives 14232 and 14583 on the caster: the one spell whose goal a kill counts
/// in its place.
const big_mama_credit = 66_449

/// The QuestObjective ids the table's rows hold, or every row the load refuses.
pub fn select(
  ids ids: List(Int),
  tables tables: table_store.Tables,
) -> Result(Set(Int), List(Refusal)) {
  objective_row.select(
    table:,
    ids:,
    tables:,
    broken: fn(tables, quest, index, listed_objective) {
      list.flatten([
        objective.visible_script_broken(
          tables:,
          quest_id: quest.id,
          index:,
          objective: listed_objective,
        ),
        objective_row.pane_broken(
          tables:,
          objective: listed_objective,
          action: "kill",
          wanted: fights(tables:, creature_id: _),
          missing: "no creature of creation type 0, which the server fights",
        ),
        case cast_counts(tables:, quest_id: quest.id, index:) {
          True -> [
            "a spell effect or an item names it, so a cast advances it, not a kill",
          ]
          False -> []
        },
      ])
    },
  )
}

/// Whether a cast or an item does what the quest's objective at `index` asks, so that no
/// kill may count it: one is named (`objective_action.named`), unless its only advance on
/// the caster is `big_mama_credit` and no item names it. An objective that rows aimed at other
/// units alone advance has no spell on the caster, so it is the cast's.
fn cast_counts(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
  index index: Int,
) -> Bool {
  objective_action.named(tables:, quest_id:, index:)
  && {
    objective_action.by_item(tables:, quest_id:, index:)
    || objective_action.advancing_spells(tables:, quest_id:, index:)
    != [big_mama_credit]
  }
}

/// Whether the server fights the creature: a Creature2 row of creation type 0 (a non-player).
pub fn fights(
  tables tables: table_store.Tables,
  creature_id creature_id: Int,
) -> Bool {
  case creature2.get(tables, Creature2Id(creature_id)) {
    Ok(creature) ->
      creation_type.kind_of(creature.creation_type_enum)
      == creation_type.NonPlayer
    Error(Nil) -> False
  }
}

/// What the load of kill objectives does not check.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Kill objectives",
      missing: "that a creature of a kill objective's pane starts in its marker's world (in some world for a goal with no marker) and that a player can fight it: the load has no spawn table to check it, so a row for a creature that never starts loads and keeps the quest from completing",
    ),
    gap.Entry(
      area: "Kill objectives",
      missing: "the gun \"Big Mama\" that the last goal of \"I Shall Call Her...\" (quests 7668 and 8058) asks to use: the server gives no button for its spells (Spell4 41085 and 41925), and a kill of a creature of the goal's pane counts with any weapon or spell and anywhere, which is bezgelor's rule",
    ),
    gap.Entry(
      area: "Kill objectives",
      missing: "the sabotage that objective 8249's text asks beside its kill (quest 5594): the row counts the kill of one Creature2 31792 alone",
    ),
  ]
}
