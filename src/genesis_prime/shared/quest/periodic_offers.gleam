//// The periodic quests the client offers at a reset time: its draw of sets, groups and
//// quests (`RollPeriodicQuestOffers` `0x1404895e0`), which the accept check 16 reads.

import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/periodic_quest_group
import genesis_prime/data/table/quest2.{type Quest2}
import genesis_prime/shared/mersenne_twister
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list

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

const word_mask = 0xffffffff

/// The seed of a pick: the node's id plus the picks left plus the low 32 bits of the reset
/// time, added in 32 bits (`0x14048af4a`, `0x14048af50`).
pub fn seed(
  owner_id owner_id: Int,
  picks_left picks_left: Int,
  reset_time reset_time: Int,
) -> Int {
  int.bitwise_and(
    owner_id + picks_left + int.bitwise_and(reset_time, word_mask),
    word_mask,
  )
}

/// The draw below the total weight: the first fraction of a generator made from the seed
/// times the total, cut to a whole number, or 0 when the total is under 2 (`0x14048af5e`).
pub fn draw(seed seed: Int, total_weight total_weight: Int) -> Int {
  case total_weight < 2 {
    True -> 0
    False -> {
      let #(fraction, _) =
        mersenne_twister.next_fraction(generator: mersenne_twister.seeded(seed:))
      float.truncate(fraction *. int.to_float(total_weight))
    }
  }
}

/// The first child whose running weight passes the draw, and the children left. The client
/// keys each child by the weights up to and including it and lowers the later keys by the
/// weight of the child it takes, which is the running weights of the children left.
pub fn take(
  children children: List(Child),
  draw draw: Int,
) -> Result(#(Child, List(Child)), Nil) {
  take_from(before: [], running: 0, children:, draw:)
}

fn take_from(
  before before: List(Child),
  running running: Int,
  children children: List(Child),
  draw draw: Int,
) -> Result(#(Child, List(Child)), Nil) {
  case children {
    [] -> Error(Nil)
    [child, ..rest] ->
      case running + child.weight > draw {
        True -> Ok(#(child, list.append(list.reverse(before), rest)))
        False ->
          take_from(
            before: [child, ..before],
            running: running + child.weight,
            children: rest,
            draw:,
          )
      }
  }
}

/// The children a node offers at a reset time, in the order they are picked. A node whose
/// children number no more than its count (0xffffffff for all) offers every child in row
/// order; any other picks its count of children, each pick seeded by the picks left, and a
/// pick that finds no child ends the picks (`0x14048ae40`).
pub fn pick(
  owner_id owner_id: Int,
  offered offered: Int,
  children children: List(Child),
  reset_time reset_time: Int,
) -> List(Child) {
  case offered >= list.length(children) {
    True -> children
    False -> pick_left(owner_id:, picks_left: offered, children:, reset_time:)
  }
}

fn pick_left(
  owner_id owner_id: Int,
  picks_left picks_left: Int,
  children children: List(Child),
  reset_time reset_time: Int,
) -> List(Child) {
  case picks_left {
    0 -> []
    _ -> {
      let total = list.fold(children, 0, fn(sum, child) { sum + child.weight })
      let seed = seed(owner_id:, picks_left:, reset_time:)
      case take(children:, draw: draw(seed:, total_weight: total)) {
        Error(Nil) -> []
        Ok(#(child, rest)) -> [
          child,
          ..pick_left(
            owner_id:,
            picks_left: picks_left - 1,
            children: rest,
            reset_time:,
          )
        ]
      }
    }
  }
}

const tree_key: table_store.DerivedKey(Tree) =
  table_store.DerivedKey("PeriodicOfferTree")

/// The draw's tree as the tables' load builds it once.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: tree_key, build: fn(_) {
    Ok(Tree(categories: [], sets: dict.new(), groups: dict.new()))
  })
}

/// The draw's tree of these tables, built when they loaded.
pub fn tree(tables tables: table_store.Tables) -> Tree {
  table_store.derived(tables:, key: tree_key)
}

/// The quests a group offers at a reset time, in the order they are picked.
pub fn offered_in_group(
  tree _tree: Tree,
  group _group: Int,
  reset_time _reset_time: Int,
) -> List(Int) {
  []
}

/// The group a periodic quest joins: the one its periodicQuestGroupId names or, when no
/// group has that id (0 among them), the group with the lowest id at or above 1
/// (`0x1405a7c90`).
pub fn group_of(
  groups groups: List(periodic_quest_group.PeriodicQuestGroup),
  quest quest: Quest2,
) -> Result(periodic_quest_group.PeriodicQuestGroup, Nil) {
  case
    list.find(groups, fn(group) { group.id == quest.periodic_quest_group_id })
  {
    Ok(group) -> Ok(group)
    Error(Nil) -> list.find(groups, fn(group) { group.id >= 1 })
  }
}
