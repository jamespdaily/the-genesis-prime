//// The contracts' accept over whole tables: the committed rows (CI) and the client's own
//// tables (a machine that has them; the tests skip where `client_tables` is not present).
//// Expected values come from these places.
//// - `ContractCanAccept` (`0x14048a2b0`): a quest that joins a group of contract type 0 or
////   quality 0 (group 1, which a quest with group 0 joins: `0x1405a7c90`) is refused; a
////   contract is acceptable only when the roll offers it (`periodic_offers.offered_in_group`,
////   the roll check 16 already uses); a Good one only when it is the 0x252 word of its type
////   (`good_contract.good_contracts`).
//// - CanAcceptQuest check 17 answers with code 17 (inline in CanAcceptQuest `0x140552550`).

import genesis_prime/character/quest/quest.{Acceptable, Refused, SendState}
import genesis_prime/character/quest/quest_log
import genesis_prime/character/reward/good_contract
import genesis_prime/data/table/id
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2.{type Quest2}
import genesis_prime/shared/quest/periodic_offers
import gleam/bool
import gleam/int
import gleam/list
import gleam/string
import support/character_tables
import support/client_tables
import support/contract_accept_support as support
import support/fixture_tables
import tools/owned_test

const contract_flag = 0x80000

/// The groups of the Excellent and Superb contracts, PvP then PvE.
const roll_groups = [50, 51, 53, 54]

/// The Good groups, PvP then PvE.
const good_groups = [49, 52]

const days_checked = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]

fn all_contracts(tables tables: table_store.Tables) -> List(Quest2) {
  list.filter(quest2.all(tables), fn(target) {
    int.bitwise_and(target.flags, contract_flag) != 0
  })
}

fn contracts_of(
  tables tables: table_store.Tables,
  groups groups: List(Int),
) -> List(Quest2) {
  list.filter(all_contracts(tables:), fn(target) {
    list.contains(groups, target.periodic_quest_group_id)
  })
}

fn id_of(target: Quest2) -> Int {
  quest2.id(target).value
}

/// The reset time the asker of this day is told.
fn reset_of(tables tables: table_store.Tables, days days: Int) -> Int {
  quest_log.told_reset(log: support.asker(tables:, holding: [], days:).log)
}

/// Every verdict of the groups' contracts over the days, for a character who holds
/// nothing: each is acceptable exactly when `wanted` says, else refused with 17. Gives the
/// numbers of the contracts it read, the acceptable ones and the refused ones.
fn answers_over_days(
  tables tables: table_store.Tables,
  groups groups: List(Int),
  wanted wanted: fn(Quest2, Int) -> Bool,
) -> #(Int, Int, Int) {
  let contracts = contracts_of(tables:, groups:)
  let results =
    list.flat_map(days_checked, fn(days) {
      let reset_time = reset_of(tables:, days:)
      list.map(contracts, fn(target) {
        let verdict =
          support.verdict(tables:, quest: id_of(target), holding: [], days:)
        let expected = case wanted(target, reset_time) {
          True -> Acceptable
          False -> Refused(code: 17)
        }
        assert verdict == expected
          as {
            "quest "
            <> int.to_string(id_of(target))
            <> " on day "
            <> int.to_string(days)
            <> " of group "
            <> int.to_string(target.periodic_quest_group_id)
          }
        verdict
      })
    })
  #(
    list.length(contracts),
    list.count(results, fn(verdict) { verdict == Acceptable }),
    list.count(results, fn(verdict) { verdict == Refused(code: 17) }),
  )
}

fn offered(
  tables tables: table_store.Tables,
  target target: Quest2,
  reset_time reset_time: Int,
) -> Bool {
  list.contains(
    periodic_offers.offered_in_group(
      tree: periodic_offers.tree(tables:),
      group: target.periodic_quest_group_id,
      reset_time:,
    ),
    id_of(target),
  )
}

fn is_good(
  tables tables: table_store.Tables,
  target target: Quest2,
  reset_time reset_time: Int,
) -> Bool {
  let good = good_contract.good_contracts(tables:, reset_time:)
  id_of(target) == good.pvp_quest_id || id_of(target) == good.pve_quest_id
}

pub fn the_four_ungrouped_contracts_are_refused_with_17_for_every_player_test() -> Nil {
  use <- owned_test.run(60_000)
  // The committed rows hold none of the four (Quest2 10514 to 10517, group 0), so the
  // contract 9884 moved to group 0 stands in: group 0 names no group, a quest with it
  // joins group 1, whose contract type and quality are 0, and the client refuses it.
  use tables <- fixture_tables.changes(edits: [
    support.into_group(quest: 9884, group: 0),
    ..support.full_set()
  ])
  list.each([[], [9910], [9910, 9929, 9936, 9937]], fn(holding) {
    list.each(days_checked, fn(days) {
      assert support.verdict(
          tables:,
          quest: 9884,
          holding: support.held(quests: holding),
          days:,
        )
        == Refused(code: 17)
        as "a contract of group 0 is refused with 17 on every day, holding any contracts"
    })
  })
  use <- bool.guard(when: !client_tables.present(), return: Nil)
  let real = client_tables.shared()
  let ungrouped = [10_514, 10_515, 10_516, 10_517]
  list.each(ungrouped, fn(quest_id) {
    let assert Ok(target) = quest2.get(tables: real, id: id.Quest2Id(quest_id))
      as "the client's tables hold the quest"
    assert target.periodic_quest_group_id == 0
      && int.bitwise_and(target.flags, contract_flag) != 0
      as "it is a contract of group 0"
    list.each(days_checked, fn(days) {
      assert support.verdict(tables: real, quest: quest_id, holding: [], days:)
        == Refused(code: 17)
        as {
          "quest " <> int.to_string(quest_id) <> " is refused with 17 every day"
        }
    })
  })
}

pub fn an_excellent_or_superb_contract_is_acceptable_only_when_the_roll_offers_it_test() -> Nil {
  use <- owned_test.run(60_000)
  // The committed rows: the three Excellent and Superb groups of the fixture.
  let wanted = fn(tables) {
    fn(target, reset_time) { offered(tables:, target:, reset_time:) }
  }
  let #(read, acceptable, refused) =
    answers_over_days(
      tables: character_tables.shared(),
      groups: roll_groups,
      wanted: wanted(character_tables.shared()),
    )
  assert read > 0 as "the committed rows hold contracts of the four groups"
  assert acceptable > 0 && refused > 0
    as "the days give both answers, so the check is not read as one"
  use <- bool.guard(when: !client_tables.present(), return: Nil)
  let real = client_tables.shared()
  let #(read, acceptable, refused) =
    answers_over_days(tables: real, groups: roll_groups, wanted: wanted(real))
  assert read == 37
    as "the client's tables hold 37 contracts in groups 50, 51, 53 and 54"
  assert acceptable > 0 && refused > 0
    as "the days give both answers on the client's tables"
}

pub fn the_rows_of_the_good_groups_are_acceptable_only_for_the_days_0x252_id_test() -> Nil {
  use <- owned_test.run(60_000)
  let wanted = fn(tables) {
    fn(target, reset_time) {
      is_good(tables:, target:, reset_time:)
      && offered(tables:, target:, reset_time:)
    }
  }
  let fixture = character_tables.shared()
  let #(read, acceptable, refused) =
    answers_over_days(
      tables: fixture,
      groups: good_groups,
      wanted: wanted(fixture),
    )
  assert read > 0 as "the committed rows hold contracts of groups 49 and 52"
  assert acceptable > 0 && refused > 0
    as "the days give both answers: one Good contract a day and the others refused"
  assert acceptable <= list.length(days_checked) * 2
    as "no more than one Good contract of each type is acceptable a day"
  use <- bool.guard(when: !client_tables.present(), return: Nil)
  let real = client_tables.shared()
  let #(read, acceptable, refused) =
    answers_over_days(tables: real, groups: good_groups, wanted: wanted(real))
  assert read > 0 as "the client's tables hold contracts of groups 49 and 52"
  assert acceptable > 0 && refused > 0
    as "the days give both answers on the client's tables"
  assert acceptable <= list.length(days_checked) * 2
    as "no more than one Good contract of each type is acceptable a day"
}

/// Each contract's accept over the days, at the dispenser: an acceptable one answers with
/// state 1, any other is refused with 16 (the roll) or 17 (the manager) and answers nothing. The number of contracts
/// and of those the character may accept.
fn accepts_over_days(tables tables: table_store.Tables) -> #(Int, Int) {
  let contracts = all_contracts(tables:)
  let accepts =
    list.flat_map(days_checked, fn(days) {
      list.map(contracts, fn(target) {
        let quest_id = id_of(target)
        let verdict =
          support.verdict(tables:, quest: quest_id, holding: [], days:)
        assert verdict == Acceptable || verdict == Refused(code: 17)
          as {
            "quest "
            <> int.to_string(quest_id)
            <> " is acceptable or refused with 17 by check 17"
          }
        let taken =
          support.accepting(
            asker: support.asker(tables:, holding: [], days:),
            quest: quest_id,
            facts: support.dispenser_at(gap: 1.0),
            tables:,
          )
        case taken.effects {
          [SendState(quest_id: sent, state: 1, objective_id: 0)] -> {
            assert sent == quest_id as "the state is told of the quest"
            assert verdict == Acceptable
              as "only a contract the checks accept is started"
            True
          }
          [quest.Log(text:, ..)] -> {
            assert string.contains(text, "refuses with code 16")
              || string.contains(text, "refuses with code 17")
              as { "a refusal names code 16 or 17: " <> text }
            assert verdict != Acceptable
              || string.contains(text, "refuses with code 16")
              as {
                "a contract the manager lists is refused only by the roll: "
                <> text
              }
            False
          }
          _ -> {
            panic as "an accept answers with state 1 or one log line"
          }
        }
      })
    })
  #(list.length(contracts), list.count(accepts, fn(accepted) { accepted }))
}

pub fn accepting_each_of_the_55_contracts_gives_a_state_or_a_named_refusal_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(read, accepted) = accepts_over_days(tables: character_tables.shared())
  assert read > 0 as "the committed rows hold contracts"
  assert accepted > 0 as "some contract of the committed rows is accepted"
  use <- bool.guard(when: !client_tables.present(), return: Nil)
  let #(read, accepted) = accepts_over_days(tables: client_tables.shared())
  assert read == 55 as "the client's tables hold 55 contracts"
  assert accepted > 0 as "some of the 55 are accepted"
}
