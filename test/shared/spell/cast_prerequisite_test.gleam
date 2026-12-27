//// A press checked against the spell's own cast conditions
//// (`genesis_prime/unit/cast/cast`): CasterCast (151) then TargetCast (281) after every other
//// check of the press, the waiver of a failed caster requirement, a held press checked
//// when it starts, and a condition the server cannot read. Expected values come from
//// these places, each named at its assertion:
//// - `0x1403ace00`: the press's last two checks are prerequisiteIdCasterCast (failure
////   151) and prerequisiteIdTargetCast (281), after CheckCast, CheckCastCaster and
////   CheckCastTarget; a press CheckCast marks 317 Queued returns before them and is
////   sent unchecked; a spell whose caster requirement block is set and whose
////   propertyFlags has bit 2 is not refused by CasterCast, which only waives the
////   requirement (`0x1403b1780`).
//// - `0x1403afb10.order`: the order of the caster checks (the dead caster, the
////   cooldowns, the requirements, the costs, the weapon).
//// - `Spell4.prerequisiteIdCasterCast` and the client's rows (`gleam run -m
////   tools/table_rows -- Prerequisite 903 12939 39321 29484 20117 29568 19750`):
////   the Esper's Spectral Form 58586 needs the caster in combat (903: type 28
////   comparison 1), the Stalker's Stealth 46073 needs it under none of the 11 spells of
////   spell group 313 (39321, nesting 12939), the Spellslinger's Spell Surge 47273 needs
////   Spell Power in slot 4 at least 25 or the caster under its own buff 47439 (29484, OR,
////   nesting 20117), the Warrior's Onslaught 46867 needs it under neither 35458 nor
////   35703 (29568), and Rampage 58524 holds 19750, which waives its requirement of 250
////   Kinetic Energy when the caster is under Overdrive 42908.
//// - `opcode.0x7fc`: a refusal is a 0x7fc {client cast id, Spell4 id, result}; a held
////   key's refusal names client cast id 0 (`cast.hold_answer`).
//// - The server's choice (the cast module's doc): a condition of a type the server
////   does not read, and every type 37 roll (a press draws none), refuses with the result
////   and a warning once for the spell, as a cost in a vital the server does not hold.
//// The planted spells use the bag indices of `cast_support`: base 1 is bag index 8,
//// base 3 is bag index 11.

import connection/intent_support
import genesis_prime/data/message/public_event_objective_status.{Active}
import genesis_prime/data/table/id.{Spell4BaseId, Spell4EffectsId}
import genesis_prime/platform/step/step.{type TimerId, LogWarning, TimerId}
import genesis_prime/shared/quest/prerequisite.{type Prerequisite}
import genesis_prime/shared/spell/class_resource
import genesis_prime/shared/spell/lasting
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/spell/spell_plan.{
  type Plans, type Spell, CastGate, NoCasterCast, RequirementWaiver, Spell,
}
import genesis_prime/shared/spell/spend
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state.{type Caster, type Effect, type State} as cast_state
import genesis_prime/unit/cast/tick as cast_tick
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import shared/quest/prerequisite_support as prerequisites
import support/client_tables
import tools/owned_test
import unit/cast/cast_support as support
import unit/cast/class_resource_support
import unitest

/// Bag index of base 3 (`cast_support.abilities`).
const under_bag = 11

fn refusals(effects effects: List(Effect)) -> List(Int) {
  support.refusal_results(effects:)
}

// ---- 5: Spectral Form ----

/// An Esper whose bag holds Spectral Form (Spell4Base 38012) at index 0.
fn esper(in_combat in_combat: Bool) -> Caster {
  cast_state.Caster(
    ..support.caster(),
    abilities: [Spell4BaseId(38_012)],
    in_combat:,
  )
}

pub fn an_esper_out_of_combat_pressing_spectral_form_is_refused_151_and_nothing_else_is_written_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let plans = spell_plan.plans(client_tables.shared())
  let #(state, effects) =
    support.press_by(
      plans:,
      state: cast_state.new(),
      caster: esper(in_combat: False),
      bag: 0,
      at: 1000,
    )
  assert support.refused_with(effects:) == [#(9, 58_586, 151)]
    as "Prerequisite 903 needs the caster in combat; the press is refused 0x7fc {client id 9, Spell4 58586, 151} (0x1403ace00)"
  assert support.ids(frames: support.writes(effects:)) == [0x07FC]
    as "nothing else is written: no 0x7fd, no cast"
  assert support.started_timers(effects:) == []
    && support.tells(effects:) == []
    && support.payments(effects:) == []
    as "no timer, no tell to a viewer, no payment"
  let #(_, in_combat_effects) =
    support.press_by(
      plans:,
      state:,
      caster: esper(in_combat: True),
      bag: 0,
      at: 1001,
    )
  assert list.take(
      support.ids(frames: support.writes(effects: in_combat_effects)),
      1,
    )
    == [0x07FD]
    as "the refusal started no global cooldown: the same press a millisecond later, in combat, is confirmed with a 0x7fd"
}

pub fn an_esper_in_combat_pressing_spectral_form_casts_it_as_before_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let #(_, effects) =
    support.press_by(
      plans: spell_plan.plans(client_tables.shared()),
      state: cast_state.new(),
      caster: esper(in_combat: True),
      bag: 0,
      at: 1000,
    )
  let ids = support.ids(frames: support.writes(effects:))
  assert list.take(ids, 1) == [0x07FD] && refusals(effects:) == []
    as "in combat 903 passes: the press is confirmed with a 0x7fd and the cast goes on"
  assert list.contains(ids, 0x07F4) as "its go is written"
}

// ---- 6: the client's order ----

/// The result of a press of the planted spell the second time, after a first press that
/// was accepted by a caster in combat.
fn second_press_result(
  spell spell: Spell,
  first first: Caster,
  second second: Caster,
) -> List(Int) {
  let plans = support.plans_with(spell:)
  let #(state, first_effects) =
    support.press_by(
      plans:,
      state: cast_state.new(),
      caster: first,
      bag: support.gated_bag_index,
      at: 1000,
    )
  assert refusals(effects: first_effects) == []
    as "the first press passes every check"
  let #(_, effects) =
    support.press_by(
      plans:,
      state:,
      caster: second,
      bag: support.gated_bag_index,
      at: 1100,
    )
  refusals(effects:)
}

pub fn a_press_that_fails_its_cooldown_and_the_cast_condition_gets_15_test() -> Nil {
  use <- owned_test.run(5000)
  let spell =
    Spell(
      ..support.gated(
        caster_cast: CastGate(prerequisite: support.in_combat()),
        target_cast: None,
      ),
      cooldown_ms: 5000,
    )
  assert second_press_result(
      spell:,
      first: support.caster_in_combat(in_combat: True),
      second: support.caster_in_combat(in_combat: False),
    )
    == [15]
    as "0x1403afb10.order: the cooldown (4900 ms left, 15) comes before CasterCast"
}

pub fn a_press_that_fails_its_cost_and_the_cast_condition_gets_50_plus_the_slot_test() -> Nil {
  use <- owned_test.run(5000)
  let spell =
    Spell(
      ..support.gated(
        caster_cast: CastGate(prerequisite: support.in_combat()),
        target_cast: None,
      ),
      costs: [spell_plan.SlotCost(slot: 1, amount: 5000, result: 51)],
    )
  let #(_, effects) =
    support.press_by(
      plans: support.plans_with(spell:),
      state: cast_state.new(),
      caster: support.caster_in_combat(in_combat: False),
      bag: support.gated_bag_index,
      at: 1000,
    )
  assert refusals(effects:) == [51]
    as "the caster's slot 1 holds 1000 of the 5000 the cost asks: 50 + 1 (0x1403b3320), before CasterCast"
}

pub fn a_press_that_fails_the_weapon_and_the_cast_condition_gets_169_test() -> Nil {
  use <- owned_test.run(5000)
  let spell =
    Spell(
      ..support.gated(
        caster_cast: CastGate(prerequisite: support.in_combat()),
        target_cast: None,
      ),
      weapon: spell_plan.PrimaryWeapon,
    )
  let #(_, effects) =
    support.press_by(
      plans: support.plans_with(spell:),
      state: cast_state.new(),
      caster: cast_state.Caster(
        ..support.caster_in_combat(in_combat: False),
        weapon: None,
      ),
      bag: support.gated_bag_index,
      at: 1000,
    )
  assert refusals(effects:) == [169]
    as "no weapon in slot 16: 169 (0x1403afb10), the last of the caster checks and still before CasterCast"
}

pub fn a_dead_caster_whose_press_also_fails_the_cast_condition_gets_57_test() -> Nil {
  use <- owned_test.run(5000)
  let spell =
    support.gated(
      caster_cast: CastGate(prerequisite: support.in_combat()),
      target_cast: None,
    )
  let #(_, effects) =
    support.press_by(
      plans: support.plans_with(spell:),
      state: cast_state.new(),
      caster: cast_state.Caster(
        ..support.caster_in_combat(in_combat: False),
        dead: True,
      ),
      bag: support.gated_bag_index,
      at: 1000,
    )
  assert refusals(effects:) == [57]
    as "the spell's caster condition row asks for a living caster (Caster_CannotBeDead, 57), the first check"
}

pub fn a_press_that_fails_both_cast_conditions_gets_151_test() -> Nil {
  use <- owned_test.run(5000)
  let spell =
    support.gated(
      caster_cast: CastGate(prerequisite: support.in_combat()),
      target_cast: Some(support.in_combat()),
    )
  let #(_, effects) =
    support.press_by(
      plans: support.plans_with(spell:),
      state: cast_state.new(),
      caster: support.caster_in_combat(in_combat: False),
      bag: support.gated_bag_index,
      at: 1000,
    )
  assert refusals(effects:) == [151]
    as "0x1403ace00: CasterCast is checked first and returns its failure"
}

pub fn a_press_that_fails_the_target_cast_alone_gets_281_test() -> Nil {
  use <- owned_test.run(5000)
  let spell =
    support.gated(
      caster_cast: NoCasterCast,
      target_cast: Some(support.in_combat()),
    )
  let #(_, effects) =
    support.press_by(
      plans: support.plans_with(spell:),
      state: cast_state.new(),
      caster: support.caster_in_combat(in_combat: False),
      bag: support.gated_bag_index,
      at: 1000,
    )
  assert refusals(effects:) == [281]
    as "0x1403ace00: TargetCast fails with 281 (Prereq_TargetCast)"
}

pub fn a_refused_press_changes_nothing_else_test() -> Nil {
  use <- owned_test.run(5000)
  let spell =
    support.gated(
      caster_cast: CastGate(prerequisite: support.in_combat()),
      target_cast: None,
    )
  let plans = support.plans_with(spell:)
  let #(state, effects) =
    support.press_by(
      plans:,
      state: cast_state.new(),
      caster: support.caster_in_combat(in_combat: False),
      bag: support.gated_bag_index,
      at: 1000,
    )
  assert support.ids(frames: support.writes(effects:)) == [0x07FC]
    && support.started_timers(effects:) == []
    as "a refusal is one 0x7fc: no 0x7fd, no timer"
  let #(_, again) =
    support.press_by(
      plans:,
      state:,
      caster: support.caster_in_combat(in_combat: True),
      bag: support.gated_bag_index,
      at: 1001,
    )
  assert refusals(effects: again) == []
    as "and it starts no cooldown: the next press, in combat, passes"
}

// ---- 7: a held press is checked at its start ----

/// A timer fired by this caster at the time, its go answered with no unit struck.
fn fired_by(
  state state: State,
  caster caster: Caster,
  timer timer: TimerId,
  at ms: Int,
) -> #(State, List(Effect)) {
  let #(state, effects) =
    cast.timer_fired(
      cast: state,
      timer:,
      caster:,
      now: support.at(ms:),
      heal_rolls: [],
    )
  support.answered_as(caster:, state:, effects:, at: ms, struck: [], rolls: [])
}

pub fn a_press_within_500_ms_of_its_cooldowns_end_is_held_with_nothing_written_and_checked_at_the_end_test() -> Nil {
  use <- owned_test.run(5000)
  let spell =
    Spell(
      ..support.gated(
        caster_cast: CastGate(prerequisite: support.in_combat()),
        target_cast: None,
      ),
      cooldown_ms: 5000,
    )
  let plans = support.plans_with(spell:)
  let in_combat_caster = support.caster_in_combat(in_combat: True)
  let out_of_combat = support.caster_in_combat(in_combat: False)
  let #(state, _) =
    support.press_by(
      plans:,
      state: cast_state.new(),
      caster: in_combat_caster,
      bag: support.gated_bag_index,
      at: 1000,
    )
  // The cooldown ends at 6000; at 5700 300 ms are left, inside the queue window.
  let #(held, effects) =
    support.press_by(
      plans:,
      state:,
      caster: out_of_combat,
      bag: support.gated_bag_index,
      at: 5700,
    )
  assert support.writes(effects:) == []
    as "0x1403ace00: a press CheckCast marks 317 returns before the prerequisites, so the client sends it unchecked and the server writes nothing when it holds it"
  let #(timer, after_ms) = support.first_timer(effects:)
  assert after_ms == 300 as "the cooldown's end"
  let #(_, at_the_end) =
    fired_by(state: held, caster: out_of_combat, timer:, at: 6000)
  assert support.refused_with(effects: at_the_end) == [#(9, 5001, 151)]
    as "at its start the condition is checked as the client would have: 0x7fc {client id 9, Spell4 5001, 151}"
  assert !list.contains(
    support.ids(frames: support.writes(effects: at_the_end)),
    0x07FD,
  )
    as "nothing is started"
}

pub fn a_held_press_whose_condition_passes_at_its_start_casts_test() -> Nil {
  use <- owned_test.run(5000)
  let spell =
    Spell(
      ..support.gated(
        caster_cast: CastGate(prerequisite: support.in_combat()),
        target_cast: None,
      ),
      cooldown_ms: 5000,
    )
  let plans = support.plans_with(spell:)
  let in_combat_caster = support.caster_in_combat(in_combat: True)
  let #(state, _) =
    support.press_by(
      plans:,
      state: cast_state.new(),
      caster: in_combat_caster,
      bag: support.gated_bag_index,
      at: 1000,
    )
  let #(held, effects) =
    support.press_by(
      plans:,
      state:,
      caster: in_combat_caster,
      bag: support.gated_bag_index,
      at: 5700,
    )
  let #(timer, _) = support.first_timer(effects:)
  let #(_, at_the_end) =
    fired_by(state: held, caster: in_combat_caster, timer:, at: 6000)
  assert refusals(effects: at_the_end) == []
    && list.take(support.ids(frames: support.writes(effects: at_the_end)), 1)
    == [0x07FD]
    as "a condition that holds at the start lets the held press start: confirmed with a 0x7fd"
}

/// The planted spell of base 3 with a cast bar and a 1000 ms cast time, which is the
/// caster's current cast while it is live.
fn blocker() -> Spell {
  Spell(
    ..support.child(spell4_id: 5002, base: 3),
    cast_time_ms: 1000,
    cast_bar: spell_plan.ShowsCastBar,
  )
}

pub fn a_press_held_behind_the_current_cast_is_checked_again_when_that_cast_clears_test() -> Nil {
  use <- owned_test.run(5000)
  let gate =
    support.gated(
      caster_cast: CastGate(prerequisite: support.in_combat()),
      target_cast: None,
    )
  let plans =
    support.with_spells(plans: support.plans(), spells: [gate, blocker()])
  let in_combat_caster = support.caster_in_combat(in_combat: True)
  let out_of_combat = support.caster_in_combat(in_combat: False)
  // The blocker starts at 1000 and its go, which clears the current cast, is at 2000.
  let #(state, started) =
    support.pressed_raw_in(
      plans:,
      state: cast_state.new(),
      caster: in_combat_caster,
      bag_index: under_bag,
      target: 0,
      at: 1000,
    )
  let #(go_timer, _) = support.first_timer(effects: started)
  // 400 ms before the go: inside the window, so the press waits for the clear.
  let #(held, held_effects) =
    support.press_by(
      plans:,
      state:,
      caster: in_combat_caster,
      bag: support.gated_bag_index,
      at: 1600,
    )
  assert support.writes(effects: held_effects) == []
    as "a press with 500 ms or less of the current cast left is held and nothing is written (cast.press_queue)"
  let #(_, cleared) =
    fired_by(state: held, caster: out_of_combat, timer: go_timer, at: 2000)
  assert support.refused_with(effects: cleared) == [#(9, 5001, 151)]
    as "when the go clears the current cast the held press starts and its condition is checked then: out of combat, 151"
}

pub fn a_held_key_whose_repeat_fails_the_condition_gets_0x7fc_with_client_id_0_and_the_hold_ends_test() -> Nil {
  use <- owned_test.run(5000)
  let spell =
    Spell(
      ..support.gated(
        caster_cast: CastGate(prerequisite: support.in_combat()),
        target_cast: None,
      ),
      cooldown_ms: 2000,
    )
  let plans = support.plans_with(spell:)
  let in_combat_caster = support.caster_in_combat(in_combat: True)
  let out_of_combat = support.caster_in_combat(in_combat: False)
  let key = fn(state, caster, held, ms) {
    let assert Ok(#(state, effects)) =
      cast.take(
        target_of: support.nothing_shown,
        cast: state,
        asked: intent_support.held(body: support.hold_body(
          bag_index: support.gated_bag_index,
          target: 0,
          held:,
        )),
        caster:,
        plans:,
        now: support.at(ms:),
      )
      as "a 0x4db that fits the message is taken"
    support.answered_as(
      caster:,
      state:,
      effects:,
      at: ms,
      struck: [],
      rolls: [],
    )
  }
  let #(state, first) = key(cast_state.new(), in_combat_caster, 1, 1000)
  assert refusals(effects: first) == []
    && list.contains(
      support.ids(frames: support.writes(effects: first)),
      0x07FF,
    )
    as "the first press of the held key passes in combat"
  // The cast over, the held key waits for the spell's cooldown on a timer of its own.
  let #(repeat_timer, after_ms) = support.first_timer(effects: first)
  assert after_ms == 2000
    as "the spell's cooldown of 2000 ms from the go at 1000"
  let #(state, repeated) =
    fired_by(state:, caster: out_of_combat, timer: repeat_timer, at: 3000)
  assert support.refused_with(effects: repeated) == [#(0, 5001, 151)]
    as "the repeat is checked and refused 0x7fc {client id 0, Spell4 5001, 151}"
  assert support.started_timers(effects: repeated) == []
    as "the refused repeat arms no further repeat"
  // A later input of the rule (a timer the rule no longer knows) lets a hold that is
  // still active cast again, and the caster is in combat now, so it would.
  let #(_, later) =
    fired_by(state:, caster: in_combat_caster, timer: TimerId(99_999), at: 3100)
  assert support.writes(effects: later) == []
    as "the refusal ended the hold: nothing repeats at the next input"
}

// ---- 8: Stealth, Spell Surge and Onslaught at the press ----

/// A planted spell of base 3 that, pressed, is a live cast with this Spell4 id and
/// these spell groups, for 1000 ms, aimed at the caster.
fn live_cast_of(spell4_id spell4_id: Int, groups groups: List(Int)) -> Spell {
  Spell(..support.child(spell4_id:, base: 3), cast_time_ms: 1000, groups:)
}

/// The real plans with the planted live-cast spell at base 3.
fn real_plans_with(spell spell: Spell) -> Plans {
  support.with_spells(plans: spell_plan.plans(client_tables.shared()), spells: [
    spell,
  ])
}

/// A caster of a class: the innate's base at bag index 0 and the planted spell at 1,
/// holding the class resource given or the default planted one.
fn classed(
  base base: Int,
  resources resources: option.Option(class_resource.Resources),
) -> Caster {
  let caster =
    cast_state.Caster(..support.caster(), abilities: [
      Spell4BaseId(base),
      Spell4BaseId(3),
    ])
  case resources {
    Some(held) -> cast_state.Caster(..caster, resources: held)
    None -> caster
  }
}

/// A press of the innate at bag index 0 after the planted spell was pressed at 1000, so
/// that the caster is under it, or after nothing: the refusals the innate's press gets.
fn innate_press(
  plans plans: Plans,
  caster caster: Caster,
  under under: Bool,
) -> List(Int) {
  let #(state, _) = case under {
    True ->
      support.press_by(
        plans:,
        state: cast_state.new(),
        caster:,
        bag: 1,
        at: 1000,
      )
    False -> #(cast_state.new(), [])
  }
  let #(_, effects) =
    support.press_by(plans:, state:, caster:, bag: 0, at: 1100)
  refusals(effects:)
}

pub fn stealth_is_refused_151_under_a_spell_of_group_313_and_accepted_under_none_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let plans =
    real_plans_with(spell: live_cast_of(spell4_id: 40_838, groups: [313]))
  let stalker = classed(base: 30_075, resources: None)
  assert innate_press(plans:, caster: stalker, under: True) == [151]
    as "Prerequisite 39321 nests 12939: not under any spell of group 313, and 40838 is one of its 11 spells (Spell4GroupList 845)"
  assert innate_press(plans:, caster: stalker, under: False) == []
    as "under none, the press is accepted"
}

pub fn a_live_cast_of_another_group_does_not_stop_stealth_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let plans =
    real_plans_with(spell: live_cast_of(spell4_id: 40_838, groups: [5, 6]))
  assert innate_press(
      plans:,
      caster: classed(base: 30_075, resources: None),
      under: True,
    )
    == []
    as "group 313 is not among the groups of the cast the caster is under"
}

pub fn spell_surge_is_refused_151_at_24_spell_power_and_not_under_its_buff_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let spellslinger = fn(power) {
    classed(
      base: 31_213,
      resources: Some(support.holding(class_id: 7, value: power)),
    )
  }
  let plans =
    real_plans_with(spell: live_cast_of(spell4_id: 47_439, groups: []))
  assert innate_press(plans:, caster: spellslinger(24.0), under: False) == [151]
    as "Prerequisite 29484 is OR: slot 4 at least 25 fails at 24 and the nested 20117 (under 47439) fails"
  assert innate_press(plans:, caster: spellslinger(24.0), under: True) == []
    as "under Spell Surge's own buff 47439 the nested row passes: the press, which toggles it off, is accepted"
  assert innate_press(plans:, caster: spellslinger(25.0), under: False) == []
    as "at 25 Spell Power the first condition passes"
}

pub fn onslaught_is_refused_151_under_35458_and_accepted_otherwise_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let warrior = classed(base: 30_828, resources: None)
  let under_35458 =
    real_plans_with(spell: live_cast_of(spell4_id: 35_458, groups: []))
  assert innate_press(plans: under_35458, caster: warrior, under: True) == [151]
    as "Prerequisite 29568: not under 35458 and not under 35703, both comparison 2 under AND"
  let under_35703 =
    real_plans_with(spell: live_cast_of(spell4_id: 35_703, groups: []))
  assert innate_press(plans: under_35703, caster: warrior, under: True) == [151]
    as "35703 is the second condition"
  let under_other =
    real_plans_with(spell: live_cast_of(spell4_id: 35_459, groups: []))
  assert innate_press(plans: under_other, caster: warrior, under: True) == []
    as "under a cast of another spell it is accepted"
  assert innate_press(plans: under_35458, caster: warrior, under: False) == []
    as "under none it is accepted"
}

// ---- 9: Rampage's waiver ----

fn kinetic_energy(value value: Float) -> Caster {
  support.caster_holding(resources: support.holding(class_id: 1, value:))
}

/// The planted plans with the live-cast spell of Overdrive 42908 at base 3.
fn plans_with_overdrive() -> Plans {
  support.plans_with(spell: live_cast_of(spell4_id: 42_908, groups: []))
}

/// The planted spell of base 3 sits at the bag index 11.
fn rampage_press(caster caster: Caster, under under: Bool) -> List(Int) {
  let plans = plans_with_overdrive()
  let #(state, _) = case under {
    True ->
      support.press_by(
        plans:,
        state: cast_state.new(),
        caster:,
        bag: under_bag,
        at: 1000,
      )
    False -> #(cast_state.new(), [])
  }
  let #(_, effects) =
    support.press_by(plans:, state:, caster:, bag: support.rampage, at: 1100)
  refusals(effects:)
}

pub fn rampage_at_249_kinetic_energy_is_refused_51_unless_the_caster_is_under_overdrive_test() -> Nil {
  use <- owned_test.run(5000)
  assert rampage_press(caster: kinetic_energy(value: 249.0), under: False)
    == [51]
    as "0x1403b1780: the requirement (250) fails and the waiver 19750 (under 42908) does not pass"
  assert rampage_press(caster: kinetic_energy(value: 249.0), under: True) == []
    as "under Overdrive 42908 the waiver passes: the client sends the press, and so does the server accept it"
  assert rampage_press(caster: kinetic_energy(value: 250.0), under: False) == []
    as "at 250 the requirement holds: 19750 is no gate, so not being under 42908 refuses nothing (0x1403ace00 skips CasterCast for a spell with the block and bit 2)"
}

pub fn a_waiver_of_a_type_the_server_does_not_read_refuses_with_the_requirements_result_and_one_warning_test() -> Nil {
  use <- owned_test.run(5000)
  let rampage =
    Spell(
      ..support.ability(base: 37_968),
      caster_cast: RequirementWaiver(prerequisite: prerequisites.unread_row()),
    )
  let plans = support.plans_with(spell: rampage)
  let caster = kinetic_energy(value: 249.0)
  let #(state, first) =
    support.press_by(
      plans:,
      state: cast_state.new(),
      caster:,
      bag: support.rampage,
      at: 1000,
    )
  assert refusals(effects: first) == [51]
    as "the requirement fails, its waiver cannot be read: the requirement's result 51"
  let warnings =
    list.filter(support.logs(effects: first), fn(line) { line.0 == LogWarning })
  assert list.length(warnings) == 1
    as "one warning for the spell on the connection"
  let #(_, second) =
    support.press_by(plans:, state:, caster:, bag: support.rampage, at: 1100)
  assert refusals(effects: second) == [51]
    && support.logs(effects: second) == []
    as "a second press writes the 0x7fc alone"
}

// ---- 10: a cast condition the server cannot read ----

fn unread_refusal(spell spell: Spell, expecting expecting: Int) -> Nil {
  let plans = support.plans_with(spell:)
  let caster = support.caster_in_combat(in_combat: True)
  let #(state, first) =
    support.press_by(
      plans:,
      state: cast_state.new(),
      caster:,
      bag: support.gated_bag_index,
      at: 1000,
    )
  assert refusals(effects: first) == [expecting]
    as "a condition of a type the server does not read refuses with the check's result"
  let warnings =
    list.filter(support.logs(effects: first), fn(line) { line.0 == LogWarning })
  assert list.length(warnings) == 1 as "and writes one warning for the spell"
  let #(_, second) =
    support.press_by(
      plans:,
      state:,
      caster:,
      bag: support.gated_bag_index,
      at: 1100,
    )
  assert refusals(effects: second) == [expecting]
    && support.logs(effects: second) == []
    as "a second press writes the 0x7fc alone"
}

pub fn a_cast_condition_of_an_unread_type_refuses_151_with_one_warning_test() -> Nil {
  use <- owned_test.run(5000)
  unread_refusal(
    spell: support.gated(
      caster_cast: CastGate(prerequisite: prerequisites.unread_row()),
      target_cast: None,
    ),
    expecting: 151,
  )
}

pub fn a_target_cast_of_an_unread_type_refuses_281_with_one_warning_test() -> Nil {
  use <- owned_test.run(5000)
  unread_refusal(
    spell: support.gated(
      caster_cast: NoCasterCast,
      target_cast: Some(prerequisites.unread_row()),
    ),
    expecting: 281,
  )
}

pub fn a_type_37_roll_in_a_cast_condition_is_not_read_test() -> Nil {
  use <- owned_test.run(5000)
  unread_refusal(
    spell: support.gated(
      caster_cast: CastGate(
        prerequisite: prerequisites.single(id: 4585, condition: #(37, 6, 0, 50)),
      ),
      target_cast: None,
    ),
    expecting: 151,
  )
}

// ---- 47 and 118: conditions that read nothing the server holds ----

/// The client's Prerequisite row of this id, loaded as the plan loads it.
fn real_prerequisite(row row: Int) -> Prerequisite {
  let tables = client_tables.shared()
  let assert Ok(loaded) =
    prerequisite.load(
      id: id.PrerequisiteId(row),
      lookups: prerequisite.lookups_of(tables:),
    )
    as "the client's rows hold the prerequisite and what it reads"
  loaded
}

pub fn casts_behind_type_47_or_an_inactive_objective_are_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // Spell4 27312 (Watchtower-Signal World Tier 1) holds prerequisiteIdCasterCast 5744, type
  // 47 comparison 2, and Spell4 51502 (PvP Warplot Blue Teleport North Warplot Tier 1) holds
  // 29089, type 118 comparison 1 on objective 2431 against 1 (`table_rows -- Prerequisite
  // 5744 29089`). The client fails type 47 for every check (slot 0x140001ba0, comparison or
  // not) and reads an objective the server does not hold as status 0 (`Prerequisite.
  // prerequisiteTypeId.118`), so the press is refused with the CasterCast result, 151.
  // The client's other stub types fail the same way (`Prerequisite.prerequisiteTypeId.27`,
  // `.30`, `.76`): Spell4 25270 holds CasterCast 4477 (type 27), Spell4 8414 holds 2249
  // (type 30) and Spell4 31725 holds 8919 (type 76).
  list.each([5744, 29_089, 4477, 2249, 8919], fn(prerequisite_id) {
    let #(_, effects) =
      support.press_by(
        plans: support.plans_with(spell: support.gated(
          caster_cast: CastGate(prerequisite: real_prerequisite(
            row: prerequisite_id,
          )),
          target_cast: None,
        )),
        state: cast_state.new(),
        caster: support.caster_in_combat(in_combat: True),
        bag: support.gated_bag_index,
        at: 1000,
      )
    assert refusals(effects:) == [151]
      as "the press behind a condition that cannot pass is refused 151"
    assert support.logs(effects:) == []
      as "every type is read, so no warning about an unread condition is written"
  })
  // While the player's goal 2431 (of PublicEvent 531) is open, the same cast goes ahead.
  let #(_, told) =
    support.press_by(
      plans: support.plans_with(spell: support.gated(
        caster_cast: CastGate(prerequisite: real_prerequisite(row: 29_089)),
        target_cast: None,
      )),
      state: cast_state.new(),
      caster: cast_state.Caster(
        ..support.caster_in_combat(in_combat: True),
        goals: prerequisites.goals_held(event_id: 531, objectives: [
          prerequisites.goal(id: 2431, status: Active, count: 0),
        ]),
      ),
      bag: support.gated_bag_index,
      at: 1000,
    )
  assert refusals(effects: told) == []
    as "goal 2431 is open, so the cast behind 29089 is accepted"
  // The same objective condition with the comparison the other way round passes.
  let #(_, accepted) =
    support.press_by(
      plans: support.plans_with(spell: support.gated(
        caster_cast: CastGate(
          prerequisite: prerequisites.single(id: 77_002, condition: #(
            118,
            2,
            2431,
            1,
          )),
        ),
        target_cast: None,
      )),
      state: cast_state.new(),
      caster: support.caster_in_combat(in_combat: True),
      bag: support.gated_bag_index,
      at: 1000,
    )
  assert refusals(effects: accepted) == []
    as "an inactive objective is not 1, so comparison 2 passes and the press is accepted"
}

// ---- 129: which casts the caster is under ----

/// A planted spell of base 3 with no cast time whose go holds a node of its cast on the
/// caster for a minute: the cast lingers after its go.
fn lingering_cast_of(
  spell4_id spell4_id: Int,
  groups groups: List(Int),
) -> Spell {
  support.with_effects(
    spell: Spell(..support.child(spell4_id:, base: 3), groups:),
    kinds: [
      spell_plan.LastingEffect(spell_plan.Lasting(
        effect_id: Spell4EffectsId(1),
        phase_flags: -1,
        aim: spell_plan.AimsAtCaster,
        row: lasting.LastingRow(
          delay_ms: 0,
          lasts: lasts.For(duration_ms: 60_000),
        ),
        condition: spell_plan.Always,
        tag: spend.always,
      )),
    ],
  )
}

pub fn a_lingering_cast_of_group_313_stops_stealth_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let plans =
    real_plans_with(spell: lingering_cast_of(spell4_id: 40_838, groups: [313]))
  assert innate_press(
      plans:,
      caster: classed(base: 30_075, resources: None),
      under: True,
    )
    == [151]
    as "the cast's go has gone and its node on the caster still lives: the caster is under it (Prerequisite.prerequisiteTypeId.129 reads the unit's cast target nodes)"
}

pub fn a_live_cast_whose_primary_target_is_another_unit_does_not_stop_stealth_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // A Proxy aimed at each struck unit starts its child with that unit as the child's
  // primary target (`cast.child`); the child is a live cast of group 313's 40838.
  let child =
    Spell(
      ..support.child(spell4_id: 40_838, base: 40_838),
      cast_time_ms: 1000,
      groups: [313],
    )
  let parent =
    support.with_effects(spell: support.child(spell4_id: 5003, base: 3), kinds: [
      spell_plan.ProxyEffect(
        spell_plan.Proxy(
          ability: None,
          period: None,
          effect_id: Spell4EffectsId(2),
          delay_ms: 0,
          phase_flags: -1,
          condition: spell_plan.Always,
          tag: spend.always,
          target: spell_plan.OnEachStruck,
          spell: child,
          gains: [],
        ),
      ),
    ])
  let plans = real_plans_with(spell: parent)
  let stalker = classed(base: 30_075, resources: None)
  let #(state, started) =
    support.pressed_raw_in(
      plans:,
      state: cast_state.new(),
      caster: stalker,
      bag_index: 1,
      target: 0,
      at: 1000,
    )
  let #(state, _) =
    support.answered_as(
      caster: stalker,
      state:,
      effects: started,
      at: 1000,
      struck: [
        cast_state.Hit(
          unit_id: 99,
          unit: cast_state.HitCreature(life: 1),
          descriptions: [],
          controls: [],
          armor_removed: 0,
          ticking: [],
        ),
      ],
      rolls: [],
    )
  let #(_, effects) =
    support.press_by(plans:, state:, caster: stalker, bag: 0, at: 1100)
  assert refusals(effects:) == []
    as "the child's primary target is the unit 99, not the caster: the caster is not under it, and the press is accepted"
}

// ---- the caster's gender, world and zone ----

/// A caster who is female, in World 870 and in zone 1411 under 1305 under 1304: what
/// the player the cast's subject holds says.
fn female_in_zone_1411() -> Caster {
  cast_state.Caster(
    ..support.caster(),
    player: prerequisite.Player(
      open_sets: [],
      race_id: 1,
      class_id: 1,
      level: 1,
      true_level: 1,
      path: 0,
      gender: 1,
      world_id: 870,
      zones: [1411, 1305, 1304],
      planes: prerequisite.starting_planes,
      zone_flags: [],
    ),
  )
}

pub fn a_cast_reads_the_casters_world_zone_and_gender_test() -> Nil {
  use <- owned_test.run(5000)
  // Each case: the condition (type, comparison, objectId, value) of the spell's
  // CasterCast, and whether a press of the spell is accepted. Types 10 (the
  // gender), 26 (the zone) and 109 (the world) are the ones a cast could not
  // decide before the caster held them (Prerequisite.prerequisiteTypeId.10, .26
  // and .109).
  let cases = [
    #(#(109, 1, 870, 0), True),
    #(#(109, 1, 3460, 0), False),
    #(#(109, 2, 3460, 0), True),
    #(#(109, 2, 870, 0), False),
    #(#(10, 1, 0, 1), True),
    #(#(10, 1, 0, 0), False),
    #(#(10, 2, 0, 0), True),
    #(#(26, 1, 0, 1305), True),
    #(#(26, 1, 0, 4962), False),
    #(#(26, 2, 0, 4962), True),
    #(#(26, 2, 0, 1411), False),
  ]
  list.each(cases, fn(case_) {
    let #(condition, accepted) = case_
    let spell =
      support.gated(
        caster_cast: CastGate(prerequisite: prerequisites.single(
          id: 77_001,
          condition:,
        )),
        target_cast: None,
      )
    let #(_, effects) =
      support.press_by(
        plans: support.plans_with(spell:),
        state: cast_state.new(),
        caster: female_in_zone_1411(),
        bag: support.gated_bag_index,
        at: 1000,
      )
    assert refusals(effects:)
      == case accepted {
        True -> []
        False -> [151]
      }
      as "a condition the player's facts decide accepts or refuses the press by its own verdict, with the CasterCast result 151"
    assert support.logs(effects:) == []
      as "the type is read, so no warning about a condition the server cannot read is written"
  })
}

// ---- types 71 and 73 on vital 15: the caster's Focus ----

/// What the prerequisite makes of a caster of the class whose Focus maximum (property 5) is
/// 1000 and who holds `held` of it, read as every spell check reads the caster
/// (`cast/tick.subject_of`).
fn verdict_for(
  row row: Int,
  class_id class_id: Int,
  held held: Int,
) -> prerequisite.Verdict {
  let resources =
    class_resource.paid(
      resources: class_resource_support.resources_with(
        class_id:,
        changes: [#(5, 1000.0)],
        level: 1,
      ),
      payments: [class_resource.Payment(slot: -1, amount: 1000 - held)],
    )
  let caster = cast_state.Caster(..support.caster(), resources:)
  prerequisite.check(
    prerequisite: prerequisites.fixture_row(row:),
    subject: cast_tick.subject_of(cast: cast_state.new(), caster:),
  )
}

pub fn a_type_71_and_73_condition_on_vital_15_reads_the_casters_focus_and_a_class_with_none_as_0_of_0_test() -> Nil {
  use <- owned_test.run(30_000)
  let medic = 4
  let warrior = 1
  // Prerequisite.prerequisiteTypeId.71: the vital's percentage of its maximum against the
  // value; .73: its current points against the value (comparisons 3 greater, 4 at least,
  // 5 less, 6 at most). Rows: 38318 type 71 at least 30 (Life Force); 39896 to 39899 at most
  // 20, 40, 60 and 80 and 39900 to 39903 greater than the same (Desperate Hope); 24340 type
  // 73 less than 50 and 22140 type 73 at least 200.
  [
    #(38_318, medic, 299, prerequisite.Fails, "29.9 percent is under 30"),
    #(38_318, medic, 300, prerequisite.Passes, "30 percent is at least 30"),
    #(39_896, medic, 200, prerequisite.Passes, "20 percent is at most 20"),
    #(39_896, medic, 201, prerequisite.Fails, "20.1 percent is over 20"),
    #(39_899, medic, 800, prerequisite.Passes, "80 percent is at most 80"),
    #(39_899, medic, 801, prerequisite.Fails, "80.1 percent is over 80"),
    #(
      39_900,
      medic,
      200,
      prerequisite.Fails,
      "20 percent is not greater than 20",
    ),
    #(
      39_900,
      medic,
      201,
      prerequisite.Passes,
      "20.1 percent is greater than 20",
    ),
    #(
      39_903,
      medic,
      801,
      prerequisite.Passes,
      "80.1 percent is greater than 80",
    ),
    #(24_340, medic, 49, prerequisite.Passes, "49 points are less than 50"),
    #(24_340, medic, 50, prerequisite.Fails, "50 points are not less than 50"),
    #(22_140, medic, 199, prerequisite.Fails, "199 points are under 200"),
    #(22_140, medic, 200, prerequisite.Passes, "200 points are at least 200"),
    // A Warrior holds no Focus: 0 of a maximum of 0 (ConstructUnit zeroes the word and
    // property 5 defaults to 0). A percentage of that is no number, which fails every
    // comparison; the points are 0.
    #(
      38_318,
      warrior,
      0,
      prerequisite.Fails,
      "0 of 0 percent is not at least 30",
    ),
    #(
      39_896,
      warrior,
      0,
      prerequisite.Fails,
      "0 of 0 percent is not at most 20",
    ),
    #(
      39_900,
      warrior,
      0,
      prerequisite.Fails,
      "0 of 0 percent is not greater than 20",
    ),
    #(24_340, warrior, 0, prerequisite.Passes, "0 points are less than 50"),
    #(22_140, warrior, 0, prerequisite.Fails, "0 points are not at least 200"),
  ]
  |> list.each(fn(row) {
    let #(prerequisite_id, class_id, held, expected, why) = row
    assert verdict_for(row: prerequisite_id, class_id:, held:) == expected
      as {
        "Prerequisite "
        <> int.to_string(prerequisite_id)
        <> " with "
        <> int.to_string(held)
        <> " held: "
        <> why
      }
  })
}
