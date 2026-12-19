//// The whole walk of the periodic draw: every category picks its sets, every picked set its
//// groups and every picked group its quests (`RollPeriodicQuestOffers` `0x1404895e0`). The
//// server rolls only the path to one group (`periodic_offers.offered_in_group`); this walk is
//// what that path must equal, for the tests and the benchmark.

import genesis_prime/shared/quest/periodic_offers.{type Node, type Tree}
import gleam/dict.{type Dict}
import gleam/list

/// What a walk offers: the sets and the groups it picked, and the quests of each picked group.
pub type Offers {
  Offers(sets: List(Int), groups: List(Int), quests: Dict(Int, List(Int)))
}

/// What the tree offers at a reset time, in Unix seconds, the ids in the order they are picked.
pub fn roll(tree tree: Tree, reset_time reset_time: Int) -> Offers {
  let picked = fn(node: Node) {
    periodic_offers.pick(
      owner_id: node.id,
      offered: node.offered,
      children: node.children,
      reset_time:,
    )
    |> list.map(fn(child) { child.id })
  }
  let node_of = fn(nodes, id) {
    case dict.get(nodes, id) {
      Ok(node) -> node
      Error(Nil) -> panic as "a child the tree names has its node"
    }
  }
  let sets = list.flat_map(tree.categories, picked)
  let groups = list.flat_map(sets, fn(id) { picked(node_of(tree.sets, id)) })
  Offers(
    sets:,
    groups:,
    quests: dict.from_list(
      list.map(groups, fn(id) { #(id, picked(node_of(tree.groups, id))) }),
    ),
  )
}
