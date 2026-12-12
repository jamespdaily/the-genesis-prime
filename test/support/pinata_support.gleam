//// What the tests of a pickup unit's look read from the tables: the display a creature's group
//// gives, read from the two tables and not from the rule under test.

import genesis_prime/data/table/creature2
import genesis_prime/data/table/creature2_display_group_entry
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/unit/pinata_look.{type Look, Look}
import gleam/list

/// The display of the entry with the lowest id in the creature's group: the server's choice
/// for a group with several (the client's weighted pick runs only for the units it creates
/// itself, `0x1404846c0`).
pub fn first_display(
  tables tables: table_store.Tables,
  creature_id creature_id: Int,
) -> Int {
  let assert Ok(creature) = creature2.get(tables:, id: Creature2Id(creature_id))
    as "the tables hold the chest creature"
  let assert Ok(entry) =
    list.find(creature2_display_group_entry.all(tables), fn(entry) {
      entry.creature2_display_group_id == creature.creature2_display_group_id
    })
    as "the creature's group has an entry"
  entry.creature2_display_info_id
}

/// The look of the creature with its display read as above.
pub fn look_of(
  tables tables: table_store.Tables,
  creature_id creature_id: Int,
) -> Look {
  Look(creature_id:, display_info_id: first_display(tables:, creature_id:))
}
