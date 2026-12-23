//// What the server holds of a dungeon's event beside the client's rows
//// (`genesis_prime/data/world/dungeon_event`), checked against those rows. Expected values
//// come from the PublicEventObjective rows of event 161: 24 of them, of which 445, 444, 446
//// and 449 are the steps, 3202 the timer bonus, 1695 has a count of -1 and 18 are not run.
//// PublicEvent 401 is another event.

import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  type Creature2Id, PublicEventId, PublicEventObjectiveId,
}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/public_event
import genesis_prime/data/table/public_event_objective
import genesis_prime/data/world/dungeon
import genesis_prime/data/world/dungeon_event.{
  type DungeonEvent, type Step, Counted, Named,
}
import genesis_prime/root/content/spawn as content_spawn
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import support/character_tables
import support/client_tables
import support/content_support
import support/database_support
import support/fixture_tables
import support/planted_table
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

/// The fixture's rows as edited, loaded with the dungeon events' requirements.
fn loaded(
  rows: Result(fixture_tables.Rows, fixture_tables.Refusal),
) -> Result(store.Tables, store.LoadError) {
  let assert Ok(rows) = rows as "the edited row is the fixture's"
  fixture_tables.edited(
    rows:,
    entries: [public_event_objective.entry()],
    requirements: dungeon_event.requirements(),
    derivations: [],
  )
}

pub fn a_dungeon_event_row_that_is_missing_or_another_events_fails_the_load_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows = fixture_tables.rows()
  let table = "PublicEventObjective"
  let removed = fn(id) { fixture_tables.remove(rows:, table:, id:) }
  let moved =
    fixture_tables.change(rows:, table:, id: 444, with: [
      #("publicEventId", planted_table.Integer(401)),
    ])
  list.each(
    [
      #("the committed rows load", Ok(rows), None),
      #("a step's row is missing", removed(445), Some(445)),
      #("the timer bonus's row is missing", removed(3202), Some(3202)),
      #("a row that is not run is missing", removed(447), Some(447)),
      #("a step's row is another event's", moved, Some(444)),
    ],
    fn(row) {
      let #(reason, edited, refused) = row
      case refused {
        None -> {
          let assert Ok(_) = loaded(edited) as reason
          Nil
        }
        Some(id) -> {
          let assert Error(store.RowMissing(to_table:, id: named, ..)) =
            loaded(edited)
            as reason
          assert to_table == table && named == id as reason
        }
      }
    },
  )
}

pub fn every_stored_door_of_a_dungeon_has_a_rule_and_a_map_object_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let assert Ok(rows) =
    content_spawn.rows(db: content_support.connect(database:))
    as "the query ran"
  let tables = character_tables.shared()
  // A door is unit type 4 (`opcode.0x262.type_data`).
  let stored =
    list.filter(rows, fn(row) {
      row.entity_type == 4
      && dungeon.is_dungeon(tables:, world_id: row.world_id)
    })
  // Each door is matched in the world its own event runs in (PublicEvent.worldId).
  let ruled =
    list.flat_map(dungeon_event.all(), fn(record) {
      let assert Ok(event) = public_event.get(tables:, id: record.event_id)
        as "the record's event is a row"
      list.map(record.doors, fn(door) { #(event.world_id, door.creature.value) })
    })
  let placed = list.map(stored, fn(row) { #(row.world_id, row.creature_id) })
  assert set.from_list(placed) == set.from_list(ruled)
    as "each stored door has a rule of its own dungeon's event, and each rule a stored door"
  list.each(dungeon_event.all(), fn(record) {
    let steps = list.map(record.steps, step_objective)
    list.each(record.doors, fn(door) {
      case door.opened_by {
        Some(objective) -> {
          assert list.contains(steps, objective.value)
            as "a door opens on a step, which a finished run has done"
        }
        None -> Nil
      }
    })
  })
  // Each door of the Ruins of Kel Voreth claims one prop of World 1336's area files
  // (`area_file.props`), on the world's own socket 0.
  assert list.filter(stored, fn(row) { row.world_id == 1336 })
    |> list.map(fn(row) {
      #(row.world_object_id, row.creature_id, row.world_socket_id)
    })
    |> list.sort(fn(first, second) { int.compare(first.0, second.0) })
    == [
      #(1_376_282, 32_778, 0),
      #(1_382_663, 32_779, 0),
      #(2_697_115, 34_155, 0),
      #(2_697_119, 34_155, 0),
      #(2_697_123, 34_155, 0),
      #(2_697_132, 34_155, 0),
      #(2_697_135, 34_155, 0),
      #(2_697_136, 34_155, 0),
      #(2_697_141, 34_155, 0),
      #(2_697_142, 34_155, 0),
      #(4_709_293, 54_221, 0),
    ]
}
