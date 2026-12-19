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

/// The draw's tree as the tables' load builds it once (`build`); a group whose set row is
/// missing, or a set of a group whose category row is missing, fails the load.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: tree_key, build: fn(tables) {
    build(tables) |> result.map_error(describe)
  })
}

/// A row the tree needs and the tables lack.
pub type MissingRow {
  NoSetRow(group: Int, set: Int)
  NoCategoryRow(set: Int, category: Int)
}

fn describe(missing: MissingRow) -> String {
  case missing {
    NoSetRow(group:, set:) ->
      "PeriodicQuestGroup "
      <> int.to_string(group)
      <> " names PeriodicQuestSet "
      <> int.to_string(set)
      <> ", which has no row"
    NoCategoryRow(set:, category:) ->
      "PeriodicQuestSet "
      <> int.to_string(set)
      <> " names PeriodicQuestSetCategory "
      <> int.to_string(category)
      <> ", which has no row"
  }
}

/// The draw's tree of these tables, built when they loaded.
pub fn tree(tables tables: table_store.Tables) -> Tree {
  table_store.derived(tables:, key: tree_key)
}

/// The draw's nodes, built from the tables as the client builds its tree. The groups are
/// walked in row order. A set's children are its groups, a category's are its sets in the
/// order their first group appears, and a group's are the quests that join it
/// (`0x140488fa0`, `0x1405a7c90`). The client skips a group whose set row is missing and
/// makes a missing category; the server has no such row in the client's tables and refuses
/// to load without one.
pub fn build(tables: table_store.Tables) -> Result(Tree, MissingRow) {
  let groups = periodic_quest_group.all(tables)
  let sets = periodic_quest_set.all(tables)
  let set_rows = dict.from_list(list.map(sets, fn(row) { #(row.id, row) }))
  let category_rows =
    dict.from_list(
      list.map(periodic_quest_set_category.all(tables), fn(row) {
        #(row.id, row)
      }),
    )
  // Each group with the row of its set and that set's category, the sets in the order
  // their first group appears.
  use placed <- result.map(
    list.try_map(groups, fn(group) {
      use set_row <- result.try(
        dict.get(set_rows, group.periodic_quest_set_id)
        |> result.replace_error(NoSetRow(
          group: group.id,
          set: group.periodic_quest_set_id,
        )),
      )
      use category <- result.map(
        dict.get(category_rows, set_row.periodic_quest_set_category_id)
        |> result.replace_error(NoCategoryRow(
          set: set_row.id,
          category: set_row.periodic_quest_set_category_id,
        )),
      )
      #(set_row, category)
    }),
  )
  let first_sets = list.unique(placed)
  let quests = quests_by_group(tables:, groups:)
  Tree(
    categories: list.map(
      list.unique(list.map(first_sets, fn(pair) { pair.1 })),
      fn(category) {
        Node(
          id: category.id,
          offered: category.periodic_sets_offered,
          children: list.filter_map(first_sets, fn(pair) {
            case pair.1.id == category.id {
              True -> Ok(Child(id: pair.0.id, weight: pair.0.weight))
              False -> Error(Nil)
            }
          }),
        )
      },
    ),
    sets: dict.from_list(
      list.map(sets, fn(set_row) {
        #(
          set_row.id,
          Node(
            id: set_row.id,
            offered: set_row.periodic_groups_offered,
            children: list.filter_map(groups, fn(group) {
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

/// The quests a group offers at a reset time, in Unix seconds, in the order they are picked.
/// The client rolls every category, set and group (`0x1404895e0`), but each draw depends only
/// on its node's id, children, weights, offered count and the reset time, so rolling the path
/// from the group's category through its set to the group gives the same quests: none when
/// the category does not pick the set or the set does not pick the group.
pub fn offered_in_group(
  tree tree: Tree,
  group group_id: Int,
  reset_time reset_time: Int,
) -> List(Int) {
  let holds = fn(node: Node, id) {
    list.any(node.children, fn(child) { child.id == id })
  }
  let path = {
    use group <- result.try(dict.get(tree.groups, group_id))
    use set <- result.try(
      list.find(dict.values(tree.sets), fn(set) { holds(set, group_id) }),
    )
    use category <- result.map(
      list.find(tree.categories, fn(category) { holds(category, set.id) }),
    )
    #(category, set, group)
  }
  case path {
    Error(Nil) -> []
    Ok(#(category, set, group)) ->
      case
        list.contains(picked(node: category, reset_time:), set.id)
        && list.contains(picked(node: set, reset_time:), group_id)
      {
        True -> picked(node: group, reset_time:)
        False -> []
      }
  }
}

/// The ids of the children a node offers at a reset time, in the order they are picked.
fn picked(node node: Node, reset_time reset_time: Int) -> List(Int) {
  pick(
    owner_id: node.id,
    offered: node.offered,
    children: node.children,
    reset_time:,
  )
  |> list.map(fn(child) { child.id })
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
    Error(Nil) ->
      list.filter(groups, fn(group) { group.id >= 1 })
      |> list.sort(fn(one, other) { int.compare(one.id, other.id) })
      |> list.first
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
