//// The cast rule's property modifiers (`genesis_prime/unit/cast/cast` `CasterChangeStarts`,
//// `CasterChangeEnds`). Expected values come from these places:
//// - `Spell4Effects.effectType.11.change`: a type 11 row applies at its go plus its
////   delayTime for its durationTime; the kit's two rows are 135954 (BaseCritChance,
////   multiplier 1.0, flat 0.08, no delay, 8000 ms, every phase) and 67777
////   (FallingDamageMultiplier, 0.0 and 0.0, delay 180, duration 400, phase 0).
//// - `Spell4Effects.effectType.17` and `opcode.0x7f4.effect_time`: an effect that has a
////   lifetime gives its spell a node on its unit, whose life is the longest effect's, so
////   a spell whose only effect is a type 11 row shows its buff for the row's time; the
////   client ends no buff on time, so the 0x7fe waits for the last node.
//// - The server's choices, in the cast rule's doc: the modifier ends at its own end by
////   a timer, a node taken off the caster ends the cast's modifiers, the caster's death
////   ends every modifier still pending, and a later go of the cast arms its modifier
////   again from that go.

import connection/intent_support
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/combat_result
import genesis_prime/data/message/damage_type
import genesis_prime/data/message/float32
import genesis_prime/data/message/spell_cast_confirmed
import genesis_prime/data/message/spell_cast_refused
import genesis_prime/data/message/spell_go
import genesis_prime/data/table/id.{Spell4EffectsId, Spell4Id, UnitProperty2Id}
import genesis_prime/platform/step/step.{type TimerId, TimerId}
import genesis_prime/shared/combat/hit.{Description}
import genesis_prime/shared/combat/player_change
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/spell/activate
import genesis_prime/shared/spell/lasting.{LastingRow}
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/spell/spell_plan.{type Plans, Always}
import genesis_prime/shared/spell/spend
import genesis_prime/shared/unit/unit_properties.{type Modifier, Change}
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/creature_view
import genesis_prime/unit/cast/proc as cast_proc
import genesis_prime/unit/cast/state.{type Effect} as cast_state
import genesis_prime/unit/cast/tick as cast_tick
import genesis_prime/unit/sight/player_address
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None}
import gleam/pair
import map/map_support
import shared/quest/prerequisite_support
import support/player_state_support
import tools/owned_test
import unit/cast/cast_support as support

/// 135954 as the client holds it: BaseCritChance, multiplier 1.0, flat 0.08, 8000 ms.
fn crit_row() -> spell_plan.PropertyModifier {
  spell_plan.PropertyModifier(
    effect_id: Spell4EffectsId(135_954),
    phase_flags: -1,
    change: spell_plan.PropertyChange(crit_modifier()),
    row: LastingRow(delay_ms: 0, lasts: lasts.For(duration_ms: 8000)),
    condition: Always,
    tag: spend.always,
    armor: None,
    factor: None,
  )
}

fn crit_modifier() -> Modifier {
  Change(
    property: UnitProperty2Id(102),
    mode: 3,
    multiplier: 1.0,
    flat: 0.08,
    per_level: 0.0,
  )
}

// The planted base 3 is bag index 11 and base 1 is bag index 8 (`cast_support.abilities`).
const bag_of_base_3 = 11

const bag_of_base_1 = 8

fn all_timer_delays(effects effects: List(Effect)) -> List(Int) {
  list.map(support.started_timers(effects:), fn(timer) { timer.1 })
  |> list.sort(int.compare)
}

// ---- what a go lists and how long the cast lasts ----

pub fn a_go_lists_a_modifier_aimed_at_the_caster_and_its_node_lives_for_the_row_test() -> Nil {
  use <- owned_test.run(5000)
  // Mind Burst's 57030 holds only 135954: its go lists the row on the caster, and the
  // cast waits for the node's 8 s before its 0x7fe.
  let plans =
    support.plans_of([
      support.spell_holding(spell4_id: 57_030, base: 3, modifiers: [crit_row()]),
    ])
  let #(state, effects) =
    support.press(plans:, state: cast_state.new(), bag: bag_of_base_3, at: 1000)
  let assert [go] = support.frames_of(message_id: spell_go.message_id, effects:)
  let assert Ok(decoded) = spell_go.decode(go.body)
  let assert [info] = decoded.targets
  assert info.unit_id == 7 as "the caster is the unit the row aims at"
  assert list.map(info.effects, fn(effect) { effect.spell4_effects_id })
    == [135_954]
  assert support.finished_ids(support.writes(effects:)) == []
    as "the node has life, so the 0x7fe waits (cast.target_node_end)"
  let id = support.pressed_id(effects:)
  let #(_, fired) = support.run_timers(state:, effects:, from_ms: 1000)
  let finishes =
    list.filter(fired, fn(step) {
      support.finished_ids(support.writes(effects: step.1)) == [id]
    })
  assert list.map(finishes, fn(step) { step.0 }) == [9000]
    as "the buff shows for the row's 8000 ms from the go"
}

// ---- when a modifier starts and ends ----

pub fn a_modifier_with_no_delay_starts_at_the_go_and_ends_after_its_duration_test() -> Nil {
  use <- owned_test.run(5000)
  let plans =
    support.plans_of([
      support.spell_holding(spell4_id: 57_030, base: 3, modifiers: [crit_row()]),
    ])
  let #(state, effects) =
    support.press(plans:, state: cast_state.new(), bag: bag_of_base_3, at: 1000)
  let id = support.pressed_id(effects:)
  let source = support.source_of(cast_id: id, effect_id: 135_954)
  assert support.property_starts(effects:) == [#(source, crit_modifier())]
    as "a row with no delay starts in the go's own step"
  assert support.caster_change_ends(effects:) == []
  let #(_, fired) = support.run_timers(state:, effects:, from_ms: 1000)
  assert support.timeline(fired:) == [#(9000, "end", source)]
    as "it ends 8000 ms after the go, once"
}

pub fn a_modifier_with_a_delay_starts_after_it_and_ends_after_its_duration_test() -> Nil {
  use <- owned_test.run(5000)
  // Gate's 67777: from go + 180 for 400 ms.
  let plans =
    support.plans_of([
      support.spell_holding(spell4_id: 34_355, base: 3, modifiers: [
        support.falling_row(),
      ]),
    ])
  let #(state, effects) =
    support.press(plans:, state: cast_state.new(), bag: bag_of_base_3, at: 1000)
  let id = support.pressed_id(effects:)
  let source = support.source_of(cast_id: id, effect_id: 67_777)
  assert support.property_starts(effects:) == []
    as "nothing starts at the go: the row waits its delay"
  assert all_timer_delays(effects:) == [180, 580, 580]
    as "a start timer at the delay, an end timer and the node's end at delay + duration"
  let #(_, fired) = support.run_timers(state:, effects:, from_ms: 1000)
  assert support.timeline(fired:)
    == [#(1180, "start", source), #(1580, "end", source)]
    as "it starts at go + 180 and ends 400 ms later"
}

pub fn a_modifier_of_a_phase_the_go_is_not_in_is_not_applied_test() -> Nil {
  use <- owned_test.run(5000)
  // Gate's 67777 has phaseFlags 1: a go of phase 1 does not hold it.
  let go_only_in_phase_1 =
    spell_plan.PropertyModifier(..support.falling_row(), phase_flags: 2)
  let plans =
    support.plans_of([
      support.spell_holding(spell4_id: 34_355, base: 3, modifiers: [
        go_only_in_phase_1,
      ]),
    ])
  let #(_, effects) =
    support.press(plans:, state: cast_state.new(), bag: bag_of_base_3, at: 1000)
  assert support.property_starts(effects:) == []
  assert all_timer_delays(effects:) == []
    as "no row applies in phase 0, so no node and no timer"
}

pub fn a_modifier_that_lasts_until_removed_starts_at_the_go_and_has_no_end_timer_test() -> Nil {
  use <- owned_test.run(5000)
  let until_removed =
    spell_plan.PropertyModifier(
      ..crit_row(),
      row: LastingRow(delay_ms: 0, lasts: lasts.UntilRemoved),
    )
  let plans =
    support.plans_of([
      support.spell_holding(spell4_id: 57_030, base: 3, modifiers: [
        until_removed,
      ]),
    ])
  let #(_, effects) =
    support.press(plans:, state: cast_state.new(), bag: bag_of_base_3, at: 1000)
  assert list.length(support.property_starts(effects:)) == 1
  assert all_timer_delays(effects:) == []
    as "flags bit 2: the modifier and the node end only when the cast is taken off"
  assert support.finished_ids(support.writes(effects:)) == []
}

pub fn a_row_with_no_life_applies_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  let lifeless =
    spell_plan.PropertyModifier(
      ..crit_row(),
      row: LastingRow(delay_ms: 0, lasts: lasts.For(duration_ms: 0)),
    )
  let plans =
    support.plans_of([
      support.spell_holding(spell4_id: 57_030, base: 3, modifiers: [lifeless]),
    ])
  let #(_, effects) =
    support.press(plans:, state: cast_state.new(), bag: bag_of_base_3, at: 1000)
  assert support.property_starts(effects:) == []
    as "a zero duration is no time to be changed for"
  assert list.length(support.finished_ids(support.writes(effects:))) == 1
    as "and no node, so the cast finishes with its go"
}

pub fn a_modifier_behind_a_target_prerequisite_is_not_applied_test() -> Nil {
  use <- owned_test.run(5000)
  let gated =
    spell_plan.PropertyModifier(
      ..crit_row(),
      condition: spell_plan.GatedOnTarget(
        prerequisite: prerequisite_support.single(id: 5, condition: #(
          38,
          1,
          0,
          5,
        )),
      ),
    )
  let plans =
    support.plans_of([
      support.spell_holding(spell4_id: 57_030, base: 3, modifiers: [gated]),
    ])
  let #(_, effects) =
    support.press(plans:, state: cast_state.new(), bag: bag_of_base_3, at: 1000)
  assert support.property_starts(effects:) == []
    as "a row behind a target prerequisite is not applied, as a Fluff effect's is not"
}

// ---- a later go, a removal and a death ----

fn two_gos() -> Plans {
  support.plans_of([
    spell_plan.Spell(
      ..support.spell_holding(spell4_id: 57_030, base: 3, modifiers: [
        crit_row(),
      ]),
      phase_delays_ms: [0, 1000],
    ),
  ])
}

pub fn a_later_go_of_the_cast_arms_its_modifier_again_from_that_go_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, effects) =
    support.press(
      plans: two_gos(),
      state: cast_state.new(),
      bag: bag_of_base_3,
      at: 1000,
    )
  let id = support.pressed_id(effects:)
  let source = support.source_of(cast_id: id, effect_id: 135_954)
  assert list.map(support.property_starts(effects:), fn(start) { start.0 })
    == [source]
  let #(_, fired) = support.run_timers(state:, effects:, from_ms: 1000)
  let ending =
    list.filter(support.timeline(fired:), fn(entry) { entry.1 == "end" })
  assert ending == [#(10_000, "end", source)]
    as "the modifier ends 8000 ms after the second go, at 2000, and once: the first go's end timer was cancelled"
  let starting_again =
    list.filter(support.timeline(fired:), fn(entry) { entry.1 == "start" })
  assert starting_again == [#(2000, "start", source)]
    as "the second go names the same source again, which the properties hold once"
}

pub fn a_type_80_removal_of_the_cast_ends_its_modifiers_and_cancels_their_timers_test() -> Nil {
  use <- owned_test.run(5000)
  let plans =
    support.plans_of([
      support.spell_holding(spell4_id: 57_030, base: 3, modifiers: [crit_row()]),
      support.with_effects(
        spell: support.child(spell4_id: 301, base: 1),
        kinds: [
          spell_plan.RemoveEffect(spell_plan.ForceRemove(
            effect_id: Spell4EffectsId(196_521),
            phase_flags: -1,
            aim: spell_plan.AimsAtCaster,
            selector: lasting.Spell(Spell4Id(57_030)),
            count: 1,
            condition: Always,
            tag: spend.always,
          )),
        ],
      ),
    ])
  let #(state, first) =
    support.press(plans:, state: cast_state.new(), bag: bag_of_base_3, at: 1000)
  let id = support.pressed_id(effects: first)
  let #(_, removal) =
    support.press(plans:, state:, bag: bag_of_base_1, at: 2000)
  assert support.caster_change_ends(effects: removal)
    == [support.source_of(cast_id: id, effect_id: 135_954)]
    as "taking the cast's node off the caster ends its modifier at once"
  let numbers = fn(timers: List(TimerId)) {
    list.map(timers, fn(timer) {
      let TimerId(number) = timer
      number
    })
    |> list.sort(int.compare)
  }
  assert numbers(support.cancelled_timers(effects: removal))
    == numbers(
      list.map(support.started_timers(effects: first), fn(started) { started.0 }),
    )
    as "exactly the two timers the first press started are cancelled: the modifier's end and the node's end"
}

pub fn a_node_that_ends_by_time_ends_its_modifiers_and_cancels_their_timers_test() -> Nil {
  use <- owned_test.run(5000)
  // A spell whose propertyFlags have bit 0x2000 takes the larger of delay and duration
  // for a node's life (`Spell4.propertyFlags`, `opcode.0x7f4.effect_time`): Gate's row
  // (delay 180, duration 400) gives a node that ends at go + 400, while the modifier's own
  // end is go + 580. The node's end ends the modifier, as taking the node off does.
  let plans =
    support.plans_of([
      spell_plan.Spell(
        ..support.spell_holding(spell4_id: 34_355, base: 3, modifiers: [
          support.falling_row(),
        ]),
        longer_of_delay_and_duration: True,
      ),
    ])
  let #(state, effects) =
    support.press(plans:, state: cast_state.new(), bag: bag_of_base_3, at: 1000)
  let id = support.pressed_id(effects:)
  let source = support.source_of(cast_id: id, effect_id: 67_777)
  let #(_, fired) = support.run_timers(state:, effects:, from_ms: 1000)
  assert support.timeline(fired:)
    == [#(1180, "start", source), #(1400, "end", source)]
    as "the modifier ends with its node at go + 400 and its own end timer at go + 580 never fires"
}

pub fn the_caster_dying_ends_every_modifier_still_pending_test() -> Nil {
  use <- owned_test.run(5000)
  let plans =
    support.plans_of([
      support.spell_holding(spell4_id: 34_355, base: 3, modifiers: [
        support.falling_row(),
      ]),
    ])
  let #(state, effects) =
    support.press(plans:, state: cast_state.new(), bag: bag_of_base_3, at: 1000)
  let id = support.pressed_id(effects:)
  let #(_, ended) =
    cast.died(
      cast: state,
      caster: support.dead_caster(),
      now: support.at(ms: 1100),
    )
  assert support.caster_change_ends(effects: ended)
    == [support.source_of(cast_id: id, effect_id: 67_777)]
    as "the modifier had not started, and its end is told: the properties hold none, so it changes nothing"
}

pub fn a_caster_that_leaves_ends_no_modifier_test() -> Nil {
  use <- owned_test.run(5000)
  let plans =
    support.plans_of([
      support.spell_holding(spell4_id: 57_030, base: 3, modifiers: [crit_row()]),
    ])
  let #(state, _) =
    support.press(plans:, state: cast_state.new(), bag: bag_of_base_3, at: 1000)
  let #(_, left) = cast_tick.left(cast: state)
  assert support.caster_change_ends(effects: left) == []
    as "the connection's properties go with the player's Entered"
}

// ---- a press at oneself of a type 11 row aimed at the primary target ----
//
// Phantasmal Armor tier 9 is Spell4 54806 (`table_rows -- Spell4 54806`): its Absorption row
// 130470 and its UnitPropertyModifier row 130474 are each targetFlags 2 (the primary
// target), 10 000 ms with no delay, and the modifier is property 161 (the magic damage a
// unit takes), mode 3, multiplier 0.86f (dataBits02 1062836634), flat 0. Pressed at oneself
// both rows are the caster's own.

const armor_pool_id = support.armor_absorb_id

const armor_modifier_id = support.armor_modifier_id

const armor_ally = 40

fn armor_spell() -> spell_plan.Spell {
  support.armor_spell(rows: support.armor_rows())
}

fn armor_plans() -> Plans {
  support.plans_of([armor_spell()])
}

/// The modifier of row 130474 as the caster's own change.
fn armor_modifier_change() -> cast_state.CasterChange {
  let assert Ok(multiplier) = float32.of_column(1_062_836_634)
    as "dataBits02 of row 130474 is a finite float"
  cast_state.HeldChange(
    player_change.Property(Change(
      property: UnitProperty2Id(161),
      mode: 3,
      multiplier:,
      flat: 0.0,
      per_level: 0.0,
    )),
  )
}

/// What one path of a press of the armor comes to: the effect ids of the caster's own
/// changes started, of the changes told to another player (with the cast's own effects),
/// the effect ids told ended with the time each was told, and whether the path cancels
/// every timer the press started.
type Armored {
  Armored(
    starts: List(Int),
    told_to_a_player: List(Int),
    ends: List(#(Int, Int)),
    cancels_every_timer: Bool,
  )
}

/// How the press of the armor goes on.
type ArmorPath {
  JustPressedAtOneself
  PressedAtAPlayer
  TimeRuns
  NodeTakenOff
  CasterDies
  CasterLeaves
}

fn effect_ids(sources: List(unit_properties.Source)) -> List(Int) {
  list.map(sources, fn(source) { source.effect_id.value })
}

fn started_ids(effects effects: List(Effect)) -> List(Int) {
  effect_ids(
    list.map(support.caster_change_starts(effects:), fn(start) { start.0 }),
  )
}

fn ended_at(ms ms: Int, effects effects: List(Effect)) -> List(#(Int, Int)) {
  list.map(effect_ids(support.caster_change_ends(effects:)), fn(effect_id) {
    #(ms, effect_id)
  })
}

/// The plans with the armor and a second ability that removes the armor's node from the
/// caster by a type 80 effect.
fn armor_and_its_removal() -> Plans {
  support.plans_of([
    armor_spell(),
    support.with_effects(spell: support.child(spell4_id: 301, base: 1), kinds: [
      spell_plan.RemoveEffect(spell_plan.ForceRemove(
        effect_id: Spell4EffectsId(196_521),
        phase_flags: -1,
        aim: spell_plan.AimsAtCaster,
        selector: lasting.Spell(Spell4Id(54_806)),
        count: 1,
        condition: Always,
        tag: spend.always,
      )),
    ]),
  ])
}

fn armored(path path: ArmorPath) -> Armored {
  let #(state, first) = pressed_at_oneself(state: cast_state.new(), at: 1000)
  let timers_started =
    support.timer_numbers(
      timers: list.map(support.started_timers(effects: first), fn(started) {
        started.0
      }),
    )
  let cancelled = fn(effects) {
    support.timer_numbers(timers: support.cancelled_timers(effects:))
    == timers_started
  }
  case path {
    JustPressedAtOneself ->
      Armored(
        starts: started_ids(effects: first),
        told_to_a_player: told_ids(effects: first),
        ends: [],
        cancels_every_timer: False,
      )
    PressedAtAPlayer -> {
      let #(_, at_a_player) = pressed_at_a_player(at: 1000)
      Armored(
        starts: started_ids(effects: at_a_player),
        told_to_a_player: told_ids(effects: at_a_player),
        ends: [],
        cancels_every_timer: False,
      )
    }
    TimeRuns -> {
      let #(_, fired) =
        support.run_timers(state:, effects: first, from_ms: 1000)
      Armored(
        starts: list.flat_map(fired, fn(step) { started_ids(effects: step.1) }),
        told_to_a_player: [],
        ends: list.flat_map(fired, fn(step) {
          ended_at(ms: step.0, effects: step.1)
        }),
        cancels_every_timer: False,
      )
    }
    NodeTakenOff -> {
      let #(_, removal) =
        support.press(
          plans: armor_and_its_removal(),
          state:,
          bag: bag_of_base_1,
          at: 2000,
        )
      Armored(
        starts: [],
        told_to_a_player: [],
        ends: ended_at(ms: 2000, effects: removal),
        cancels_every_timer: cancelled(removal),
      )
    }
    CasterDies -> {
      let #(_, died) =
        cast.died(
          cast: state,
          caster: support.dead_caster(),
          now: support.at(ms: 1100),
        )
      Armored(
        starts: [],
        told_to_a_player: [],
        ends: ended_at(ms: 1100, effects: died),
        cancels_every_timer: False,
      )
    }
    CasterLeaves -> {
      let #(_, left) = cast_tick.left(cast: state)
      Armored(
        starts: [],
        told_to_a_player: [],
        ends: ended_at(ms: 0, effects: left),
        cancels_every_timer: cancelled(left),
      )
    }
  }
}

/// The effect ids of the changes told to another player.
fn told_ids(effects effects: List(Effect)) -> List(Int) {
  list.filter_map(effects, fn(effect) {
    case effect {
      cast_state.OtherPlayerChangeStarts(source:, ..) ->
        Ok(source.effect_id.value)
      _ -> Error(Nil)
    }
  })
}

/// A press of the armor at the caster itself (the unit 7 of the default caster: a Targeted
/// spell whose mechanics let the caster be its own target) and its go, answered by a round
/// that struck nobody.
fn pressed_at_oneself(
  state state: cast_state.State,
  at ms: Int,
) -> #(cast_state.State, List(Effect)) {
  support.pressed_in(
    plans: armor_plans(),
    state:,
    caster: support.caster(),
    bag_index: bag_of_base_3,
    target: 7,
    at: ms,
  )
}

/// A press of the armor at the player `armor_ally`, whom the caster sees, and its go.
fn pressed_at_a_player(at ms: Int) -> #(cast_state.State, List(Effect)) {
  let caster =
    cast_state.Caster(
      ..support.caster(),
      other_players: player_state_support.in_range_of_the_caster(units: [
        armor_ally,
      ]),
      players_in_sight: dict.from_list([
        #(
          armor_ally,
          player_address.PlayerAddress(
            address: map_support.address(number: 2),
            unit_id: armor_ally,
          ),
        ),
      ]),
    )
  let assert Ok(#(state, effects)) =
    cast.take(
      cast: cast_state.new(),
      asked: intent_support.pressed(body: support.press_body(
        client_cast_id: 9,
        bag_index: bag_of_base_3,
        target: armor_ally,
        press: 1,
      )),
      caster:,
      plans: armor_plans(),
      target_of: fn(unit_id) {
        case unit_id == armor_ally {
          True -> activate.AnotherPlayer
          False -> activate.Unseen
        }
      },
      now: support.at(ms:),
    )
    as "the press at the player in sight is taken"
  support.answered_each(
    caster:,
    state:,
    effects:,
    at: ms,
    struck_of: fn(_) { [] },
    rolls: [],
    poses: dict.new(),
  )
}

pub fn a_press_at_oneself_of_a_type_11_row_aimed_at_the_primary_target_changes_the_caster_and_ends_by_each_path_test() -> Nil {
  use <- owned_test.run(5000)
  let both = [armor_pool_id, armor_modifier_id]
  // Each path of the press and what it comes to. Each change ends once, in the order of
  // the spell's rows, by the one path that ends it: its own timer, the removal of the cast's
  // node, the caster's death; a caster that leaves tells none (the connection's properties
  // go with the player's own entry).
  let rows = [
    #(
      "a go starts the pool and the modifier as the caster's own changes and tells another player none",
      JustPressedAtOneself,
      Armored(
        starts: both,
        told_to_a_player: [],
        ends: [],
        cancels_every_timer: False,
      ),
    ),
    #(
      "the same press at a player in sight tells the player both and starts none of the caster's own",
      PressedAtAPlayer,
      Armored(
        starts: [],
        told_to_a_player: both,
        ends: [],
        cancels_every_timer: False,
      ),
    ),
    #(
      "time ends each change once at the go plus 10 000, starting none, and the node's end in that millisecond tells nothing more",
      TimeRuns,
      Armored(
        starts: [],
        told_to_a_player: [],
        ends: [#(11_000, armor_pool_id), #(11_000, armor_modifier_id)],
        cancels_every_timer: False,
      ),
    ),
    #(
      "a type 80 removal of the cast's node on the caster ends both and cancels the timers",
      NodeTakenOff,
      Armored(
        starts: [],
        told_to_a_player: [],
        ends: [#(2000, armor_pool_id), #(2000, armor_modifier_id)],
        cancels_every_timer: True,
      ),
    ),
    #(
      "the caster's death ends both",
      CasterDies,
      Armored(
        starts: [],
        told_to_a_player: [],
        ends: [#(1100, armor_pool_id), #(1100, armor_modifier_id)],
        cancels_every_timer: False,
      ),
    ),
    #(
      "the caster leaving ends none and cancels the timers",
      CasterLeaves,
      Armored(
        starts: [],
        told_to_a_player: [],
        ends: [],
        cancels_every_timer: True,
      ),
    ),
  ]
  list.each(rows, fn(row) {
    let #(reason, path, expected) = row
    assert armored(path:) == expected as reason
  })
  let #(_, first) = pressed_at_oneself(state: cast_state.new(), at: 1000)
  assert support.listed_by_unit(effects: first)
    == [#(7, [armor_pool_id, armor_modifier_id])]
    as "the go lists both rows on the caster's unit"
  assert list.filter_map(
      support.caster_change_starts(effects: first),
      fn(start) {
        case start.0.effect_id.value == armor_modifier_id {
          True -> Ok(start.1)
          False -> Error(Nil)
        }
      },
    )
    == [armor_modifier_change()]
    as "the modifier is the row's property 161 by 0.86f"
  assert support.target_changes(effects: first) == []
    as "no change is told to a creature"
}

// ---- a modifier aimed at the units the go struck ----
//
// A type 11 row whose targetFlags are 2, 4 or 6 aims at units other than the caster; the
// cast starts it on each creature the go struck and ends it on every path a node ends
// (`Spell4Effects.targetFlags`). The row is 7711 as the client holds it: Spell4 671,
// targetFlags 4 (the units the go hit), property 100, mode 2, multiplier 0.5 (dataBits02
// 1056964608 = 0x3F000000), flat 0, per level 0, from go + 1000 ms for 5000 ms, phase 0.

const creature = 21

const other_player = 22

const bag_of_base_2 = 10

/// 7711 as the client holds it.
fn slowing_row() -> spell_plan.PropertyModifier {
  spell_plan.PropertyModifier(
    effect_id: Spell4EffectsId(7711),
    phase_flags: 1,
    change: spell_plan.StruckChange(
      modifier: slowing_modifier(),
      aim: spell_plan.AimsAtArea,
    ),
    row: LastingRow(delay_ms: 1000, lasts: lasts.For(duration_ms: 5000)),
    condition: Always,
    tag: spend.always,
    armor: None,
    factor: None,
  )
}

fn slowing_modifier() -> Modifier {
  support.slowing_change()
}

/// The same row with no delay, so its start is in the go's own step.
fn immediate_row(effect_id effect_id: Int) -> spell_plan.PropertyModifier {
  spell_plan.PropertyModifier(
    ..slowing_row(),
    effect_id: Spell4EffectsId(effect_id),
    row: LastingRow(delay_ms: 0, lasts: lasts.For(duration_ms: 5000)),
  )
}

/// The creature 21 in its life 3, struck at the monotonic time 1000.
fn creature_struck() -> List(cast_state.Struck) {
  [support.creature_hit(unit_id: creature, life: 3)]
}

fn pressed_striking(
  plans plans: Plans,
  state state: cast_state.State,
  bag bag: Int,
  struck struck: List(cast_state.Struck),
  at ms: Int,
) -> #(cast_state.State, List(Effect)) {
  support.pressed_striking_in(plans:, state:, bag_index: bag, struck:, at: ms)
}

fn striking_plans(row: spell_plan.PropertyModifier) -> Plans {
  support.plans_of([
    support.spell_holding(spell4_id: 671, base: 3, modifiers: [row]),
  ])
}

fn started_on_creature(source: unit_properties.Source) -> Effect {
  cast_state.TargetChangeStarts(
    unit_id: creature,
    life: 3,
    source:,
    modifier: slowing_modifier(),
  )
}

fn ended_on_creature(source: unit_properties.Source) -> Effect {
  cast_state.TargetChangeEnds(unit_id: creature, life: 3, source:)
}

pub fn go_lists_modifier_in_creature_target_info_test() -> Nil {
  use <- owned_test.run(5000)
  let #(_, effects) =
    pressed_striking(
      plans: striking_plans(slowing_row()),
      state: cast_state.new(),
      bag: bag_of_base_3,
      struck: creature_struck(),
      at: 1000,
    )
  let assert [go] = support.frames_of(message_id: spell_go.message_id, effects:)
  let assert Ok(decoded) = spell_go.decode(go.body)
  let assert [info] =
    list.filter(decoded.targets, fn(target) { target.unit_id == creature })
    as "the struck creature is a unit of the go"
  assert list.map(info.effects, fn(effect) { effect.spell4_effects_id })
    == [7711]
    as "the row aimed at the units the go hit is an effect of the creature's entry"
  assert list.filter(decoded.targets, fn(target) { target.unit_id == 7 }) == []
    as "and not of the caster's, which the row does not aim at"
}

pub fn modifier_on_creature_starts_after_delay_test() -> Nil {
  use <- owned_test.run(5000)
  let plans = striking_plans(slowing_row())
  let #(state, effects) =
    pressed_striking(
      plans:,
      state: cast_state.new(),
      bag: bag_of_base_3,
      struck: creature_struck(),
      at: 1000,
    )
  let id = support.pressed_id(effects:)
  let source = support.source_of(cast_id: id, effect_id: 7711)
  assert support.target_changes(effects:) == []
    as "the row waits its delayTime of 1000 ms: nothing starts at the go"
  assert support.caster_change_starts(effects:) == []
    as "and the caster's own properties are not the row's"
  let #(_, fired) =
    support.run_timers_striking(
      state:,
      effects:,
      from_ms: 1000,
      struck: creature_struck(),
    )
  assert support.target_timeline(fired:)
    == [
      #(2000, started_on_creature(source)),
      #(7000, ended_on_creature(source)),
    ]
    as "it starts at go + 1000 for the life and the strike time of the hit, and ends with the node at go + 1000 + 5000"
}

pub fn node_end_ends_creature_modifier_test() -> Nil {
  use <- owned_test.run(5000)
  let plans = striking_plans(immediate_row(effect_id: 7711))
  let #(state, effects) =
    pressed_striking(
      plans:,
      state: cast_state.new(),
      bag: bag_of_base_3,
      struck: creature_struck(),
      at: 1000,
    )
  let id = support.pressed_id(effects:)
  let source = support.source_of(cast_id: id, effect_id: 7711)
  assert support.target_changes(effects:) == [started_on_creature(source)]
    as "a row with no delay starts in the go's own step"
  let #(state, fired) =
    support.run_timers_striking(
      state:,
      effects:,
      from_ms: 1000,
      struck: creature_struck(),
    )
  assert support.target_timeline(fired:) == [#(6000, ended_on_creature(source))]
    as "the node's life is the row's 5000 ms, and its end ends the modifier once"
  let assert [#(_, ending)] =
    list.filter(fired, fn(step) {
      support.target_changes(effects: step.1) != []
    })
  assert support.finished_ids(support.writes(effects: ending)) == [id]
    as "the lingering cast left with no node ends with its 0x7fe, as for any lasting node"
  assert support.target_changes(effects: cast_tick.left(cast: state).1) == []
    as "and nothing is told again when the caster leaves"
}

pub fn removal_ends_creature_modifier_test() -> Nil {
  use <- owned_test.run(5000)
  let plans =
    support.plans_of([
      support.spell_holding(spell4_id: 671, base: 3, modifiers: [
        immediate_row(effect_id: 7711),
      ]),
      support.with_effects(
        spell: support.child(spell4_id: 301, base: 1),
        kinds: [
          spell_plan.RemoveEffect(spell_plan.ForceRemove(
            effect_id: Spell4EffectsId(196_521),
            phase_flags: -1,
            aim: spell_plan.AimsAtArea,
            selector: lasting.Spell(Spell4Id(671)),
            count: 1,
            condition: Always,
            tag: spend.always,
          )),
        ],
      ),
    ])
  let #(state, first) =
    pressed_striking(
      plans:,
      state: cast_state.new(),
      bag: bag_of_base_3,
      struck: creature_struck(),
      at: 1000,
    )
  let id = support.pressed_id(effects: first)
  let source = support.source_of(cast_id: id, effect_id: 7711)
  let #(state, removal) =
    pressed_striking(
      plans:,
      state:,
      bag: bag_of_base_1,
      struck: creature_struck(),
      at: 2000,
    )
  assert support.target_changes(effects: removal) == [ended_on_creature(source)]
    as "the type 80 row takes the cast's node off the creature, which ends its modifier"
  assert list.contains(
    support.removed_targets(support.writes(effects: removal)),
    #(id, [creature]),
  )
    as "with the 0x811 for the creature"
  let #(_, fired) =
    support.run_timers_striking(
      state:,
      effects: first,
      from_ms: 1000,
      struck: creature_struck(),
    )
  assert support.target_timeline(fired:) == []
    as "its node's end timer was cancelled with the node, so nothing ends it twice"
  assert support.target_changes(effects: cast_tick.left(cast: state).1) == []
}

pub fn removal_before_the_delay_ran_out_starts_nothing_on_the_creature_test() -> Nil {
  use <- owned_test.run(5000)
  let plans =
    support.plans_of([
      support.spell_holding(spell4_id: 671, base: 3, modifiers: [slowing_row()]),
      support.with_effects(
        spell: support.child(spell4_id: 301, base: 1),
        kinds: [
          spell_plan.RemoveEffect(spell_plan.ForceRemove(
            effect_id: Spell4EffectsId(196_521),
            phase_flags: -1,
            aim: spell_plan.AimsAtArea,
            selector: lasting.Spell(Spell4Id(671)),
            count: 1,
            condition: Always,
            tag: spend.always,
          )),
        ],
      ),
    ])
  let #(state, first) =
    pressed_striking(
      plans:,
      state: cast_state.new(),
      bag: bag_of_base_3,
      struck: creature_struck(),
      at: 1000,
    )
  assert support.target_changes(effects: first) == []
    as "the row waits its delayTime of 1000 ms: nothing has started at the go"
  let #(state, removal) =
    pressed_striking(
      plans:,
      state:,
      bag: bag_of_base_1,
      struck: creature_struck(),
      at: 1500,
    )
  assert support.target_changes(effects: removal) == []
    as "the removal takes the cast's node off the creature before its modifier started: nothing was started to end"
  let #(_, fired) =
    support.run_timers_striking(
      state:,
      effects: first,
      from_ms: 1000,
      struck: creature_struck(),
    )
  assert support.target_timeline(fired:) == []
    as "a start due after the node left starts nothing on the creature, and keeps nothing to end"
}

pub fn caster_death_ends_creature_modifier_test() -> Nil {
  use <- owned_test.run(5000)
  let plans = striking_plans(immediate_row(effect_id: 7711))
  let #(state, effects) =
    pressed_striking(
      plans:,
      state: cast_state.new(),
      bag: bag_of_base_3,
      struck: creature_struck(),
      at: 1000,
    )
  let id = support.pressed_id(effects:)
  let source = support.source_of(cast_id: id, effect_id: 7711)
  let #(state, died) =
    cast.died(
      cast: state,
      caster: support.dead_caster(),
      now: support.at(ms: 1100),
    )
  assert support.target_changes(effects: died) == [ended_on_creature(source)]
    as "the cast's modifier on the creature is told ended, once"
  assert support.target_changes(effects: cast_tick.left(cast: state).1) == []
    as "and the caster's leaving tells nothing more"
}

pub fn creature_leaving_sight_ends_its_modifier_test() -> Nil {
  use <- owned_test.run(5000)
  let plans = striking_plans(immediate_row(effect_id: 7711))
  let #(state, effects) =
    pressed_striking(
      plans:,
      state: cast_state.new(),
      bag: bag_of_base_3,
      struck: creature_struck(),
      at: 1000,
    )
  let id = support.pressed_id(effects:)
  let source = support.source_of(cast_id: id, effect_id: 7711)
  let #(state, removed) =
    cast_proc.unit_removed(cast: state, unit_id: creature, now_ms: 1100)
  assert support.target_changes(effects: removed) == [ended_on_creature(source)]
    as "the cast drops its node on a creature that left the caster's sight, so the modifier it holds there ends with it"
  assert support.target_changes(effects: cast_tick.left(cast: state).1) == []
    as "and is not told again"
}

/// A spell of the stack group 143 (Fissure's, a type 0 group) with a cap of 1 whose go leaves
/// the immediate slowing row `effect_id` on each creature it struck.
fn fissure(
  spell4_id spell4_id: Int,
  base base: Int,
  effect_id effect_id: Int,
) -> spell_plan.Spell {
  spell_plan.Spell(
    ..support.spell_holding(spell4_id:, base:, modifiers: [
      immediate_row(effect_id:),
    ]),
    stack: lasting.Stack(
      group_id: 143,
      cap: 1,
      kind: lasting.SharedByCasters,
      priority: 100,
    ),
  )
}

fn fissures() -> Plans {
  support.plans_of([
    fissure(spell4_id: 671, base: 3, effect_id: 7711),
    fissure(spell4_id: 672, base: 2, effect_id: 7712),
  ])
}

/// What the creature 21 took in a round: a blow of 14 Tech damage, effect 96125.
fn blown_creature() -> List(cast_state.Struck) {
  [
    support.hit_with(
      unit_id: creature,
      unit: cast_state.HitCreature(life: 3),
      descriptions: [
        Description(
          spell4_effects_id: 96_125,
          delay_ms: 166,
          damage: support.landed_damage(
            amount: 14,
            killed: 0,
            combat_result: combat_result.Hit,
            damage_type: damage_type.Tech,
          ),
        ),
      ],
      controls: [],
      ticking: [],
    ),
  ]
}

/// The effect ids the 0x7f4 of the effects lists for each unit, by unit id.
fn go_listing(effects effects: List(Effect)) -> List(#(Int, List(Int))) {
  let assert [go] = support.frames_of(message_id: spell_go.message_id, effects:)
  let assert Ok(decoded) = spell_go.decode(go.body)
  list.map(decoded.targets, fn(info) {
    #(
      info.unit_id,
      list.map(info.effects, fn(effect) { effect.spell4_effects_id }),
    )
  })
}

/// What the creatures are told of the state's casts: the compare's changes.
fn views_told(state state: cast_state.State) -> List(creature_view.Change) {
  creature_view.compared(cast: state, caster_unit_id: 7).1
}

pub fn pushed_off_node_ends_creature_modifier_test() -> Nil {
  use <- owned_test.run(5000)
  // The creature's ledger replaced the first cast of the group: its tell to the caster
  // (`cast.pushed_off`) ends the cast's modifier on the creature, with the 0x811 for it.
  let plans = fissures()
  let #(state, first) =
    pressed_striking(
      plans:,
      state: cast_state.new(),
      bag: bag_of_base_3,
      struck: creature_struck(),
      at: 1000,
    )
  let first_id = support.pressed_id(effects: first)
  let #(_, pushed) =
    cast.pushed_off(
      cast: state,
      now: support.at(ms: 2000),
      pushed: strike_tell.Pushed(unit_id: creature, life: 3, cast_ids: [
        first_id,
      ]),
    )
  assert support.target_changes(effects: pushed)
    == [
      ended_on_creature(support.source_of(cast_id: first_id, effect_id: 7711)),
    ]
    as "the first cast's modifier ends when the creature tells its node was pushed off"
  assert support.removed_targets(support.writes(effects: pushed))
    == [#(first_id, [creature])]
    as "with the 0x811 for the creature"
}

pub fn a_pushed_off_cast_ends_its_modifier_node_and_nothing_else_of_the_caster_test() -> Nil {
  use <- owned_test.run(5000)
  // Two casts on the creature: the tell names the first, so the second keeps its node and its
  // modifier.
  let plans = fissures()
  let #(state, first) =
    pressed_striking(
      plans:,
      state: cast_state.new(),
      bag: bag_of_base_3,
      struck: creature_struck(),
      at: 1000,
    )
  let first_id = support.pressed_id(effects: first)
  let #(state, second) =
    pressed_striking(
      plans:,
      state:,
      bag: bag_of_base_2,
      struck: creature_struck(),
      at: 2000,
    )
  let second_id = support.pressed_id(effects: second)
  let #(state, pushed) =
    cast.pushed_off(
      cast: state,
      now: support.at(ms: 3000),
      pushed: strike_tell.Pushed(unit_id: creature, life: 3, cast_ids: [
        first_id,
      ]),
    )
  assert support.removed_targets(support.writes(effects: pushed))
    == [#(first_id, [creature])]
    as "only the named cast's node goes"
  assert list.map(views_told(state:), fn(change) {
      case change {
        creature_view.ViewSet(view:, ..) -> view.cast_id
        creature_view.ViewEnds(cast_id:, ..) -> cast_id
      }
    })
    |> list.contains(second_id)
    as "the second cast's view stands"
}

pub fn a_casters_second_cast_on_a_creature_is_pushed_off_by_the_creatures_verdict_not_its_own_list_test() -> Nil {
  use <- owned_test.run(5000)
  // Two casts of one group at a cap of 1 on a creature: the caster's rule no longer takes
  // the first off the creature itself; the creature's ledger tells it (`cast.pushed_off`).
  let plans = fissures()
  let #(state, first) =
    pressed_striking(
      plans:,
      state: cast_state.new(),
      bag: bag_of_base_3,
      struck: creature_struck(),
      at: 1000,
    )
  let first_id = support.pressed_id(effects: first)
  let #(state, second) =
    pressed_striking(
      plans:,
      state:,
      bag: bag_of_base_2,
      struck: creature_struck(),
      at: 2000,
    )
  let second_id = support.pressed_id(effects: second)
  assert support.removed_targets(support.writes(effects: second)) == []
    as "no 0x811 for the first cast at the second's go"
  assert support.target_changes(effects: second)
    == [
      started_on_creature(support.source_of(cast_id: second_id, effect_id: 7712)),
    ]
    as "the first cast's modifier is not ended by the caster, the second starts"
  assert list.length(
      list.filter(views_told(state:), fn(change) {
        case change {
          creature_view.ViewSet(view:, ..) -> view.cast_id == first_id
          _ -> False
        }
      }),
    )
    == 1
    as "and the first cast's node on the creature stands"
}

pub fn a_declined_creature_keeps_its_blows_in_the_go_without_its_node_test() -> Nil {
  use <- owned_test.run(5000)
  // `opcode.0x7f4.instance_count`: the go lists a unit it struck with the effects it had; a
  // unit whose ledger declined the cast has no node, so no view and no modifier (the row
  // 7711 is its node's); a unit with no effect info left is not in the go (a node with none
  // still makes a buff, `opcode.0x7f4.first_start`).
  let plans = striking_plans(immediate_row(effect_id: 7711))
  let declined =
    dict.from_list([
      #(
        creature,
        strike_tell.StackRefused(
          cast_result.StackingTargetHasMorePowerfulSpells,
        ),
      ),
    ])
  list.each(
    [
      #(
        "a node made: the contrast",
        blown_creature(),
        dict.new(),
        [
          #(creature, [96_125, 7711]),
        ],
        True,
      ),
      #(
        "blows and a declined cast: listed with its blows, no node",
        blown_creature(),
        declined,
        [
          #(creature, [96_125]),
        ],
        False,
      ),
      #(
        "no blow and a declined cast: left out of the go whole",
        creature_struck(),
        declined,
        [],
        False,
      ),
    ],
    fn(row) {
      let #(why, struck, node_left_out, listed, node) = row
      let #(state, _, _, went) =
        support.pressed_stacked_in(
          plans:,
          state: cast_state.new(),
          bag_index: bag_of_base_3,
          struck:,
          node_left_out:,
          stack_lodged: [],
          at: 1000,
        )
      assert go_listing(effects: went) == listed as why
      assert list.length(views_told(state:))
        == case node {
          True -> 1
          False -> 0
        }
        as { why <> ": the creature's view" }
      assert list.length(support.target_changes(effects: went))
        == case node {
          True -> 1
          False -> 0
        }
        as { why <> ": the modifier" }
    },
  )
}

/// How many ids come before the first `id`.
fn position(of id: Int, in ids: List(Int)) -> Int {
  list.length(list.take_while(ids, fn(other) { other != id }))
}

pub fn a_refusal_is_written_as_0x7fc_after_the_0x7fd_and_the_creature_has_no_node_effect_in_the_0x7f4_test() -> Nil {
  use <- owned_test.run(5000)
  // `opcode.0x7fc.timing`: a 0x7fc after the go's 0x7fd shows the text and leaves the cast
  // alone; 148 is the target's, 149 the caster's own more powerful spells
  // (`Spell.CodeEnumCastResult.stacking.shown`).
  let plans = striking_plans(immediate_row(effect_id: 7711))
  list.each(
    [
      cast_result.StackingTargetHasMorePowerfulSpells,
      cast_result.StackingCasterHasMorePowerfulSpells,
    ],
    fn(result) {
      let #(_, _, pressed, went) =
        support.pressed_stacked_in(
          plans:,
          state: cast_state.new(),
          bag_index: bag_of_base_3,
          struck: blown_creature(),
          node_left_out: dict.from_list([
            #(creature, strike_tell.StackRefused(result)),
          ]),
          stack_lodged: [],
          at: 1000,
        )
      let why = "result " <> int.to_string(cast_result.to_value(result))
      assert support.refused_with(effects: went)
        |> list.map(fn(refused) { #(refused.1, refused.2) })
        == [#(671, cast_result.to_value(result))]
        as { why <> ": one 0x7fc with the spell's Spell4 id and the result" }
      // The 0x7fd is the press's: the go refuses the stack after it.
      let ids = support.written_ids(effects: list.append(pressed, went))
      assert list.contains(ids, spell_cast_confirmed.message_id)
        as { why <> ": the press confirmed the cast" }
      assert position(of: spell_cast_refused.message_id, in: ids)
        > position(of: spell_cast_confirmed.message_id, in: ids)
        as { why <> ": the 0x7fc follows the 0x7fd" }
      assert go_listing(effects: went) == [#(creature, [96_125])]
        as { why <> ": the 0x7f4 lists the blows and no node effect" }
    },
  )
  let #(_, _, _, left_out) =
    support.pressed_stacked_in(
      plans:,
      state: cast_state.new(),
      bag_index: bag_of_base_3,
      struck: creature_struck(),
      node_left_out: dict.from_list([
        #(
          creature,
          strike_tell.StackRefused(
            cast_result.StackingTargetHasMorePowerfulSpells,
          ),
        ),
      ]),
      stack_lodged: [],
      at: 1000,
    )
  assert go_listing(effects: left_out) == []
    as "with no effect info left the creature is not in the 0x7f4"
  assert list.length(support.refused_with(effects: left_out)) == 1
    as "and the refusal is still shown"
}

pub fn a_push_off_that_comes_before_the_round_closes_never_makes_the_node_test() -> Nil {
  use <- owned_test.run(5000)
  // The creature replaced the cast while the round was open: the strike rule filed the push
  // (`PushedBeforeClose`), the go lists the creature with its blows and makes no node, shows no
  // refusal and tells no view end. The push the cast rule gets finds no node and changes nothing.
  let plans = striking_plans(immediate_row(effect_id: 7711))
  let #(pressed, pressed_effects) =
    support.pressed_raw_in(
      plans:,
      state: cast_state.new(),
      caster: support.caster(),
      bag_index: bag_of_base_3,
      target: 0,
      at: 1000,
    )
  let id = support.pressed_id(effects: pressed_effects)
  let push = strike_tell.Pushed(unit_id: creature, life: 3, cast_ids: [id])
  assert cast.pushed_off(cast: pressed, now: support.at(ms: 1100), pushed: push)
    == #(pressed, [])
    as "a push before the go finds no node of the cast"
  let #(state, _, _, went) =
    support.pressed_stacked_in(
      plans:,
      state: cast_state.new(),
      bag_index: bag_of_base_3,
      struck: blown_creature(),
      node_left_out: dict.from_list([
        #(creature, strike_tell.PushedBeforeClose),
      ]),
      stack_lodged: [],
      at: 1000,
    )
  assert go_listing(effects: went) == [#(creature, [96_125])]
    as "the go lists the creature with its blows only"
  assert support.refused_with(effects: went) == []
    as "nothing is shown to the caster"
  assert support.target_changes(effects: went) == [] as "no modifier starts"
  assert views_told(state:) == [] as "no view is told, and no view end"
  assert cast.pushed_off(cast: state, now: support.at(ms: 1200), pushed: push)
    |> pair.second
    == []
    as "a second push of the cast finds no node and changes nothing"
}

/// What the creatures are told after each of the states in turn, the told map carried from
/// one to the next as the connection's state carries it, the first starting from the told map
/// its own state holds (a go records there the creatures whose ledger may hold its cast).
fn views_in_turn(
  states states: List(cast_state.State),
) -> List(List(creature_view.Change)) {
  let first = case states {
    [state, ..] -> state.creature_told
    [] -> dict.new()
  }
  let #(_, changes) =
    list.fold(states, #(first, []), fn(so_far, state) {
      let #(told, changes) = so_far
      let #(compared, now) =
        creature_view.compared(
          cast: cast_state.State(..state, creature_told: told),
          caster_unit_id: 7,
        )
      #(compared.creature_told, list.append(changes, [now]))
    })
  changes
}

pub fn a_go_with_a_lodged_creature_and_no_node_tells_a_view_end_and_one_with_an_earlier_node_tells_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  // `cast.went` lists the creatures whose ledger may hold the cast (`stack_lodged`): the cast
  // tells `CastViewEnds` for each on which it holds no node of the cast and life after the go.
  let lodged = [#(creature, 3)]
  let plans = striking_plans(immediate_row(effect_id: 7711))
  let gated =
    spell_plan.PropertyModifier(
      ..immediate_row(effect_id: 7711),
      condition: spell_plan.GatedOnTarget(
        prerequisite: prerequisite_support.single(id: 5, condition: #(
          38,
          1,
          0,
          5,
        )),
      ),
    )
  let went = fn(plans, struck) {
    let #(state, id, _, _) =
      support.pressed_stacked_in(
        plans:,
        state: cast_state.new(),
        bag_index: bag_of_base_3,
        struck:,
        node_left_out: dict.new(),
        stack_lodged: lodged,
        at: 1000,
      )
    #(state, id)
  }
  let #(timed_out, timed_out_id) = went(plans, [])
  let #(made, _) = went(plans, creature_struck())
  let #(gate_failed, gate_failed_id) =
    went(striking_plans(gated), creature_struck())
  let two_phases =
    support.plans_of([
      spell_plan.Spell(
        ..support.spell_holding(spell4_id: 671, base: 3, modifiers: [
          immediate_row(effect_id: 7711),
        ]),
        phase_delays_ms: [0, 1000],
      ),
    ])
  let #(first_go, two_phase_id) = went(two_phases, creature_struck())
  let #(second_go, _) =
    support.went_stacked(
      cast: first_go,
      cast_id: two_phase_id,
      phase: 1,
      fired: False,
      spell: Error(Nil),
      struck: [],
      node_left_out: dict.new(),
      stack_lodged: lodged,
      at: 2000,
    )
  let #(gone, _) =
    support.went_stacked(
      cast: cast_state.new(),
      cast_id: 55,
      phase: 0,
      fired: False,
      spell: Ok(
        support.spell_holding(spell4_id: 671, base: 3, modifiers: [
          immediate_row(effect_id: 7711),
        ]),
      ),
      struck: creature_struck(),
      node_left_out: dict.new(),
      stack_lodged: lodged,
      at: 1000,
    )
  let ends = fn(cast_id) {
    creature_view.ViewEnds(unit_id: creature, life: 3, cast_id:)
  }
  let sets = fn(changes: List(creature_view.Change)) {
    list.count(changes, fn(change) {
      case change {
        creature_view.ViewSet(..) -> True
        creature_view.ViewEnds(..) -> False
      }
    })
  }
  assert views_in_turn(states: [timed_out]) == [[ends(timed_out_id)]]
    as "a creature that timed out and holds no node of the cast: its view ends"
  assert views_in_turn(states: [gate_failed]) == [[ends(gate_failed_id)]]
    as "a condition the caster checks at the go fails for the node row: its view ends"
  assert views_in_turn(states: [gone]) == [[ends(55)]]
    as "a cast no longer live at the go holds no node: its view ends"
  assert list.map(views_in_turn(states: [made]), sets) == [1]
    as "a node made at this go: a set and no end"
  let in_turn = views_in_turn(states: [first_go, second_go])
  assert list.map(in_turn, sets) == [1, 0]
    as "go 2 of a cast whose go 1 made the node: nothing is told, the node's view stands"
  assert list.flatten(in_turn)
    |> list.all(fn(change) {
      case change {
        creature_view.ViewSet(..) -> True
        creature_view.ViewEnds(..) -> False
      }
    })
    as "and no view end"
}

pub fn a_push_off_of_a_cast_the_caster_no_longer_holds_changes_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  let plans = striking_plans(immediate_row(effect_id: 7711))
  let #(state, effects) =
    pressed_striking(
      plans:,
      state: cast_state.new(),
      bag: bag_of_base_3,
      struck: creature_struck(),
      at: 1000,
    )
  let id = support.pressed_id(effects:)
  let #(pushed_once, _) =
    cast.pushed_off(
      cast: state,
      now: support.at(ms: 2000),
      pushed: strike_tell.Pushed(unit_id: creature, life: 3, cast_ids: [id]),
    )
  list.each(
    [
      #(
        "a cast the caster never held",
        state,
        strike_tell.Pushed(unit_id: creature, life: 3, cast_ids: [9999]),
      ),
      #(
        "a node of another life of the creature",
        state,
        strike_tell.Pushed(unit_id: creature, life: 4, cast_ids: [id]),
      ),
      #(
        "a node on another unit",
        state,
        strike_tell.Pushed(unit_id: 99, life: 3, cast_ids: [id]),
      ),
      #(
        "the same cast told twice",
        pushed_once,
        strike_tell.Pushed(unit_id: creature, life: 3, cast_ids: [id]),
      ),
      #(
        "a caster that holds no cast",
        cast_state.new(),
        strike_tell.Pushed(unit_id: creature, life: 3, cast_ids: [id]),
      ),
    ],
    fn(row) {
      let #(why, held, push) = row
      assert cast.pushed_off(
          cast: held,
          now: support.at(ms: 3000),
          pushed: push,
        )
        == #(held, [])
        as why
    },
  )
}

pub fn modifier_on_another_player_is_left_out_test() -> Nil {
  use <- owned_test.run(5000)
  // A row aimed at a player the round struck that the press did not name changes nothing: a
  // modifier lands on another player only when it is the player the press named
  // (`cast_gate.modifier_applies`, `cast_player_change_test`).
  let struck = [
    cast_state.Hit(
      unit_id: other_player,
      unit: cast_state.HitPlayer,
      descriptions: [],
      controls: [],
      armor_removed: 0,
      ticking: [],
    ),
  ]
  let #(_, effects) =
    pressed_striking(
      plans: striking_plans(immediate_row(effect_id: 7711)),
      state: cast_state.new(),
      bag: bag_of_base_3,
      struck:,
      at: 1000,
    )
  assert support.target_changes(effects:) == []
  assert support.caster_change_starts(effects:) == []
  assert all_timer_delays(effects:) == [] as "and no node, so no timer"
}

pub fn a_delayed_modifier_on_a_creature_starts_though_a_removal_takes_the_casters_node_of_the_cast_off_first_test() -> Nil {
  use <- owned_test.run(5000)
  // The row 7711 is aimed at the primary target and the area (`AimsAtPrimaryTargetAndArea`),
  // so a press that names the caster or a creature makes it the caster's row as well as the
  // struck creature's, and the cast holds a node on each. A type 80 removal aimed at the
  // caster takes the caster's node off before the row's delay of 1000 ms runs out: it ends
  // the caster's changes, and the start the creature waits for belongs to the creature's own
  // node, which is still there, so it starts.
  let creature_row =
    spell_plan.PropertyModifier(
      ..slowing_row(),
      change: spell_plan.StruckChange(
        modifier: slowing_modifier(),
        aim: spell_plan.AimsAtPrimaryTargetAndArea,
      ),
    )
  let plans =
    support.plans_of([
      support.spell_holding(spell4_id: 671, base: 3, modifiers: [creature_row]),
      support.with_effects(
        spell: support.child(spell4_id: 301, base: 1),
        kinds: [
          spell_plan.RemoveEffect(spell_plan.ForceRemove(
            effect_id: Spell4EffectsId(196_521),
            phase_flags: -1,
            aim: spell_plan.AimsAtCaster,
            selector: lasting.Spell(Spell4Id(671)),
            count: 1,
            condition: Always,
            tag: spend.always,
          )),
        ],
      ),
    ])
  let #(state, first) =
    pressed_striking(
      plans:,
      state: cast_state.new(),
      bag: bag_of_base_3,
      struck: creature_struck(),
      at: 1000,
    )
  let id = support.pressed_id(effects: first)
  let source = support.source_of(cast_id: id, effect_id: 7711)
  let #(state, removal) =
    pressed_striking(plans:, state:, bag: bag_of_base_1, struck: [], at: 1500)
  assert support.caster_change_ends(effects: removal) == [source]
    as "the removal of the caster's node ends the caster's change of the row"
  let #(_, fired) =
    support.run_timers_striking(
      state:,
      effects: list.append(first, removal),
      from_ms: 1000,
      struck: creature_struck(),
    )
  assert support.target_timeline(fired:)
    == [
      #(2000, started_on_creature(source)),
      #(7000, ended_on_creature(source)),
    ]
    as "the creature's modifier starts at go + 1000 and ends with its node, though the caster's node of the cast was removed at 1500"
}
