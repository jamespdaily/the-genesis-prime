//// A creature's `Outgoing` as what its map takes (`creature.told_to_map`): each of the five
//// becomes the map's tell of the same name, field for field.
//// Layer: the pure converter, no process.

import genesis_prime/map/message as map_message
import genesis_prime/platform/address/generation
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/unit/unit_news
import genesis_prime/unit/creature/creature
import gleam/option.{None}
import gleam/list
import map/map_support
import tools/owned_test

pub fn a_creature_builds_tell_for_its_five_tells_test() -> Nil {
  use <- owned_test.run(5000)
  let by = map_support.address_for(incarnation: 1, number: 1, rank: 7)
  let news =
    unit_news.PeerNews(unit_id: 4, news: unit_news.Stealth(stealthed: True))
  let payload =
    map_message.Fight(told: strike_tell.Threatened(unit_id: 3, life: 2))
  let rows = [
    #(
      "Snapshot",
      creature.Snapshot(
        unit_id: 3,
        life: 2,
        by:,
        generation: generation.first(),
        burst: [news],
      ),
      map_message.Snapshot(
        unit_id: 3,
        life: 2,
        by:,
        generation: generation.first(),
        burst: [news],
      ),
    ),
    #(
      "Broadcast",
      creature.Broadcast(unit_id: 3, life: 2, news:),
      map_message.Broadcast(unit_id: 3, life: 2, news:),
    ),
    #(
      "Relay",
      creature.Relay(unit_id: 3, life: 2, to: by, payload:),
      map_message.Relay(unit_id: 3, life: 2, to: by, payload:),
    ),
    #(
      "Expired",
      creature.Expired(unit_id: 3, life: 2),
      map_message.Expired(unit_id: 3, life: 2),
    ),
    #(
      "Slain",
      creature.Slain(unit_id: 3, life: 2, by: None),
      map_message.Slain(unit_id: 3, life: 2, by: None),
    ),
  ]
  list.each(rows, fn(row) {
    assert creature.told_to_map(outgoing: row.1) == row.2
      as {
        row.0 <> ": the creature's tell becomes the map's tell of the same name"
      }
  })
}
