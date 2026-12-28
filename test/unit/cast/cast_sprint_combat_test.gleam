//// The cast rule (`genesis_prime/unit/cast/cast`, `tick`) for the sprint the client's key
//// casts in combat: Spell4 1316 "Sprint - Tier 1", started by the server on the key frame
//// 0x17E 1 and ended by the key frame 0, by the end of combat or by its own persistence, on a
//// clock the test drives. Expected values come from these places.
//// - Spell4 1316 (`table_rows`): castTime 0, global cooldown kind 3, stack group 26,
////   innateCostType0 5 and innateCost0 25 (a cost of type 5 is slot 0's, refused with result
////   50: `spell_plan.cost_of`), prerequisiteIdCasterPersistence 38044.
//// - Prerequisite 38044: type 73, vital 5, AtLeast 25. The client never evaluates a
////   persistence column (`Spell4.prerequisiteIdCasterPersistence`), it keeps them to word the
////   results 282 and 283, so the end is the server's: `opcode.0x7f9` with 282, then `opcode.0x7fe`
////   as `cast_persistence_test` has it. Vital 5 is the player's slot 0, the sprint energy
////   (`class_resource.sprint_slot`; the type 5 reach measure in the fact file).
//// - Spell4Effects 1922: type 1, vital 5, -25, delay 250, tick 250, no duration, flags 2: the
////   drain, 25 points each tick. A tick k lands delay plus k times tickTime after the go
////   (`ticking.tick_at_ms`, the convention of every periodic row), so the first drain lands 500
////   ms after the start and the rate is 100 points a second, as the row's own delay and tick say.
//// - Spell4Effects 1923: type 11, property 16, mode 3, multiplier 0, flat 0: property 16 is
////   zeroed while the cast lives (`opcode.0x93a`: the change reaches the player as the caster's
////   change).
//// - Spell4Effects 73046: a periodic Proxy to Spell4 40931 "Warrior - Kinetic Drive - Add
////   Cell", whose effect 91480 is type 1, vital 6, +45 behind caster prerequisite 19619 (type
////   15, comparison 2, value 42908: it passes when the unit is under no cast of Spell4 42908,
////   Overdrive; `Prerequisite.prerequisiteTypeId.15`). The Proxy's own gate is Prerequisite
////   24579 (type 3 class 1, type 15 a live cast of 59197, type 28 InCombat): only a Warrior in
////   combat with Kinetic Drive up and no Overdrive gets the +45 of its class slot (vital 6 is
////   slot 1).

import genesis_prime/data/message/cast_result
import genesis_prime/data/message/crowd_control_state
import genesis_prime/data/table/id.{Spell4EffectsId, Spell4Id, UnitProperty2Id}
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/class_resource.{Gain, Payment}
import genesis_prime/shared/spell/spell_plan.{type Spell, Spell}
import genesis_prime/shared/spell/sprint
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/cost as cast_cost
import genesis_prime/unit/cast/press as cast_press
import genesis_prime/unit/cast/state.{
  type Caster, type Effect, type PressRefusal, type State,
} as cast_state
import genesis_prime/unit/cast/tick as cast_tick
import genesis_prime/unit/spell/sprint_spell
import gleam/dict
import gleam/list
import gleam/option.{None}
import gleam/result
import support/fixture_tables
import support/planted_table
import tools/owned_test
import unit/cast/cast_support as support
import unit/cast/class_resource_support

/// The unit id of the caster of `support.caster()`.
const caster_unit = 7

/// The Spell4 of the combat sprint.
const combat_id = 1316

/// The property 16, zeroed while the combat sprint lives.
const property_16 = 16

/// What a full sprint meter holds.
const full = 1000

fn combat_sprint() -> Spell {
  sprint_spell.combat_spell(
    tables: fixture_tables.shared(),
    riding: sprint.OnFoot,
  )
}

/// The caster of `class_id` with its sprint energy (slot 0) at `energy`, out of combat.
fn holding(class_id class_id: Int, energy energy: Int) -> Caster {
  let player = support.caster().player
  cast_state.Caster(
    ..support.caster_holding(
      resources: class_resource.paid(
        resources: class_resource_support.resources_of(class_id),
        payments: [
          Payment(slot: class_resource.sprint_slot, amount: full - energy),
        ],
      ),
    ),
    player: prerequisite.Player(..player, class_id:),
  )
}

/// The press of the combat sprint at `ms`: its answer or the refusal.
fn pressed(
  state state: State,
  caster caster: Caster,
  at ms: Int,
) -> Result(#(State, List(Effect)), PressRefusal) {
  support.sprint_pressed(state:, caster:, spell: combat_sprint(), at: ms)
}

/// The same for a press the caster can pay, which starts the cast.
fn started(
  state state: State,
  caster caster: Caster,
  at ms: Int,
) -> #(State, List(Effect)) {
  support.sprint_started(state:, caster:, spell: combat_sprint(), at: ms)
}

/// The caster after the effects' payments and gains: what the next check reads.
fn after(caster caster: Caster, effects effects: List(Effect)) -> Caster {
  cast_cost.after_payments(caster:, effects:)
}

/// The slot 0 points of the caster.
fn energy_of(caster caster: Caster) -> Float {
  class_resource.value(
    resources: caster.resources,
    slot: class_resource.sprint_slot,
  )
}

/// A cast of the Spell4 that stands for its cast time: a spell the rule is under, as the
/// prerequisites of type 15 read it (`cast_prerequisite_test`).
fn standing(
  state state: State,
  caster caster: Caster,
  spell4_id spell4_id: Int,
) -> State {
  let spell = Spell(..support.child(spell4_id:, base: 3), cast_time_ms: 60_000)
  cast.level_up_started(cast: state, caster:, spell:, now: support.at(ms: 900)).0
}

pub fn sprint_started_pays_25_and_starts_1316_as_0x7ff_with_no_0x7fd_and_no_global_cooldown_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, effects) =
    started(
      state: cast_state.new(),
      caster: holding(class_id: 1, energy: full),
      at: 1000,
    )
  assert support.payments(effects:) == [Payment(slot: 0, amount: 25)]
    as "innateCostType0 5, innateCost0 25: a cost of type 5 is 25 of slot 0"
  assert list.count(effects, fn(effect) {
      case effect {
        cast_state.Pay(..) -> True
        _ -> False
      }
    })
    == 1
    as "the payment goes out as one Pay"
  let ids = support.ids(frames: support.writes(effects:))
  assert list.first(ids) == Ok(0x07FF)
    as "opcode.0x7ff: the cast starts with its start, before any write the payment brings"
  assert !list.contains(ids, 0x07FD)
    as "no 0x7fd: that answers a press, and the client's key frame is no cast press"
  let assert [start] = support.started_in(effects:)
  assert start.spell4_id == combat_id && start.root_spell4_id == combat_id
    as "Spell4 1316 is spell and root"
  assert start.parent_spell4_id == 0
    && start.caster_unit_id == caster_unit
    && start.primary_target_unit_id == caster_unit
    as "no parent, the caster its own primary target"
  let assert [go] = support.goes_in(effects:)
  assert go.cast_id == start.cast_id
    as "castTime 0: the go answers the start at once"
  assert state.global_cooldown_ends_ms == None
    as "global cooldown kind 3 starts none"
  assert dict.size(state.casts) + dict.size(state.lingering) == 1
    as "one cast stands"
  assert list.unique(
      list.map(support.started_timers(effects:), fn(started) { started.1 }),
    )
    == [500]
    as "what the go arms is the first tick, 500 ms on: rows 1922 and 73046 both hold delay 250 and tick 250"
}

pub fn sprint_started_below_25_starts_no_cast_and_pays_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each([24, 10, 0], fn(energy) {
    assert pressed(
        state: cast_state.new(),
        caster: holding(class_id: 1, energy:),
        at: 1000,
      )
      == Error(cast_state.PressRefused(result: cast_result.from_value(50)))
      as "a cost of type 5 holds 25 of slot 0: below it the press is refused with result 50 (spell_plan.cost_of), and no cast starts"
  })
  assert pressed(
      state: cast_state.new(),
      caster: holding(class_id: 1, energy: 25),
      at: 1000,
    )
    != Error(cast_state.PressRefused(result: cast_result.from_value(50)))
    as "at 25 the cost is met"
}

pub fn a_running_cast_does_not_stop_the_combat_sprint_because_1316_ignores_casting_test() -> Nil {
  use <- owned_test.run(60_000)
  let caster = holding(class_id: 1, energy: full)
  // Telekinetic Strike (bag 0) shows a cast bar, so its cast from 1000 is the unit's current
  // cast and ends about 1250 ms later (`cast_test`: 550 ms left at 1700).
  let #(running, _) =
    support.pressed_by(
      state: cast_state.new(),
      caster:,
      bag_index: 0,
      target: 0,
      at: 1000,
    )
  assert cast_cost.casting(running)
    as "the setup is a live cast that blocks a press of a spell that does not ignore casting"
  assert result.is_ok(pressed(state: running, caster:, at: 1100))
    as "Spell4 1316 holds propertyFlags 525313, whose bit 0x1 makes a press of it never refused 13 for a live cast (spell_plan.Spell.ignores_casting): the sprint starts during another cast"
  let blocked = Spell(..combat_sprint(), ignores_casting: False)
  list.each([1100, 1800], fn(at) {
    assert support.sprint_pressed(state: running, caster:, spell: blocked, at:)
      == Error(cast_state.PressRefused(result: cast_result.SpellAlreadyCasting))
      as "the press goes through the verdict of any press (cast_press.verdict): a spell without that bit is refused 13 whether the cast has more than 500 ms left (1100) or less (1800), since the client's key frame is not sent again, so the press is not held"
  })
}

pub fn a_dead_caster_cannot_start_the_combat_sprint_test() -> Nil {
  use <- owned_test.run(60_000)
  let dead = cast_state.Caster(..holding(class_id: 1, energy: full), dead: True)
  assert pressed(state: cast_state.new(), caster: dead, at: 1000)
    == Error(cast_state.PressRefused(result: cast_result.CasterCannotBeDead))
    as "Spell4Conditions row 1 of Spell4 1316 masks bit 0, a dead caster (cast_press.verdict, spell_plan.refused_life): the press is refused as a press of any spell is"
}

pub fn a_cooldown_of_the_spell_refuses_the_next_combat_sprint_press_test() -> Nil {
  use <- owned_test.run(60_000)
  let caster = holding(class_id: 1, energy: full)
  let spell = Spell(..combat_sprint(), cooldown_ms: 5000)
  let #(state, _) =
    support.sprint_started(state: cast_state.new(), caster:, spell:, at: 1000)
  let #(ended, _) =
    cast.sprint_ended(cast: state, spell:, now: support.at(ms: 1100))
  assert support.sprint_pressed(state: ended, caster:, spell:, at: 2000)
    == Error(cast_state.PressRefused(result: cast_result.SpellCooldown))
    as "a cooldown of the spell (spell_plan.Spell.cooldown_ms, here 5000 ms from the press at 1000) refuses a press with most of it left, as press_checked does"
  assert result.is_ok(support.sprint_pressed(
    state: ended,
    caster:,
    spell:,
    at: 6100,
  ))
    as "and lets the press through when it is over"
}

pub fn the_verdict_of_1316_is_decided_with_its_target_gate_test() -> Nil {
  use <- owned_test.run(60_000)
  let caster = holding(class_id: 1, energy: full)
  assert case
    cast_press.verdict(
      cast: cast_state.new(),
      caster:,
      spell: combat_sprint(),
      now_ms: 1000,
      is_release: False,
      target_subject: None,
      level_refusal: None,
    )
  {
    cast_state.Accept(..) -> True
    _ -> False
  }
    as "a press of 1316 is decided: its TargetCast prerequisite 35864 is type 56, which cast_tick.cast_conditions reads on the caster's own unit, and a player that holds no state passes it"
  assert result.is_ok(pressed(state: cast_state.new(), caster:, at: 1000))
    as "so the key frame's press starts the cast"
}

pub fn a_combat_sprint_is_refused_while_the_player_holds_disable_test() -> Nil {
  use <- owned_test.run(60_000)
  // The client's key frame checks the sprint's TargetCast, Prerequisite 35864 (type 56,
  // comparison 2, value 12: the unit does not hold Disable), on the player's own unit as both
  // units (`0x1404a2100` case 56, `0x14045d440.count`); the player holds Disable while a cast
  // of its own holds it (`Caster.restrictions`).
  let caster = holding(class_id: 1, energy: full)
  let holding_state = fn(state) {
    cast_state.State(
      ..cast_state.new(),
      restrictions: dict.insert(
        dict.new(),
        unit_properties.Source(cast_id: 5, effect_id: Spell4EffectsId(1)),
        cast_state.HeldRestriction(state:, instance_id: 1),
      ),
    )
  }
  assert pressed(
      state: holding_state(crowd_control_state.Disable),
      caster:,
      at: 1000,
    )
    == Error(cast_state.PressRefused(result: cast_result.PrereqTargetCast))
    as "the player held under Disable (state 12) fails the gate that needs it not held: refused 281, and no cast starts"
  assert result.is_ok(pressed(
    state: holding_state(crowd_control_state.Stun),
    caster:,
    at: 1000,
  ))
    as "a player held under another state (Stun) passes the gate: the sprint starts"
  assert result.is_ok(pressed(state: cast_state.new(), caster:, at: 1000))
    as "a player that holds no state passes it: the sprint starts"
}

pub fn the_drain_takes_25_from_slot_0_500_ms_after_the_start_and_again_every_250_ms_until_the_cast_ends_test() -> Nil {
  use <- owned_test.run(60_000)
  let caster = holding(class_id: 1, energy: full)
  let #(state, effects) = started(state: cast_state.new(), caster:, at: 1000)
  let #(state, steps) =
    support.run_timers_until_as(
      caster:,
      state:,
      effects:,
      from_ms: 1000,
      until_ms: 2000,
    )
  assert list.map(steps, fn(step) { #(step.0, support.gains(effects: step.1)) })
    == [
      #(1500, [[Gain(slot: 0, amount: -25)]]),
      #(1750, [[Gain(slot: 0, amount: -25)]]),
      #(2000, [[Gain(slot: 0, amount: -25)]]),
    ]
    as "Spell4Effects 1922 (delay 250, tick 250): tick k lands 250 + k * 250 ms after the go, so 500, 750 and 1000 ms after the start, each one change of slot 0 by -25 and no other"
  // The cast ends at 2100: the tick due at 2250 changes nothing.
  let #(state, due) = {
    let #(state, _, left) =
      support.run_timers_checked(
        caster:,
        state:,
        pending: support.due_of(effects:, now_ms: 1000),
        until_ms: 1750,
        after: fn(state, _, _) { #(state, []) },
      )
    #(state, left)
  }
  let #(state, ended) =
    cast.sprint_ended(
      cast: state,
      spell: combat_sprint(),
      now: support.at(ms: 1800),
    )
  assert support.finished_ids(support.writes(effects: ended)) != []
    as "the end writes the 0x7fe"
  list.each(due, fn(timer) {
    let #(_, fired) =
      support.fired_raw_as(caster:, state:, timer: timer.1, at: timer.0)
    assert support.gains(effects: fired) == []
      as "a tick of a cast that ended takes nothing"
  })
}

pub fn a_drain_that_leaves_slot_0_under_25_ends_the_cast_by_persistence_38044_and_one_that_leaves_25_keeps_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, effects) =
    started(
      state: cast_state.new(),
      caster: holding(class_id: 1, energy: full),
      at: 1000,
    )
  let assert [start] = support.started_in(effects:)
  let at_25 =
    cast.persisted(
      cast: state,
      caster: holding(class_id: 1, energy: 25),
      now: support.at(ms: 1500),
      place_of: fn(_) { Error(Nil) },
    )
  assert at_25 == #(state, [])
    as "Prerequisite 38044 (type 73, vital 5, AtLeast 25) holds at 25: nothing happens"
  let #(ended, effects) =
    cast.persisted(
      cast: state,
      caster: holding(class_id: 1, energy: 24),
      now: support.at(ms: 1500),
      place_of: fn(_) { Error(Nil) },
    )
  assert support.failed(effects:) == [#(start.cast_id, 282, caster_unit, 0)]
    as "38044 fails at 24: 0x7f9 {the cast, 282 Prereq_CasterPersistence, the caster, 0}"
  assert support.ids(frames: support.writes(effects:)) == [0x07F9, 0x07FE]
    && support.finished_ids(support.writes(effects:)) == [start.cast_id]
    as "then the 0x7fe that takes the cast out of the client's table, as sprint_cast_ends_with_0x7fe_and_leaves_no_lingering_node_test has it for 80529"
  assert ended.casts == dict.new() && ended.lingering == dict.new()
    as "no cast and no lingering node stand"
  assert list.contains(
    support.caster_change_ends(effects:),
    support.source_of(cast_id: start.cast_id, effect_id: 1921),
  )
    as "and the property change of effect 1921 ends"
}

pub fn the_persistence_columns_stay_unread_test() -> Nil {
  use <- owned_test.run(60_000)
  // The kept edit makes Prerequisite 38044, the caster persistence of Spell4 1316, the shape of
  // Prerequisite 30737 (the caster and target persistence of Spell4 83898, a 3,000 ms cast): not
  // moving (type 87, comparison 2) and not jumping (type 86, comparison 2). No effect row of
  // the 59 under type 86 or the 28 under type 87 names a persistence column, so the spell
  // column is the only persistence that reads the word, and it reads the caster's, the first
  // unit of a caster persistence.
  use tables <- fixture_tables.changed(table: "Prerequisite", id: 38_044, with: [
    #("prerequisiteTypeId0", planted_table.Integer(87)),
    #("prerequisiteTypeId1", planted_table.Integer(86)),
    #("prerequisiteComparisonId0", planted_table.Integer(2)),
    #("prerequisiteComparisonId1", planted_table.Integer(2)),
    #("objectId0", planted_table.Integer(0)),
    #("objectId1", planted_table.Integer(0)),
    #("value0", planted_table.Integer(0)),
    #("value1", planted_table.Integer(0)),
  ])
  let still = holding(class_id: 1, energy: full)
  let #(state, effects) =
    support.sprint_started(
      state: cast_state.new(),
      caster: still,
      spell: sprint_spell.combat_spell(tables:, riding: sprint.OnFoot),
      at: 1000,
    )
  let assert [start] = support.started_in(effects:)
  assert cast.persisted(
      cast: state,
      caster: still,
      now: support.at(ms: 1500),
      place_of: fn(_) { Error(Nil) },
    )
    == #(state, [])
    as "a caster whose word is 0 neither moves nor jumps: the cast stays"
  let ended_by = fn(flags: Int) {
    let #(_, effects) =
      cast.persisted(
        cast: state,
        caster: cast_state.Caster(..still, state_flags: flags),
        now: support.at(ms: 1500),
        place_of: fn(_) { Error(Nil) },
      )
    support.failed(effects:)
  }
  assert ended_by(0x2) == [#(start.cast_id, 282, caster_unit, 0)]
    as "the move bit set: 0x7f9 with 282, the caster persistence"
  assert ended_by(0x40) == [#(start.cast_id, 282, caster_unit, 0)]
    as "the jump bit set: the same"
  assert ended_by(0x3ffbd) == []
    as "every other bit set, and those two clear: the cast stays"
}

pub fn the_persistence_subject_holds_vital_5_as_the_value_of_slot_0_for_every_class_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(class_resource.playable_class_ids(), fn(class_id) {
    let caster = holding(class_id:, energy: 25)
    let subject = cast_tick.subject_of(cast: cast_state.new(), caster:)
    assert dict.get(subject.vitals, 5)
      == Ok(prerequisite.Vital(current: 25.0, maximum: 1000.0))
      as "a prerequisite of vital 5 reads the player's slot 0, the sprint energy, whatever the class's own slot is"
    let drained = holding(class_id:, energy: 24)
    assert dict.get(
        cast_tick.subject_of(cast: cast_state.new(), caster: drained).vitals,
        5,
      )
      == Ok(prerequisite.Vital(current: 24.0, maximum: 1000.0))
      as "and follows it"
  })
}

pub fn a_press_at_25_to_49_pays_and_the_cast_ends_at_its_first_persistence_check_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each([25, 37, 49], fn(energy) {
    let caster = holding(class_id: 1, energy:)
    let #(state, effects) = started(state: cast_state.new(), caster:, at: 1000)
    assert support.payments(effects:) == [Payment(slot: 0, amount: 25)]
      as "the press pays 25"
    let paid = after(caster:, effects:)
    assert energy_of(caster: paid) <. 25.0
      as "which leaves 0 to 24 points, under the 25 that 38044 asks"
    let #(_, checked) =
      cast.persisted(
        cast: state,
        caster: paid,
        now: support.at(ms: 1001),
        place_of: fn(_) { Error(Nil) },
      )
    assert list.map(support.failed(effects: checked), fn(failure) { failure.1 })
      == [282]
      as "the first check ends the cast with 282"
  })
  let caster = holding(class_id: 1, energy: 50)
  let #(state, effects) = started(state: cast_state.new(), caster:, at: 1000)
  let #(_, checked) =
    cast.persisted(
      cast: state,
      caster: after(caster:, effects:),
      now: support.at(ms: 1001),
      place_of: fn(_) { Error(Nil) },
    )
  assert checked == []
    as "50 pays to 25, which 38044 still allows: the cast stands"
}

pub fn a_combat_sprint_zeroes_property_16_and_its_end_restores_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, effects) =
    started(
      state: cast_state.new(),
      caster: holding(class_id: 1, energy: full),
      at: 1000,
    )
  let assert [start] = support.started_in(effects:)
  let zeroing = support.source_of(cast_id: start.cast_id, effect_id: 1923)
  let assert [#(_, modifier)] =
    list.filter(support.property_starts(effects:), fn(started) {
      started.0 == zeroing
    })
    as "Spell4Effects 1923 starts one change of the caster's own, which reaches the player as a 0x93a"
  assert modifier
    == unit_properties.Change(
      property: UnitProperty2Id(property_16),
      mode: 3,
      multiplier: 0.0,
      flat: 0.0,
      per_level: 0.0,
    )
    as "property 16 becomes x * 0 + 0"
  let #(_, ended) =
    cast.sprint_ended(
      cast: state,
      spell: combat_sprint(),
      now: support.at(ms: 2000),
    )
  assert list.contains(support.caster_change_ends(effects: ended), zeroing)
    as "the end takes the modifier off, so property 16 is its own again"
}

pub fn a_warriors_combat_sprint_adds_45_of_slot_1_at_each_drain_tick_only_while_spell_42908_does_not_live_test() -> Nil {
  use <- owned_test.run(60_000)
  let warrior =
    cast_state.Caster(..holding(class_id: 1, energy: full), in_combat: True)
  // Every Spell4 whose live cast Prerequisite 24579 and 19619 name: Kinetic Drive 59197, which
  // 24579 asks for, and Overdrive 42908, which 19619 asks not to be under.
  let with_kinetic_drive =
    standing(state: cast_state.new(), caster: warrior, spell4_id: 59_197)
  let with_both =
    standing(state: with_kinetic_drive, caster: warrior, spell4_id: 42_908)
  let slot_1_gains = fn(state: State, caster: Caster) -> List(
    #(Int, List(class_resource.Gain)),
  ) {
    let #(state, effects) = started(state:, caster:, at: 1000)
    let #(_, steps) =
      support.run_timers_until_as(
        caster: after(caster:, effects:),
        state:,
        effects:,
        from_ms: 1000,
        until_ms: 2000,
      )
    list.filter_map(steps, fn(step) {
      case slot_1_gains_in(effects: step.1) {
        [] -> Error(Nil)
        gains -> Ok(#(step.0, gains))
      }
    })
  }
  assert slot_1_gains(with_kinetic_drive, warrior)
    == [
      #(1500, [Gain(slot: 1, amount: 45)]),
      #(1750, [Gain(slot: 1, amount: 45)]),
      #(2000, [Gain(slot: 1, amount: 45)]),
    ]
    as "Proxy 73046 (delay 250, tick 250) casts Spell4 40931 at each tick, 500, 750 and 1000 ms after the start, whose effect 91480 gives +45 of vital 6, slot 1, with Kinetic Drive up and no 42908"
  assert slot_1_gains(with_both, warrior) == []
    as "with a live 42908 the caster prerequisite 19619 (type 15, comparison 2) fails: no gain"
  assert slot_1_gains(cast_state.new(), warrior) == []
    as "without a live Kinetic Drive 59197 the Proxy's gate 24579 fails: no tick casts it"
  assert slot_1_gains(
      with_kinetic_drive,
      cast_state.Caster(..warrior, in_combat: False),
    )
    == []
    as "out of combat 24579's type 28 fails"
  let engineer =
    cast_state.Caster(..holding(class_id: 2, energy: full), in_combat: True)
  assert slot_1_gains(with_kinetic_drive, engineer) == []
    as "another class fails 24579's type 3 (class 1): the other classes get nothing"
}

/// The gains of slot 1 among the effects.
fn slot_1_gains_in(effects effects: List(Effect)) -> List(class_resource.Gain) {
  list.filter(list.flatten(support.gains(effects:)), fn(gain) {
    case gain {
      Gain(slot: 1, ..) -> True
      Gain(..)
      | class_resource.ClassVitalGain(..)
      | class_resource.FocusShare(..) -> False
    }
  })
}

/// Spell4 56476 (Spell4 table: innateCost0 25; Spell4Effects 134728: -25 of vital 5 every
/// 250 ms).
pub fn a_mounts_combat_sprint_pays_sprint_energy_test() -> Nil {
  use <- owned_test.run(60_000)
  let spell =
    sprint_spell.combat_spell(
      tables: fixture_tables.shared(),
      riding: sprint.OnMount,
    )
  assert spell.spell4_id == Spell4Id(56_476)
  let caster = holding(class_id: 1, energy: full)
  let #(state, effects) =
    support.sprint_started(state: cast_state.new(), caster:, spell:, at: 1000)
  assert support.payments(effects:) == [Payment(slot: 0, amount: 25)]
    as "the press pays 25"
  let #(_, steps) =
    support.run_timers_until_as(
      caster:,
      state:,
      effects:,
      from_ms: 1000,
      until_ms: 2000,
    )
  assert list.map(steps, fn(step) { #(step.0, support.gains(effects: step.1)) })
    == [
      #(1500, [[Gain(slot: 0, amount: -25)]]),
      #(1750, [[Gain(slot: 0, amount: -25)]]),
      #(2000, [[Gain(slot: 0, amount: -25)]]),
    ]
    as "25 more each 250 ms, as the foot sprint's drain is timed"
}
