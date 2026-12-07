//// The receivers of the client's quests (Creature2 `questIdReceive00` to 24), by what the
//// placement does for each quest's receiver circle (Quest2 `WorldLocation2IdReceiver`).
////
//// ```
//// quest ─▶ names no circle                         ─▶ without a circle
////       ─▶ its circle has no WorldLocation2 row    ─▶ circle without a row
////       ─▶ a stored row of a receiver is in the world ─▶ served
////       ─▶ the circle's world holds no stored spawn ─▶ in an empty world
////       ─▶ the creature chosen is not started      ─▶ not started
////       ─▶ otherwise                               ─▶ placed
//// ```
////
//// The measure asks `objective_spawn.receiver_outcomes`, so it cannot disagree with the
//// placement. Two things are counted beside the groups: the quests that name an alternate
//// receiver circle (which gets no stand) and the quests several creatures receive (the one
//// that stands is the server's guess).

import genesis_prime/data/table/loader/store
import genesis_prime/map/objective_spawn.{type ReceiverGroup}
import genesis_prime/shared/creature/spawn.{type Row}
import gleam/int
import gleam/list
import gleam/result
import gleam/string

/// What the placement does for the receivers of the quests: the quest ids of each group, and
/// of the two counted beside them.
pub type Placement {
  Placement(
    groups: List(#(ReceiverGroup, List(Int))),
    alternates: List(Int),
    guessed: List(Int),
  )
}

/// The groups in the order the coverage prints them.
const placement_order = [
  objective_spawn.ReceiverPlaced,
  objective_spawn.ReceiverServed,
  objective_spawn.ReceiverInEmptyWorld,
  objective_spawn.ReceiverNotStarted,
  objective_spawn.ReceiverCircleWithoutRow,
  objective_spawn.ReceiverWithoutCircle,
]

/// The placement's outcome for each quest a creature receives, given the stored rows: asks
/// `objective_spawn.receiver_outcomes`, so it cannot disagree with the placement.
pub fn placement(
  tables tables: store.Tables,
  stored stored: List(Row),
) -> Placement {
  let outcomes = objective_spawn.receiver_outcomes(tables:, stored:)
  let quests_where = fn(keep: fn(objective_spawn.ReceiverOutcome) -> Bool) {
    list.filter(outcomes, keep)
    |> list.map(fn(outcome) { outcome.quest_id })
    |> list.sort(int.compare)
  }
  Placement(
    groups: list.map(placement_order, fn(group) {
      #(group, quests_where(fn(outcome) { outcome.group == group }))
    }),
    alternates: quests_where(fn(outcome) { outcome.has_alternate_circle }),
    guessed: quests_where(fn(outcome) { outcome.guessed }),
  )
}

/// The quest ids of this group.
pub fn placement_ids(
  placement placement: Placement,
  group group: ReceiverGroup,
) -> List(Int) {
  list.key_find(placement.groups, group) |> result.unwrap([])
}

/// The plain name of a group, as the coverage prints it.
pub fn group_label(group group: ReceiverGroup) -> String {
  case group {
    objective_spawn.ReceiverPlaced -> "a creature stands at the circle, placed"
    objective_spawn.ReceiverServed ->
      "a stored row of a receiver is in the circle's world"
    objective_spawn.ReceiverInEmptyWorld ->
      "the circle's world holds no stored spawn, listed and not placed"
    objective_spawn.ReceiverNotStarted ->
      "the creature chosen is of a unit type the server does not start"
    objective_spawn.ReceiverCircleWithoutRow ->
      "the circle has no WorldLocation2 row"
    objective_spawn.ReceiverWithoutCircle -> "the quest names no circle"
  }
}

/// The label of the quests that name an alternate receiver circle.
pub const alternates_label = "an alternate receiver circle, which gets no stand"

/// The label of the quests whose receiver is one of several creatures.
pub const guessed_label =
  "several creatures receive it, the one that receives the fewest stands (a guess)"

/// The placement as the coverage output prints it.
pub fn render_placement(placement placement: Placement) -> String {
  let total =
    list.fold(placement.groups, 0, fn(sum, entry) { sum + list.length(entry.1) })
  string.join(
    list.flatten([
      [
        "Quest receivers: "
        <> int.to_string(total)
        <> " quests a creature receives, by what the placement does for the receiver:",
      ],
      list.map(placement.groups, fn(entry) {
        "- "
        <> group_label(entry.0)
        <> ": "
        <> int.to_string(list.length(entry.1))
        <> " quests"
      }),
      [
        "- " <> alternates_label <> ": " <> count_line(placement.alternates),
        "- " <> guessed_label <> ": " <> count_line(placement.guessed),
      ],
    ]),
    "\n",
  )
}

fn count_line(quests quests: List(Int)) -> String {
  int.to_string(list.length(quests)) <> " quests"
}
