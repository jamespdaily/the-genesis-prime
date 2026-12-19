//// The periodic quest draw built from the client's own tables. Expected values come from
//// these places.
//// - `0x140488fa0` (BuildPeriodicQuestTree): the groups are walked in row order; a group
////   whose set or category row is missing is skipped by the client, which makes a missing
////   category, and fails the server's load (CLAUDE.md: a missing row fails the load; the
////   shipped rows have none); a set's children are its groups in
////   row order, a category's children are its sets in the order their first group appears,
////   each child weighing its row's weight; the count each node offers is its own column
////   (`PeriodicQuestSetCategory.periodicSetsOffered`, `PeriodicQuestSet.periodicGroupsOffered`,
////   `PeriodicQuestGroup.periodicQuestsOffered`, as the generated tables read them, unsigned: 0xffffffff for all).
//// - `0x1405a7c90` (LoadQuests): the quests join their groups in Quest2 row order, only a
////   quest with a repeat period and a weight, into the group its `periodicQuestGroupId`
////   names or, when no group has that id, the group of the lowest id from 1.
//// - `0x1404895e0`: each category picks its sets, each picked set its groups and each picked
////   group its quests, so a roll offers each node as many children as its count column, or
////   all of them when it has no more.
//// The shipped rows hold 85 groups, 67 sets and 47 categories, none of weight 0
//// (`table_rows -- PeriodicQuestGroup`, `-- PeriodicQuestSet`, `-- PeriodicQuestSetCategory`).

import genesis_prime/data/table/loader/store
import genesis_prime/data/table/periodic_quest_group
import genesis_prime/data/table/periodic_quest_set
import genesis_prime/data/table/periodic_quest_set_category
import genesis_prime/data/table/quest2
import genesis_prime/shared/quest/periodic_offers.{Child, Node}
import gleam/dict
import gleam/int
import gleam/list
import gleam/result
import gleam/set
import gleam/string
import support/client_tables
import support/fixture_tables
import tools/owned_test
import tools/periodic_walk
import unitest

pub fn every_group_node_of_the_shipped_tables_builds_with_its_quests_in_row_order_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let groups = periodic_quest_group.all(tables)
  let sets = periodic_quest_set.all(tables)
  let categories = periodic_quest_set_category.all(tables)
  assert #(list.length(groups), list.length(sets), list.length(categories))
    == #(85, 67, 47)
    as "the shipped rows"
  let tree = periodic_offers.tree(tables:)
  assert Ok(tree) == periodic_offers.build(tables)
    as "the tree the load derived is the tree the rows build"
  assert dict.size(tree.groups) == 85
    && dict.size(tree.sets) == 67
    && list.length(tree.categories) == 47
    as "a node for each row: no group, set or category is skipped"
  // The quests of each group: the group a quest names, else the lowest id from 1.
  let lowest = case list.find(groups, fn(group) { group.id >= 1 }) {
    Ok(group) -> group.id
    Error(Nil) -> panic as "the table has a group of id 1 or above"
  }
  let group_ids = set.from_list(list.map(groups, fn(group) { group.id }))
  let joined =
    list.filter_map(quest2.all(tables), fn(quest) {
      case
        quest.quest_repeat_period_enum != 0 && quest.periodic_quest_weight != 0
      {
        False -> Error(Nil)
        True -> {
          let group_id = case
            set.contains(group_ids, quest.periodic_quest_group_id)
          {
            True -> quest.periodic_quest_group_id
            False -> lowest
          }
          Ok(#(
            group_id,
            Child(
              id: quest2.id(quest).value,
              weight: quest.periodic_quest_weight,
            ),
          ))
        }
      }
    })
  list.each(groups, fn(group) {
    let assert Ok(node) = dict.get(tree.groups, group.id)
      as "the group has a node"
    assert node
      == Node(
        id: group.id,
        offered: group.periodic_quests_offered,
        children: list.filter_map(joined, fn(pair) {
          case pair.0 == group.id {
            True -> Ok(pair.1)
            False -> Error(Nil)
          }
        }),
      )
      as "0x1405a7c90: the group's quests in Quest2 row order, each with its weight"
  })
  assert list.length(joined)
    == list.fold(dict.values(tree.groups), 0, fn(total, node) {
      total + list.length(node.children)
    })
    as "every periodic quest with a weight is a child of exactly one group"
  // The sets: each set's groups in row order, then the categories in order of first appearance.
  list.each(sets, fn(set_row) {
    let assert Ok(node) = dict.get(tree.sets, set_row.id)
      as "the set has a node"
    assert node
      == Node(
        id: set_row.id,
        offered: set_row.periodic_groups_offered,
        children: list.filter_map(groups, fn(group) {
          case group.periodic_quest_set_id == set_row.id {
            True -> Ok(Child(id: group.id, weight: group.weight))
            False -> Error(Nil)
          }
        }),
      )
      as "0x140488fa0: the set's groups in row order, each with its weight"
  })
  let first_sets =
    list.fold(groups, [], fn(found, group) {
      case list.contains(found, group.periodic_quest_set_id) {
        True -> found
        False -> list.append(found, [group.periodic_quest_set_id])
      }
    })
  let category_of = fn(set_id) {
    let assert Ok(set_row) = list.find(sets, fn(row) { row.id == set_id })
      as "a group's set row is in the table"
    set_row.periodic_quest_set_category_id
  }
  let first_categories =
    list.fold(first_sets, [], fn(found, set_id) {
      case list.contains(found, category_of(set_id)) {
        True -> found
        False -> list.append(found, [category_of(set_id)])
      }
    })
  assert list.map(tree.categories, fn(node) { node.id }) == first_categories
    as "the categories in the order their first set appears"
  list.each(tree.categories, fn(node) {
    let assert Ok(category) =
      list.find(categories, fn(row) { row.id == node.id })
      as "the category has a row"
    assert node.offered == category.periodic_sets_offered
      as "a category offers its own column"
    assert node.children
      == list.filter_map(first_sets, fn(set_id) {
        case category_of(set_id) == node.id {
          True -> {
            let assert Ok(set_row) =
              list.find(sets, fn(row) { row.id == set_id })
              as "the set has a row"
            Ok(Child(id: set_id, weight: set_row.weight))
          }
          False -> Error(Nil)
        }
      })
      as "a category's sets in the order of their first group, each with its weight"
  })
  Nil
}

pub fn each_roll_over_a_year_of_daily_reset_times_offers_each_group_its_column_count_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let tree = periodic_offers.tree(tables:)
  // The daily resets of 2025-04-24 to 2026-04-23, at 10:00 UTC.
  let resets =
    int.range(from: 364, to: -1, with: [], run: fn(found, day) {
      list.prepend(found, 1_745_488_800 + day * 86_400)
    })
  let count_in = fn(node: periodic_offers.Node, ids) {
    list.count(ids, fn(id) {
      list.any(node.children, fn(child) { child.id == id })
    })
  }
  let expected = fn(node: periodic_offers.Node) {
    int.min(node.offered, list.length(node.children))
  }
  list.each(resets, fn(reset_time) {
    let offers = periodic_walk.roll(tree:, reset_time:)
    list.each(tree.categories, fn(category) {
      assert count_in(category, offers.sets) == expected(category)
        as "a category offers the count of its column"
    })
    list.each(dict.to_list(tree.sets), fn(pair) {
      let #(set_id, node) = pair
      assert count_in(node, offers.groups)
        == case list.contains(offers.sets, set_id) {
          True -> expected(node)
          False -> 0
        }
        as "an offered set offers the count of its column and another set none"
    })
    list.each(dict.to_list(tree.groups), fn(pair) {
      let #(group_id, node) = pair
      case
        list.contains(offers.groups, group_id),
        dict.get(offers.quests, group_id)
      {
        True, Ok(quests) -> {
          assert list.length(quests) == expected(node)
            as "an offered group offers the count of its column"
          Nil
        }
        False, Error(Nil) -> Nil
        _, _ -> panic as "only an offered group holds quests"
      }
    })
  })
}

pub fn offered_in_a_group_equals_the_walk_of_every_node_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tree = periodic_offers.tree(tables: client_tables.shared())
  // 0x1404895e0: a node's draw depends only on its id, children, weights, offered count and
  // the low 32 bits of the reset time, so the path to one group offers what the walk of every
  // node offers it. The reset times are 0, 1 and the daily resets of 2025-04-24 to 2025-04-26.
  list.each([0, 1, 1_745_488_800, 1_745_575_200, 1_745_661_600], fn(reset_time) {
    let walked = periodic_walk.roll(tree:, reset_time:)
    list.each(dict.keys(tree.groups), fn(group) {
      assert periodic_offers.offered_in_group(tree:, group:, reset_time:)
        == result.unwrap(dict.get(walked.quests, group), [])
        as "the path roll equals the walk of every category, set and group"
    })
    assert list.any(dict.to_list(walked.quests), fn(pair) { pair.1 != [] })
      as "the walk offers some quest, so the comparison is not of empty lists"
  })
}

pub fn a_group_with_no_set_row_or_a_set_with_no_category_row_fails_the_load_test() -> Nil {
  use <- owned_test.run(60_000)
  // The fixture's group 29 is in set 20, which is in category 18.
  let derivations = [periodic_offers.derivation()]
  let assert Ok(rows) =
    fixture_tables.remove(
      rows: fixture_tables.rows(),
      table: "PeriodicQuestSet",
      id: 20,
    )
    as "the fixture holds PeriodicQuestSet 20"
  let assert Error(store.DerivationFailed(name: "PeriodicOfferTree", reason:)) =
    fixture_tables.load_deriving(rows:, derivations:)
    as "a group names a set with no row"
  assert string.contains(reason, "PeriodicQuestSet 20")
    as "the reason names the missing row"
  let assert Ok(rows) =
    fixture_tables.remove(
      rows: fixture_tables.rows(),
      table: "PeriodicQuestSetCategory",
      id: 18,
    )
    as "the fixture holds PeriodicQuestSetCategory 18"
  let assert Error(store.DerivationFailed(name: "PeriodicOfferTree", reason:)) =
    fixture_tables.load_deriving(rows:, derivations:)
    as "a set names a category with no row"
  assert string.contains(reason, "PeriodicQuestSetCategory 18")
    as "the reason names the missing row"
  let assert Ok(_) =
    fixture_tables.load_deriving(rows: fixture_tables.rows(), derivations:)
    as "the shipped rows have none missing"
  Nil
}
