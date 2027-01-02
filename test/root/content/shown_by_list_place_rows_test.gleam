//// The units judged by a place on a quest's list (the Timed Explosives of quests 7898 and
//// 8042, and the arrows beside the Flank Points of 7664 and 8054) over this server's stored
//// places. Expected values come from these places.
//// - `priv/places/grimvault.sql` stores 16 units of Creature2 39841, the Timed Explosive
////   Marker, and 16 of Creature2 39904, the Timed Explosive, one of each at each place, 8
////   places in each side's hall.
//// - Goals 14039 and 14540 are checklists over the markers and 14482 and 14541 over the
////   explosives. `Prerequisite 15875` (the marker's visibility) and `15881` (the
////   explosive's) read the unit's own place on those lists (type 94).
//// - It also stores six Flank Points of each side (Creature2 38456 and 40419) and twelve
////   Flank Point Arrows (54696), which no checklist counts. `Prerequisite 24746`, the
////   arrow's, is 14858 or 15998: each passes while the side's goal of quest 7664 or 8054
////   does not count the unit (type 94) and the goal is open (type 43).

import genesis_prime/data/table/id.{Creature2Id, PrerequisiteId}
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/creature/static_object.{type StaticObject}
import genesis_prime/shared/quest/prerequisite.{Subject}
import genesis_prime/shared/quest/visibility
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import shared/creature/spawn_support
import shared/quest/prerequisite_support
import support/content_support
import support/database_support
import support/quest_support
import tools/owned_test

const marker = 39_841

const explosive = 39_904

const arrow = 54_696

fn of_creature(
  objects: List(StaticObject),
  creature: Int,
) -> List(StaticObject) {
  list.filter(objects, fn(object) {
    object.creature_id == Creature2Id(creature)
  })
}

/// The load of the stored rows of these creatures.
fn stored_of(creatures: List(Int)) -> spawn.Selection {
  let database =
    database_support.new_database_with_places(on: database_support.shared())
  let selection =
    spawn_support.selected_from_client(
      rows: list.filter(content_support.stored_spawns(database:), fn(row) {
        list.contains(creatures, row.creature_id)
      }),
      vendor_creatures: set.new(),
    )
  assert selection.refusals == [] as "every stored row loads"
  selection
}

pub fn a_marker_and_its_explosive_share_their_list_place_test() -> Nil {
  use <- owned_test.run(60_000)
  let selection = stored_of([marker, explosive])
  let objects = spawn_support.objects_in(selection)
  let markers = of_creature(objects, marker)
  let explosives = of_creature(objects, explosive)
  assert #(list.length(markers), list.length(explosives)) == #(16, 16)
    as "the 16 pairs"
  let places =
    list.map(markers, fn(one) {
      let assert [pair] =
        list.filter(explosives, fn(other) { other.place == one.place })
        as "one explosive stands where the marker stands"
      let place = one.checklist_index
      assert pair.checklist_index == place
        as "the pair is at one place on the lists"
      assert one.visibility
        == Some(visibility.ListPlace(PrerequisiteId(15_875), place))
        as "the marker is shown by its place"
      assert pair.visibility
        == Some(visibility.ListPlace(PrerequisiteId(15_881), place))
        as "and so is its explosive"
      place
    })
  assert list.sort(places, int.compare)
    == [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15]
    as "each pair has a place of its own"
}

pub fn a_flank_point_arrow_stays_shown_when_a_flank_point_is_counted_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each([#(7664, 38_456), #(8054, 40_419)], fn(side) {
    let #(quest_id, flank_point) = side
    let selection = stored_of([flank_point, arrow])
    let objects = spawn_support.objects_in(selection)
    let arrows = of_creature(objects, arrow)
    assert list.length(arrows) == 12 as "the arrows of both sides"
    let assert [first] =
      list.filter(of_creature(objects, flank_point), fn(one) {
        one.checklist_index == 0
      })
      as "one Flank Point of the side is at place 0"
    // The tank is used (goal 0) and goal 1 counts the point at place 0.
    let quests =
      quest_support.view_of(rows: [
        quest_support.active(
          quest_id:,
          state: 1,
          placeholder: 0,
          tracked: False,
          done_mask: 0b1,
          progress: [1, 0b1, 0],
        ),
      ])
    let assert Ok(gates) = dict.get(selection.visibility, 1061)
      as "World 1061 has gates"
    let hidden =
      visibility.hidden(
        gates:,
        subject: Subject(
          ..prerequisite_support.holding(held: [], second_unit: None),
          quests: Some(quests),
        ),
      )
    let shown = fn(one: StaticObject) {
      let assert Some(key) = one.visibility as "the unit has a key"
      !set.contains(hidden, key)
    }
    assert !shown(first) as "the counted point is hidden"
    assert list.all(arrows, shown)
      as "no checklist counts an arrow, so the point's place is none of its own"
  })
}
