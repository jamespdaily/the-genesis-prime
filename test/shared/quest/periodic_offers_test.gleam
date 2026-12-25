//// The client's draw of the periodic quests it offers (`RollPeriodicQuestOffers`
//// `0x1404895e0`, its picks `0x14048a580`, `0x14048a9e0` and `0x14048ae40`, and the
//// generator `0x1401ae3c0`), as pure rules over the nodes of its tree. Expected values come
//// from these places.
//// - The pick `0x14048ae40`: a node whose children number no more than the count it offers
////   (0xffffffff for all) takes every child; otherwise each pick, with n picks left counting
////   down to 1, seeds the generator with the node's id plus n plus the low 32 bits of the
////   reset time (`0x14048af4a`, `0x14048af50`), draws `(int)(fraction * total weight)` or 0
////   when the total is under 2, takes the first child whose running weight passes the draw
////   and lowers the weights after it.
//// - The picks of a node in a reset time, and the offers of the tree below, are worked by an
////   independent implementation of the same steps: the nodes here are four children of
////   weights 3, 5, 2 and 4 under the node 7, offered two, at the reset times 0, 1 and the
////   daily resets of 2025-04-24 to 2025-04-26 (1745488800, 1745575200 and 1745661600).

import genesis_prime/data/table/id.{Quest2Id}
import genesis_prime/data/table/periodic_quest_group.{PeriodicQuestGroup}
import genesis_prime/data/table/quest2
import genesis_prime/shared/quest/periodic_offers.{
  type Child, type Node, type Tree, Child, Node, Tree,
}
import gleam/dict
import gleam/int
import gleam/list
import gleam/set
import qcheck
import support/fixture_tables
import tools/owned_test
import tools/periodic_walk.{Offers}

const all = 0xffffffff

fn children(of pairs: List(#(Int, Int))) -> List(Child) {
  list.map(pairs, fn(pair) { Child(id: pair.0, weight: pair.1) })
}

/// Two categories, below them four sets and seven groups, with the offered counts of rows
/// the client could hold: category 1 offers 2 of its 3 sets; set 1 offers 1 of 2 groups; set 2
/// offers all; set 3 offers 2 of 3 groups; group 11 offers 1 of 3 quests; group 21 offers 2 of
/// 4; group 31 offers 1 of 2; group 33 offers 3 of 3.
fn tree() -> Tree {
  let node = fn(id, offered, kids) {
    Node(id:, offered:, children: children(of: kids))
  }
  Tree(
    categories: [
      node(1, 2, [#(1, 3), #(2, 1), #(3, 2)]),
      node(2, all, [#(4, 1)]),
    ],
    sets: dict.from_list([
      #(1, node(1, 1, [#(11, 1), #(12, 1)])),
      #(2, node(2, all, [#(21, 5)])),
      #(3, node(3, 2, [#(31, 1), #(32, 2), #(33, 3)])),
      #(4, node(4, 1, [#(41, 2)])),
    ]),
    groups: dict.from_list([
      #(11, node(11, 1, [#(111, 2), #(112, 2), #(113, 1)])),
      #(12, node(12, all, [#(121, 1)])),
      #(21, node(21, 2, [#(211, 1), #(212, 2), #(213, 3), #(214, 4)])),
      #(31, node(31, 1, [#(311, 1), #(312, 1)])),
      #(32, node(32, all, [#(321, 1)])),
      #(33, node(33, 3, [#(331, 1), #(332, 1), #(333, 1)])),
      #(41, node(41, 1, [#(411, 3), #(412, 1)])),
    ]),
  )
}

pub fn a_node_whose_children_number_no_more_than_its_offered_count_takes_all_children_test() -> Nil {
  use <- owned_test.run(10_000)
  let three = children(of: [#(10, 3), #(20, 5), #(30, 2)])
  assert periodic_offers.pick(
      owner_id: 7,
      offered: 3,
      children: three,
      reset_time: 1_745_488_800,
    )
    == three
    as "0x14048ae6c, 0x14048ae72: three children and three offered: every child, in row order"
  assert periodic_offers.pick(
      owner_id: 7,
      offered: 5,
      children: three,
      reset_time: 1,
    )
    == three
    as "more offered than children: every child"
  assert periodic_offers.pick(
      owner_id: 7,
      offered: 0,
      children: [],
      reset_time: 1,
    )
    == []
    as "no children and none offered: none"
}

pub fn an_offered_count_of_all_ones_offers_every_child_test() -> Nil {
  use <- owned_test.run(10_000)
  let four = children(of: [#(10, 3), #(20, 5), #(30, 2), #(40, 4)])
  assert periodic_offers.pick(
      owner_id: 7,
      offered: all,
      children: four,
      reset_time: 1_745_488_800,
    )
    == four
    as "0xffffffff offers every child whatever the reset time"
  assert periodic_offers.pick(
      owner_id: 7,
      offered: all,
      children: [],
      reset_time: 0,
    )
    == []
    as "0xffffffff of no children is none"
}

pub fn a_pick_seeds_with_owner_id_plus_picks_left_plus_the_low_reset_word_test() -> Nil {
  use <- owned_test.run(10_000)
  // #(owner id, picks left, reset time, seed, why)
  let rows = [
    #(7, 3, 5, 15, "the three added"),
    #(100, 2, 1_745_488_800, 1_745_488_902, "a daily reset time of 2025"),
    #(7, 1, 0x1_0000_0005, 13, "only the low 32 bits of the reset time: 5"),
    #(
      0xffffffff,
      1,
      0,
      0,
      "the sum wraps in 32 bits, as the client's 32-bit add does",
    ),
    #(0, 1, 0xffffffff, 0, "a sum of exactly 2 to the 32 is 0"),
  ]
  list.each(rows, fn(row) {
    let #(owner_id, picks_left, reset_time, seed, why) = row
    assert periodic_offers.seed(owner_id:, picks_left:, reset_time:) == seed
      as { "0x14048af4a: " <> why }
  })
}

pub fn a_pick_takes_the_first_child_whose_cumulative_weight_passes_the_draw_and_lowers_the_later_keys_test() -> Nil {
  use <- owned_test.run(10_000)
  let three = children(of: [#(10, 3), #(20, 5), #(30, 2)])
  // The running weights are 3, 8 and 10: the first child whose weight is above the draw.
  // #(draw, the child taken, why)
  let cases = [
    #(0, 10, "the draw 0 is below the first weight 3"),
    #(2, 10, "2 is below 3"),
    #(3, 20, "3 is not below 3: the first key must pass the draw"),
    #(7, 20, "7 is below 8"),
    #(8, 30, "8 is not below 8"),
    #(9, 30, "9 is below 10"),
  ]
  list.each(cases, fn(row) {
    let #(draw, taken, why) = row
    let assert Ok(#(child, _)) = periodic_offers.take(children: three, draw:)
      as why
    assert child.id == taken as why
  })
  assert periodic_offers.take(children: three, draw: 10) == Error(Nil)
    as "a draw at the total passes no key, which the client reports as a failed pick"
  assert periodic_offers.take(children: [], draw: 0) == Error(Nil)
    as "no child to take"
  let assert Ok(#(first, left)) = periodic_offers.take(children: three, draw: 3)
    as "the child 20 is taken"
  assert first == Child(id: 20, weight: 5)
  assert left == children(of: [#(10, 3), #(30, 2)])
    as "the rest keep their row order"
  // After the first child is taken the later keys are lowered by its weight: 5 and 7.
  let assert Ok(#(next, _)) =
    periodic_offers.take(children: children(of: [#(20, 5), #(30, 2)]), draw: 5)
    as "the first of two is not above 5"
  assert next.id == 30
    as "the key of the child 30 is 7 once 10 is gone, and 10 before"
  let assert Ok(#(second, _)) = periodic_offers.take(children: left, draw: 3)
    as "from the rest, the keys are 3 and 5"
  assert second.id == 30 as "3 is not below 3, so the second child"
}

pub fn a_total_weight_under_two_draws_zero_test() -> Nil {
  use <- owned_test.run(10_000)
  assert periodic_offers.draw(seed: 5489, total_weight: 0) == 0
    as "0x14048af5e: a total of 0 draws 0"
  assert periodic_offers.draw(seed: 5489, total_weight: 1) == 0
    as "a total of 1 draws 0, where the fraction 0.8147 would also give 0"
  assert periodic_offers.draw(seed: 5489, total_weight: 2) == 1
    as "a total of 2 reads the word: 3499211612 over 2 to the 32 is 0.8147, times 2 is 1.629"
  assert periodic_offers.draw(seed: 5489, total_weight: 10) == 8
    as "0.8147 times 10"
  assert periodic_offers.draw(seed: 1, total_weight: 2) == 0
    as "seed 1: 1791095845 over 2 to the 32 is 0.4170, times 2 is 0.834"
  assert periodic_offers.draw(seed: 1, total_weight: 1000) == 417
    as "0.4170 times 1000"
}

pub fn the_same_reset_time_rolls_the_same_offers_and_another_reset_time_may_roll_others_test() -> Nil {
  use <- owned_test.run(30_000)
  let four = children(of: [#(10, 3), #(20, 5), #(30, 2), #(40, 4)])
  // The picks of the node 7 that offers 2, worked by hand from the steps in the module doc.
  // #(reset time, the ids picked in order)
  let picks = [
    #(0, [10, 40]),
    #(1, [40, 10]),
    #(1_745_488_800, [20, 40]),
    #(1_745_575_200, [20, 10]),
    #(1_745_661_600, [10, 30]),
  ]
  list.each(picks, fn(row) {
    let #(reset_time, ids) = row
    let picked =
      periodic_offers.pick(owner_id: 7, offered: 2, children: four, reset_time:)
    assert list.map(picked, fn(child) { child.id }) == ids
      as "the ids the independent implementation picks at this reset time"
    assert periodic_offers.pick(
        owner_id: 7,
        offered: 2,
        children: four,
        reset_time:,
      )
      == picked
      as "the same reset time picks the same children"
  })
  // The offers of the whole tree: the same at one reset time, and not the same at all of them.
  let first = periodic_walk.roll(tree: tree(), reset_time: 1_745_488_800)
  assert first
    == Offers(
      sets: [1, 2, 4],
      groups: [11, 21, 41],
      quests: dict.from_list([#(11, [111]), #(21, [214, 213]), #(41, [412])]),
    )
    as "the offers the independent implementation rolls at the first daily reset"
  assert periodic_walk.roll(tree: tree(), reset_time: 1_745_488_800) == first
    as "the same reset time rolls the same offers"
  assert periodic_walk.roll(tree: tree(), reset_time: 1_745_575_200)
    == Offers(
      sets: [1, 3, 4],
      groups: [12, 32, 33, 41],
      quests: dict.from_list([
        #(12, [121]),
        #(32, [321]),
        #(33, [331, 332, 333]),
        #(41, [411]),
      ]),
    )
    as "the next daily reset rolls other offers"
}

/// Every id of a node's children.
fn ids(node node: Node) -> List(Int) {
  list.map(node.children, fn(child) { child.id })
}

/// How many of a node's children it offers: its count, or all of its children.
fn count_offered(node node: Node) -> Int {
  case node.offered >= list.length(node.children) {
    True -> list.length(node.children)
    False -> node.offered
  }
}

pub fn a_roll_never_offers_more_quests_than_the_group_offers_and_never_a_quest_outside_its_group_test() -> Nil {
  use <- owned_test.run(60_000)
  let tree = tree()
  let node_of = fn(nodes, id) {
    let assert Ok(node) = dict.get(nodes, id) as "the tree holds the node"
    node
  }
  qcheck.given(qcheck.bounded_int(from: 0, to: 10_000_000_000), fn(reset_time) {
    let offers = periodic_walk.roll(tree:, reset_time:)
    assert list.length(offers.sets) == set.size(set.from_list(offers.sets))
      && list.length(offers.groups) == set.size(set.from_list(offers.groups))
      as "no set and no group is offered twice"
    // Each category offers its count of its own sets.
    list.each(tree.categories, fn(category) {
      let offered_here =
        list.filter(offers.sets, fn(id) { list.contains(ids(category), id) })
      assert list.length(offered_here) == count_offered(category)
        as "a category offers its count of sets"
    })
    assert list.all(offers.sets, fn(id) {
      list.any(tree.categories, fn(category) {
        list.contains(ids(category), id)
      })
    })
      as "a set offered belongs to a category"
    // Each offered set offers its count of its own groups, and no other set offers any.
    list.each(dict.to_list(tree.sets), fn(pair) {
      let offered_here =
        list.filter(offers.groups, fn(id) { list.contains(ids(pair.1), id) })
      let expected = case list.contains(offers.sets, pair.0) {
        True -> count_offered(pair.1)
        False -> 0
      }
      assert list.length(offered_here) == expected
        as "an offered set offers its count of groups and another none"
    })
    // Each offered group offers its count of its own quests, and no other group any.
    assert list.sort(dict.keys(offers.quests), int.compare)
      == list.sort(offers.groups, int.compare)
      as "only the offered groups hold quests"
    list.each(dict.to_list(offers.quests), fn(pair) {
      let group = node_of(tree.groups, pair.0)
      assert list.length(pair.1) == count_offered(group)
        as "a group never offers more quests than its count"
      assert list.all(pair.1, fn(id) { list.contains(ids(group), id) })
        as "a quest offered is one of its group's"
      assert list.length(pair.1) == set.size(set.from_list(pair.1))
        as "no quest twice"
    })
  })
}

pub fn a_group_whose_set_the_category_does_not_pick_is_offered_no_quest_test() -> Nil {
  use <- owned_test.run(30_000)
  // `0x14048a580`, `0x1404895e0`: the category 1 offers 1 of its 2 sets, and a set not
  // picked offers none of its groups, so the group below it is offered no quest.
  let node = fn(id, offered, kids) {
    Node(id:, offered:, children: children(of: kids))
  }
  let two_sets =
    Tree(
      categories: [node(1, 1, [#(1, 1), #(2, 1)])],
      sets: dict.from_list([
        #(1, node(1, all, [#(11, 1)])),
        #(2, node(2, all, [#(21, 1)])),
      ]),
      groups: dict.from_list([
        #(11, node(11, all, [#(111, 1)])),
        #(21, node(21, all, [#(211, 1)])),
      ]),
    )
  let picked_sets =
    list.map([0, 1, 2, 3, 4, 5, 6, 7, 8, 9], fn(reset_time) {
      let assert [picked] =
        periodic_offers.pick(
          owner_id: 1,
          offered: 1,
          children: children(of: [#(1, 1), #(2, 1)]),
          reset_time:,
        )
        as "a category offering 1 picks 1 set"
      let #(taken, left) = case picked.id {
        1 -> #(#(11, 111), #(21, 211))
        _ -> #(#(21, 211), #(11, 111))
      }
      assert periodic_offers.offered_in_group(
          tree: two_sets,
          group: taken.0,
          reset_time:,
        )
        == [taken.1]
        as "the group of the set picked is offered its quest"
      assert periodic_offers.offered_in_group(
          tree: two_sets,
          group: left.0,
          reset_time:,
        )
        == []
        as "the group of the set not picked is offered none"
      picked.id
    })
  assert list.unique(picked_sets) |> list.sort(int.compare) == [1, 2]
    as "the reset times 0 to 9 pick each set at least once, so each side of the test ran"
}

pub fn group_of_takes_the_lowest_id_from_1_whatever_the_row_order_test() -> Nil {
  use <- owned_test.run(30_000)
  // `0x1405a7c90`: a quest whose group has no row joins the lowest group id from 1.
  let group = fn(id) {
    PeriodicQuestGroup(
      id:,
      periodic_quest_set_id: 1,
      periodic_quests_offered: all,
      max_periodic_quests_allowed: all,
      weight: 1,
      contract_type_enum: 0,
      contract_quality_enum: 0,
    )
  }
  let assert Ok(row) =
    quest2.get(tables: fixture_tables.shared(), id: Quest2Id(9713))
    as "the fixture holds the quest 9713"
  let naming = fn(group_id) {
    quest2.Quest2(..row, periodic_quest_group_id: group_id)
  }
  let descending = [group(30), group(20), group(0), group(7)]
  let assert Ok(joined) =
    periodic_offers.group_of(groups: descending, quest: naming(999))
    as "groups from 1 up exist"
  assert joined.id == 7 as "the lowest id from 1, not the first row from 1"
  let assert Ok(zero) =
    periodic_offers.group_of(groups: descending, quest: naming(0))
    as "a group of id 0 is named"
  assert zero.id == 0
    as "a quest that names a group the table holds keeps it, 0 too"
  let assert Ok(named) =
    periodic_offers.group_of(groups: descending, quest: naming(20))
    as "a named group"
  assert named.id == 20 as "a named group is the quest's"
  assert periodic_offers.group_of(groups: [group(0)], quest: naming(999))
    == Error(Nil)
    as "no group from id 1 up: none"
}
