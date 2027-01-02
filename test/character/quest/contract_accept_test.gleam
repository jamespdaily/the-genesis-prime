//// A contract accepted from the contracts manager (`genesis_prime/character/quest/quest`
//// check 17 and the source of an accept, `genesis_prime/shared/quest/contract_accept`).
//// Expected values come from these places, and never from the helpers that build the input.
//// - `ContractCanAccept` (`0x14048a2b0`): a contract whose group has contract type 0 or
////   quality 0 is refused; a quest with no group row is refused; a group offers a contract
////   only when the roll has it among its offers (accepted plus done under
////   `maxPeriodicQuestsAllowed`); a Good contract (quality 1) is acceptable only when its id
////   is the 0x252 word of its type; the contracts of the type the log holds in its active
////   list (Quest2 flags 0x80000, a group of that type) must number less than reward property
////   37, a Good contract the character holds taking no slot. CanAcceptQuest check 17 answers
////   with code 17 (inline in CanAcceptQuest `0x140552550`).
//// - `Contract:Accept` (`0x1406a3760`, the Lua the Contracts window calls): it tests that a
////   unit of kind 85 (the dispenser) is near (range 6.0), then `CanAcceptQuest`, and sends
////   0x365 for a quest in state 4 and 0x35B (location 300, bag index 0xFFFFFFFF) for any other.
//// - `0x1405fc680` and CanAcceptQuest check 15: the log limit (GameFormula 655, 40) counts
////   the quests of the active list whose flags lack 0x80000.
//// - `CanAbandonQuest` (`0x140552930`): flags 0x4000 forbid an abandon; no contract has them.
//// - The committed rows are edited by `contract_accept_support.full_set`: the roll offers
////   every contract of the Excellent and Superb groups, so a refusal is the slots'.
//// - Marked guesses of the server: the slot limit is reward property 37 (4 at the Hybrid
////   tier 1 the server sends) and a held Good contract takes no slot; the client's code says
////   so and the server is fairly sure, but no live run has confirmed it.

import character/quest/quest_turn_in_support as turn_in_support
import character/world_entry_support
import genesis_prime/character/quest/objective
import genesis_prime/character/quest/quest.{Acceptable, Refused, SendState}
import genesis_prime/character/quest/quest_advance
import genesis_prime/character/quest/quest_log
import genesis_prime/character/reward/contract_track
import genesis_prime/character/reward/good_contract
import genesis_prime/data/message/quest_active.{QuestActive}
import genesis_prime/data/message/quest_log as quest_message
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{GameFormulaId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import genesis_prime/platform/store/store.{
  type QuestRow, HeldRewardTrack, RewardTrackPoints,
}
import genesis_prime/shared/item/reward_property
import genesis_prime/shared/quest/objective_advance.{Advance}
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import support/character_tables
import support/client_tables
import support/contract_accept_support as support
import support/facts_support
import support/fixture_tables
import support/planted_table.{Integer}
import support/quest_support
import tools/owned_test

/// The contract the tests accept: PvE Excellent, group 53.
const candidate = 9894

/// A contract with one objective of type 5 (Scripted), which the accept reads whole.
const scripted = 9886

fn refused_17(
  tables tables: table_store.Tables,
  quest quest_id: Int,
  holding quests: List(Int),
) -> Bool {
  support.verdict(
    tables:,
    quest: quest_id,
    holding: support.held(quests:),
    days: 0,
  )
  == Refused(code: 17)
}

fn acceptable(
  tables tables: table_store.Tables,
  quest quest_id: Int,
  holding quests: List(Int),
) -> Bool {
  support.verdict(
    tables:,
    quest: quest_id,
    holding: support.held(quests:),
    days: 0,
  )
  == Acceptable
}

pub fn a_contract_is_refused_with_17_when_the_held_contracts_of_its_type_fill_the_slots_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- fixture_tables.changes(edits: support.full_set())
  assert acceptable(tables:, quest: candidate, holding: [])
    as "no contract held: 0 is under the 4 slots"
  assert acceptable(tables:, quest: candidate, holding: [9910, 9929, 9936])
    as "three held: 3 is under 4"
  assert refused_17(tables:, quest: candidate, holding: [
    9910,
    9929,
    9936,
    9937,
  ])
    as "four held of the type reach the 4 slots: check 17 refuses with code 17"
  assert refused_17(tables:, quest: 9910, holding: [9929, 9936, 9937, 9947])
    as "the same for a Superb contract, whatever its own group holds"
}

pub fn a_held_good_contract_takes_no_slot_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- fixture_tables.changes(edits: support.full_set())
  // 9880 is a PvE Good contract: with three others held the type holds 4, which reaches the
  // 4 slots, but the Good one is not counted (`0x14048a2b0` takes the Good group's accepted
  // count off when the slots are reached).
  assert acceptable(tables:, quest: candidate, holding: [
    9880,
    9910,
    9929,
    9936,
  ])
    as "three that take a slot and a Good one that takes none leave a slot"
  assert refused_17(tables:, quest: candidate, holding: [
    9880,
    9910,
    9929,
    9936,
    9937,
  ])
    as "four that take a slot fill them whether or not a Good one is held"
  assert refused_17(tables:, quest: candidate, holding: [
    9880,
    9881,
    9910,
    9929,
    9936,
    9937,
  ])
    as "two Good ones are both taken off"
}

pub fn held_pvp_contracts_do_not_fill_pve_slots_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- fixture_tables.changes(edits: support.full_set())
  let four_pvp = [9886, 9887, 9888, 9889]
  assert acceptable(tables:, quest: candidate, holding: four_pvp)
    as "four PvP contracts held leave the PvE slots free"
  assert refused_17(tables:, quest: 9896, holding: four_pvp)
    as "and fill the PvP slots"
  assert refused_17(tables:, quest: candidate, holding: [
    9886,
    9887,
    9910,
    9929,
    9936,
    9937,
  ])
    as "a mix counts each type apart: four PvE refuse a PvE contract"
}

pub fn the_slot_limit_is_the_value_the_server_sends_for_property_37_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let sent =
    reward_property.premium_values(
      tables:,
      system: reward_property.hybrid_system,
      tier: reward_property.signature_tier,
    )
    |> list.filter(fn(value) { value.property_id == 37 })
    |> list.map(fn(value) { value.value })
  assert sent == [4]
    as "RewardPropertyPremiumModifier 226 (property 37, Hybrid tier 1) is 4, the value 0x92C sends"
  assert reward_property.contract_slots(
      tables:,
      system: reward_property.hybrid_system,
      tier: 0,
    )
    == 3
    as "row 225 (tier 0) is 3"
  assert reward_property.contract_slots(
      tables:,
      system: reward_property.hybrid_system,
      tier: reward_property.signature_tier,
    )
    == 4
    as "row 226 (tier 1) is 4"
  // A table whose row 226 holds 5 gives 5 slots, so the limit is the value sent and no number
  // of the rule's own.
  use five <- fixture_tables.changes(edits: [
    #("RewardPropertyPremiumModifier", 226, [
      #("modifierValueInt", Integer(5)),
    ]),
    ..support.full_set()
  ])
  assert acceptable(tables: five, quest: candidate, holding: [
    9910,
    9929,
    9936,
    9937,
  ])
    as "four held are under 5 slots"
  assert refused_17(tables: five, quest: candidate, holding: [
    9910,
    9929,
    9936,
    9937,
    9947,
  ])
    as "five held reach the 5 slots"
}

fn rows_of(taken taken: quest.Taken) -> List(QuestRow) {
  quest_log.rows(log: taken.log, now_ms: 0)
}

pub fn a_contract_accept_needs_a_dispenser_in_reach_and_a_retry_needs_none_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- fixture_tables.changes(edits: support.full_set())
  let asker = support.asker(tables:, holding: [], days: 0)
  // The accept: `Contract:Accept` tests for a unit of kind 85 within 6.0 first.
  let near =
    support.accepting(
      asker:,
      quest: scripted,
      facts: support.dispenser_at(gap: 6.0),
      tables:,
    )
  assert near.effects
    == [SendState(quest_id: scripted, state: 1, objective_id: 0)]
    as "the dispenser at 6.0, the range the client's test includes, takes the accept"
  let far =
    support.accepting(
      asker:,
      quest: scripted,
      facts: support.dispenser_at(gap: 6.01),
      tables:,
    )
  assert set.to_list(far.logged) == ["no source"]
    as "beyond 6.0 no dispenser is in reach"
  assert quest_log.stored_state(log: far.log, quest_id: scripted) == 0
    as "a refused accept leaves the log as it was"
  let alone =
    support.accepting(
      asker:,
      quest: scripted,
      facts: facts_support.none(),
      tables:,
    )
  assert set.to_list(alone.logged) == ["no source"]
    as "no unit at all: a contract has no giver, no communicator call and no item"
  // A retry carries no place, so the giver and the item of a plain quest start it; a
  // contract's only sender is `Contract:Accept`, which tests the dispenser first.
  let botched =
    support.asker(
      tables:,
      holding: [quest_support.known(quest_id: scripted, state: 4)],
      days: 0,
    )
  let retried =
    support.retrying(
      asker: botched,
      quest: scripted,
      facts: support.dispenser_at(gap: 1.0),
      tables:,
    )
  assert retried.effects
    == [SendState(quest_id: scripted, state: 1, objective_id: 0)]
    as "a retry with the dispenser in reach needs no giver and no item"
  let unreached =
    support.retrying(
      asker: botched,
      quest: scripted,
      facts: facts_support.none(),
      tables:,
    )
  assert set.to_list(unreached.logged) == ["no source"]
    as "a retry with no dispenser near is not one the client sends"
}

pub fn a_botched_contract_is_retried_through_the_same_checks_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- fixture_tables.changes(edits: support.full_set())
  let botched = [quest_support.known(quest_id: candidate, state: 4)]
  let retried = fn(holding) {
    support.retrying(
      asker: support.asker(tables:, holding:, days: 0),
      quest: candidate,
      facts: support.dispenser_at(gap: 1.0),
      tables:,
    )
  }
  assert retried(botched).effects
    == [SendState(quest_id: candidate, state: 1, objective_id: 0)]
    as "a botched contract with a free slot starts again"
  assert quest_log.stored_state(log: retried(botched).log, quest_id: candidate)
    == 1
    as "and is held accepted"
  let full = list.append(botched, support.held([9910, 9929, 9936, 9937]))
  assert set.to_list(retried(full).logged) == ["refused 17"]
    as "CanAcceptQuest runs first: with the slots full the retry is refused with code 17"
  assert quest_log.stored_state(log: retried(full).log, quest_id: candidate)
    == 4
    as "and the contract stays botched"
  // A botched contract takes no slot: three held and one botched leave a slot.
  assert retried(list.append(botched, support.held([9910, 9929, 9936]))).effects
    == [SendState(quest_id: candidate, state: 1, objective_id: 0)]
    as "a botched contract is not in the active list, so it fills no slot"
}

pub fn accepting_a_contract_stores_state_1_and_answers_with_0x35c_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- fixture_tables.changes(edits: support.full_set())
  let taken =
    support.accepting(
      asker: support.asker(tables:, holding: [], days: 0),
      quest: scripted,
      facts: support.dispenser_at(gap: 1.0),
      tables:,
    )
  assert taken.effects
    == [SendState(quest_id: scripted, state: 1, objective_id: 0)]
    as "0x35C names the contract, state 1 and no objective"
  assert quest_log.stored_state(log: taken.log, quest_id: scripted) == 1
    as "the log holds the contract accepted"
  let assert [row] = rows_of(taken:)
  let assert Some(active) = quest_support.active_of(row:)
  assert quest_support.state_of(row) == 1
  assert active.progress
    == list.repeat(0, quest_support.objective_count(quest_id: scripted))
    as "no objective is done"
}

pub fn a_held_contract_is_in_the_active_list_of_the_login_0x35f_after_a_relogin_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let taken =
    support.accepting(
      asker: support.asker(tables:, holding: [], days: 0),
      quest: scripted,
      facts: support.dispenser_at(gap: 1.0),
      tables:,
    )
  // The rows the store saves are the rows the next entry loads.
  let character =
    world_entry_support.character(class: 2, faction: 166, level: 1)
  let #(effects, _, _) =
    world_entry_support.entry_at_played(
      tables:,
      character:,
      items: world_entry_support.novice_items(character:),
      quests: rows_of(taken:),
      now: world_entry_support.now(),
    )
  let frames = world_entry_support.frames_of(effects:)
  let frame =
    world_entry_support.only_frame(
      frames:,
      message_id: quest_message.message_id,
    )
  let assert Ok(message) = quest_message.decode(frame.body) as "0x35F decodes"
  let assert [QuestActive(quest_id:, state:, ..)] = message.active
    as "the contract is the one entry of the active list"
  assert quest_id == scripted
  // The entry's settle completes a scripted objective that no row of the script tables takes
  // (`objective.stand_in_scripts`, a server choice), so the loaded contract is Achieved (2)
  // where the accept stored it Accepted (1).
  assert state == 2
    as "the saved contract is in the active list, Achieved by the entry's stand-in"
  assert message.completed == [] && message.known == []
    as "and it is in no other list"
}

pub fn abandoning_a_held_contract_frees_its_slot_and_none_of_the_55_rows_forbids_it_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- fixture_tables.changes(edits: support.full_set())
  let four = [9910, 9929, 9936, 9937]
  let asker = support.asker(tables:, holding: support.held(four), days: 0)
  assert refused_17(tables:, quest: candidate, holding: four)
    as "four held fill the slots"
  let abandoned = support.abandoning(asker:, quest: 9937, tables:)
  assert abandoned.effects
    == [SendState(quest_id: 9937, state: 6, objective_id: 0)]
    as "the abandon is answered with state 6"
  assert quest_log.stored_state(log: abandoned.log, quest_id: 9937) == 6
  let after =
    support.verdict(
      tables:,
      quest: candidate,
      holding: rows_of(taken: abandoned),
      days: 0,
    )
  assert after == Acceptable
    as "the abandoned contract is no longer held, so its slot is free again"
  // No contract carries flags 0x4000, which would forbid the abandon.
  let contracts =
    quest2.all(tables)
    |> list.filter(fn(row) { int.bitwise_and(row.flags, 0x80000) != 0 })
  assert contracts != [] as "the committed rows hold contracts"
  assert list.all(contracts, fn(row) { int.bitwise_and(row.flags, 0x4000) == 0 })
    as "no committed contract is marked as one that cannot be abandoned"
  use <- bool.guard(when: !client_tables.present(), return: Nil)
  let real_contracts =
    quest2.all(client_tables.shared())
    |> list.filter(fn(row) { int.bitwise_and(row.flags, 0x80000) != 0 })
  assert list.length(real_contracts) == 55
    as "the client's tables hold 55 contracts"
  assert list.all(real_contracts, fn(row) {
    int.bitwise_and(row.flags, 0x4000) == 0
  })
    as "none of the 55 has flags 0x4000, so an abandon of a contract is never forbidden"
}

pub fn a_contract_does_not_use_the_log_limit_and_the_log_limit_does_not_count_it_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- fixture_tables.changes(edits: support.full_set())
  let assert Ok(formula) = game_formula.get(tables:, id: GameFormulaId(655))
    as "GameFormula 655 holds the log limit"
  let limit = formula.dataint0
  // Quests with no flags and no period fill the log limit.
  let plain =
    quest2.all(tables)
    |> list.filter(fn(row) {
      int.bitwise_and(row.flags, 0x80000) == 0
      && row.quest_repeat_period_enum == 0
      && row.id != 1806
    })
    |> list.map(fn(row) { row.id })
  let full = list.take(plain, limit)
  let log_check = 0x2000
  let answer = fn(quest_id, holding) {
    let assert Ok(target) = quest2.get(tables:, id: id.Quest2Id(quest_id))
      as "the tables hold the quest"
    let assert Ok(verdict) =
      quest.can_accept(
        tables:,
        quest: target,
        asker: support.asker(tables:, holding: support.held(holding), days: 0),
        mask: log_check,
      )
      as "check 15 reads rows the tables hold"
    verdict
  }
  assert list.length(full) == limit
    as "the committed rows hold enough quests to fill the log"
  assert answer(1806, full) == Refused(code: 15)
    as "a plain quest is refused when the log holds the limit of plain quests"
  assert answer(
      1806,
      list.append(list.take(plain, limit - 1), support.pve_good),
    )
    == Acceptable
    as "contracts held beside one under the limit count for nothing"
  assert answer(candidate, full) == Acceptable
    as "a contract is accepted into a log that holds the limit of plain quests"
  // The slots count contracts only: forty plain quests leave all four slots.
  assert acceptable(tables:, quest: candidate, holding: full)
    as "plain quests held fill no contract slot"
}

pub fn one_contract_walks_accept_objective_and_turn_in_to_the_track_points_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  // 9884 is the one PvP Good contract with an objective the walk advances (type 5); it is
  // acceptable on the day the 0x252 word of the PvP side names it.
  let assert Ok(days) =
    list.find([0, 1, 2], fn(days) {
      good_contract.good_contracts(
        tables:,
        reset_time: entry_reset + days * 86_400,
      ).pvp_quest_id
      == 9884
    })
    as "one of three days offers each of the three Good PvP contracts"
  let accepted =
    support.accepting(
      asker: support.asker(tables:, holding: [], days:),
      quest: 9884,
      facts: support.dispenser_at(gap: 1.0),
      tables:,
    )
  assert accepted.effects
    == [SendState(quest_id: 9884, state: 1, objective_id: 0)]
    as "the day's Good contract is accepted at the dispenser"
  // The objective's advance is made by hand: the server completes this contract's objective
  // only through a stand-in script, so this walk proves the turn-in, not the objective.
  let advanced =
    quest_advance.advance(
      log: accepted.log,
      tables:,
      advances: [Advance(quest_id: 9884, objective_index: 0, amount: 1)],
      with: None,
      scripts: objective.no_rows(),
      now_ms: 0,
    )
  let rows = quest_log.rows(log: advanced.log, now_ms: 0)
  assert list.map(rows, quest_support.state_of) == [2]
    as "its one objective done, the contract is Achieved"
  let scene = turn_in_support.at_dispenser(quest_id: 9884, gap: 1.0)
  let #(turn_in, _) =
    turn_in_support.asked(
      scene: turn_in_support.Scene(..scene, log: rows),
      tables:,
    )
  assert turn_in.track_points
    == Some(RewardTrackPoints(
      held: HeldRewardTrack(reward_track_id: 4, points: 0, claimed_mask: 0),
      after: 50,
    ))
    as "GameFormula 1193 gives a Good contract 50 points, on RewardTrack 4, the PvP track"
  let assert Ok(row) = quest2.get(tables:, id: id.Quest2Id(9884))
    as "the tables hold the quest"
  assert turn_in.track_points
    == contract_track.turn_in_points(quest: row, reward_tracks: [], tables:)
    as "the walk ends at the points the track rule gives the contract"
}

/// The reset time the tests' entry is told, Unix seconds.
const entry_reset = 1_745_488_800
