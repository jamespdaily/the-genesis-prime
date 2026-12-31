//// What the rule does with a click script, a visible, required, marked type 5 objective of the
//// click table (`genesis_prime/character/quest/objective`, `script_of`, `counts` and `advance`): the
//// activation of a creature of its reward pane counts, and nothing completes it when the quest
//// is accepted. Expected values come from these places.
//// - `QuestObjective.type.5`, `opcode.0x361`: nothing the client sends completes a type 5
////   objective; the server's 0x361 does, and the client then shows it done.
//// - `0x140550c50` (`QuestObjectiveCountsUnit`): a unit of the objective's reward pane
////   TargetGroup counts for an objective whatever its type, and the group test reads the
////   unit's Creature2 id for a type 1 group.
//// - `0x140553790`: flags 1 and 2 keep an objective closed behind the ones before it.
//// - The activation of a creature is the client's 0x97 cast of its own activate spell
////   (`opcode.0x97`); a use by an item's spell is not that cast (`objective_event.Event` `by_item`).
//// - The order of the server's rules is the one `script_of` documents: a spell or an item
////   that names the objective, the arrival table, the kill table, the click table, the
////   stand-in.
////
//// The client's rows in the fixture (`table_rows -- QuestObjective`, `TargetGroup`, `Quest2`):
//// - quest 6591: objective 16165 (type 22, flags 0), 16170 (type 5, count 1, flags 3, pane 6299
////   = Creature2 51440), 10523 (type 3, flags 57) and 10256 (type 2, flags 7).
//// - quest 5918: objective 8903 (type 12, flags 0), 9002 (type 5, count 1, flags 3, pane 7874 =
////   Creature2 26436) and 9003.

import genesis_prime/character/quest/click_objective
import genesis_prime/character/quest/kill_objective
import genesis_prime/character/quest/objective.{
  Advanced, ReleaseUnit, SendProgress,
}
import genesis_prime/character/quest/quest_log
import genesis_prime/data/table/id.{Creature2DifficultyId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/quest/objective_event.{Killed, TalkedTo}
import gleam/list
import gleam/set
import shared/creature/spawn_support
import support/character_tables
import support/content_support
import support/place_support
import support/quest_support
import tools/owned_test

/// The creature of pane 6299, quest 6591's.
const pyrius = 51_440

/// The creature of pane 7874, quest 5918's.
const the_augmentor = 26_436

/// A creature of no pane of these quests.
const a_beast = 73_464

/// The rows of the click table these tests use: every objective they name.
fn click_rows(objectives objectives: List(Int)) -> objective.ScriptRows {
  objective.ScriptRows(..objective.no_rows(), clicks: set.from_list(objectives))
}

/// What `script_of` says of the objective at `index` of a quest, over the fixture with
/// these QuestObjective cells edited (objective, column, value).
type ScriptCase {
  ScriptCase(
    why: String,
    quest_id: Int,
    index: Int,
    edits: List(#(Int, String, Int)),
    arrivals: List(Int),
    clicks: List(Int),
    script: objective.Script,
  )
}

pub fn a_type_5_row_in_the_click_table_is_the_click_script_and_never_a_stand_in_test() -> Nil {
  use <- owned_test.run(60_000)
  let base =
    ScriptCase(
      why: "a visible, required, marked, unlinked row in the table",
      quest_id: 6591,
      index: 1,
      edits: [],
      arrivals: [],
      clicks: [16_170],
      script: objective.ClickScript,
    )
  let cases = [
    base,
    ScriptCase(
      ..base,
      why: "the same row not in the table is the stand-in",
      clicks: [],
      script: objective.StandInOnAccept,
    ),
    ScriptCase(
      ..base,
      why: "a row Spell4Effects 89873 names is the cast's, whatever else lists it",
      quest_id: 3769,
      index: 0,
      clicks: [4849],
      script: objective.NamedAction,
    ),
    ScriptCase(
      ..base,
      why: "a row in the arrival table is a place: the arrival table is read first",
      quest_id: 3667,
      index: 0,
      arrivals: [4770],
      clicks: [4770],
      script: objective.PlaceScript,
    ),
    ScriptCase(
      ..base,
      why: "a hidden row (flag 0x8) waits for its quest, in the table or not",
      edits: [#(16_170, "flags", 3 + 8)],
      script: objective.StandInWithQuest,
    ),
    ScriptCase(
      ..base,
      why: "objective 9659 of quest 6296, a row Creature2 27768 links and here made type 5, is its creature's",
      quest_id: 6296,
      index: 1,
      edits: [#(9659, "type", 5), #(9659, "flags", 0)],
      clicks: [9659],
      script: objective.UsedByCreature,
    ),
  ]
  list.each(cases, fn(row) {
    use tables <- quest_support.with_objectives(edits: row.edits)
    assert objective.script_of(
        tables:,
        quest_id: row.quest_id,
        index: row.index,
        objective: quest_support.objective_at(
          tables:,
          quest_id: row.quest_id,
          index: row.index,
        ),
        arrival_objectives: set.from_list(row.arrivals),
        scripts: click_rows(objectives: row.clicks),
      )
      == row.script
      as row.why
  })
}

/// The log and effects after the event, with the click table holding these objectives.
fn advanced(
  log log: quest_log.QuestLog,
  tables tables: table_store.Tables,
  event event: objective_event.Event,
  clicks clicks: List(Int),
) -> objective.Advanced {
  objective.advance(
    log:,
    tables:,
    event:,
    reused: set.new(),
    scripts: click_rows(objectives: clicks),
    now_ms: 0,
  )
}

/// Whether the event counts for the objective at `index` of a quest, with the click table
/// holding these objectives.
type CountCase {
  CountCase(
    why: String,
    quest_id: Int,
    index: Int,
    clicks: List(Int),
    event: objective_event.Event,
    counts: Bool,
  )
}

pub fn an_activation_of_a_pane_creature_counts_the_click_script_and_nothing_else_does_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let base =
    CountCase(
      why: "the activation of the creature of pane 6299",
      quest_id: 6591,
      index: 1,
      clicks: [16_170],
      event: quest_support.a_use_event(
        creature: pyrius,
        spawn: 7,
        by_item: False,
      ),
      counts: True,
    )
  let cases = [
    base,
    CountCase(
      ..base,
      why: "the activation of a creature of no pane",
      event: quest_support.a_use_event(
        creature: a_beast,
        spawn: 7,
        by_item: False,
      ),
      counts: False,
    ),
    CountCase(
      ..base,
      why: "the activation of quest 5918's creature, which is of another objective's pane",
      event: quest_support.a_use_event(
        creature: the_augmentor,
        spawn: 7,
        by_item: False,
      ),
      counts: False,
    ),
    CountCase(
      ..base,
      why: "the use of the creature by an item's spell is not its own activate cast",
      event: quest_support.a_use_event(
        creature: pyrius,
        spawn: 7,
        by_item: True,
      ),
      counts: False,
    ),
    CountCase(
      ..base,
      why: "a talk to the pane creature",
      event: TalkedTo(
        target: quest_support.unit_of(creature: pyrius),
        checklist_index: 0,
      ),
      counts: False,
    ),
    CountCase(
      ..base,
      why: "a kill of the pane creature",
      event: Killed(
        target: quest_support.unit_of(creature: pyrius),
        checklist_index: -1,
        difficulty: Creature2DifficultyId(0),
        hostile: False,
      ),
      counts: False,
    ),
    CountCase(
      ..base,
      why: "a type 5 row not in the table counts no activation",
      clicks: [],
      counts: False,
    ),
    CountCase(
      ..base,
      why: "quest 5918's objective 9002 counts the activation of the creature of its pane 7874",
      quest_id: 5918,
      index: 1,
      clicks: [9002],
      event: quest_support.a_use_event(
        creature: the_augmentor,
        spawn: 7,
        by_item: False,
      ),
    ),
  ]
  list.each(cases, fn(row) {
    assert objective.counts(
        tables:,
        event: row.event,
        quest_id: row.quest_id,
        index: row.index,
        objective: quest_support.objective_at(
          tables:,
          quest_id: row.quest_id,
          index: row.index,
        ),
        scripts: click_rows(objectives: row.clicks),
      )
      == row.counts
      as row.why
  })

  // Quest 6591 with its place objective (16165) done: the click opens, counts, and releases
  // the unit once; the same unit counts nothing again, and nor does another unit of the
  // creature once the count 1 is reached.
  let open = quest_support.logged(tables:, quest_id: 6591, done: [0])
  let first =
    advanced(
      log: open,
      tables:,
      event: quest_support.a_use_event(
        creature: pyrius,
        spawn: 7,
        by_item: False,
      ),
      clicks: [16_170],
    )
  assert first.effects
    == [
      SendProgress(quest_id: 6591, objective_index: 1, progress: 1),
      ReleaseUnit(unit_id: 7),
    ]
    as "opcode.0x361 sets the count 1; the kill objective 10256 behind it keeps the quest Accepted; the used unit is released once"
  assert advanced(
      log: first.log,
      tables:,
      event: quest_support.a_use_event(
        creature: pyrius,
        spawn: 7,
        by_item: False,
      ),
      clicks: [16_170],
    )
    == Advanced(log: first.log, effects: [])
    as "the same unit counts once"
  assert advanced(
      log: first.log,
      tables:,
      event: quest_support.a_use_event(
        creature: pyrius,
        spawn: 8,
        by_item: False,
      ),
      clicks: [16_170],
    )
    == Advanced(log: first.log, effects: [])
    as "a done objective counts nothing for another unit"

  // The server offers a use of the creature only while an open objective counts it
  // (`use_targets`): the click row's pane creature, and only with the click table.
  let offered = fn(clicks) {
    objective.use_targets(
      view: quest_log.view(log: open),
      tables:,
      scripts: click_rows(objectives: clicks),
    )(
      quest_support.unit_of(creature: pyrius),
      0,
      quest_support.unit_ref(unit_id: 7),
    )
  }
  assert offered([16_170])
    as "an open click row offers a use of its pane creature"
  assert !offered([]) as "a type 5 row not in the click table offers none"

  // Closed behind an earlier objective: 16170's flags 3 keep it closed while 16165 is open.
  let closed = quest_support.logged(tables:, quest_id: 6591, done: [])
  assert advanced(
      log: closed,
      tables:,
      event: quest_support.a_use_event(
        creature: pyrius,
        spawn: 7,
        by_item: False,
      ),
      clicks: [16_170],
    )
    == Advanced(log: closed, effects: [])
    as "0x140553790: an objective of flags 3 counts nothing while the one before it is open"
}

pub fn the_exit_steps_wait_for_their_use_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest 3963's objective 5201 is the use of the Northern Wilds exit (pane 7573 =
  // Creature2 27196). Quest 5594's are 8249, a kill (pane 7577, which lists the Warbot
  // 31792), then 8365, a use of Creature2 24482 (type 12), then 8366, the use of the
  // Crimson Isle exit (pane 7684 = 39962). The rows are the migrated database's.
  let tables = character_tables.shared()
  let scripts =
    objective.ScriptRows(
      ..objective.no_rows(),
      kills: content_support.objective_ids(table: kill_objective.table),
      clicks: content_support.objective_ids(table: click_objective.table),
    )
  let settled = fn(log) {
    objective.settle(
      log:,
      tables:,
      items: [],
      zones: [],
      place: place_support.at(
        world_id: 51,
        world_zone_id: 1,
        x: 0.0,
        y: 0.0,
        z: 0.0,
      ),
      standing: fn() { [] },
      numbers: spawn_support.numbers,
      arrival_objectives: set.new(),
      held_objectives: set.new(),
      unix_ms: 0,
      now_ms: 0,
      scripts:,
      materials: [],
      tradeskills: [],
    )
  }
  let told = fn(log, event) {
    objective.advance(
      log:,
      tables:,
      event:,
      reused: set.new(),
      scripts:,
      now_ms: 0,
    )
  }
  let used = fn(log, creature) {
    told(
      log,
      quest_support.a_use_event(creature:, spawn: creature, by_item: False),
    )
  }
  let progress = fn(advanced: objective.Advanced) {
    list.filter(advanced.effects, fn(effect) {
      case effect {
        SendProgress(..) -> True
        _ -> False
      }
    })
  }
  let done_first = fn(index) {
    [SendProgress(quest_id: 3963, objective_index: index, progress: 1)]
  }

  let wilds = quest_support.logged(tables:, quest_id: 3963, done: [])
  assert settled(wilds) == Advanced(log: wilds, effects: [])
    as "5201 is open after accept"
  assert progress(used(wilds, 27_196)) == done_first(0)
    as "the yes at 27196 does 5201"

  let isle = quest_support.logged(tables:, quest_id: 5594, done: [])
  assert settled(isle) == Advanced(log: isle, effects: [])
    as "8249 is open after accept, and 8366 behind it"
  let slain =
    told(
      isle,
      Killed(
        target: quest_support.unit_of(creature: 31_792),
        checklist_index: -1,
        difficulty: Creature2DifficultyId(0),
        hostile: False,
      ),
    )
  assert progress(slain)
    == [SendProgress(quest_id: 5594, objective_index: 0, progress: 1)]
    as "the kill of the Warbot does 8249"
  let launched = used(slain.log, 24_482)
  assert progress(launched)
    == [SendProgress(quest_id: 5594, objective_index: 1, progress: 1)]
  assert progress(used(launched.log, 39_962))
    == [SendProgress(quest_id: 5594, objective_index: 2, progress: 1)]
    as "the yes at 39962 does 8366"
}
