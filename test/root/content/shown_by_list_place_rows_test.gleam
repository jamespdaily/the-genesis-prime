//// The Timed Explosives of quests 7898 and 8042 over this server's stored places. Expected
//// values come from these places.
//// - `priv/places/grimvault.sql` stores 16 units of Creature2 39841, the Timed Explosive
////   Marker, and 16 of Creature2 39904, the Timed Explosive, one of each at each place, 8
////   places in each side's hall.
//// - Goals 14039 and 14540 are checklists over the markers and 14482 and 14541 over the
////   explosives. `Prerequisite 15875` (the marker's visibility) and `15881` (the
////   explosive's) read the unit's own place on those lists (type 94).

import genesis_prime/data/table/id.{Creature2Id, PrerequisiteId}
import genesis_prime/shared/creature/static_object.{type StaticObject}
import genesis_prime/shared/quest/visibility
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/set
import shared/creature/spawn_support
import support/content_support
import support/database_support
import tools/owned_test

const marker = 39_841

const explosive = 39_904

fn of_creature(
  objects: List(StaticObject),
  creature: Int,
) -> List(StaticObject) {
  list.filter(objects, fn(object) {
    object.creature_id == Creature2Id(creature)
  })
}

pub fn a_marker_and_its_explosive_share_their_list_place_test() -> Nil {
  use <- owned_test.run(60_000)
  let database =
    database_support.new_database_with_places(on: database_support.shared())
  let selection =
    spawn_support.selected_from_client(
      rows: list.filter(content_support.stored_spawns(database:), fn(row) {
        row.creature_id == marker || row.creature_id == explosive
      }),
      vendor_creatures: set.new(),
    )
  assert selection.refusals == [] as "every stored row loads"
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
