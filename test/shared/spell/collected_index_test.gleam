//// Where a collected mount sits in the player's ability bag. The server's choice: the client
//// takes any bag index from its message, so a mount sits above every class's bag, and a level
//// rise, which appends to the bag, never moves it.

import genesis_prime/data/table/id.{ClassId}
import genesis_prime/shared/item/loadout
import genesis_prime/shared/spell/ability_book
import gleam/list
import support/fixture_tables
import tools/owned_test

pub fn a_level_rise_moves_no_mount_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  list.each([1, 2, 3, 4, 5, 7], fn(class_id) {
    let assert Ok(loadout) =
      loadout.of(tables:, class_id: ClassId(class_id), faction_id: 166)
      as "the class has a loadout"
    assert ability_book.size(loadout:, level: 50)
      <= ability_book.first_collected_index
      as "the bag of a level 50 character ends below the first mount"
  })
  assert list.map([0, 1, 5], fn(position) {
      ability_book.collected_index(position:)
    })
    == [256, 257, 261]
}
