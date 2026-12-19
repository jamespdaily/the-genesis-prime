//// The worlds each MapZone joins, by the client's MapZoneWorldJoin table. The importers read
//// the table's rows as (MapZone id, World id) pairs; one fold turns them into the set of worlds
//// a MapZone joins, so no importer carries its own copy of the fold.

import gleam/dict.{type Dict}
import gleam/list
import gleam/option
import gleam/set.{type Set}

/// The worlds each MapZone id joins: every World id the pairs give it. A MapZone no pair names
/// has no entry.
pub fn by_map_zone(joins joins: List(#(Int, Int))) -> Dict(Int, Set(Int)) {
  list.fold(joins, dict.new(), fn(held, join) {
    let #(map_zone_id, world_id) = join
    dict.upsert(held, map_zone_id, fn(worlds) {
      set.insert(option.unwrap(worlds, set.new()), world_id)
    })
  })
}
