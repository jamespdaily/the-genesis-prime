//// The fold from MapZoneWorldJoin rows to the worlds a MapZone joins (`tools/map_zone_worlds`).
//// The pairs below stand for rows of the client's table: a MapZone id and a World id.

import gleam/dict
import gleam/set
import tools/map_zone_worlds
import tools/owned_test

pub fn a_map_zone_joins_every_world_its_pairs_name_test() {
  use <- owned_test.run(1000)
  let worlds =
    map_zone_worlds.by_map_zone(joins: [#(10, 1), #(11, 2), #(10, 3), #(10, 1)])
  assert dict.get(worlds, 10) == Ok(set.from_list([1, 3]))
  assert dict.get(worlds, 11) == Ok(set.from_list([2]))
}

pub fn a_map_zone_no_pair_names_has_no_entry_test() {
  use <- owned_test.run(1000)
  assert dict.get(map_zone_worlds.by_map_zone(joins: [#(10, 1)]), 12)
    == Error(Nil)
  assert map_zone_worlds.by_map_zone(joins: []) == dict.new()
}
