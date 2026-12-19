//// The periodic quests the client offers at a reset time: its draw of sets, groups and
//// quests (`RollPeriodicQuestOffers` `0x1404895e0`), which the accept check 16 reads.

import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/periodic_quest_group
import genesis_prime/data/table/periodic_quest_set
import genesis_prime/data/table/periodic_quest_set_category
import genesis_prime/data/table/quest2.{type Quest2}
import genesis_prime/shared/mersenne_twister
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option
import gleam/result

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

/// The draw's nodes, built from the tables as the client builds its tree. The groups are
/// walked in row order; a group whose set or category row is missing joins no set. A set's
/// children are its groups, a category's are its sets in the order their first group
/// appears, and a group's are the quests that join it (`0x140488fa0`, `0x1405a7c90`).
pub fn tree(tables tables: table_store.Tables) -> Tree {
  let groups = periodic_quest_group.all(tables)
  let sets = periodic_quest_set.all(tables)
  let set_rows = dict.from_list(list.map(sets, fn(row) { #(row.id, row) }))
  let category_rows =
    dict.from_list(
      list.map(periodic_quest_set_category.all(tables), fn(row) {
        #(row.id, row)
      }),
    )
  let quests = quests_by_group(tables:, groups:)
  let joined =
    list.filter(groups, fn(group) {
      case dict.get(set_rows, group.periodic_quest_set_id) {
        Ok(set_row) ->
          dict.has_key(category_rows, set_row.periodic_quest_set_category_id)
        Error(Nil) -> False
      }
    })
  let first_sets =
    list.unique(list.map(joined, fn(group) { group.periodic_quest_set_id }))
  let category_of = fn(set_id) {
    held(
      in: set_rows,
      id: set_id,
      because: "a set of a joined group has its row",
    ).periodic_quest_set_category_id
  }
  Tree(
    categories: list.map(list.unique(list.map(first_sets, category_of)), fn(id) {
      let category =
        held(
          in: category_rows,
          id:,
          because: "a joined set's category has its row",
        )
      Node(
        id:,
        offered: category.periodic_sets_offered,
        children: list.filter_map(first_sets, fn(set_id) {
          case category_of(set_id) == id {
            True -> {
              let set_row =
                held(
                  in: set_rows,
                  id: set_id,
                  because: "a joined set has its row",
                )
              Ok(Child(id: set_id, weight: set_row.weight))
            }
            False -> Error(Nil)
          }
        }),
      )
    }),
    sets: dict.from_list(
      list.map(sets, fn(set_row) {
        #(
          set_row.id,
          Node(
            id: set_row.id,
            offered: set_row.periodic_groups_offered,
            children: list.filter_map(joined, fn(group) {
              case group.periodic_quest_set_id == set_row.id {
                True -> Ok(Child(id: group.id, weight: group.weight))
                False -> Error(Nil)
              }
            }),
          ),
        )
      }),
    ),
    groups: dict.from_list(
      list.map(groups, fn(group) {
        #(
          group.id,
          Node(
            id: group.id,
            offered: group.periodic_quests_offered,
            children: result.unwrap(dict.get(quests, group.id), []),
          ),
        )
      }),
    ),
  )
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

/// The quests of each group in Quest2 row order: a quest with a repeat period and a weight
/// joins its group (`group_of`).
fn quests_by_group(
  tables tables: table_store.Tables,
  groups groups: List(periodic_quest_group.PeriodicQuestGroup),
) -> Dict(Int, List(Child)) {
  list.fold(quest2.all(tables), dict.new(), fn(found, quest) {
    case quest.quest_repeat_period_enum, quest.periodic_quest_weight {
      0, _ | _, 0 -> found
      _, weight ->
        case group_of(groups:, quest:) {
          Error(Nil) -> found
          Ok(group) ->
            dict.upsert(found, group.id, fn(before) {
              [
                Child(id: quest2.id(quest).value, weight:),
                ..option.unwrap(before, [])
              ]
            })
        }
    }
  })
  |> dict.map_values(fn(_, children) { list.reverse(children) })
}

/// What the tree offers at a reset time, in Unix seconds: each category picks its sets,
/// each set picked picks its groups and each group picked picks its quests, the ids in the
/// order they are picked.
pub fn roll(tree tree: Tree, reset_time reset_time: Int) -> Offers {
  let picked = fn(node: Node) {
    pick(
      owner_id: node.id,
      offered: node.offered,
      children: node.children,
      reset_time:,
    )
    |> list.map(fn(child) { child.id })
  }
  let node_of = fn(nodes, id) {
    held(in: nodes, id:, because: "a child the tree names has its node")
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

/// The row or node held under an id, which the tree's own building guarantees.
fn held(in rows: Dict(Int, a), id id: Int, because reason: String) -> a {
  case dict.get(rows, id) {
    Ok(found) -> found
    Error(Nil) -> panic as reason
  }
}
