//// The kill objectives of types 8 and 16 whose TargetGroup reaches a creature set (a group
//// of type 9), so the coverage measure can show which of them a creature of the
//// creature_set table serves and which no creature of the server's does.
////
//// ```
//// QuestObjective type 8 or 16 ─▶ data group, reward pane ─▶ set words (type 9, through 10 and 11)
////   ─▶ the quests that hold it ─▶ each creature of the table: does its kill count? (objective.counts)
////   ─▶ Entry: served by those creatures, or unreached
//// ```
////
//// - **Reaches** a set when the objective's data group or reward pane holds a type 9 word,
////   directly or through the groups a type 10 or 11 group names
////   (`target_group.set_words_of`). That is an upper bound: a type 10 group needs every
////   sub-group, so the words alone do not say a unit is a member.
//// - **Served** is settled by `objective.counts`, the rule a kill is counted by, over a unit
////   with the creature's own set value, in each quest that holds the objective, so the
////   measure and the server agree on what counts.
//// - **Unreached** is an objective no creature of the table serves: a kill cannot finish it.
////   The report gives the set values it waits on. An objective no quest holds is always
////   unreached, since a kill counts only inside a quest's slot.

import genesis_prime/character/quest/objective
import genesis_prime/data/content/refusal
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id, Faction2Id}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/quest2
import genesis_prime/data/table/quest_objective.{type QuestObjective}
import genesis_prime/data/world/target_group
import genesis_prime/root/content/creature_set as content_creature_set
import genesis_prime/shared/creature/creature_set.{type Sets}
import genesis_prime/shared/quest/objective_event
import genesis_prime/shared/quest/quest_row
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option
import gleam/result
import gleam/string
import pog
import tools/coverage/play_row

/// A kill objective that reaches a creature set: its QuestObjective id and type, the quests
/// that hold it (none for a row no Quest2 row names), the set values its data group and
/// reward pane hold, and the creatures of the table whose kill counts for it (none when it
/// is unreached).
pub type Entry {
  Entry(
    objective: Int,
    type_number: Int,
    quests: List(Int),
    words: List(Int),
    served_by: List(Int),
  )
}

/// A slot of a quest that holds the objective: the quest, the slot's index among the
/// quest's objectives and the objective as the quest rules read it.
type Slot {
  Slot(quest: Int, index: Int, objective: quest_row.Objective)
}

/// The objectives of types 8 and 16 that reach a creature set, each with the creatures of
/// `sets` whose kill counts for it, by objective id.
pub fn find(tables tables: store.Tables, sets sets: Sets) -> List(Entry) {
  let slots = slots_by_objective(tables:)
  quest_objective.all(tables)
  |> list.filter(fn(row) { row.type_ == 8 || row.type_ == 16 })
  |> list.filter_map(fn(row) {
    case words_of(tables:, row:) {
      [] -> Error(Nil)
      words -> {
        let held = dict.get(slots, row.id) |> result.unwrap(or: [])
        Ok(Entry(
          objective: row.id,
          type_number: row.type_,
          quests: list.map(held, fn(slot) { slot.quest })
            |> list.unique
            |> list.sort(int.compare),
          words:,
          served_by: serving(tables:, sets:, held:),
        ))
      }
    }
  })
  |> list.sort(fn(first, second) {
    int.compare(first.objective, second.objective)
  })
}

/// The set values the objective's data group and reward pane hold, each once, in order.
fn words_of(tables tables: store.Tables, row row: QuestObjective) -> List(Int) {
  list.append(
    target_group.set_words_of(tables:, group: row.data),
    target_group.set_words_of(tables:, group: row.target_group_id_reward_pane),
  )
  |> list.unique
  |> list.sort(int.compare)
}

/// Every slot of every quest the client's Quest2 holds that names a QuestObjective row, by
/// the objective's id. A quest that names a row the table lacks is left out.
fn slots_by_objective(tables tables: store.Tables) -> Dict(Int, List(Slot)) {
  quest2.all(tables)
  |> list.filter_map(fn(row) {
    quest_row.quest_of(tables:, id: quest2.id(row).value)
  })
  |> list.flat_map(fn(quest) {
    list.index_map(quest.objectives, fn(objective, index) {
      Slot(quest: quest.id, index:, objective:)
    })
  })
  |> list.fold(dict.new(), fn(by_objective, slot) {
    dict.upsert(by_objective, slot.objective.objective_id, fn(held) {
      [slot, ..option.unwrap(held, or: [])]
    })
  })
}

/// The creatures of the sets whose kill counts for a slot of the objective. The slots are of
/// types 8 and 16, which read neither the difficulty nor the hostility the event now carries;
/// the unit is built with none Hostile, so a type 46 slot would count none of them.
fn serving(
  tables tables: store.Tables,
  sets sets: Sets,
  held held: List(Slot),
) -> List(Int) {
  dict.to_list(sets.by_creature)
  |> list.filter(fn(pair) {
    let #(creature, set_id) = pair
    case creature2.get(tables, Creature2Id(creature)) {
      Error(Nil) -> False
      Ok(row) -> {
        let unit =
          target_group.Unit(
            creature_id: Creature2Id(creature),
            faction_id: Faction2Id(0),
            unit_race_id: creature2.unit_race_id(row),
            set_id:,
          )
        list.any(held, fn(slot) {
          objective.counts(
            tables:,
            event: objective_event.Killed(
              target: unit,
              checklist_index: -1,
              difficulty: creature2.creature2_difficulty_id(row),
              hostile: False,
            ),
            quest_id: slot.quest,
            index: slot.index,
            objective: slot.objective,
            scripts: objective.no_rows(),
          )
        })
      }
    }
  })
  |> list.map(fn(pair) { pair.0 })
  |> list.sort(int.compare)
}

/// Whether a creature of the table counts for the objective.
pub fn is_served(entry entry: Entry) -> Bool {
  entry.served_by != []
}

/// The line that counts the objectives, those served and those unreached.
pub fn count_line(entries entries: List(Entry)) -> String {
  let served = list.count(entries, is_served)
  "Kill objectives that reach a creature set: "
  <> int.to_string(list.length(entries))
  <> ", served by a seeded creature "
  <> int.to_string(served)
  <> ", unreached "
  <> int.to_string(list.length(entries) - served)
}

/// The list the coverage measure prints: each objective, served with its creatures or
/// unreached with its reason.
pub fn report(entries entries: List(Entry)) -> String {
  string.join(
    [
      "Creature sets of the kill objectives (a kill counts for a type 9 group only for a creature of the creature_set table):",
      ..case entries {
        [] -> ["- none"]
        _ -> list.map(entries, describe)
      }
    ],
    "\n",
  )
}

fn describe(entry: Entry) -> String {
  "- QuestObjective "
  <> int.to_string(entry.objective)
  <> " (type "
  <> int.to_string(entry.type_number)
  <> ", "
  <> plural(entry.quests, "quest")
  <> ") "
  <> case entry.served_by {
    [] ->
      "unreached: no creature of the table has a set value of "
      <> numbers(entry.words)
    creatures ->
      "served by "
      <> string.join(
        list.map(creatures, fn(creature) {
          "Creature2 " <> int.to_string(creature)
        }),
        ", ",
      )
  }
}

fn plural(numbers_of: List(Int), word: String) -> String {
  case numbers_of {
    [] -> "no " <> word
    [only] -> word <> " " <> int.to_string(only)
    several -> word <> "s " <> numbers(several)
  }
}

/// The numbers as a list in a sentence of the measure.
pub fn numbers(of: List(Int)) -> String {
  string.join(list.map(of, int.to_string), ", ")
}

/// The row of the measure for the play database, or why it cannot be measured.
pub fn measure(
  tables tables: store.Tables,
  pool pool: play_row.Pool,
) -> String {
  play_row.report(
    pool:,
    what: "creature set",
    reads: "read the creature_set table",
    tables: "creature_set table",
    row: fn(db) { row(db:, tables:) },
  )
}

/// The row of the measure for the play database: the creature_set table's rows, checked
/// as the server's load checks them, then the objectives they serve. A row the load would
/// refuse is named in place of the counts.
pub fn row(
  db db: pog.Connection,
  tables tables: store.Tables,
) -> Result(String, pog.QueryError) {
  use rows <- result.map(content_creature_set.rows(db))
  case creature_set.select(rows:, tables:) {
    Error(refusals) ->
      "The creature_set table holds rows the server's load refuses:\n"
      <> string.join(
        list.map(refusals, fn(refused) {
          "- " <> refusal.describe(refusal: refused)
        }),
        "\n",
      )
    Ok(sets) -> {
      let entries = find(tables:, sets:)
      count_line(entries) <> "\n" <> report(entries)
    }
  }
}
