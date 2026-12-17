//// A press of an ability that uses charges (`genesis_prime/unit/cast/cast`,
//// `genesis_prime/shared/combat/ability_charges`). Expected values come from these
//// places:
//// - `0x14039a040` CastAbilityBagSpell: a press of an ability that uses charges and holds
////   none is refused with result 182 (0xB6, `SpellNoCharges`) before the target pick, the
////   cooldown checks and the send, so a cooldown that runs does not change the answer.
//// - `opcode.0x914`: the client spends no charge, so the server writes 0x914 {Spell4Base,
////   number held} for the spend, after the cast's 0x7fd.
//// - The planted spells (`cast_support`): `slow` is Spell4 3 of base 3, at bag index 11,
////   with a cast time of 1000 ms and a cooldown of 5000 ms. The charge data of its row
////   is the test's own: the caster's `charges_of` gives it a recharge step of 10 000 ms
////   giving 1 back, and the number of charges the test says.

import genesis_prime/data/message/ability_charges
import genesis_prime/data/message/spell_cast_confirmed
import genesis_prime/data/table/id.{Spell4Id}
import genesis_prime/shared/combat/ability_charges.{Charges} as _charges
import genesis_prime/unit/cast/state as cast_state
import gleam/list
import gleam/option.{None, Some}
import tools/owned_test
import unit/cast/cast_support as support

const bag_of_slow = 11

/// The default caster, whose `slow` spell (Spell4 3) uses this many charges.
fn holding(most most: Int) -> cast_state.Caster {
  cast_state.Caster(..support.caster(), charges_of: fn(spell4_id) {
    case spell4_id {
      Spell4Id(3) ->
        Some(Charges(most:, recharge_ms: 10_000, recharge_count: 1))
      _ -> None
    }
  })
}

/// The ids of the messages the effects write, in order.
fn written_ids(effects effects: List(cast_state.Effect)) -> List(Int) {
  list.map(support.writes(effects:), fn(frame) { frame.message_id })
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
  let ids = written_ids(effects:)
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
