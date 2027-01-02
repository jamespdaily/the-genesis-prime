//// What a touch of an energy shard counts in quest 7759, by the quest rules. Expected values
//// come from these places.
//// - `support/touch_support`: quest 7759's objectives and the five stored shards.
//// - `QuestObjective.flags` 7 on 18016: its bit 2 keeps it closed until 14247 is done.
//// - 18011 is hidden (flag 8) with a marker (44922) and no quest direction, and its TargetGroup
////   8911 holds only Creature2 58867, of which the client offers no use: nothing the player
////   does counts it. That the capacitors light at the fifth shard, and not one by one, is
////   this server's guess.
//// - A shard counts once: this server stores five for a count of five.

import genesis_prime/character/quest/objective
import genesis_prime/character/quest/objective_units
import genesis_prime/character/quest/quest_log.{type QuestLog}
import genesis_prime/data/table/id.{Creature2DifficultyId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/platform/store/store.{ActiveQuest, ActiveRow}
import genesis_prime/shared/quest/objective_event.{SpawnedUnit}
import gleam/dict
import gleam/list
import gleam/set
import support/character_tables
import support/quest_support
import support/settle_support
import support/touch_support
import tools/owned_test

/// The goals of this kind the load derives for the quest, as these tests give them.
fn scripts(tables: table_store.Tables) -> objective.ScriptRows {
  objective.ScriptRows(
    ..objective.no_rows(),
    touches: touch_support.goals(),
    uncountable_hidden: objective.uncountable_hidden(
      tables:,
      standing: set.from_list([
        touch_support.shard,
        touch_support.charger,
        touch_support.capacitor,
      ]),
      touches: touch_support.goals(),
    ),
  )
}

/// The Touched of the shard stored as this spawn.
fn touched(spawn: Int) -> objective_event.Event {
  objective_event.Touched(
    target: quest_support.unit_of(touch_support.shard),
    unit: SpawnedUnit(unit_id: 70 + spawn, spawn_id: SpawnId(spawn)),
  )
}

/// The log and the effects after this event and the settle that follows it, with the goals
/// short of units as the load works them out for five stored shards.
fn after(
  log log: QuestLog,
  tables tables: table_store.Tables,
  event event: objective_event.Event,
) -> objective.Advanced {
  let reused =
    objective_units.reused(
      tables:,
      spawn_counts: dict.from_list([
        #(touch_support.shard, 5),
        #(touch_support.charger, 1),
        #(touch_support.capacitor, 3),
      ]),
      placed_counts: dict.new(),
      touches: touch_support.goals(),
      presses: dict.new(),
    )
  let advanced =
    objective.advance(
      reused:,
      log:,
      tables:,
      event:,
      now_ms: 0,
      scripts: scripts(tables),
    )
  let settled =
    settle_support.settled(
      log: advanced.log,
      tables:,
      items: [],
      place: touch_support.beside(dx: 0.0, dz: 0.0),
      arrivals: set.new(),
      rows: scripts(tables),
      held: set.new(),
    )
  objective.Advanced(
    log: settled.log,
    effects: list.append(advanced.effects, settled.effects),
  )
}

/// The log and every effect after a touch of each of these spawns in turn.
fn touching(
  log log: QuestLog,
  tables tables: table_store.Tables,
  spawns spawns: List(Int),
) -> objective.Advanced {
  list.fold(spawns, objective.Advanced(log:, effects: []), fn(so_far, spawn) {
    let next = after(log: so_far.log, tables:, event: touched(spawn))
    objective.Advanced(
      log: next.log,
      effects: list.append(so_far.effects, next.effects),
    )
  })
}

/// The stored progress of the quest's three objectives.
fn progress(log: QuestLog) -> List(Int) {
  quest_support.progress_of(log:, quest_id: touch_support.quest)
}

/// The quest accepted, with the charger pressed.
fn pressed_charger(tables: table_store.Tables) -> QuestLog {
  quest_support.logged(tables:, quest_id: touch_support.quest, done: [0])
}

pub fn each_shard_counts_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  // #(case, the shards touched, the shards counted)
  let rows = [
    #("five shards", [1, 2, 3, 4, 5], 5),
    #("the same shard twice", [1, 1], 1),
    #("the fifth twice", [1, 2, 3, 4, 5, 5], 5),
  ]
  list.each(rows, fn(row) {
    let #(name, spawns, counted) = row
    let advanced =
      touching(log: pressed_charger(tables), tables:, spawns: spawns)
    let assert [_, found, _] = progress(advanced.log) as name
    assert found == counted as name
  })
}

pub fn the_fifth_shard_lights_the_capacitors_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let four =
    touching(log: pressed_charger(tables), tables:, spawns: [1, 2, 3, 4])
  assert progress(four.log) == [1, 4, 0] as "four shards light nothing"
  let five = touching(log: four.log, tables:, spawns: [5])
  assert quest_log.stored_state(log: five.log, quest_id: touch_support.quest)
    == 2
    as "the quest is Achieved"
  let states =
    list.filter(list.append(four.effects, five.effects), fn(effect) {
      case effect {
        objective.SendState(..) -> True
        _ -> False
      }
    })
  assert states
    == [objective.SendState(quest_id: touch_support.quest, state: 2)]
    as "the quest's state 2 is told once"
}

pub fn a_touch_counts_for_no_other_goal_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let log = pressed_charger(tables)
  // The capacitor is a creature of no touch goal.
  let other =
    after(
      log:,
      tables:,
      event: objective_event.Touched(
        target: quest_support.unit_of(touch_support.capacitor),
        unit: SpawnedUnit(unit_id: 80, spawn_id: SpawnId(80)),
      ),
    )
  assert progress(other.log) == [1, 0, 0]
  assert other.effects == [] as "nothing is told"
  let shard = touching(log:, tables:, spawns: [1])
  assert progress(shard.log) == [1, 1, 0]
    as "the shard counts for its goal and no other"
}

pub fn a_login_with_three_shards_counts_the_other_two_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let assert ActiveRow(active: entry, ..) as row =
    quest_support.accepted_with_used(
      quest_id: touch_support.quest,
      progress: [1, 3, 0],
      used: [
        #(touch_support.slot, 1),
        #(touch_support.slot, 2),
        #(touch_support.slot, 3),
      ],
    )
  let assert Ok(log) =
    quest_log.from_rows(
      rows: [ActiveRow(..row, active: ActiveQuest(..entry, done_mask: 1))],
      tables:,
    )
    as "the saved rows are ones the client takes"
  let again = touching(log:, tables:, spawns: [2])
  assert progress(again.log) == [1, 3, 0] as "a shard counted before the login"
  assert again.effects == []
  let rest = touching(log: again.log, tables:, spawns: [4, 5])
  let assert [_, counted, _] = progress(rest.log) as "the quest is held"
  assert counted == 5 as "the other two"
}

pub fn a_press_at_a_shard_counts_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let log = pressed_charger(tables)
  let target = quest_support.unit_of(touch_support.shard)
  let unit = SpawnedUnit(unit_id: 71, spawn_id: SpawnId(1))
  // #(case, event)
  let rows = [
    #(
      "a use",
      objective_event.Used(target:, checklist_index: 0, unit:, by_item: False),
    ),
    #(
      "a use by an item",
      objective_event.Used(target:, checklist_index: 0, unit:, by_item: True),
    ),
    #("a talk", objective_event.TalkedTo(target:, checklist_index: 0)),
    #(
      "a kill",
      objective_event.Killed(
        target:,
        checklist_index: 0,
        difficulty: Creature2DifficultyId(1),
        hostile: False,
      ),
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, event) = row
    let advanced = after(log:, tables:, event:)
    assert progress(advanced.log) == [1, 0, 0] as name
  })
  assert progress(touching(log:, tables:, spawns: [1]).log) == [1, 1, 0]
    as "a move through it counts"
}
