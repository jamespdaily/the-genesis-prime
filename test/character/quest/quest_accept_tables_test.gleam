//// The accept check against every quest of the client's Quest2 table.
//// Expected values come from these places.
//// - `0x140552550` (CanAcceptQuest): the checks and what each reads; a row it needs
////   that the tables lack is a load that fails (CLAUDE.md), so no quest may end in a
////   check error.
//// - Each gap names the column that makes it: `Quest2.flags` 0x80000 for a contract,
////   `Quest2.questRepeatPeriodEnum` with a periodic group that draws or limits for a
////   periodic draw, and a Prerequisite row of that type (nested rows followed) for a
////   prerequisite type. A gap is counted for every quest whose own columns reach it,
////   whatever the first check to stop a particular player is. The reputation
////   (`Quest2.factionIdPreq0` to `02`, check 6) and the item (`Quest2.preq_item`, check 7)
////   are rules (`0x140552eb0`, `0x1403ac840`), so no quest answers `NotRead` for either.
////
//// The counts of each verdict are printed for the issue's coverage measure.

import genesis_prime/character/quest/held_objective
import genesis_prime/character/quest/objective
import genesis_prime/character/quest/quest.{
  type Verdict, Acceptable, Asker, NotRead, Refused,
}
import genesis_prime/character/reputation_standing
import genesis_prime/data/table/id.{
  PrerequisiteId, Quest2Id, QuestObjectiveId, TradeskillTierId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/periodic_quest_group
import genesis_prime/data/table/prerequisite as prerequisite_table
import genesis_prime/data/table/quest2.{type Quest2}
import genesis_prime/data/table/quest_objective
import genesis_prime/data/table/tradeskill_material
import genesis_prime/data/table/tradeskill_tier
import genesis_prime/shared/quest/prerequisite.{Factions}
import genesis_prime/shared/quest/quest_row
import gleam/dict
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set
import gleam/string
import shared/quest/prerequisite_support
import support/client_tables
import support/content_support
import support/quest_support
import tools/owned_test
import unitest

const exile = 167

const dominion = 166

/// The verdict for a level 20 character of this faction who holds no item, no standing and no
/// quest, with these checks.
fn verdict_as(
  tables tables: table_store.Tables,
  target target: Quest2,
  faction faction: Int,
  mask mask: Int,
) -> Verdict {
  verdict_holding(
    tables:,
    target:,
    faction:,
    mask:,
    checker: prerequisite.Checker(
      ..prerequisite_support.empty_checker(),
      achievements: Some(dict.new()),
    ),
  )
}

/// The same for a character whose own game object is this checker.
fn verdict_holding(
  tables tables: table_store.Tables,
  target target: Quest2,
  faction faction: Int,
  mask mask: Int,
  checker checker: prerequisite.Checker,
) -> Verdict {
  let asker =
    Asker(
      player: prerequisite_support.player(),
      factions: Factions(current: faction, base: faction),
      log: quest_support.log_of(rows: []),
      standings: reputation_standing.none(),
      checker:,
    )
  let assert Ok(verdict) =
    quest.can_accept(tables:, quest: target, asker:, mask:)
    as {
      "quest "
      <> int.to_string(quest2.id(target).value)
      <> " runs the accept check against the client's tables"
    }
  verdict
}

fn verdict_of(tables: table_store.Tables, target: Quest2) -> Verdict {
  verdict_as(tables:, target:, faction: exile, mask: quest.every_check)
}

/// The codes of the checks `0x140552550` runs before check 12, the prerequisite, in the
/// client's order: a quest an earlier check refuses never reaches it.
const checks_before_the_prerequisite = [11, 2, 14, 4, 5, 10, 3, 8, 9, 6, 7]

/// The mask that asks check 12 alone (bit 10, `0x400`).
const prerequisite_check = 0x400

/// The mask the client's marking of a creature's quests passes (`0x1405a8d40`, `mov edx,
/// 0xffffdfff` at `0x1405a8e26`).
const giver_mask = 0xffff_dfff

fn has_flag(target: Quest2, flag: Int) -> Bool {
  int.bitwise_and(target.flags, flag) != 0
}

pub fn every_quest_runs_the_accept_check_and_counts_its_gaps_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let quests = quest2.all(tables)
  let verdicts =
    list.map(quests, fn(target) { #(target, verdict_of(tables, target)) })
  // Every quest got a verdict: a missing Prerequisite, Episode or periodic group
  // row would have stopped the run above.
  assert list.length(verdicts) == list.length(quests)
  // A quest whose rows the table lacks has no gaps to count: its verdict stops on
  // that row, so `gaps` states the same error. Every other quest has its gaps.
  let #(stated, lacking) =
    list.partition(quests, fn(target) {
      result.is_ok(quest.unread_gaps(tables:, quest: target))
    })
  assert list.length(lacking) == 2
    as "only the two quests naming a Prerequisite row the table lacks"
  let gaps_of = fn(target) {
    let assert Ok(found) = quest.unread_gaps(tables:, quest: target)
    found
  }
  // A gap a check stops on is one the quest's own columns reach.
  list.each(verdicts, fn(pair) {
    let #(target, verdict) = pair
    case verdict {
      NotRead(gap:) -> {
        assert list.contains(gaps_of(target), gap)
          as {
            "quest "
            <> int.to_string(quest2.id(target).value)
            <> ": a gap the check stops on is one its own columns reach"
          }
        Nil
      }
      Acceptable | Refused(..) -> Nil
    }
  })
  // The client's order puts check 7 before 12, 13, 15, 16 and 17: a character that holds no
  // item is refused by check 7 or an earlier check for every quest that names an item, and
  // the codes 6 and 7 are given only to a quest whose columns name a faction or an item.
  let up_to_item = checks_before_the_prerequisite
  list.each(verdicts, fn(pair) {
    let #(target, verdict) = pair
    let id = int.to_string(quest2.id(target).value)
    case target.preq_item != 0, verdict {
      True, Refused(code:) -> {
        assert list.contains(up_to_item, code)
          as {
            "quest " <> id <> " needs an item: refused by check 7 or earlier"
          }
        Nil
      }
      True, _ ->
        panic as { "quest " <> id <> " needs an item and is not refused" }
      False, Refused(code: 7) ->
        panic as { "quest " <> id <> " names no item and is refused by check 7" }
      False, _ -> Nil
    }
    case verdict {
      Refused(code: 6) -> {
        assert target.faction_id_preq0 != 0
          || target.faction_id_preq01 != 0
          || target.faction_id_preq02 != 0
          as { "quest " <> id <> " names no faction and is refused by check 6" }
        Nil
      }
      _ -> Nil
    }
  })
  assert list.any(verdicts, fn(pair) { pair.1 == Refused(code: 7) })
    as "some quest is refused for its item"
  let reached = list.flat_map(stated, gaps_of)
  // The gaps whose columns the table states directly, counted from the table.
  assert list.count(reached, fn(gap) { gap == quest.Contract })
    == list.count(stated, fn(target) { has_flag(target, 0x80000) })
    as "a contract gap for each quest with flags 0x80000"
  let reached_counts =
    list.fold(reached, dict.new(), fn(counts, gap) {
      dict.upsert(counts, quest.describe_gap(gap:), fn(count) {
        case count {
          Some(count) -> count + 1
          None -> 1
        }
      })
    })
  io.println(
    "quests whose own columns reach each gap:\n"
    <> string.join(
      reached_counts
        |> dict.to_list
        |> list.sort(fn(a, b) { int.compare(b.1, a.1) })
        |> list.map(fn(pair) { int.to_string(pair.1) <> "  " <> pair.0 }),
      "\n",
    ),
  )
  // A quest naming a Prerequisite id the table lacks fails the client's evaluator
  // (`0x1404a1ca0`), so no such quest is acceptable: it is refused by check 12 or
  // by an earlier check.
  let dangling =
    list.filter(verdicts, fn(pair) {
      pair.0.prerequisite_id != 0
      && result.is_error(prerequisite_table.get(
        tables:,
        id: PrerequisiteId(pair.0.prerequisite_id),
      ))
    })
  assert list.all(dangling, fn(pair) { pair.1 != Acceptable })
    as "a prerequisite with no row fails"
  io.println(
    int.to_string(list.length(dangling))
    <> " quests name a Prerequisite id with no row",
  )
  let counts =
    list.fold(verdicts, dict.new(), fn(counts, pair) {
      let label = case pair.1 {
        Acceptable -> "acceptable"
        Refused(code:) -> "refused " <> int.to_string(code)
        NotRead(gap:) -> "not read: " <> quest.describe_gap(gap:)
      }
      dict.upsert(counts, label, fn(count) {
        case count {
          Some(count) -> count + 1
          None -> 1
        }
      })
    })
  let lines =
    counts
    |> dict.to_list
    |> list.sort(fn(a, b) { int.compare(b.1, a.1) })
    |> list.map(fn(pair) { int.to_string(pair.1) <> "  " <> pair.0 })
  io.println(
    "quests "
    <> int.to_string(list.length(quests))
    <> ":\n"
    <> string.join(lines, "\n"),
  )
  assert dict.get(counts, "acceptable") != Error(Nil)
    as "some quest is acceptable to a clean level 1 Exile"
  // Type 19 is decided for this character, who holds a checker with no tradeskill tier. Of the
  // 5194 quests 650 sit behind a type 19 condition (`Quest2.prerequisiteId`, nested rows
  // followed); 313 of them passed every check before check 12 and were `NotRead` there; each is
  // now refused with code 12 (the tier 0 the client measures fails every one of the table's
  // comparisons 1 and 4), so the 91 that check 12 refused for another type became 404. No
  // quest changes between accepted and refused: 873 stay acceptable. Type 7 is decided for this
  // character too, who holds no achievement (a view with no entry, so every Achievement measures
  // 0): the 3 quests that were `NotRead` there are now decided, 9022 and 9023 behind Prerequisite
  // 22591 acceptable (it asks for nine achievements not complete) and 9438 behind 22645 refused
  // with code 12. Type 117 is decided too (no public event is ever active): of the 10 quests
  // that reach it, 3 (10115, 10116 and 10117 behind Prerequisite 39049) ask for an active event
  // and are refused with code 12, and 1 more passes every check, so 876 are acceptable and 408
  // refused with code 12. Check 16 is answered from the client's roll at the reset time 0 of a
  // log that was never sent: of the 21 quests that were not read at the draw of their group
  // and passed every check before 16, 14 are offered and 7 are refused with code 16.
  assert dict.get(counts, "acceptable") == Ok(890)
    as "873 quests acceptable before type 7 was read, plus 9022 and 9023, plus 1 that was not read at type 117, plus 14 that the roll offers"
  assert dict.get(counts, "refused 16") == Ok(7)
    as "the 7 quests the roll does not offer"
  assert dict.get(counts, "refused 12") == Ok(408)
    as "91 quests refused by check 12 before plus the 313 that were not read at type 19, plus 9438 that was not read at type 7, plus the 3 refused at type 117"
  assert !list.any(dict.keys(counts), fn(label) {
    string.ends_with(label, "type 19") || string.ends_with(label, "type 7")
  })
    as "no quest is left not read at type 19 or type 7"
  assert !list.any(dict.keys(counts), fn(label) {
    string.contains(label, "draw")
  })
    as "no quest is left not read at the draw of a periodic group"
  Nil
}

/// The mask that asks check 16 alone (bit 14, `0x4000`), and the one that asks 16 and 17.
const periodic_check = 0x4000

const periodic_and_contract = 0xc000

/// The flag of a contract (`Quest2.flags`, check 17).
const contract_flag = 0x80000

const all_offered = 0xffffffff

/// Whether the quest has a period and a weight and its group (`0x1405a7c90`: the one
/// its `periodicQuestGroupId` names, else the lowest id from 1) offers some of its quests
/// or limits how many a character holds, so that its check 16 needs the group's roll.
fn draw_gated(
  tables tables: table_store.Tables,
  target target: Quest2,
) -> Bool {
  case
    target.quest_repeat_period_enum != 0 && target.periodic_quest_weight != 0
  {
    False -> False
    True -> {
      let groups = periodic_quest_group.all(tables)
      let assert Ok(group) = case
        list.find(groups, fn(group) {
          group.id == target.periodic_quest_group_id
        })
      {
        Ok(group) -> Ok(group)
        Error(Nil) -> list.find(groups, fn(group) { group.id >= 1 })
      }
        as "the table holds a group of id 1 or above"
      group.periodic_quests_offered != all_offered
      || group.max_periodic_quests_allowed != all_offered
    }
  }
}

pub fn every_draw_gated_quest_answers_acceptable_or_refused_16_for_a_character_who_passes_the_checks_before_16_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let gated =
    list.filter(quest2.all(tables), fn(target) { draw_gated(tables:, target:) })
  assert list.length(gated) == 189
    as "189 quests of the shipped table have a period and a weight in a group that draws or limits"
  list.each(gated, fn(target) {
    let id = int.to_string(quest2.id(target).value)
    let verdict =
      verdict_as(tables:, target:, faction: exile, mask: periodic_check)
    assert verdict == Acceptable || verdict == Refused(code: 16)
      as {
        "quest "
        <> id
        <> ": check 16 answers from the group's roll, never as not read"
      }
    let assert Ok(gaps) = quest.unread_gaps(tables:, quest: target)
      as { "quest " <> id <> " has its group row" }
    assert !list.any(gaps, fn(gap) {
      string.contains(quest.describe_gap(gap:), "draw")
    })
      as { "quest " <> id <> " reaches no gap at a periodic draw" }
  })
}

pub fn the_36_contract_quests_of_the_draw_groups_stay_not_read_as_contracts_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let contracts =
    list.filter(quest2.all(tables), fn(target) {
      draw_gated(tables:, target:) && has_flag(target, contract_flag)
    })
  assert list.length(contracts) == 36
    as "36 of the draw-gated quests carry flags 0x80000"
  list.each(contracts, fn(target) {
    let id = int.to_string(quest2.id(target).value)
    assert verdict_as(tables:, target:, faction: exile, mask: contract_check)
      == NotRead(gap: quest.Contract)
      as { "quest " <> id <> ": check 17 is the contracts manager, not read" }
    let both =
      verdict_as(tables:, target:, faction: exile, mask: periodic_and_contract)
    assert both == NotRead(gap: quest.Contract) || both == Refused(code: 16)
      as {
        "quest "
        <> id
        <> ": check 16 refuses it or passes it on to the contract, never a draw"
      }
    let assert Ok(gaps) = quest.unread_gaps(tables:, quest: target)
      as "the contract quests name every row they read"
    assert list.contains(gaps, quest.Contract)
      && !list.any(gaps, fn(gap) {
        string.contains(quest.describe_gap(gap:), "draw")
      })
      as { "quest " <> id <> " reaches the contract and no draw" }
  })
}

/// The mask that asks check 17 alone (bit 15, `0x8000`).
const contract_check = 0x8000

/// `0x1403ac840` adds the supply satchel's count of an Item2 only when it is a TradeskillMaterial
/// row's item (mask & 0x42 of `0x140552550` is set). So a character who holds no item in the
/// bags is refused by check 7 for each of these quests whatever the satchel holds, as no
/// prerequisite item is a material: 165 Quest2 rows name a prerequisite item, 151 distinct Item2
/// ids.
pub fn no_prerequisite_item_is_a_tradeskill_material_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // TradeskillMaterial is a table no rule of the server reads, so it is in `every_table` only.
  let tables = client_tables.every_table()
  let needing =
    list.filter(quest2.all(tables), fn(target) { target.preq_item != 0 })
  assert list.length(needing) == 165
    as "165 Quest2 rows name a prerequisite item"
  let items =
    needing
    |> list.map(fn(target) { target.preq_item })
    |> list.unique
  assert list.length(items) == 151 as "they name 151 distinct Item2 ids"
  let material_items =
    list.flat_map(tradeskill_material.all(tables), fn(row) {
      [
        tradeskill_material.item2_id(row).value,
        tradeskill_material.item2_id_stat_revolution(row).value,
      ]
    })
  list.each(items, fn(item) {
    assert !list.contains(material_items, item)
      as {
        "Item2 "
        <> int.to_string(item)
        <> " is a TradeskillMaterial item, which the supply satchel would count"
      }
    Nil
  })
  // With the satchel left out and no item held, check 7 alone refuses each of the 165 quests.
  list.each(needing, fn(target) {
    assert verdict_as(tables:, target:, faction: exile, mask: 0x20)
      == Refused(code: 7)
      as {
        "quest "
        <> int.to_string(quest2.id(target).value)
        <> " with no item held is refused by check 7"
      }
    Nil
  })
}

/// Quest2 names a faction in 5 rows (`0x140552eb0`): 1866 (faction 438, level 6, comparison 0),
/// 3243 (648, level 5, comparison 1) and 3721, 3724 and 3725 (609, level 6, comparison 0). A
/// character with no standing reads the Faction2Relationship level: 1207 gives an Exile 10 toward
/// 438 and 1014 gives a Dominion 0; 1295 gives 5 toward 648 for both (their parent 165); 1839 gives
/// an Exile 0 and 1231 gives a Dominion 5 toward 609.
pub fn the_five_reputation_quests_answer_as_the_client_with_no_standing_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let naming =
    list.filter(quest2.all(tables), fn(target) {
      target.faction_id_preq0 != 0
      || target.faction_id_preq01 != 0
      || target.faction_id_preq02 != 0
    })
  assert list.map(naming, fn(target) { quest2.id(target).value })
    |> list.sort(int.compare)
    == [1866, 3243, 3721, 3724, 3725]
    as "exactly 5 Quest2 rows name a faction"
  let checked = fn(quest_id, faction) {
    let assert Ok(target) = quest2.get(tables:, id: Quest2Id(quest_id))
      as "the quest has a row"
    verdict_as(tables:, target:, faction:, mask: 0x10)
  }
  assert checked(1866, exile) == Acceptable
  assert checked(1866, dominion) == Refused(code: 6)
    as "a Dominion with no standing reads relationship 1014: level 0, below 6"
  assert checked(3243, exile) == Acceptable
  assert checked(3243, dominion) == Acceptable
  list.each([3721, 3724, 3725], fn(quest_id) {
    assert checked(quest_id, exile) == Refused(code: 6)
    assert checked(quest_id, dominion) == Refused(code: 6)
  })
}

/// The ids of the quests whose Prerequisite, with every row it nests (type 11, whose
/// objectId is the nested row), holds a condition of this type, read from the raw rows.
fn quests_behind(
  tables tables: table_store.Tables,
  type_id type_id: Int,
) -> List(Int) {
  quest2.all(tables)
  |> list.filter(fn(target) {
    prerequisite_support.reaches(
      tables:,
      type_id:,
      row_id: target.prerequisite_id,
    )
  })
  |> list.map(fn(target) { quest2.id(target).value })
  |> list.sort(int.compare)
}

pub fn the_one_quest_behind_a_title_check_is_10510_and_each_store_text_objective_is_decided_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  assert quests_behind(tables:, type_id: 288) == [10_510]
    as "Prerequisite.prerequisiteTypeId.288: the table's one condition of the type (row 43305, title 400) is nested in 43306, which only Quest2 10510 names"
  list.each(quest2.all(tables), fn(target) {
    // The two quests that name a Prerequisite row the table lacks state no gaps.
    case quest.unread_gaps(tables:, quest: target) {
      Ok(found) -> {
        assert !list.contains(
          found,
          quest.PrerequisiteType(prerequisite_type: 288),
        )
          as "type 288 is read, so no quest names it as a gap"
        Nil
      }
      Error(quest.PrerequisiteNotLoaded(..)) -> Nil
      Error(quest.NoEpisodeRow(..)) | Error(quest.NoPeriodicGroupRow(..)) ->
        panic as "only a prerequisite row the table lacks stops the gaps"
    }
  })
  let held = content_support.objective_ids(table: held_objective.table)
  // Each case: QuestObjective id, its quest, its script, whether the migrated database
  // holds it, and why. The ids are the five whose text names the In-Game Store
  // (`client_files.py text` 745285, 753381, 753384, 753435 and 753437), with flags 64,
  // 96, 40, 40 and 96 (`table_rows -- QuestObjective 21267 21371 21372 21374 21375`).
  let purchase = "a purchase the server has no store for"
  let opening =
    "opening the store is not a purchase: a creature's row links it, so a use of that creature counts it"
  let cases = [
    #(21_267, 10_510, objective.StandInWithQuest, True, purchase),
    #(
      21_371,
      10_540,
      objective.Optional,
      False,
      "an optional purchase: its flag leaves it open",
    ),
    #(
      21_375,
      10_541,
      objective.Optional,
      False,
      "an optional purchase: its flag leaves it open",
    ),
    #(21_372, 10_540, objective.UsedByCreature, False, opening),
    #(21_374, 10_541, objective.UsedByCreature, False, opening),
  ]
  list.each(cases, fn(case_) {
    let #(objective_id, quest_id, script, is_held, reason) = case_
    let assert Ok(target) = quest_row.quest_of(tables:, id: quest_id)
      as "the quest is a row of the table"
    let assert Ok(#(index, found)) =
      list.index_map(target.objectives, fn(found, index) { #(index, found) })
      |> list.find(fn(pair) { { pair.1 }.objective_id == objective_id })
      as "the quest names the objective"
    assert objective.script_of(
        tables:,
        quest_id:,
        index:,
        objective: found,
        arrival_objectives: set.new(),
        scripts: objective.no_rows(),
      )
      == script
      as reason
    assert set.contains(held, objective_id) == is_held as reason
  })
}

/// The Quest2 row of each id.
fn quest_rows(
  tables tables: table_store.Tables,
  ids ids: List(Int),
) -> List(Quest2) {
  list.map(ids, fn(quest_id) {
    let assert Ok(target) = quest2.get(tables:, id: Quest2Id(quest_id))
      as "the quest has a row"
    target
  })
}

/// Whether one of the quest's six objective slots names a QuestObjective row of this type.
fn has_objective_of_type(
  tables tables: table_store.Tables,
  target target: Quest2,
  type_ type_: Int,
) -> Bool {
  [
    target.objective0,
    target.objective01,
    target.objective02,
    target.objective03,
    target.objective04,
    target.objective05,
  ]
  |> list.any(fn(objective_id) {
    case quest_objective.get(tables:, id: QuestObjectiveId(objective_id)) {
      Ok(row) -> row.type_ == type_
      Error(Nil) -> False
    }
  })
}

/// Prerequisite type 19 stands behind 650 quests, every one by a row of its own (none by a nested
/// row): for a character whose checker holds no tradeskill tier, the tier the client measures is
/// 0, which fails every one of the table's conditions in these rows (comparisons 1 and 4 against a
/// tier of 1 or more; no quest's row holds comparison 5), so the quest is refused with code 12
/// unless an earlier check refused it. 260 quests have a QuestObjective of type 31 and 257 of them
/// are among the 650.
pub fn every_quest_behind_a_tradeskill_tier_is_refused_for_a_character_with_no_tradeskill_state_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let behind = quest_rows(tables:, ids: quests_behind(tables:, type_id: 19))
  assert list.length(behind) == 650
    as "650 quests have a type 19 condition in their Prerequisite row"
  list.each([quest.every_check, giver_mask], fn(mask) {
    let refusals =
      list.map(behind, fn(target) {
        let id = int.to_string(quest2.id(target).value)
        case verdict_as(tables:, target:, faction: exile, mask:) {
          Refused(code: 12) -> 12
          Refused(code:) -> {
            assert list.contains(checks_before_the_prerequisite, code)
              as {
                "quest "
                <> id
                <> " is refused by check "
                <> int.to_string(code)
                <> ", which does not come before check 12"
              }
            code
          }
          Acceptable ->
            panic as {
              "quest " <> id <> " behind a tradeskill tier is acceptable"
            }
          NotRead(gap:) ->
            panic as {
              "quest " <> id <> " is not read: " <> quest.describe_gap(gap:)
            }
        }
      })
    assert list.count(refusals, fn(code) { code == 12 }) == 313
      as "313 of the 650 pass every check before check 12 and are refused there"
  })
  let type_31 =
    list.filter(behind, fn(target) {
      has_objective_of_type(tables:, target:, type_: 31)
    })
  assert list.length(type_31) == 257
    as "257 of the 260 quests with a QuestObjective of type 31 are among the 650"
  list.each(type_31, fn(target) {
    assert case verdict_of(tables, target) {
      Refused(..) -> True
      Acceptable | NotRead(..) -> False
    }
      as {
        "quest "
        <> int.to_string(quest2.id(target).value)
        <> " with a type 31 objective is refused"
      }
  })
  list.each(behind, fn(target) {
    let assert Ok(found) = quest.unread_gaps(tables:, quest: target)
      as "the quest's Prerequisite row is in the table"
    assert !list.contains(found, quest.PrerequisiteType(prerequisite_type: 19))
      as {
        "quest "
        <> int.to_string(quest2.id(target).value)
        <> ": type 19 is read, so it is no gap"
      }
  })
}

/// `0x14049f0f0` compares the tier the player holds in the row's tradeskill with the row's tier
/// by the condition's comparison. The condition of a quest's row passes when the checker holds
/// exactly the row's tier in the row's tradeskill (comparisons 1 and 4, the two the quests'
/// rows use): the first condition is held, which is enough for the 24 quests whose row takes any
/// one of two conditions. Check 12 alone is asked (bit 10), so no other check stands in for it.
pub fn a_character_holding_the_tier_each_quest_names_is_not_refused_by_check_12_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let behind = quest_rows(tables:, ids: quests_behind(tables:, type_id: 19))
  list.each(behind, fn(target) {
    let id = int.to_string(quest2.id(target).value)
    let assert Ok(row) =
      prerequisite_table.get(
        tables:,
        id: PrerequisiteId(target.prerequisite_id),
      )
      as "the quest's Prerequisite row is in the table"
    let assert [#(_, _, tier_id, _), ..] =
      list.filter(prerequisite.kept_conditions(row:), fn(condition) {
        condition.0 == 19
      })
      as { "quest " <> id <> " holds a type 19 condition in its own row" }
    let assert Ok(tier) =
      tradeskill_tier.get(tables:, id: TradeskillTierId(tier_id))
      as { "quest " <> id <> " names a TradeskillTier row the table holds" }
    assert verdict_as(
        tables:,
        target:,
        faction: exile,
        mask: prerequisite_check,
      )
      == Refused(code: 12)
      as { "quest " <> id <> ": a checker with no tier fails check 12" }
    assert verdict_holding(
        tables:,
        target:,
        faction: exile,
        mask: prerequisite_check,
        checker: prerequisite_support.taught_checker(tiers: [
          #(tier.trade_skill_id, tier.tier),
        ]),
      )
      == Acceptable
      as {
        "quest "
        <> id
        <> ": a checker holding tier "
        <> int.to_string(tier.tier)
        <> " of tradeskill "
        <> int.to_string(tier.trade_skill_id)
        <> " passes check 12"
      }
  })
}
