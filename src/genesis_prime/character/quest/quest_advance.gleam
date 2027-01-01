//// A spell's QuestAdvanceObjective effect applied to the player's quest log: the rule that
//// turns the advances a go (or the timer of a delayed row) hands the connection into
//// progress, a quest's state and its completion.
////
//// ```
//// advances (quest, index, amount) + the cast's own use or cast ─▶ advance(log) ─▶ Advanced(log, effects)
//// ```
////
//// - **The amount** is `dataBits02`, added to the stored progress and capped at the
////   objective's needed count (`quest_log.progressed`, `0x140551840`); for a percent kind of
////   kill objective the amount counts kills and the stored progress is thousandths
////   (`0x1405515c0`) (`Spell4Effects.effectType.42`).
//// - **An objective that takes no progress** gets none and tells nothing: a quest that is not
////   in the log, an objective that is done or closed behind another, an index past the quest's
////   objectives (`quest_log.progressed`, `0x1405510d0`, `0x140553790`), and a checklist, whose
////   stored value is a mask of units and has no unit to set a bit for (a server choice).
//// - **A tool or a kill goal takes no advance** (a server choice): an objective of the tool
////   table is counted by the press of its button and one of the kill table by a kill
////   (`objective.counts`), so a spell's row adds nothing to it: a unit that died before the
////   go counts nothing, and no kill counts twice.
//// - **One count per cast** (a server choice): an objective that the cast's own use or cast
////   counts (`objective.counts`) is skipped, so a creature's activate spell that also holds a
////   row for the objective its use counts does not count it twice. A use does not count a
////   kill objective, so the row advances it.
//// - **The effects** are those of `objective.advance`, one quest at a time in quest id order:
////   its progress messages in objective order, then its state 2 and the server's completion
////   when the advance made it Achieved.
////
//// A rule: the log, the advances and the cast's own event in, the log and the effects out.

import genesis_prime/character/quest/objective.{type Advanced, Advanced}
import genesis_prime/character/quest/quest_log.{type QuestLog}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/quest/objective_advance.{type Advance}
import genesis_prime/shared/quest/objective_event
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/quest/quest_view
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set

/// The log and the messages after a cast advanced these objectives, `with` the event of the
/// cast's own use or cast, when it made one (`objective_event.Event`), which counts for the
/// objectives it names itself.
pub fn advance(
  log log: QuestLog,
  tables tables: table_store.Tables,
  advances advances: List(Advance),
  with with: Option(objective_event.Event),
  scripts scripts: objective.ScriptRows,
  now_ms now_ms: Int,
) -> Advanced {
  list.fold(
    quest_view.active_ids(view: quest_log.view(log: log)),
    Advanced(log:, effects: []),
    fn(so_far, quest_id) {
      let named =
        list.filter(advances, fn(one) { one.quest_id == quest_id })
        |> list.sort(fn(a, b) {
          int.compare(a.objective_index, b.objective_index)
        })
      case named {
        [] -> so_far
        [_, ..] -> {
          let assert Ok(quest) = quest_row.quest_of(tables:, id: quest_id)
            as "a quest of the player's log has its rows in the tables"
          quest_advanced(
            so_far:,
            tables:,
            quest:,
            advances: named,
            with:,
            scripts:,
            now_ms:,
          )
        }
      }
    },
  )
}

/// One quest's advances applied in the order given, each to its objective when it takes
/// progress, and the quest's state and completion after them when one made it Achieved.
fn quest_advanced(
  so_far so_far: Advanced,
  tables tables: table_store.Tables,
  quest quest: quest_row.Quest,
  advances advances: List(Advance),
  with with: Option(objective_event.Event),
  scripts scripts: objective.ScriptRows,
  now_ms now_ms: Int,
) -> Advanced {
  let counted =
    list.fold(
      advances,
      objective.Pass(
        log: so_far.log,
        progress: [],
        became_achieved: False,
        credited_a_new_unit: False,
      ),
      fn(pass, one) {
        case takes_the_advance(tables:, quest:, one:, with:, scripts:) {
          False -> pass
          True ->
            objective.progressed_by(
              pass:,
              quest:,
              index: one.objective_index,
              amount: one.amount,
              now_ms:,
            )
        }
      },
    )
  let state = case counted.became_achieved {
    True -> objective.achieved(tables:, quest_id: quest.id)
    False -> []
  }
  Advanced(
    log: counted.log,
    effects: list.flatten([
      so_far.effects,
      list.reverse(counted.progress),
      state,
    ]),
  )
}

/// Whether the advance goes on to the quest's objective: it exists, is no checklist, no tool
/// or kill goal and not one the cast's own event counts.
fn takes_the_advance(
  tables tables: table_store.Tables,
  quest quest: quest_row.Quest,
  one one: Advance,
  with with: Option(objective_event.Event),
  scripts scripts: objective.ScriptRows,
) -> Bool {
  case list.drop(quest.objectives, one.objective_index), one.objective_index {
    [objective, ..], index if index >= 0 ->
      !objective.checklist
      && !set.contains(scripts.tools, objective.objective_id)
      && !set.contains(scripts.kills, objective.objective_id)
      && case with {
        Some(event) ->
          !objective.counts(
            tables:,
            event:,
            quest_id: quest.id,
            index:,
            objective:,
            // Tool and kill goals are left out above, and a click goal (the other table a use
            // or a cast is asked of) is one no spell effect names (`click_objective`).
            scripts: objective.no_rows(),
          )
        None -> True
      }
    _, _ -> False
  }
}
