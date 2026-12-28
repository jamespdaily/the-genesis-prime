//// A class's innate passive started at each join (`genesis_prime/unit/cast/cast`
//// `standing_changed`, with the plans of the client's tables). The client never
//// casts a passive and shows no buff for it, so the server starts it as a cast
//// of the player's own with no client press. Expected values come from these
//// places.
//// - `Class.spell4IdInnateAbilityPassive00`: Warrior 44926, Engineer 45000 and
////   Stalker 45057, whose Spell4Base ids are 29035, 29076 and 29131; their
////   uiFlags 4 shows no buff and propertyFlags 0x100 keeps the cast when its
////   caster is removed; every one holds globalCooldownEnum 1 with a global row
////   (100 or 146) and a caster condition row 4 (mask 0: alive or dead).
//// - `table_rows -- Spell4Effects spellId=44926`: 103997, 174526 and 174527
////   (type 11, the DamageDealtMultiplier properties 141 to 143 x 1.0 + 0, until
////   removed), 104001 (Fluff behind 24595), 108420 (VitalModifier -1200 behind
////   24604) and 112840 (removes Spell4 42908, Overdrive).
//// - `spellId=45000`: 104980, 177521 and 177522 (the same three properties), 108412
////   (Proxy to 46297 behind Prerequisite 30012) and 229304 (type 145, not read).
//// - `table_rows -- Prerequisite 30012 30010 38897 29795`: 30012 negates 30010 (type 11,
////   comparison 2), which is AND of 38897 and "under Spell4 57168"; 38897 is OR of 29795
////   and "under a spell of group 503"; 29795 is AND of "slot 1 above 29" and "slot 1 below
////   71" (type 64). A caster whose slot 1 holds 0 or 1000 and is under no cast fails 29795,
////   so 38897, 30010 and so passes 30012: the Proxy to 46297 starts.
//// - `spellId=45057`: 147119, 147132, 159136, 202043 and 211002 (type 14 procs, read,
////   `cast_proc_test`), 147125 (Proxy to 60724 after 50 ms, ungated), 173780 (VitalModifier
////   behind 37067: in combat) and 173872 (Proxy to 60868 behind 28773); `spellId=60724`:
////   146910, type 24, not read.
//// - `Spell4.spellCastStealthChange`, `cast.target_node_end`: a cast whose nodes last
////   until removed lingers and writes its 0x7fe only when its nodes end.
//// The server's choices, in the rule's doc: a passive starts no global cooldown, is
//// never the current cast and opens no threshold, lingers with no 0x7fe, and is the
//// one cast a death leaves; a camp drops it.
//// Skipped where the client's tables are not on the machine, but for the tests that
//// plant a spell.

import genesis_prime/data/table/id.{Spell4BaseId, Spell4Id}
import genesis_prime/platform/step/step.{LogDebug}
import genesis_prime/shared/spell/spell_plan.{
  type Plans, type Spell, GlobalCooldown, ShowsCastBar, Spell,
}
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/proc as cast_proc
import genesis_prime/unit/cast/state.{type Caster, type Effect, type State} as cast_state
import genesis_prime/unit/cast/tick as cast_tick
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/client_tables
import tools/owned_test
import unit/cast/cast_support as support
import unitest

/// The passive of the Spell4Base started at the time, its go answered with no unit
/// struck.
fn started_in(
  plans plans: Plans,
  caster caster: Caster,
  base base: Int,
  at ms: Int,
) -> #(State, List(Effect)) {
  let #(state, effects) =
    support.standing_started(
      cast: cast_state.new(),
      caster:,
      plans:,
      base: Spell4BaseId(base),
      now: support.at(ms:),
    )
  support.answered_as(caster:, state:, effects:, at: ms, struck: [], rolls: [])
}

fn started(base base: Int) -> #(State, List(Effect)) {
  started_in(
    plans: support.real_plans(),
    caster: support.caster(),
    base:,
    at: 1000,
  )
}

/// The Spell4Effects ids every go of the effects lists, in id order.
fn listed(effects effects: List(Effect)) -> List(Int) {
  list.sort(support.listed_effect_ids(effects:), int.compare)
}

fn lines(effects effects: List(Effect)) -> List(String) {
  support.cast_lines(frames: support.writes(effects:))
}

// ---- what each passive starts ----

pub fn the_warriors_passive_starts_with_0x7ff_no_0x7fd_and_lists_the_fluff_and_the_three_properties_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let #(state, effects) = started(base: 29_035)
  assert lines(effects:)
    == ["started k1 44926 root 44926 parent 0", "went k1 p0"]
    as "opcode.0x7ff: the start of a cast no press made, so no 0x7fd confirms it; its one go follows (castTime 0), and no 0x7fe ends it"
  assert listed(effects:) == [103_997, 104_001, 112_840, 174_526, 174_527]
    as "Spell4Effects 104001 (Fluff, behind 24595, which a caster not under Spell4 59078 passes), the properties 103997, 174526, 174527 and the removal 112840, which a go lists as it lists every type 80 row it applies; 108420 is a gain, which a go does not list"
  assert support.removed_targets(support.writes(effects:)) == []
    as "112840 removes Spell4 42908, which no cast of the caster is"
  let #(_, timers) = support.run_timers(state:, effects:, from_ms: 1000)
  assert timers == [] as "no timer is left: its nodes last until removed"
}

pub fn the_engineers_passive_lists_its_three_properties_and_its_conversion_and_starts_46297_behind_the_nested_gate_it_passes_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let #(_, effects) = started(base: 29_076)
  assert lines(effects:)
    == [
      "started k1 45000 root 45000 parent 0",
      "went k1 p0",
      "started k2 46297 root 45000 parent 45000",
      "went k2 p0",
      "finished k2",
    ]
    as "Prerequisite 30012 passes for a caster holding 1000 in slot 1 and under no cast (the module's evidence above), so Proxy 108412 starts 46297"
  assert listed(effects:) == [104_980, 177_521, 177_522, 229_304]
    as "Spell4Effects 104980, 177521 and 177522: the properties 141 to 143, and 229304, the conversion of property 47 into 60 (type 145); 46297 lists no row the server reads"
  assert list.filter(support.logs(effects:), fn(line) {
      string.contains(line.1, "30012")
    })
    == []
    as "the type 11 gate is read, so no line says it cannot be"
  assert list.all(support.logs(effects:), fn(line) { line.0 == LogDebug })
    as "what is skipped is a debug line"
}

pub fn the_stalkers_passive_lists_its_five_procs_and_starts_60724_50_ms_later_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let #(state, effects) = started(base: 29_131)
  assert lines(effects:)
    == ["started k1 45057 root 45057 parent 0", "went k1 p0"]
    as "the go lists the procs 147119, 147132, 159136, 202043 and 211002 (type 14) and the cast lingers with no 0x7fe"
  assert listed(effects:) == [147_119, 147_132, 159_136, 202_043, 211_002]
  assert support.started_timers(effects:) |> list.map(fn(timer) { timer.1 })
    == [50]
    as "Spell4Effects 147125, the ungated Proxy to 60724, waits its delayTime of 50 ms; 173780 (behind 37067: in combat) and the Proxy to 60868 (behind 28773: under Spell4 59312) are withheld out of combat"
  let #(_, steps) = support.run_timers(state:, effects:, from_ms: 1000)
  let assert [#(due, child)] = steps
  assert due == 1050
  assert lines(effects: child)
    == [
      "started k1 60724 root 45057 parent 45057",
      "went k1 p0",
      "finished k1",
    ]
    as "60724's one row, 146910 (type 24), is not read: its go lists nothing and its cast ends"
}

// ---- the passive is no ordinary cast ----

/// A planted passive spell: a cast time of 1000 ms with a cast bar, a global
/// cooldown of 1500 ms that refuses while it runs, which an ordinary press makes the
/// current cast and starts the global cooldown with.
fn slow_passive() -> Spell {
  Spell(
    ..support.child(spell4_id: 250_001, base: 250_001),
    cast_time_ms: 1000,
    cast_bar: ShowsCastBar,
    global_cooldown: GlobalCooldown(
      refused_while_running: True,
      starts_for_ms: Some(1500),
    ),
  )
}

fn planted_plans() -> Plans {
  support.with_spells(plans: support.plans(), spells: [slow_passive()])
}

/// A caster whose bag holds the planted spell at index 0 and Telekinetic Strike
/// at 1.
fn caster_of_planted() -> Caster {
  cast_state.Caster(..support.caster(), abilities: [
    Spell4BaseId(250_001),
    Spell4BaseId(19_102),
  ])
}

pub fn an_ordinary_press_of_the_planted_spell_is_the_current_cast_and_starts_the_global_cooldown_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _) =
    support.pressed_raw_in(
      plans: planted_plans(),
      state: cast_state.new(),
      caster: caster_of_planted(),
      bag_index: 0,
      target: 0,
      at: 1000,
    )
  let #(_, pressed) =
    support.pressed_raw_in(
      plans: planted_plans(),
      state:,
      caster: caster_of_planted(),
      bag_index: 1,
      target: 0,
      at: 1100,
    )
  assert support.refusal_results(effects: pressed) == [13]
    as "the control: a cast with a cast bar is the current cast, which refuses a press while it lasts (13, 0x1403b14c0)"
}

pub fn a_passive_starts_no_global_cooldown_is_never_the_current_cast_and_opens_no_threshold_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, effects) =
    support.standing_started(
      cast: cast_state.new(),
      caster: caster_of_planted(),
      plans: planted_plans(),
      base: Spell4BaseId(250_001),
      now: support.at(ms: 1000),
    )
  assert lines(effects:) == ["started k1 250001 root 250001 parent 0"]
    as "0x7ff alone: no 0x7fd, and its go waits for its cast time"
  let #(_, pressed) =
    support.pressed_raw_in(
      plans: planted_plans(),
      state:,
      caster: caster_of_planted(),
      bag_index: 1,
      target: 0,
      at: 1100,
    )
  assert support.refusal_results(effects: pressed) == []
    as "the passive is not the current cast, so it refuses nothing, and its 1500 ms global cooldown is not started, so the press is not held by it (14)"
  assert support.frames_of(message_id: 0x0816, effects:) == []
    as "opcode.0x816: no threshold opens for a passive"
  let beside = Spell(..slow_passive(), spell4_id: Spell4Id(250_002))
  let #(state, effects) =
    cast.standing_changed(
      cast: state,
      caster: caster_of_planted(),
      wanted: support.without_item([slow_passive(), beside]),
      now: support.at(ms: 1050),
    )
  assert lines(effects:) == ["started k1 250002 root 250002 parent 0"]
    as "a spell the call adds starts as the first did: 0x7ff alone, no 0x7fd, and the first stands on"
  let #(_, pressed) =
    support.pressed_raw_in(
      plans: planted_plans(),
      state:,
      caster: caster_of_planted(),
      bag_index: 1,
      target: 0,
      at: 1100,
    )
  assert support.refusal_results(effects: pressed) == []
    as "neither standing spell is the current cast or starts a global cooldown"
  assert support.frames_of(message_id: 0x0816, effects:) == []
    as "and neither opens a threshold"
}

// ---- death, camp and entry ----

/// The Warrior's passive pressed as an ordinary ability: its nodes linger as a
/// passive's do.
fn warrior_pressed_as_an_ability() -> #(State, List(Effect)) {
  let caster =
    cast_state.Caster(..support.caster(), abilities: [Spell4BaseId(29_035)])
  let #(state, effects) =
    support.pressed_raw_in(
      plans: support.real_plans(),
      state: cast_state.new(),
      caster:,
      bag_index: 0,
      target: 0,
      at: 1000,
    )
  support.answered_as(
    caster:,
    state:,
    effects:,
    at: 1000,
    struck: [],
    rolls: [],
  )
}

pub fn death_leaves_the_passive_with_its_nodes_and_modifiers_where_it_ends_an_ordinary_cast_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let #(ordinary, _) = warrior_pressed_as_an_ability()
  let #(_, ordinary_death) =
    cast.died(
      cast: ordinary,
      caster: support.dead_caster(),
      now: support.at(ms: 5000),
    )
  assert list.length(support.frames_of(
      message_id: 0x07FE,
      effects: ordinary_death,
    ))
    == 1
    as "the control: the same spell pressed as an ability lingers, and its caster's death ends it with its 0x7fe (cast.died)"
  assert list.length(support.caster_change_ends(effects: ordinary_death)) == 3
    as "and takes its three property modifiers off"
  let #(passive, _) = started(base: 29_035)
  let #(left, died) =
    cast.died(
      cast: passive,
      caster: support.dead_caster(),
      now: support.at(ms: 5000),
    )
  assert support.frames_of(message_id: 0x07FE, effects: died) == []
    as "Spell4.44926: caster condition row 4 holds alive or dead, and propertyFlags 0x100 keeps the cast when its caster is removed, so death leaves the passive"
  assert support.caster_change_ends(effects: died) == [] as "and its modifiers"
  let #(_, after) =
    cast.died(
      cast: left,
      caster: support.dead_caster(),
      now: support.at(ms: 6000),
    )
  assert support.frames_of(message_id: 0x07FE, effects: after) == []
    as "a second death still leaves it"
  let proc_cast =
    Spell(
      ..support.child(spell4_id: 250_900, base: 250_900),
      caster_death: spell_plan.AliveOrDead,
      caster_bits: spell_plan.ConditionBits(mask: 0, value: 0),
    )
  let holder =
    support.standing_holder(
      250_101,
      fires_on: spell_plan.Died,
      casts: proc_cast,
    )
  let #(standing, _) =
    cast.standing_changed(
      cast: cast_state.new(),
      caster: support.caster(),
      wanted: support.without_item([holder]),
      now: support.at(ms: 1000),
    )
    |> then_answered(caster: support.caster(), at: 1000)
  let #(standing, first_death) =
    cast.died(
      cast: standing,
      caster: support.dead_caster(),
      now: support.at(ms: 5000),
    )
    |> support.then_procs(caster: support.dead_caster(), at: 5000)
  assert support.frames_of(message_id: 0x07FE, effects: first_death) == []
    as "a standing spell is left as the passive is: no 0x7fe, though a spell its proc casts ends"
  assert support.caster_change_ends(effects: first_death) == []
    as "its modifier stays on"
  assert list.map(support.started_in(effects: first_death), fn(start) {
      start.spell4_id
    })
    == [250_900]
    as "its Died proc fires at the first death"
  let #(_, second_death) =
    cast.died(
      cast: standing,
      caster: support.dead_caster(),
      now: support.at(ms: 6000),
    )
    |> support.then_procs(caster: support.dead_caster(), at: 6000)
  assert list.map(support.started_in(effects: second_death), fn(start) {
      start.spell4_id
    })
    == [250_900]
    as "and is held, so it fires at the next death, the first death's window over"
}

/// The go of each cast a step started answered with no unit struck.
fn then_answered(
  step step: #(State, List(Effect)),
  caster caster: Caster,
  at ms: Int,
) -> #(State, List(Effect)) {
  support.answered_as(
    caster:,
    state: step.0,
    effects: step.1,
    at: ms,
    struck: [],
    rolls: [],
  )
}

pub fn a_camp_or_the_holocrypt_drops_the_passive_writing_nothing_and_the_next_join_starts_it_again_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let #(passive, _) = started(base: 29_035)
  let #(dropped, effects) = cast_tick.left(cast: passive)
  assert support.writes(effects:) == []
    as "a camp writes nothing for any cast (cast.left)"
  assert dict.is_empty(dropped.standing)
    as "the camp forgets every standing cast, so the next join's list starts them all"
  let #(_, again) =
    support.standing_started(
      cast: dropped,
      caster: support.caster(),
      plans: support.real_plans(),
      base: Spell4BaseId(29_035),
      now: support.at(ms: 9000),
    )
  assert lines(effects: again) == ["started k1 44926 root 44926 parent 0"]
    as "the next join starts the passive afresh"
  let #(_, nothing) =
    cast.standing_changed(
      cast: dropped,
      caster: support.caster(),
      wanted: [],
      now: support.at(ms: 9100),
    )
  assert support.writes(effects: nothing) == []
    as "the camp dropped every standing cast, so a list that wants none ends none: no 0x7fe for a cast the client no longer holds"
  // The spells of AMPs stand beside the passive and a camp drops them with it: the next join
  // starts every one afresh.
  let assert Ok(amp_spell) =
    dict.get(spell_plan.amp_plans(client_tables.shared()), 59_436)
    as "Spell4 59436, AMP 863's spell, is planned"
  let assert Ok(passive_spell) =
    spell_plan.in_plans(plans: support.real_plans(), base: Spell4BaseId(29_035))
  let wanted = support.without_item(spells: [passive_spell, amp_spell])
  let join = fn(cast, ms) {
    let #(state, effects) =
      cast.standing_changed(
        cast:,
        caster: support.caster(),
        wanted:,
        now: support.at(ms:),
      )
    support.answered_as(
      caster: support.caster(),
      state:,
      effects:,
      at: ms,
      struck: [],
      rolls: [],
    )
  }
  let roots_started = fn(effects) {
    list.filter(lines(effects:), fn(line) {
      string.starts_with(line, "started ")
      && string.ends_with(line, " parent 0")
    })
  }
  let #(with_amp, joined) = join(cast_state.new(), 1000)
  assert roots_started(joined)
    == [
      "started k1 44926 root 44926 parent 0",
      "started k2 59436 root 59436 parent 0",
    ]
    as "the join starts the passive and AMP 863's spell"
  let #(camped, left) = cast_tick.left(cast: with_amp)
  assert support.writes(effects: left) == []
    as "a camp writes nothing for the AMP spell either"
  assert dict.is_empty(camped.standing) as "and forgets it with the passive"
  let #(_, again) = join(camped, 9000)
  assert roots_started(again) == roots_started(joined)
    as "the next join starts the passive and the AMP spell again"
}

pub fn a_player_saved_dead_starts_the_passive_at_entry_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let caster = cast_state.Caster(..support.caster(), dead: True)
  let #(_, effects) =
    started_in(plans: support.real_plans(), caster:, base: 29_035, at: 1000)
  assert lines(effects:)
    == ["started k1 44926 root 44926 parent 0", "went k1 p0"]
    as "Spell4.44926: caster condition row 4 (mask 0) holds alive or dead, so a dead player holds it too"
}

/// The ids of the casts the effects start, in order.
fn started_ids(effects effects: List(Effect)) -> List(Int) {
  list.map(support.started_in(effects:), fn(start) { start.cast_id })
}

pub fn the_passive_still_lingers_after_a_death_so_taking_its_unit_off_ends_it_with_its_0x7fe_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let #(passive, effects) = started(base: 29_035)
  let #(left, died) =
    cast.died(
      cast: passive,
      caster: support.dead_caster(),
      now: support.at(ms: 5000),
    )
  assert support.frames_of(message_id: 0x07FE, effects: died) == []
  let #(_, removed) =
    cast_proc.unit_removed(
      cast: left,
      unit_id: support.caster().unit_id,
      now_ms: 5100,
    )
  assert support.finished_ids(support.writes(effects: removed))
    == started_ids(effects:)
    as "the passive's nodes are on the caster's unit, so the unit's removal leaves the cast with none and writes its 0x7fe: the cast a death left is still the passive's, lingering"
  let #(_, unwanted) =
    cast.standing_changed(
      cast: left,
      caster: support.dead_caster(),
      wanted: [],
      now: support.at(ms: 5200),
    )
  let assert [passive_cast] = started_ids(effects:)
    as "the passive started one cast"
  assert support.finished_ids(support.writes(effects: unwanted))
    == [passive_cast]
    as "a standing spell no longer wanted after a death ends with its 0x7fe, as a lingering cast taken off does"
}

pub fn the_passives_pending_child_survives_a_death_and_starts_when_its_timer_fires_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let #(state, effects) = started(base: 29_131)
  // The connection matches the death's event against the passive's procs (63366 for the
  // `Died` proc) as it does after every input; the child's timer is what the test follows.
  let #(state, _) =
    cast.died(
      cast: state,
      caster: support.dead_caster(),
      now: support.at(ms: 1020),
    )
    |> support.then_procs(caster: support.dead_caster(), at: 1020)
  let #(_, steps) = support.run_timers(state:, effects:, from_ms: 1000)
  let assert [#(due, child)] = steps
    as "the Proxy to 60724 waited 50 ms (Spell4Effects 147125) and the death 20 ms after the start left its timer"
  assert due == 1050
  assert lines(effects: child)
    == [
      "started k1 60724 root 45057 parent 45057",
      "went k1 p0",
      "finished k1",
    ]
    as "the child starts after the death as it would without one"
}

pub fn a_passive_taken_off_the_caster_is_forgotten_so_a_cast_that_gets_its_id_later_ends_at_death_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let filler = support.child(spell4_id: 250_010, base: 250_010)
  let plans = support.with_spells(plans: support.real_plans(), spells: [filler])
  let caster =
    cast_state.Caster(..support.caster(), abilities: [
      Spell4BaseId(250_010),
      Spell4BaseId(29_035),
    ])
  let #(passive, started_effects) =
    started_in(plans:, caster:, base: 29_035, at: 1000)
  let #(state, _) =
    cast_proc.unit_removed(cast: passive, unit_id: caster.unit_id, now_ms: 1100)
  // The ids of a unit's casts count up and wrap after 2048 starts, so the
  // 2048th start after the passive's gets its id again.
  let state =
    int.range(from: 0, to: 2047, with: state, run: fn(state, number) {
      let #(state, _) =
        support.pressed_in(
          plans:,
          state:,
          caster:,
          bag_index: 0,
          target: 0,
          at: 2000 + number,
        )
      state
    })
  let #(state, pressed) =
    support.pressed_in(
      plans:,
      state:,
      caster:,
      bag_index: 1,
      target: 0,
      at: 9000,
    )
  assert support.pressed_id(effects: pressed)
    == case started_ids(effects: started_effects) {
      [first, ..] -> first
      [] -> 0
    }
    as "the setup: the 2049th cast of the unit has the passive's old cast id"
  let #(_, died) =
    cast.died(
      cast: state,
      caster: support.dead_caster(),
      now: support.at(ms: 9500),
    )
  assert list.length(support.frames_of(message_id: 0x07FE, effects: died)) == 1
    as "the Warrior's spell pressed as an ability lingers and ends with its 0x7fe at death, as the control of the death test shows: it is not mistaken for the passive that held its id"
}

pub fn a_passives_go_does_not_clear_the_cast_another_press_made_current_test() -> Nil {
  use <- owned_test.run(10_000)
  let second =
    Spell(
      ..slow_passive(),
      spell4_id: Spell4Id(250_002),
      spell4_base_id: Spell4BaseId(250_002),
      cast_time_ms: 2000,
      global_cooldown: GlobalCooldown(
        refused_while_running: False,
        starts_for_ms: None,
      ),
    )
  let plans =
    support.with_spells(plans: support.plans(), spells: [slow_passive(), second])
  let caster =
    cast_state.Caster(..support.caster(), abilities: [
      Spell4BaseId(250_001),
      Spell4BaseId(250_002),
      Spell4BaseId(19_102),
    ])
  let #(state, started) =
    support.standing_started(
      cast: cast_state.new(),
      caster:,
      plans:,
      base: Spell4BaseId(250_001),
      now: support.at(ms: 1000),
    )
  let assert [#(passive_go, 1000)] = support.started_timers(effects: started)
    as "the passive's go waits its cast time of 1000 ms"
  let #(state, _) =
    support.pressed_raw_in(
      plans:,
      state:,
      caster:,
      bag_index: 1,
      target: 0,
      at: 1500,
    )
  let #(state, _) = support.fired(state:, timer: passive_go, at: 2000)
  let #(_, pressed) =
    support.pressed_raw_in(
      plans:,
      state:,
      caster:,
      bag_index: 2,
      target: 0,
      at: 2100,
    )
  assert support.refusal_results(effects: pressed) == [13]
    as "a cast with a cast bar clears the current cast at its go when it has a cast time and no parent; the passive's go does not, so the press at 1500 stays the current cast, with more than 500 ms left (13, 0x1403b14c0)"
}
