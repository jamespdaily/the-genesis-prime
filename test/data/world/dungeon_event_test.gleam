//// What the server holds of a dungeon's event beside the client's rows
//// (`genesis_prime/data/world/dungeon_event`), checked against those rows. Expected values
//// come from the PublicEventObjective rows of event 161: 24 of them, of which 445, 444, 446
//// and 449 are the steps, 3202 the timer bonus, 1695 has a count of -1 and 18 are not run.

import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  type Creature2Id, PublicEventId, PublicEventObjectiveId,
}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/public_event_objective
import genesis_prime/data/world/dungeon_event.{
  type DungeonEvent, type Step, Counted, Named,
}
import gleam/int
import gleam/list
import support/client_tables
import tools/owned_test
import unitest

fn step_objective(step: Step) -> Int {
  step.objective.value
}

fn rows_of(
  record: DungeonEvent,
) -> List(public_event_objective.PublicEventObjective) {
  public_event_objective.all(client_tables.shared())
  |> list.filter(fn(row) { row.public_event_id == record.event_id.value })
}

fn are_creatures(tables: store.Tables, creatures: List(Creature2Id)) -> Nil {
  assert creatures != []
  list.each(creatures, fn(creature) {
    let assert Ok(_) = creature2.get(tables:, id: creature)
      as int.to_string(creature.value)
    Nil
  })
}

pub fn every_dungeon_event_row_named_by_the_table_is_a_row_of_its_event_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let assert [_, ..] = dungeon_event.all() as "a dungeon's event is run"
  list.each(dungeon_event.all(), fn(record) {
    let rows = list.map(rows_of(record), fn(row) { row.id })
    let named = [
      record.timer.objective.value,
      ..list.append(
        list.map(record.steps, step_objective),
        list.map(record.unrun, fn(objective) { objective.value }),
      )
    ]
    list.each(named, fn(id) {
      assert list.contains(rows, id) as int.to_string(id)
    })
    list.each(record.steps, fn(step) {
      case step {
        Counted(..) -> Nil
        Named(creatures:, ..) -> are_creatures(tables, creatures)
      }
    })
    let medals = record.medals
    assert 0 < medals.bronze
      && medals.bronze < medals.silver
      && medals.silver < medals.gold
  })
}

pub fn every_row_of_a_run_dungeon_event_is_a_step_a_bonus_a_named_gap_or_never_completes_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let assert Ok(record) = dungeon_event.of_event(PublicEventId(161))
    as "Kel Voreth's event is run"
  let steps = list.map(record.steps, step_objective)
  let unrun = list.map(record.unrun, fn(objective) { objective.value })
  list.each(rows_of(record), fn(row) {
    let classes =
      list.count(
        [
          list.contains(steps, row.id),
          record.timer.objective == PublicEventObjectiveId(row.id),
          list.contains(unrun, row.id),
          row.count == -1,
        ],
        fn(in) { in },
      )
    assert classes == 1 as int.to_string(row.id)
  })
  assert list.sort(unrun, int.compare)
    == [
      447, 448, 450, 451, 453, 456, 457, 459, 461, 845, 846, 847, 869, 975, 976,
      977, 5178, 5344,
    ]
}
