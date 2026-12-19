//// The periodic quests the client offers at a reset time: its draw of sets, groups and
//// quests (`RollPeriodicQuestOffers` `0x1404895e0`), which the accept check 16 reads.

import genesis_prime/data/table/loader/store as table_store
import gleam/dict.{type Dict}

/// One child of a node: its id and its weight.
pub type Child {
  Child(id: Int, weight: Int)
}

/// A node of the draw: its row id, how many children it offers (0xffffffff for all) and its
/// children in row order.
pub type Node {
  Node(id: Int, offered: Int, children: List(Child))
}

/// The nodes of the draw: the categories in row order, and the sets and the groups by id.
pub type Tree {
  Tree(categories: List(Node), sets: Dict(Int, Node), groups: Dict(Int, Node))
}

/// What a roll offers: the sets and the groups it picked, and the quests of each picked group.
pub type Offers {
  Offers(sets: List(Int), groups: List(Int), quests: Dict(Int, List(Int)))
}

/// The seed of a pick.
pub fn seed(
  owner_id _owner_id: Int,
  picks_left _picks_left: Int,
  reset_time _reset_time: Int,
) -> Int {
  panic as "the roll is not written"
}

/// The draw below the total weight.
pub fn draw(seed _seed: Int, total_weight _total_weight: Int) -> Int {
  panic as "the roll is not written"
}

/// The first child whose running weight passes the draw, and the children left.
pub fn take(
  children _children: List(Child),
  draw _draw: Int,
) -> Result(#(Child, List(Child)), Nil) {
  panic as "the roll is not written"
}

/// The children a node offers at a reset time.
pub fn pick(
  owner_id _owner_id: Int,
  offered _offered: Int,
  children _children: List(Child),
  reset_time _reset_time: Int,
) -> List(Child) {
  panic as "the roll is not written"
}

/// The draw's nodes, built from the tables.
pub fn tree(tables _tables: table_store.Tables) -> Tree {
  panic as "the roll is not written"
}

/// What the tree offers at a reset time, in Unix seconds.
pub fn roll(tree _tree: Tree, reset_time _reset_time: Int) -> Offers {
  panic as "the roll is not written"
}
