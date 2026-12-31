//// Whether a unit is in a TargetGroup row (`0x1403b4a20`, which a quest objective's kill
//// test calls for its data and its reward pane).

import genesis_prime/data/gap
import genesis_prime/data/kind/objective_kind.{type PlacedTarget}
import genesis_prime/data/kind/target_group_kind
import genesis_prime/data/table/id.{
  type Creature2Id, type Faction2Id, type UnitRaceId, Creature2Id, TargetGroupId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest_objective.{type QuestObjective}
import genesis_prime/data/table/target_group.{type TargetGroup}
import gleam/bool
import gleam/list
import gleam/result
import gleam/set.{type Set}

/// What the client's tester reads of a unit (`0x140b66440`): the unit's Creature2 id,
/// its current Faction2 id (the one its 0x262 gave it, which its spawn row holds), the
/// UnitRace id of its Creature2 row and its creature-set value (the third tagged entry of
/// its 0x262, 0 for a unit that carries none).
pub type Unit {
  Unit(
    creature_id: Creature2Id,
    faction_id: Faction2Id,
    unit_race_id: UnitRaceId,
    set_id: Int,
  )
}

/// The TargetGroup rows of the loaded tables by id, for `load`.
pub fn rows_of(
  tables tables: table_store.Tables,
) -> fn(Int) -> Result(TargetGroup, Nil) {
  fn(group) { target_group.get(tables:, id: TargetGroupId(group)) }
}

/// A TargetGroup and the groups it names, read from the table once: a gate keeps the
/// tree and asks `holds` of each unit it meets.
pub opaque type Tree {
  /// A group the client reads: its kind, its non-zero data words, and for a type 10 or
  /// 11 group the trees of the groups its words name (not its own id).
  Group(kind: target_group_kind.Kind, words: List(Int), subs: List(Tree))
  /// A group with no row, or one met again on the way to itself: no unit is a member.
  NoMember
}

/// The tree of the TargetGroup row `group`, read through `rows`.
pub fn load(
  group group: Int,
  rows rows: fn(Int) -> Result(TargetGroup, Nil),
) -> Tree {
  loaded(group:, rows:, path: [])
}

/// The tree of a group reached through the groups of `path`: a group naming itself again
/// through the others ends as no member (the client would not return).
fn loaded(
  group group: Int,
  rows rows: fn(Int) -> Result(TargetGroup, Nil),
  path path: List(Int),
) -> Tree {
  use <- bool.guard(when: list.contains(path, group), return: NoMember)
  case rows(group) {
    Error(Nil) -> NoMember
    Ok(row) -> {
      let kind = target_group_kind.of_row(row)
      let words = words_of(row:)
      Group(
        kind:,
        words: list.filter(words, fn(word) { word != 0 }),
        subs: case target_group_kind.names_sub_groups(kind) {
          True ->
            list.map(others(words:, row:), fn(sub) {
              loaded(group: sub, rows:, path: [group, ..path])
            })
          False -> []
        },
      )
    }
  }
}

/// Whether the unit is in the tree.
///
/// The client's cases: types 1, 3 and 12 are members when a non-zero data word equals
/// the unit's Creature2, Faction2 or UnitRace id, and types 2, 4 and 13 are their
/// negations. Type 10 needs every sub-group its words name (not its own id) and type 11
/// any. A missing row, or a type the client has no case for, is not a member. Type 9 is a
/// member when a non-zero word equals the unit's creature-set value (the third tagged
/// entry of its 0x262: `TargetGroup.type.9`), so a unit with the value 0 is in none. Types
/// 5 to 8 read the unit's race and class, which the server does not hold, so they are
/// never members here.
pub fn holds(tree tree: Tree, unit unit: Unit) -> Bool {
  case tree {
    NoMember -> False
    Group(kind:, words:, subs:) ->
      case kind {
        target_group_kind.ByCreature ->
          names(words:, value: unit.creature_id.value)
        target_group_kind.NotCreature ->
          !names(words:, value: unit.creature_id.value)
        target_group_kind.ByFaction -> by_faction(words:, unit:, wanted: True)
        target_group_kind.NotFaction -> by_faction(words:, unit:, wanted: False)
        target_group_kind.ByUnitRace ->
          names(words:, value: unit.unit_race_id.value)
        target_group_kind.NotUnitRace ->
          !names(words:, value: unit.unit_race_id.value)
        target_group_kind.BySet -> names(words:, value: unit.set_id)
        target_group_kind.AllOf ->
          list.all(subs, fn(sub) { holds(tree: sub, unit:) })
        target_group_kind.AnyOf ->
          list.any(subs, fn(sub) { holds(tree: sub, unit:) })
        // The unit's race and class are not held: never members.
        target_group_kind.ByRace
        | target_group_kind.NotRace
        | target_group_kind.ByClass
        | target_group_kind.NotClass
        | target_group_kind.Unread(_) -> False
      }
  }
}

/// The kinds of the groups of the tree that test a unit, each once, depth first: the
/// groups a type 10 or 11 group combines are not listed, nor is a group with no row or a
/// type the client has no case for (which tests nothing).
pub fn kinds_read(tree tree: Tree) -> List(target_group_kind.Kind) {
  case tree {
    NoMember -> []
    Group(kind: target_group_kind.Unread(_), ..) -> []
    Group(kind: target_group_kind.AllOf, subs:, ..)
    | Group(kind: target_group_kind.AnyOf, subs:, ..) ->
      list.flat_map(subs, fn(sub) { kinds_read(tree: sub) }) |> list.unique
    Group(kind:, ..) -> [kind]
  }
}

/// Whether the unit is in the TargetGroup row `group` of the loaded tables: `holds` of
/// its `load`.
pub fn contains(
  tables tables: table_store.Tables,
  group group: Int,
  unit unit: Unit,
) -> Bool {
  holds(tree: load(group:, rows: rows_of(tables:)), unit:)
}

/// The Creature2 ids a group lists, each once, in the order of its words and
/// depth first through the groups a type 10 or 11 group names: the words of a
/// type 1 group. The other types hold a unit by a test of its faction or race, or
/// the opposite of a list, so they list no creature. A listed creature may still
/// be no member (a type 10 group needs every sub-group), so a caller that needs
/// members asks `contains` of each.
pub fn listed_creatures(
  tables tables: table_store.Tables,
  group group: Int,
) -> List(Int) {
  leaves(tables:, group:, path: [], of_row: fn(row) {
    list.map(creatures_in(row:), fn(creature) { creature.value })
  })
  |> list.unique
}

/// The creature-set values a group holds, each once, depth first through the groups a
/// type 10 or 11 group names: the non-zero words of a type 9 group. The other types hold
/// no set value.
pub fn set_words_of(
  tables tables: table_store.Tables,
  group group: Int,
) -> List(Int) {
  leaves(tables:, group:, path: [], of_row: set_words_in) |> list.unique
}

/// Every creature-set value the table's type 9 groups hold, the words a creature's set
/// value can match. No other value can ever make a unit a member of a type 9 group.
pub fn set_words(tables tables: table_store.Tables) -> Set(Int) {
  target_group.all(tables)
  |> list.flat_map(set_words_in)
  |> set.from_list
}

/// The Creature2 ids a kill objective's placed target names: the one creature of a type 2
/// objective, or the creatures a type 8 or 16 objective's TargetGroup lists
/// (`listed_creatures`). A group that holds a unit by its faction or race lists none.
pub fn placed_creatures(
  tables tables: table_store.Tables,
  placed placed: PlacedTarget,
) -> List(Int) {
  case placed {
    objective_kind.OneCreature(creature2_id:) -> [creature2_id.value]
    objective_kind.GroupOf(target_group_id:) ->
      listed_creatures(tables:, group: target_group_id.value)
  }
}

/// The objectives a kill names and what each names: the objectives of the kill table
/// (`kills`, the QuestObjective ids the load accepted, whose reward pane is the group), and
/// types 2, 8 and 16 (`objective_kind.placed_target`). The client counts a unit of an
/// objective's reward pane for the objective whatever its type (`0x140550c50`).
pub fn kill_targets(
  tables tables: table_store.Tables,
  kills kills: Set(Int),
) -> List(#(QuestObjective, PlacedTarget)) {
  quest_objective.all(tables)
  |> list.filter_map(fn(objective) {
    case set.contains(kills, objective.id) {
      True ->
        Ok(#(
          objective,
          objective_kind.GroupOf(
            target_group_id: quest_objective.target_group_id_reward_pane(
              objective,
            ),
          ),
        ))
      False ->
        result.map(
          objective_kind.placed_target(objective_kind.of_row(objective)),
          fn(named) { #(objective, named) },
        )
    }
  })
}

/// What `of_row` takes from each group that names no sub-group, depth first through the
/// groups a type 10 or 11 group names (a group already on `path` ends the walk there).
fn leaves(
  tables tables: table_store.Tables,
  group group: Int,
  path path: List(Int),
  of_row of_row: fn(TargetGroup) -> List(Int),
) -> List(Int) {
  use <- bool.guard(when: list.contains(path, group), return: [])
  case target_group.get(tables:, id: TargetGroupId(group)) {
    Error(Nil) -> []
    Ok(row) -> {
      case target_group_kind.names_sub_groups(target_group_kind.of_row(row)) {
        True ->
          list.flat_map(others(words: words_of(row:), row:), fn(sub) {
            leaves(tables:, group: sub, path: [group, ..path], of_row:)
          })
        False -> of_row(row)
      }
    }
  }
}

/// The data words of a row, the zero ones included.
fn words_of(row row: TargetGroup) -> List(Int) {
  [row.data0, row.data1, row.data2, row.data3, row.data4, row.data5, row.data6]
}

/// The Creature2 ids a group of type 1 names (the non-zero words `contains` tests a unit's
/// Creature2 id against), none for a group of another type or one the table lacks.
pub fn creatures_of(
  tables tables: table_store.Tables,
  group group: Int,
) -> List(Creature2Id) {
  case target_group.get(tables:, id: TargetGroupId(group)) {
    Ok(row) -> creatures_in(row:)
    Error(Nil) -> []
  }
}

/// The Creature2 ids a row names: its non-zero words when it is of type 1, none for
/// any other type.
fn creatures_in(row row: TargetGroup) -> List(Creature2Id) {
  list.map(
    non_zero_words(row:, when: target_group_kind.names_creatures),
    Creature2Id,
  )
}

/// The non-zero words of a row of type 9, none for any other type.
fn set_words_in(row: TargetGroup) -> List(Int) {
  non_zero_words(row:, when: target_group_kind.names_sets)
}

/// The non-zero words of a row whose kind passes `when`, none for any other kind: the client
/// skips the zero words.
fn non_zero_words(
  row row: TargetGroup,
  when when: fn(target_group_kind.Kind) -> Bool,
) -> List(Int) {
  case when(target_group_kind.of_row(row)) {
    True -> words_of(row:) |> list.filter(fn(word) { word != 0 })
    False -> []
  }
}

/// Whether a non-zero word equals the value: the client skips the zero words.
fn names(words words: List(Int), value value: Int) -> Bool {
  list.any(words, fn(word) { word != 0 && word == value })
}

fn by_faction(
  words words: List(Int),
  unit unit: Unit,
  wanted wanted: Bool,
) -> Bool {
  names(words:, value: unit.faction_id.value) == wanted
}

/// The non-zero words of a type 10 or 11 group that are not its own id.
fn others(words words: List(Int), row row: TargetGroup) -> List(Int) {
  list.filter(words, fn(word) { word != 0 && word != row.id })
}

/// The memberships the client's TargetGroup types give that the server does not.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Target groups",
      missing: "the membership of a TargetGroup of types 5 to 8, which read a unit's race and class: the server holds neither, so no unit is a member",
    ),
    gap.Entry(
      area: "Target groups",
      missing: "the membership of a TargetGroup of type 9 for a unit a use, a standing, a departure or a public event's talk goal is built for: a kill, a quest's talk and a checklist target carry their creature's set value (the creature_set table), the others carry 0, so a use objective whose group reaches type 9 counts none",
    ),
  ]
}
