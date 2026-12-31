//// The receivers of the client's quests (Creature2 `questIdReceive00` to 24) against what the
//// placement does for each quest's receiver circle (`genesis_prime/map/objective_spawn`
//// `receiver_outcomes`) and the coverage measure's classes (`tools/coverage/receiver_class`).
//// Expected values come from these places.
//// - The real Quest2 table joined to Creature2 (`questIdReceive00` to 24, the distinct ids that
////   have a Quest2 row) and to WorldLocation2 (`WorldLocation2IdReceiver`), with the world of
////   each circle looked up in the spawn rows of Jim's world database: a quest is in one group,
////   the first that fits in the order `objective_spawn.ReceiverGroup` lists.
//// - The world database's rows, read through `collect.stored_by_the_world_database`, so a
////   group's count is the count against what the server stores.
//// Skipped where `GENESIS_NO_CLIENT=1` or the world data is not present.

import envoy
import genesis_prime/map/objective_spawn
import gleam/int
import gleam/list
import gleam/string
import support/client_tables
import support/collect_placement_support as collect
import tools/coverage/receiver_class
import tools/owned_test
import unitest

pub fn the_coverage_run_lists_the_receiver_gaps_with_their_counts_test() -> Nil {
  use <- owned_test.run(450_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(envoy.get("GENESIS_WORLD_DATA") != Error(Nil))
  let tables = client_tables.with_content_tables()
  let placement =
    receiver_class.placement(
      tables:,
      stored: collect.stored_by_the_world_database(),
    )
  // A quest with no receiver circle (644) and one whose circle has no row (1) get no stand.
  // 2021 quests are served by a stored row of a receiver in their circle's world. 734 quests
  // are in the 25 worlds that hold no stored spawn, listed and not placed. The rest, 425, are
  // placed or not started: the scope of the placement (423 of them beyond World 3460). Quest2
  // 9446 (circle 45073 in World 1336, received by Creature2 47082) is in the scope since
  // migration 0102 stores spawns of that world, 5497 (circle 12785 in World 382, received by
  // Creature2 16812) since migration 0126 does, and 7598 (circle 17870 in World 1263, received
  // by Creature2 24285) since migration 0129 does, and 5346 and 7583 (circle 50724 in World
  // 1232, received by Creature2 71764) since migration 0138 does. The 5 quests Freight
  // Supervisor Lola (Creature2 71762) receives in World 3180 (9837, 9838, 9873, 9874 and
  // 10126) are served since migration 0147 stores her. 3765, 4696, 4929 and 5057 are in the
  // scope since a stored receiver that hides once its quest is achieved serves no circle.
  let expected = [
    #(objective_spawn.ReceiverWithoutCircle, 644),
    #(objective_spawn.ReceiverCircleWithoutRow, 1),
    #(objective_spawn.ReceiverServed, 2021),
    #(objective_spawn.ReceiverInEmptyWorld, 734),
  ]
  list.each(expected, fn(entry) {
    assert list.length(receiver_class.placement_ids(placement:, group: entry.0))
      == entry.1
      as { "the quests of the group " <> receiver_class.group_label(entry.0) }
  })
  assert list.length(receiver_class.placement_ids(
      placement:,
      group: objective_spawn.ReceiverPlaced,
    ))
    + list.length(receiver_class.placement_ids(
      placement:,
      group: objective_spawn.ReceiverNotStarted,
    ))
    == 425
    as "the quests placed or not started are the scope"
  assert list.length(placement.alternates) == 22
    as "22 quests name an alternate receiver circle, which gets no stand"
  assert list.length(placement.guessed) == 77
    as "77 quests have several receivers, and the one that receives the fewest stands"
  let guessed_in = fn(group) {
    let ids = receiver_class.placement_ids(placement:, group:)
    list.count(placement.guessed, fn(quest) { list.contains(ids, quest) })
  }
  assert [
      guessed_in(objective_spawn.ReceiverPlaced),
      guessed_in(objective_spawn.ReceiverNotStarted),
      guessed_in(objective_spawn.ReceiverInEmptyWorld),
    ]
    == [36, 0, 41]
    as "of the 77 quests with several receivers, those placed, those not started and those in a world with no stored spawn"
  let rendered = receiver_class.render_placement(placement:)
  list.each(expected, fn(entry) {
    assert string.contains(
      rendered,
      receiver_class.group_label(entry.0)
        <> ": "
        <> int.to_string(entry.1)
        <> " quests",
    )
      as "the printed measure names each group with its count"
  })
  assert string.contains(
    rendered,
    receiver_class.alternates_label <> ": 22 quests",
  )
    as "the printed measure names the alternate circles with their count"
  assert string.contains(
    rendered,
    receiver_class.guessed_label <> ": 77 quests",
  )
    as "the printed measure names the guessed choices with their count"
}
