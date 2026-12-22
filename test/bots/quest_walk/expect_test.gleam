//// What the quest walker expects of each Quest2 row, from the client's raw columns alone. Every
//// figure a test names was read from the rows (`gleam run -m tools/table_rows -- Quest2 <ids>`),
//// never from the server's accept rule.

import bots/quest_walk/expect.{type Expectation, Unwalkable, Walkable}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/quest2.{type Quest2}
import genesis_prime/shared/quest/quest_row
import gleam/dict
import gleam/int
import gleam/list
import gleam/set
import gleam/string
import simplifile
import support/client_tables
import tools/owned_test
import unitest

/// Every Creature2 row stands in world 1, so a quest's giver and receiver are never the reason
/// for a row to be left unwalked (a row with no giver or no receiver at all still is).
fn all() -> List(Expectation) {
  let tables = client_tables.shared()
  let standing =
    creature2.all(tables)
    |> list.map(fn(creature) { { creature2.id(creature) }.value })
    |> set.from_list
  expect.of_tables(tables:, spawned: dict.from_list([#(1, standing)]))
}

/// The expectations by quest id.
fn by_quest(held held: List(Expectation)) -> dict.Dict(Int, Expectation) {
  list.map(held, fn(expectation) {
    case expectation {
      Walkable(plan:) -> #(plan.quest_id, expectation)
      Unwalkable(quest_id:, ..) -> #(quest_id, expectation)
    }
  })
  |> dict.from_list
}

/// The expectation of one quest.
fn the_quest(
  held held: dict.Dict(Int, Expectation),
  quest quest: Int,
) -> Expectation {
  let assert Ok(expectation) = dict.get(held, quest)
    as "the list holds the quest"
  expectation
}

/// The raw row of a quest.
fn row(quest quest: Int) -> Quest2 {
  let assert Ok(row) =
    expect.row_of(tables: client_tables.shared(), quest_id: quest)
    as "the table holds the quest"
  row
}

/// The plan of each quest is its raw row's columns: quest 3918 (flags 8, level 11, either of
/// its prerequisite quests, 4294) asks level 11 and the one quest 4294 completed, the Exile's
/// faction (enum 0) and no item; quest 3300 (level 3, prerequisite row 7455) is not walked;
/// and a walked row's level, race, item and mention equal its columns, as its faction does
/// the enum's (1 the Dominion's 166, the rest the Exile's 167).
pub fn walk_plan_from_quest_row_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let held = all()
  let named = by_quest(held:)
  let assert Walkable(plan:) = the_quest(held: named, quest: 3918)
    as "quest 3918 is walked"
  assert plan.level == 11
  assert plan.completed == [4294]
  assert plan.faction_id == 167
  assert plan.item == 0
  assert plan.mention == False
  assert the_quest(held: named, quest: 3300)
    == Unwalkable(quest_id: 3300, reason: expect.Prerequisite(7455))
  list.each(held, fn(expectation) {
    case expectation {
      Unwalkable(..) -> Nil
      Walkable(plan:) -> {
        let raw = row(quest: plan.quest_id)
        assert plan.level == raw.preq_level
        assert plan.race_id == raw.preq_race
        assert plan.item == raw.preq_item
        assert plan.mention == quest_row.has_flag(flags: raw.flags, flag: 0x400)
        assert plan.faction_id
          == case raw.quest_player_faction_enum {
            1 -> 166
            _ -> 167
          }
        assert plan.givers != [] || plan.start == expect.TurnsInUntaken
        assert plan.receivers != []
      }
    }
  })
}

/// Every Quest2 row has one expectation, and a row that is not walked has one reason that its
/// own columns show: quest 1866 asks a standing toward faction 438, 6276 is periodic (group
/// 18), 9880 is a contract (flags 786464). Of the 1,236 rows that name a Prerequisite row, the
/// 1,233 that no contract, periodic group or faction stops first are each left out as
/// Prerequisite, counted from the raw columns.
pub fn every_quest_walkable_or_named_unwalkable_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let held = all()
  let named = by_quest(held:)
  let rows = quest2.all(client_tables.shared())
  assert list.length(held) == list.length(rows)
    as "one expectation for each Quest2 row"
  assert the_quest(held: named, quest: 1866)
    == Unwalkable(quest_id: 1866, reason: expect.Reputation(438))
  assert the_quest(held: named, quest: 6276)
    == Unwalkable(quest_id: 6276, reason: expect.Periodic(18))
  assert the_quest(held: named, quest: 9880)
    == Unwalkable(quest_id: 9880, reason: expect.Contract)
  list.each(held, fn(expectation) {
    case expectation {
      Walkable(..) -> Nil
      Unwalkable(quest_id:, reason:) -> {
        let raw = row(quest: quest_id)
        let shown = case reason {
          expect.Contract -> quest_row.is_contract(quest: raw)
          expect.Periodic(group_id:) ->
            group_id == raw.periodic_quest_group_id && group_id != 0
          expect.Prerequisite(prerequisite_id:) ->
            prerequisite_id == raw.prerequisite_id && prerequisite_id != 0
          expect.Reputation(faction_id:) ->
            faction_id != 0
            && list.contains(
              [
                raw.faction_id_preq0,
                raw.faction_id_preq01,
                raw.faction_id_preq02,
              ],
              faction_id,
            )
          expect.NoFaction(faction_enum:) ->
            faction_enum == raw.quest_player_faction_enum && faction_enum > 2
          expect.NoGiver | expect.NoReceiver -> True
          expect.GiverNotSpawned
          | expect.ReceiverNotSpawned
          | expect.NoCommonWorld -> False
        }
        assert shown
          as {
            "quest "
            <> int.to_string(quest_id)
            <> " is left out as "
            <> expect.describe(reason:)
            <> ", which its row does not show"
          }
      }
    }
  })
  let left_out =
    list.filter(held, fn(expectation) {
      case expectation {
        Unwalkable(..) -> True
        Walkable(..) -> False
      }
    })
  let walked = list.length(held) - list.length(left_out)
  assert walked > 0 as "some quests are walked"
  assert left_out != [] as "some quests are left out"
  let naming = list.filter(rows, fn(raw) { raw.prerequisite_id != 0 })
  assert list.length(naming) == 1236
    as "1,236 Quest2 rows name a Prerequisite row (prerequisiteId above 0)"
  let reached =
    list.filter(naming, fn(raw) {
      !quest_row.is_contract(quest: raw)
      && raw.periodic_quest_group_id == 0
      && raw.quest_player_faction_enum <= 2
    })
  assert list.length(reached) == 1233
    as "1,233 of them are no contract, no periodic quest and ask no faction beyond the two playable ones"
  let left_for_prerequisite =
    list.filter_map(left_out, fn(expectation) {
      case expectation {
        Unwalkable(quest_id:, reason: expect.Prerequisite(..)) -> Ok(quest_id)
        _ -> Error(Nil)
      }
    })
    |> list.sort(int.compare)
  assert left_for_prerequisite
    == list.map(reached, fn(raw) { raw.id })
    |> list.sort(int.compare)
    as "each of those rows is left out as Prerequisite, and no other row is"
}

/// The expectation reads the quest rows and never the server's accept rule: the walker's
/// expectation module names neither `quest_rule` nor `can_accept`, and it reads the table's
/// rows (`quest2.all`).
pub fn expectation_never_reads_server_accept_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("code_rule")
  let assert Ok(source) = simplifile.read("dev/bots/quest_walk/expect.gleam")
    as "the expectation module is there"
  let code =
    string.split(source, "\n")
    |> list.filter(fn(line) { !string.starts_with(string.trim(line), "//") })
    |> string.join("\n")
  assert !string.contains(code, "can_accept")
    as "the expectation calls no accept rule"
  assert !string.contains(code, "quest_rule")
    as "the expectation imports no quest rule"
  assert !string.contains(code, "character/quest")
    as "the expectation reads no server-side quest module"
  assert string.contains(code, "quest2.all(")
    as "the expectation reads the Quest2 rows"
}

/// A quest whose flags have bit 0 set completes without being accepted (203 rows of the whole
/// table): each one is a turn-in only, so the plan has no accept to refuse, and a giver is not
/// asked of it.
pub fn flag_bit_zero_quest_completes_without_accept_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let flagged =
    quest2.all(client_tables.shared())
    |> list.filter(fn(raw) { int.bitwise_and(raw.flags, 1) != 0 })
    |> list.map(fn(raw) { raw.id })
  assert list.length(flagged) == 203
    as "the table holds 203 rows with flags bit 0"
  let named = by_quest(held: all())
  list.each(flagged, fn(quest) {
    case the_quest(held: named, quest:) {
      Walkable(plan:) -> {
        assert plan.start == expect.TurnsInUntaken
        assert plan.receivers != []
      }
      Unwalkable(reason:, ..) -> {
        assert reason != expect.NoGiver
          as "a quest that completes untaken needs no giver"
        Nil
      }
    }
  })
  let accepted =
    list.filter(dict.values(named), fn(held) {
      case held {
        Walkable(plan:) ->
          !list.contains(flagged, plan.quest_id)
          && plan.start == expect.TurnsInUntaken
        Unwalkable(..) -> False
      }
    })
  assert accepted == [] as "no quest without the flag completes untaken"
}
