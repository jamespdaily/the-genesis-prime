//// The spawns that go with a used object (`spawn.captives`), over the world database's rows
//// and the rows the server places, as the server's load makes them.

import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/world/start_place
import genesis_prime/root/content/spawn as content_spawn
import genesis_prime/shared/creature/spawn
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import support/client_tables
import support/world_content_support
import tools/owned_test
import unitest

/// The quest givers Creature2 44797, 42697, 46440 and 46676 stand in World 51. 44797 stands at
/// the x and z of the used object 44739, which a type 12 objective names, so it must not go
/// with that object; none of the four goes with any.
pub fn the_quest_people_of_world_51_stand_after_the_object_beside_them_is_used_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(world_content_support.present())
  let content = world_content_support.world_content()
  let world = content_spawn.world(key: content.key, world_id: 51)
  let taken =
    spawn.captives(world:, tables: client_tables.with_content_tables())
    |> dict.values
    |> list.flatten
  let spawns_of = fn(creature) {
    dict.values(world.by_id)
    |> list.filter(fn(found) { found.creature_id == Creature2Id(creature) })
  }
  list.each([44_797, 42_697, 46_440, 46_676], fn(person) {
    let spawns = spawns_of(person)
    assert spawns != [] as { int.to_string(person) <> " stands in World 51" }
    assert !list.any(spawns, fn(found) { list.contains(taken, found.id) })
      as { int.to_string(person) <> " goes with no used object" }
  })
  let assert [receiver] = spawns_of(44_797) as "one 44797"
  assert list.any(dict.values(world.objects), fn(object) {
    object.creature_id == Creature2Id(44_739)
    && float.loosely_equals(
      start_place.x(object.place),
      with: start_place.x(receiver.place),
      tolerating: 0.01,
    )
    && float.loosely_equals(
      start_place.z(object.place),
      with: start_place.z(receiver.place),
      tolerating: 0.01,
    )
  })
    as "the used object 44739 stands at 44797's x and z"
}
