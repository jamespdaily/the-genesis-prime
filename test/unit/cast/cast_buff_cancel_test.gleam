//// The client's click on a buff icon (0x802) in the cast rule: the cast whose aura the
//// player ends. Expected values come from these places:
//// - `opcode.0x802`: the client sends the cast id when the spell's class (Spell4Base
////   `spellClass`) is 14 or 36 and, for castMethod 10, the cast's primary target is the
////   player (sender 0x14039cda0, caller 0x1405ba010); it expects no reply.
//// - `opcode.0x811`: the client destroys the cast's node on each unit the frame names.
////   A cast of method 1, 3, 8 or 10 stays on the client until the 0x7fe, which the
////   server sends when the last node is gone.
//// - bezgelor: a click ends the player's own node of the named cast only. This is a
////   marked guess, as is the reaction to a click on a cast that is still live.
//// The planted spells are `cast_lasting_test`'s buffs, on a clock the test drives.

import genesis_prime/data/table/id.{Spell4EffectsId}
import genesis_prime/platform/step/step.{LogDebug}
import genesis_prime/shared/spell/lasting
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/spell/spell_plan.{type Plans, type Spell}
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state.{type Effect, type State} as cast_state
import gleam/dict
import gleam/list
import gleam/string
import shared/spell/cast_lasting_test
import tools/owned_test
import unit/cast/cast_support as support

// The bag index of the planted base 3 (`cast_support.abilities`).
const bag_of_base_3 = 11

/// A buff on the caster for 8000 ms, of this spell class and method.
fn aura(
  spell4_id spell4_id: Int,
  base base: Int,
  class class: spell_plan.SpellClass,
  method method: spell_plan.CastMethod,
) -> Spell {
  spell_plan.Spell(
    ..cast_lasting_test.buff(spell4_id:, base:, lasting: [
      cast_lasting_test.fluff(
        id: 100_000 + spell4_id,
        aim: spell_plan.AimsAtCaster,
        lasts: lasts.For(duration_ms: 8000),
      ),
    ]),
    class:,
    method:,
  )
}

/// A press of the buff at 1000 that leaves it lingering with its node on the caster.
fn lingering(plans plans: Plans, bag bag: Int) -> #(State, List(Effect), Int) {
  let #(state, effects) =
    support.press(plans:, state: cast_state.new(), bag:, at: 1000)
  #(state, effects, support.pressed_id(effects:))
}

/// The server's own start of the spell at 1000, its go answered with no unit struck: the cast
/// of a spell the press refuses to start (a castMethod 10 buff), lingering with its nodes.
fn started_lingering(spell spell: Spell) -> #(State, Int) {
  let #(state, started) =
    cast.level_up_started(
      cast: cast_state.new(),
      caster: support.caster(),
      spell:,
      now: support.at(ms: 1000),
    )
  let #(state, _) =
    support.answered_with_no_targets(state:, effects: started, at: 1000)
  let assert [start, ..] = support.started_in(effects: started)
    as "the server's start writes the cast's 0x7ff"
  #(state, start.cast_id)
}

pub fn cancel_buff_ends_the_players_node_of_the_cast_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [
      #(spell_plan.BuffNonDispelRightClickOk, "class 14"),
      #(spell_plan.BuffDispellable, "class 36"),
    ],
    fn(row) {
      let spell =
        support.with_effects(
          spell: support.child(spell4_id: 101, base: 3),
          kinds: [
            spell_plan.LastingEffect(cast_lasting_test.fluff(
              id: 1010,
              aim: spell_plan.AimsAtCaster,
              lasts: lasts.For(duration_ms: 8000),
            )),
            spell_plan.ModifierEffect(support.spectral_form_row(
              aim: spell_plan.AimsAtCaster,
            )),
          ],
        )
      let spell = spell_plan.Spell(..spell, class: row.0)
      let plans = support.plans_of([spell])
      let #(state, pressed, id) = lingering(plans:, bag: bag_of_base_3)
      let assert [#(modifier_timer, 5000), #(timer, 8000)] =
        support.started_timers(effects: pressed)
        as row.1
      let assert Ok(#(state, clicked)) =
        support.buff_cancelled_in(plans:, state:, cast_id: id, at: 2000)
        as row.1
      assert support.removed_targets(support.writes(effects: clicked))
        == [#(id, [7])]
        as { row.1 <> ": the 0x811 names the player (opcode.0x811)" }
      assert support.caster_change_ends(effects: clicked)
        == [
          unit_properties.Source(
            cast_id: id,
            effect_id: Spell4EffectsId(199_192),
          ),
        ]
        as { row.1 <> ": the modifier of the node ends" }
      assert list.contains(support.cancelled_timers(effects: clicked), timer)
        as { row.1 <> ": the node's end timer is cancelled" }
      assert list.contains(
        support.cancelled_timers(effects: clicked),
        modifier_timer,
      )
        as { row.1 <> ": and the timer of the modifier's end" }
      assert dict.has_key(state.lingering, id) == False
        as { row.1 <> ": the cast is gone with its last node" }
      let #(_, late) = support.fired(state:, timer:, at: 9000)
      assert support.writes(effects: late) == []
        as { row.1 <> ": the timer finds no cast" }
    },
  )
}

pub fn cancel_buff_lingering_cast_left_without_a_node_ends_by_method_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [
      #(spell_plan.Normal, False, "method 0"),
      #(spell_plan.Channeled, True, "method 1"),
      #(spell_plan.ChanneledField, True, "method 3"),
      #(spell_plan.Multiphase, True, "method 8"),
      #(spell_plan.OtherMethod(id: 10), True, "method 10"),
    ],
    fn(row) {
      let #(method, finishes, reason) = row
      let spell =
        aura(
          spell4_id: 77_116,
          base: 3,
          class: spell_plan.BuffDispellable,
          method:,
        )
      let #(state, id) = started_lingering(spell:)
      let plans = support.plans_of([spell])
      let assert Ok(#(state, clicked)) =
        support.buff_cancelled_in(plans:, state:, cast_id: id, at: 2000)
        as reason
      let expected = case finishes {
        True -> [0x0811, 0x07FE]
        False -> [0x0811]
      }
      assert support.ids(frames: support.writes(effects: clicked)) == expected
        as { reason <> ": 0x811, and the 0x7fe too for methods 1, 3, 8 and 10" }
      assert dict.has_key(state.lingering, id) == False
        as { reason <> ": the cast is gone" }
    },
  )
}

pub fn cancel_buff_of_one_of_two_casts_keeps_the_other_test() -> Nil {
  use <- owned_test.run(5000)
  // One spell pressed twice: the client's icon groups a spell's casts and its click names
  // the last cast (`opcode.0x802`), so the rule must tell two casts of one spell apart.
  // A second cast of a spell replaces the first unless its stack group's cap allows both
  // (`cast_lasting_test`'s stacking rows), so the spell has a group of cap 5.
  let spell =
    spell_plan.Spell(
      ..aura(
        spell4_id: 101,
        base: 3,
        class: spell_plan.BuffDispellable,
        method: spell_plan.Normal,
      ),
      stack: lasting.Stack(
        group_id: 7,
        cap: 5,
        kind: lasting.PerCaster,
        priority: 100,
      ),
    )
  let plans = support.plans_of([spell])
  let #(state, first, first_id) = lingering(plans:, bag: bag_of_base_3)
  let #(state, second) =
    support.press(plans:, state:, bag: bag_of_base_3, at: 1500)
  let second_id = support.pressed_id(effects: second)
  assert second_id != first_id as "the setup: the second press is a second cast"
  assert dict.has_key(state.lingering, first_id)
    as "the setup: both casts hold their node"
  let assert [#(first_timer, 8000)] = support.started_timers(effects: first)
  let assert [#(second_timer, 8000)] = support.started_timers(effects: second)
  let assert Ok(#(state_after, clicked)) =
    support.buff_cancelled_in(plans:, state:, cast_id: first_id, at: 2000)
  assert support.removed_targets(support.writes(effects: clicked))
    == [#(first_id, [7])]
    as "only the named cast's node goes"
  let state_before = state
  let state = state_after
  assert dict.has_key(state.lingering, second_id)
    as "the other cast still holds its node"
  assert dict.has_key(state.lingering, first_id) == False
  let #(_, late) = support.fired(state:, timer: first_timer, at: 9000)
  assert support.writes(effects: late) == []
  // The other cast's timer is the one the press started, and it does what it does without
  // the click.
  let #(_, ended) = support.fired(state:, timer: second_timer, at: 9500)
  let #(_, unclicked) =
    support.fired(state: state_before, timer: second_timer, at: 9500)
  assert support.writes(effects: ended) != []
    as "the other cast's own timer still ends it"
  assert support.writes(effects: ended) == support.writes(effects: unclicked)
    as "the other cast ends by its own time as if no click had come"
}

pub fn cancel_buff_keeps_the_casts_nodes_on_other_units_test() -> Nil {
  use <- owned_test.run(5000)
  // The server's marked guess (bezgelor): a click ends the player's node only.
  let spell =
    spell_plan.Spell(
      ..cast_lasting_test.buff(spell4_id: 101, base: 3, lasting: [
        cast_lasting_test.fluff(
          id: 1,
          aim: spell_plan.AimsAtCaster,
          lasts: lasts.UntilRemoved,
        ),
        cast_lasting_test.fluff(
          id: 2,
          aim: spell_plan.AimsAtArea,
          lasts: lasts.For(duration_ms: 8000),
        ),
      ]),
      class: spell_plan.BuffDispellable,
    )
  let plans = support.plans_of([spell])
  let #(state, effects) =
    support.pressed_striking_in(
      plans:,
      state: cast_state.new(),
      bag_index: bag_of_base_3,
      struck: support.hits([20]),
      at: 1000,
    )
  let id = support.pressed_id(effects:)
  let assert [#(_, 8000)] = support.started_timers(effects:)
  let assert Ok(#(state, clicked)) =
    support.buff_cancelled_in(plans:, state:, cast_id: id, at: 2000)
  assert support.removed_targets(support.writes(effects: clicked))
    == [#(id, [7])]
    as "the 0x811 names the player alone, not unit 20"
  assert dict.has_key(state.lingering, id)
    as "the cast still holds its node on unit 20"
  // The cast's node timer is started again for the node that stays.
  let assert [#(timer, 7000)] = support.started_timers(effects: clicked)
  let #(state, ended) = support.fired(state:, timer:, at: 9000)
  assert support.finished_ids(support.writes(effects: ended)) == [id]
    as "the cast's last node ends by its own time, and the cast finishes"
  assert dict.has_key(state.lingering, id) == False
}

pub fn cancel_buff_holding_no_node_of_the_players_changes_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  // The cast holds a node on unit 20 only, as after the first click of the test above, or
  // as the player's heal over time on an ally does: the node timer and a 0x811 for the
  // player would be wrong, since the player holds no node of it.
  let spell =
    spell_plan.Spell(
      ..cast_lasting_test.buff(spell4_id: 101, base: 3, lasting: [
        cast_lasting_test.fluff(
          id: 2,
          aim: spell_plan.AimsAtArea,
          lasts: lasts.For(duration_ms: 8000),
        ),
      ]),
      class: spell_plan.BuffDispellable,
    )
  let plans = support.plans_of([spell])
  let #(state, effects) =
    support.pressed_striking_in(
      plans:,
      state: cast_state.new(),
      bag_index: bag_of_base_3,
      struck: support.hits([20]),
      at: 1000,
    )
  let id = support.pressed_id(effects:)
  let assert Ok(lingering_cast) = dict.get(state.lingering, id)
  assert dict.keys(lingering_cast.nodes) == [20]
    as "the setup: the cast holds a node on unit 20 and none on the player"
  let assert Ok(#(after, clicked)) =
    support.buff_cancelled_in(plans:, state:, cast_id: id, at: 2000)
  assert support.writes(effects: clicked) == []
    as "nothing is written for a node the player does not hold"
  assert support.started_timers(effects: clicked) == []
    as "and no node timer is started again"
  assert after == state as "the cast keeps its node on unit 20"
  let assert [line] = support.lines_at(level: LogDebug, effects: clicked)
  assert string.contains(line, "holds no node")
    as "the debug line names the reason"
}

pub fn cancel_buff_class_not_cancelable_changes_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [
      #(spell_plan.BuffNonDispellable, "class 37"),
      #(spell_plan.DebuffDispellable, "class 38"),
      #(spell_plan.DebuffNonDispellable, "class 39"),
    ],
    fn(row) {
      let plans =
        support.plans_of([
          aura(spell4_id: 101, base: 3, class: row.0, method: spell_plan.Normal),
        ])
      let #(state, _, id) = lingering(plans:, bag: bag_of_base_3)
      let assert Ok(#(after, clicked)) =
        support.buff_cancelled_in(plans:, state:, cast_id: id, at: 2000)
        as { row.1 <> ": the connection stays" }
      assert support.writes(effects: clicked) == [] as row.1
      assert after == state as { row.1 <> ": the cast keeps its node" }
      assert list.length(support.lines_at(level: LogDebug, effects: clicked))
        == 1
        as { row.1 <> ": one debug line" }
    },
  )
}

pub fn cancel_buff_method_10_needs_the_player_as_primary_target_test() -> Nil {
  use <- owned_test.run(5000)
  let spell =
    aura(
      spell4_id: 101,
      base: 3,
      class: spell_plan.BuffDispellable,
      method: spell_plan.OtherMethod(id: 10),
    )
  let plans = support.plans_of([spell])
  let #(state, id) = started_lingering(spell:)
  let assert Ok(lingering_cast) = dict.get(state.lingering, id)
  assert lingering_cast.primary_target == 7
    as "the setup: the server's own cast is aimed at the player"
  let assert Ok(#(_, clicked)) =
    support.buff_cancelled_in(plans:, state:, cast_id: id, at: 2000)
  assert support.removed_targets(support.writes(effects: clicked))
    == [#(id, [7])]
    as "a method 10 cast whose primary target is the player ends (sender 0x14039cda0)"
  // The cast aimed at another unit: the state the cast would hold had it been started at
  // that unit, since a press starts a method 10 cast only for a field.
  let at_another =
    cast_state.State(
      ..state,
      lingering: dict.insert(
        state.lingering,
        id,
        cast_state.Lingering(..lingering_cast, primary_target: 1000),
      ),
    )
  let assert Ok(#(after, clicked)) =
    support.buff_cancelled_in(plans:, state: at_another, cast_id: id, at: 2000)
  assert support.writes(effects: clicked) == []
    as "a method 10 cast at another unit changes nothing"
  assert after == at_another as "and its node stays"
  assert list.length(support.lines_at(level: LogDebug, effects: clicked)) == 1
    as "with a debug line"
}

pub fn cancel_buff_unknown_cast_id_is_dropped_test() -> Nil {
  use <- owned_test.run(5000)
  let plans =
    support.plans_of([
      aura(
        spell4_id: 101,
        base: 3,
        class: spell_plan.BuffDispellable,
        method: spell_plan.Normal,
      ),
    ])
  let #(state, _, id) = lingering(plans:, bag: bag_of_base_3)
  let unknown = cast_state.cast_id(unit_id: 7, number: 1500)
  assert unknown != id
  let assert Ok(#(after, clicked)) =
    support.buff_cancelled_in(plans:, state:, cast_id: unknown, at: 2000)
    as "an unknown cast id keeps the connection"
  assert support.writes(effects: clicked) == []
  assert after == state
  assert list.length(support.lines_at(level: LogDebug, effects: clicked)) == 1
    as "a debug line says so"
}

pub fn cancel_buff_twice_changes_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  let plans =
    support.plans_of([
      aura(
        spell4_id: 101,
        base: 3,
        class: spell_plan.BuffDispellable,
        method: spell_plan.Normal,
      ),
    ])
  let #(state, _, id) = lingering(plans:, bag: bag_of_base_3)
  let assert Ok(#(state, first)) =
    support.buff_cancelled_in(plans:, state:, cast_id: id, at: 2000)
  assert support.removed_targets(support.writes(effects: first)) == [#(id, [7])]
    as "the setup: the first click ends the node"
  let assert Ok(#(after, second)) =
    support.buff_cancelled_in(plans:, state:, cast_id: id, at: 2100)
  assert support.writes(effects: second) == []
    as "the second click writes nothing: the first ended the cast, so it is not held"
  assert after == state
  assert list.length(support.lines_at(level: LogDebug, effects: second)) == 1
    as "it is a debug line"
}

pub fn cancel_buff_of_another_casters_cast_changes_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  let plans =
    support.plans_of([
      aura(
        spell4_id: 101,
        base: 3,
        class: spell_plan.BuffDispellable,
        method: spell_plan.Normal,
      ),
    ])
  let #(state, _, own_id) = lingering(plans:, bag: bag_of_base_3)
  let others = cast_state.cast_id(unit_id: 8, number: 1)
  assert cast_state.caster_of(cast_id: others) == 8
  assert cast_state.caster_of(cast_id: own_id) == 7
  let assert Ok(#(after, clicked)) =
    support.buff_cancelled_in(plans:, state:, cast_id: others, at: 2000)
  assert support.writes(effects: clicked) == []
    as "a buff another caster cast ends nothing"
  assert after == state
  let assert [line] = support.lines_at(level: LogDebug, effects: clicked)
  assert string.contains(line, "another caster")
    as "the debug line names the reason"
}

pub fn cancel_buff_during_a_live_channel_test() -> Nil {
  use <- owned_test.run(5000)
  // The server's marked guess: a click on a cast still live ends only the node, as it
  // does for a lingering cast.
  let spell =
    spell_plan.Spell(
      ..cast_lasting_test.channel(
        lasting: [
          cast_lasting_test.fluff(
            id: 1,
            aim: spell_plan.AimsAtCaster,
            lasts: lasts.For(duration_ms: 8000),
          ),
        ],
        channel: spell_plan.Channel(
          initial_delay_ms: 0,
          max_time_ms: 6000,
          pulse_time_ms: 3000,
        ),
      ),
      class: spell_plan.BuffDispellable,
    )
  let plans = support.plans_of([spell])
  let #(state, effects) =
    support.press(plans:, state: cast_state.new(), bag: bag_of_base_3, at: 1000)
  let id = support.pressed_id(effects:)
  assert dict.has_key(state.casts, id) as "the setup: the channel is live"
  let assert Ok(#(state, clicked)) =
    support.buff_cancelled_in(plans:, state:, cast_id: id, at: 2000)
  assert support.removed_targets(support.writes(effects: clicked))
    == [#(id, [7])]
    as "the node on the player ends"
  assert support.finished_ids(support.writes(effects: clicked)) == []
    as "no 0x7fe: the cast goes on"
  assert dict.has_key(state.casts, id) as "the cast is still live"
}
