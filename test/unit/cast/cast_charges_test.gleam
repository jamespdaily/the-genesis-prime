//// A press of an ability that uses charges (`genesis_prime/unit/cast/cast`,
//// `genesis_prime/shared/combat/ability_charges`). Expected values come from these
//// places:
//// - `0x14039a040` CastAbilityBagSpell: a press of an ability that uses charges and holds
////   none is refused with result 182 (0xB6, `SpellNoCharges`) before the target pick, the
////   cooldown checks and the send, so a cooldown that runs does not change the answer.
//// - `opcode.0x914`: the client spends no charge, so the server writes 0x914 {Spell4Base,
////   number held} for the spend, after the cast's 0x7fd.
//// - `0x1403ba550` AddAbilityBookEntry fills the client's count to the most of the tier-1 row
////   at the add, and 0x914 is the only other write of it, so the server tells the number
////   held at every entry (`charges_told`): a map change carries the numbers held across, and
////   the count of a base whose tiers differ is read from the row of the tier held.
//// - The planted spells (`cast_support`): `slow` is Spell4 3 of base 3, at bag index 11,
////   with a cast time of 1000 ms and a cooldown of 5000 ms. The charge data of its row
////   is the test's own: the caster's `charges_of` gives it a recharge step of 10 000 ms
////   giving 1 back, and the number of charges the test says.

import genesis_prime/data/message/ability_charges
import genesis_prime/data/message/spell_cast_confirmed
import genesis_prime/data/table/id.{Spell4BaseId}
import genesis_prime/shared/combat/ability_charges.{Charges} as rule
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state as cast_state
import gleam/list
import gleam/option.{None, Some}
import support/ability_charges_support
import tools/owned_test
import unit/cast/cast_support as support

const bag_of_slow = 11

/// The default caster, whose `slow` spell (Spell4 3) uses this many charges.
fn holding(most most: Int) -> cast_state.Caster {
  cast_state.Caster(..support.caster(), charges_of: fn(base) {
    case base {
      Spell4BaseId(3) ->
        Some(Charges(most:, recharge_ms: 10_000, recharge_count: 1))
      _ -> None
    }
  })
}

fn position_of(ids ids: List(Int), id id: Int) -> Int {
  case list.key_find(list.index_map(ids, fn(found, at) { #(found, at) }), id) {
    Ok(at) -> at
    Error(Nil) -> -1
  }
}

pub fn a_cast_that_spends_the_last_charge_sends_0x914_after_the_cast_result_test() -> Nil {
  use <- owned_test.run(5000)
  let #(_, effects) =
    support.press_as(
      plans: support.plans(),
      state: cast_state.new(),
      caster: holding(most: 1),
      bag: bag_of_slow,
      at: 0,
    )
  assert support.refusal_results(effects:) == []
    as "a press with a charge held is accepted"
  let ids = support.written_ids(effects:)
  let confirmed = position_of(ids:, id: spell_cast_confirmed.message_id)
  let told = position_of(ids:, id: ability_charges.message_id)
  assert confirmed >= 0 as "the press is confirmed (0x7fd)"
  assert told > confirmed
    as "the number held follows the cast's result (opcode.0x914)"
  let assert [frame] =
    support.frames_of(message_id: ability_charges.message_id, effects:)
  assert ability_charges.decode(frame.body)
    == Ok(ability_charges.AbilityCharges(spell4_base_id: 3, charges: 0))
    as "base 3 now holds none"
  assert list.contains(
    list.map(support.started_timers(effects:), fn(started) { started.1 }),
    10_000,
  )
    as "the recharge step of the row's time starts"
}

pub fn a_refused_press_sends_the_cast_result_and_no_0x914_test() -> Nil {
  use <- owned_test.run(5000)
  let caster = holding(most: 1)
  let #(state, effects) =
    support.press_as(
      plans: support.plans(),
      state: cast_state.new(),
      caster:,
      bag: bag_of_slow,
      at: 0,
    )
  // The cast's go and finish run; the spell's own cooldown runs from the go until 6000.
  let #(state, _) =
    support.run_timers_until_as(
      caster:,
      state:,
      effects:,
      from_ms: 0,
      until_ms: 2000,
    )
  let #(after, effects) =
    support.press_as(
      plans: support.plans(),
      state:,
      caster:,
      bag: bag_of_slow,
      at: 2000,
    )
  assert support.refusal_results(effects:) == [182]
    as "result 182 (0xB6, no charges), not the own cooldown's 15 that runs: the charge check comes first (0x14039a040)"
  assert support.frames_of(message_id: ability_charges.message_id, effects:)
    == []
    as "a refused press tells no number: nothing changed"
  assert support.started_timers(effects:) == []
  assert after.charges == state.charges as "nothing is spent"
  assert after.cooldowns == state.cooldowns as "no cooldown starts"
}

fn is_a_charge_step(due: cast_state.Due) -> Bool {
  case due {
    cast_state.ChargeStep(..) -> True
    _ -> False
  }
}

pub fn an_entry_tells_the_number_held_of_each_charged_ability_of_the_book_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, effects) =
    cast.charges_told(cast: cast_state.new(), caster: holding(most: 2))
  assert ability_charges_support.told(frames: support.frames_of(
      message_id: ability_charges.message_id,
      effects:,
    ))
    == [#(3, 2)]
    as "opcode.0x914: a player who enters holds the most, and the client is told it (its own count can differ)"
  assert support.started_timers(effects:) == []
    as "an ability at its most runs no step"
  assert rule.held(
      book: state.charges,
      base: Spell4BaseId(3),
      charges: Charges(most: 2, recharge_ms: 10_000, recharge_count: 1),
    )
    == 2
    as "the number told is the number kept"
}

pub fn a_book_carried_across_a_map_change_is_told_and_its_recharge_starts_again_test() -> Nil {
  use <- owned_test.run(5000)
  let caster = holding(most: 2)
  let charges = Charges(most: 2, recharge_ms: 10_000, recharge_count: 1)
  let #(spent, _) =
    rule.spend(book: rule.new(), base: Spell4BaseId(3), charges:)
  let #(spent, _) = rule.spend(book: spent, base: Spell4BaseId(3), charges:)
  let carried =
    cast_state.State(..cast_state.new(), charges: rule.settled(book: spent))
  let #(state, effects) = cast.charges_told(cast: carried, caster:)
  assert ability_charges_support.told(frames: support.frames_of(
      message_id: ability_charges.message_id,
      effects:,
    ))
    == [#(3, 0)]
    as "the client is told none: its own count may have been refilled by the leave"
  assert list.map(support.started_timers(effects:), fn(started) { started.1 })
    == [10_000]
    as "the next stay's timers start empty, so the step starts again, a full step of the row's time"
  let assert [timer] =
    support.timers_matching(state:, matching: is_a_charge_step)
  let #(_, fired) = support.fired_raw_as(caster:, state:, timer:, at: 10_000)
  assert ability_charges_support.told(frames: support.frames_of(
      message_id: ability_charges.message_id,
      effects: fired,
    ))
    == [#(3, 1)]
    as "and it gives one back"
}

pub fn a_tell_while_a_step_runs_starts_no_second_step_test() -> Nil {
  use <- owned_test.run(5000)
  let caster = holding(most: 2)
  let #(state, _) =
    support.press_as(
      plans: support.plans(),
      state: cast_state.new(),
      caster:,
      bag: bag_of_slow,
      at: 0,
    )
  let #(state, effects) = cast.charges_told(cast: state, caster:)
  assert ability_charges_support.told(frames: support.frames_of(
      message_id: ability_charges.message_id,
      effects:,
    ))
    == [#(3, 1)]
  assert support.started_timers(effects:) == []
  assert list.length(support.timers_matching(state:, matching: is_a_charge_step))
    == 1
    as "the step of the press is the one that runs"
}

pub fn a_base_the_caster_gives_no_charges_is_not_told_test() -> Nil {
  use <- owned_test.run(5000)
  let #(_, effects) =
    cast.charges_told(cast: cast_state.new(), caster: support.caster())
  assert ability_charges_support.told(frames: support.frames_of(
      message_id: ability_charges.message_id,
      effects:,
    ))
    == []
    as "a book whose rows hold no charge data has nothing to tell"
}

/// The caster's death ends its casts, not the recharge: a step runs on in a corpse, and the
/// ability recharges after a death.
pub fn a_recharge_step_runs_on_through_a_death_test() -> Nil {
  use <- owned_test.run(5000)
  let caster = holding(most: 2)
  let #(state, _) =
    support.press_as(
      plans: support.plans(),
      state: cast_state.new(),
      caster:,
      bag: bag_of_slow,
      at: 0,
    )
  let #(state, _) = cast.died(cast: state, caster:, now: support.at(ms: 100))
  let assert [timer] =
    support.timers_matching(state:, matching: is_a_charge_step)
    as "the death leaves the step running"
  let #(_, fired) = support.fired_raw_as(caster:, state:, timer:, at: 10_000)
  assert ability_charges_support.told(frames: support.frames_of(
      message_id: ability_charges.message_id,
      effects: fired,
    ))
    == [#(3, 2)]
    as "the step ends after the death and gives the charge back"
}

/// A tier raise during a step changes the row the step ends under: it reads the row the
/// player holds at its end (here, a most of 3 and a step that goes on), not the row it started
/// with.
pub fn a_step_ends_under_the_row_of_the_tier_held_at_its_end_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) =
    support.press_as(
      plans: support.plans(),
      state: cast_state.new(),
      caster: holding(most: 2),
      bag: bag_of_slow,
      at: 0,
    )
  let assert [timer] =
    support.timers_matching(state:, matching: is_a_charge_step)
  let raised =
    cast_state.Caster(..support.caster(), charges_of: fn(base) {
      case base {
        Spell4BaseId(3) ->
          Some(Charges(most: 3, recharge_ms: 8000, recharge_count: 1))
        _ -> None
      }
    })
  let #(_, fired) =
    support.fired_raw_as(caster: raised, state:, timer:, at: 10_000)
  assert ability_charges_support.told(frames: support.frames_of(
      message_id: ability_charges.message_id,
      effects: fired,
    ))
    == [#(3, 2)]
  assert list.map(support.started_timers(effects: fired), fn(started) {
      started.1
    })
    == [8000]
    as "held 2 is below the new most of 3, so the next step starts, of the new row's time"
}

/// The row at the tier held has no charge data at the step's end: the step is dropped, and a
/// later tell starts one again.
pub fn a_step_whose_row_has_no_charge_data_is_dropped_test() -> Nil {
  use <- owned_test.run(5000)
  let caster = holding(most: 2)
  let #(state, _) =
    support.press_as(
      plans: support.plans(),
      state: cast_state.new(),
      caster:,
      bag: bag_of_slow,
      at: 0,
    )
  let assert [timer] =
    support.timers_matching(state:, matching: is_a_charge_step)
  let #(state, fired) =
    support.fired_raw_as(caster: support.caster(), state:, timer:, at: 10_000)
  assert ability_charges_support.told(frames: support.frames_of(
      message_id: ability_charges.message_id,
      effects: fired,
    ))
    == []
    as "a tier whose row holds no charge data gives nothing back and tells nothing"
  assert support.started_timers(effects: fired) == []
  let #(_, again) = cast.charges_told(cast: state, caster:)
  assert ability_charges_support.told(frames: support.frames_of(
      message_id: ability_charges.message_id,
      effects: again,
    ))
    == [#(3, 1)]
  assert list.map(support.started_timers(effects: again), fn(started) {
      started.1
    })
    == [10_000]
    as "the tier back to a row with charges starts a step again"
}
