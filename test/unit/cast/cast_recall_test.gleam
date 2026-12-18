//// The cast rule's recall cast (`genesis_prime/unit/cast/cast.recall`): a press of one of the
//// Stuck window's recall buttons, the client's 0x831, on the client's own rows, on a clock the
//// test drives. Expected values come from these places.
//// - `opcode.0x831`: the client sends the action (1, 2 or 3) and its own cast id and waits for
////   the server's start of the cast (0x7FD); the caller `0x14053bfc0` maps only the buttons
////   1, 2 and 3 to a recall, so any other action is bytes the client never makes and the
////   connection ends.
//// - GameFormula 971, 972 and 994 name the Spell4 of each action (49881, 49882 and 52577).
////   Spell4 49881, the bind recall: castTime 10000, spellCoolDown 1200000, cooldown group 168
////   (SpellCoolDown 168, 1200000 ms), prerequisiteIdCasterCast 37809, whose type 11 rows name
////   Prerequisite 30178 (type 204, the client's duel state: set by 0x895, cleared by 0x894)
////   and 37806 (type 269, the Healthy Gaming state of 0x4DA: refused only while it is 2).
////   Spell4 49882 holds the same prerequisite and group 169.
//// - Spell4 8568 (GameFormula 777), the Recall Ability item's Teleport spell, holds the
////   group 168 too, so it shares the bind recall's cooldown. A cooldown is not saved at
////   logout: the server saves no spell cooldown, so a recall on cooldown is ready again after a
////   new login.
//// - Spell4 49882 (house) is a 10 s cast of the cooldown group 169 (SpellCoolDown 169,
////   1200000 ms) whose one effect, Spell4Effects 118453, is type 22 (HousingTeleport): no rule
////   reads the type, so the plan holds no strike for it and the cast still runs to its go, which
////   raises the recall (the character moves the owner). The groups 168 and 169 differ, so the
////   bind and house recalls keep no cooldown from each other.
//// - Spell4 52577 (death) names an effect of type 130 that the server does not build, so its
////   press is refused at the press as not built.
//// - Spell4 49881's Spell4Conditions 19 (conditionMask 224, no bit 1) leaves the caster alive
////   or dead, so a dead player's press is the character's to refuse (`character_recall_rule_test`).
//// - The Recall frame's button (`lua.RecallFrame.RecallActionBtn`, `0x1405c9900`) presses the
////   first Ability item of the bag whose Spell4Base is 7575, as a bag press: hold-to-continue
////   sends the 0x4DB (key down, key up), and hold off sends the 0x9A. Spell4 8568 (GameFormula
////   777) holds castTime 10000, spellCoolDown 1200000 and the group 168. The frame shows the
////   button only with a bind point (`RecallFrame.lua:98-101`), so a press without one is bytes
////   the client never makes: the server refuses it as an ability the player does not hold.
//// - The recall bar's House button (GCBar entry 19, `0x14077f8d0`) presses the first Ability item
////   of the bag whose Spell4Base is 22919, as a bag press: the 0x4DB or the 0x9A, never the
////   0x831 (`0x1405c9b90`, `0x1405c9900`). GameFormula 778's dataint0 is Spell4 38408: castTime
////   10000, spellCoolDown 1200000, the cooldown group 169 (SpellCoolDown 169, 1200000 ms, the
////   group of 49882, the Stuck window's house recall) and the prerequisite 37806. Its
////   Spell4Effects 82307 is type 22 (HousingTeleport), left out of the plan as 49882's is, and
////   201794 is type 17 (500 ms, aimed at the caster), a lasting row. Marked guesses: the go
////   lists 201794 only, since the client's reading of type 17 is open; the item is in a
////   residence owner's bag only, so a non-owner's press of its slot is refused as an unknown
////   spell, as the bind item's is; the client may show one timer for the group the bar and the
////   Stuck window share.
//// - A cast the caster ends before its end moves nobody: a cancel (0x801) or an interrupt the
////   rule knows (`cast.stopped_by_placement`, `cast.died`) cancels the go timer and clears
////   the cast, and a go that did not happen raises no `Completed`.
//// The whole-server tests hold the moves themselves (`game_wire_recall_test`).

import genesis_prime/data/message/cast_result
import genesis_prime/data/message/recall_action.{
  type RecallAction, Other, RecallBind, RecallDeath, RecallHouse,
}
import genesis_prime/data/message/spell_cast_confirmed
import genesis_prime/data/message/stuck_recall.{StuckRecall}
import genesis_prime/data/table/id.{Spell4BaseId, Spell4EffectsId, Spell4Id}
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_effects
import genesis_prime/shared/combat/cooldown
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/activate.{Planned}
import genesis_prime/shared/spell/lasting.{LastingRow}
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/spell/recall_spells
import genesis_prime/shared/spell/spell_effect.{PlannedEffect}
import genesis_prime/shared/spell/spell_plan.{
  type Plans, AimsAtCaster, CastGate, LastingEffect,
}
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state.{type Effect, type State} as cast_state
import gleam/int
import gleam/list
import gleam/result
import support/fixture_tables
import tools/owned_test
import unit/cast/cast_support as support

/// A failure message: the case, then what was expected of it.
fn said(case_name: String, expected: String) -> String {
  case_name <> expected
}

/// The client's id of its first recall cast: its counter's next value, never 0.
const client_cast_id = 41

/// The time of the press, on the clock the test drives.
const pressed_at = 1000

/// Spell4 49881's castTime.
const cast_ms = 10_000

fn activations() -> activate.Activations {
  activate.activations(tables: fixture_tables.shared())
}

/// The client's 0x831, taken by the rule (or refused as a connection's end).
fn recalled_by(
  state state: State,
  caster caster: cast_state.Caster,
  action action: RecallAction,
  client_cast_id client_cast_id: Int,
  at ms: Int,
) -> Result(#(State, List(Effect)), cast_state.Refusal) {
  cast.recall(
    cast: state,
    press: StuckRecall(action:, client_cast_id:),
    caster:,
    activations: activations(),
    now: support.at(ms:),
  )
}

/// A 0x831 that the rule must answer, not end the connection for.
fn pressed(
  state state: State,
  caster caster: cast_state.Caster,
  action action: RecallAction,
  client_cast_id client_cast_id: Int,
  at ms: Int,
) -> #(State, List(Effect)) {
  let assert Ok(taken) =
    recalled_by(state:, caster:, action:, client_cast_id:, at: ms)
    as "a 0x831 that fits the message is answered"
  taken
}

/// The first press of the bind recall by the default player.
fn first_press() -> #(State, List(Effect)) {
  pressed(
    state: cast_state.new(),
    caster: support.caster(),
    action: RecallBind,
    client_cast_id:,
    at: pressed_at,
  )
}

/// The actions the effects raise as a recall's go, in order.
fn recalls(effects effects: List(Effect)) -> List(RecallAction) {
  list.filter_map(effects, fn(effect) {
    case effect {
      cast_state.Completed(from: cast_state.Recall(action:)) -> Ok(action)
      _ -> Error(Nil)
    }
  })
}

/// The actions the timers' steps raise, with the time of each step.
fn recalls_of(
  steps steps: List(#(Int, List(Effect))),
) -> List(#(Int, RecallAction)) {
  list.flat_map(steps, fn(step) {
    list.map(recalls(effects: step.1), fn(action) { #(step.0, action) })
  })
}

/// Whether the effects start a cast of this Spell4 under the client's cast id.
fn confirms(
  effects effects: List(Effect),
  client_cast_id client_cast_id: Int,
) -> Bool {
  list.map(
    support.decoded_in(
      effects:,
      message_id: spell_cast_confirmed.message_id,
      decode: spell_cast_confirmed.decode,
    ),
    fn(confirmed) { confirmed.client_cast_id },
  )
  == [client_cast_id]
}

pub fn a_recall_action_outside_one_to_three_ends_the_connection_test() -> Nil {
  use <- owned_test.run(10_000)
  // The caller 0x14053bfc0 maps the buttons 1, 2 and 3 only: the 3-bit field's other values
  // are bytes the client never makes, so the rule ends the connection for each.
  list.each([0, 4, 5, 6, 7], fn(number) {
    assert recalled_by(
        state: cast_state.new(),
        caster: support.caster(),
        action: Other(number),
        client_cast_id:,
        at: pressed_at,
      )
      == Error(cast_state.UnknownRecallAction(action: number))
      as "an action outside 1 to 3 is refused as one the client never sends"
  })
  // The three the client sends are answered: a press, or a refusal frame, never the
  // connection's end (the death recall is refused as not built).
  list.each([RecallBind, RecallHouse, RecallDeath], fn(action) {
    assert result.is_ok(recalled_by(
      state: cast_state.new(),
      caster: support.caster(),
      action:,
      client_cast_id:,
      at: pressed_at,
    ))
      as "an action of 1 to 3 is answered"
  })
  // The client's counter never gives 0 (`0x140c1e71c`), as for any cast it sends.
  assert recalled_by(
      state: cast_state.new(),
      caster: support.caster(),
      action: RecallBind,
      client_cast_id: 0,
      at: pressed_at,
    )
    == Error(cast_state.NoClientCastId)
    as "a cast id of 0 is refused as no client cast id"
}

pub fn a_recall_cast_takes_ten_seconds_then_teleports_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, started) = first_press()
  assert confirms(effects: started, client_cast_id:)
    as "the press is accepted with one 0x7fd under the client's own cast id"
  assert list.map(support.started_told(effects: started), fn(start) { start.0 })
    == [49_881]
    as "the cast is of Spell4 49881, the bind recall's spell (GameFormula 971's dataint0), told to the map: a pressed cast is answered with a 0x7fd, which names no spell, and never a 0x7ff"
  assert recalls(effects: started) == []
    as "the press moves nobody: the teleport is the cast's last go"
  // One millisecond short of the cast's 10000 ms nothing has moved.
  let #(_, early) =
    support.run_timers_until(
      state:,
      effects: started,
      from_ms: pressed_at,
      until_ms: pressed_at + cast_ms - 1,
    )
  assert recalls_of(steps: early) == []
    as "Spell4 49881's castTime is 10000: nothing moves before it has run"
  // At its end the cast's go raises the recall, once, with the action.
  let #(_, all) =
    support.run_timers_until(
      state:,
      effects: started,
      from_ms: pressed_at,
      until_ms: pressed_at + cast_ms,
    )
  assert recalls_of(steps: all) == [#(pressed_at + cast_ms, RecallBind)]
    as "the last go, at the end of the 10000 ms, raises one recall of the bind action"
}

/// A cast ended before its go moves nobody, however it is ended: the go timer is cancelled
/// and the cast is gone, so a timer that still fires finds no cast to raise the recall.
pub fn a_recall_interrupted_before_its_end_moves_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, started) = first_press()
  let server_cast_id = support.pressed_id(effects: started)
  let assert Ok(#(cancelled_state, cancelled)) =
    support.cancelled(
      state:,
      cast_id: server_cast_id,
      reason: cast_result.SpellCancelled,
      bit: 1,
      at: 5000,
    )
    as "the client's cancel of the waiting cast is taken"
  assert recalls(effects: cancelled) == [] as "a cancel raises no recall"
  assert support.cancelled_timers(effects: cancelled) != []
    as "and cancels the cast's go timer"
  let #(_, after_cancel) =
    support.run_timers_until(
      state: cancelled_state,
      effects: started,
      from_ms: pressed_at,
      until_ms: pressed_at + cast_ms + 10_000,
    )
  assert recalls_of(steps: after_cancel) == []
    as "a go timer that still fires after the cancel finds no cast: nothing moves"
  // The interrupts the rule knows end the cast the same way.
  let ended = fn(why: String, end: fn(State) -> #(State, List(Effect))) {
    let #(ended_state, ending) = end(state)
    assert recalls(effects: ending) == []
      as said(why, ": the end raises no recall")
    assert support.cancelled_timers(effects: ending) != []
      as said(why, ": the go timer is cancelled")
    let #(_, late) =
      support.run_timers_until(
        state: ended_state,
        effects: started,
        from_ms: pressed_at,
        until_ms: pressed_at + cast_ms + 10_000,
      )
    assert recalls_of(steps: late) == []
      as said(why, ": a go timer that still fires finds no cast")
  }
  ended("stopped by a placement (the player moved)", fn(state) {
    cast.stopped_by_placement(
      cast: state,
      caster: support.caster(),
      now: support.at(ms: 5000),
    )
  })
  ended("the player died", fn(state) {
    cast.died(
      cast: state,
      caster: support.dead_caster(),
      now: support.at(ms: 5000),
    )
  })
}

/// A player in each of these worlds, with the client's duel state and Healthy Gaming state
/// as the unit holds them, presses the bind recall: the prerequisite 37809 judges the duel
/// and the state, in no zone.
pub fn the_recall_prerequisite_is_judged_test() -> Nil {
  use <- owned_test.run(60_000)
  let player_in = fn(world_id, in_duel, healthy_gaming_state) {
    let caster = support.caster()
    cast_state.Caster(
      ..caster,
      player: prerequisite.Player(..caster.player, world_id:),
      checker: prerequisite.Checker(
        ..caster.checker,
        in_duel:,
        healthy_gaming_state:,
      ),
    )
  }
  let press = fn(world_id, in_duel, healthy_gaming_state) {
    pressed(
      state: cast_state.new(),
      caster: player_in(world_id, in_duel, healthy_gaming_state),
      action: RecallBind,
      client_cast_id:,
      at: pressed_at,
    )
  }
  let assert_starts = fn(world_id, in_duel, healthy_gaming_state, why: String) {
    let #(_, effects) = press(world_id, in_duel, healthy_gaming_state)
    assert confirms(effects:, client_cast_id:) as said(why, ": the cast starts")
    assert support.refusal_results(effects:) == []
      as said(why, ": and nothing is refused")
  }
  let assert_refused = fn(world_id, in_duel, healthy_gaming_state, why: String) {
    let #(_, effects) = press(world_id, in_duel, healthy_gaming_state)
    assert support.refusal_results(effects:)
      == [cast_result.to_value(cast_result.PrereqCasterCast)]
      as said(why, ": the press is refused with 151, PrereqCasterCast")
    assert support.started_timers(effects:) == []
      as said(why, ": and no timer starts")
    assert !confirms(effects:, client_cast_id:)
      as said(why, ": and no cast is confirmed")
  }
  // No duel and no 0x4DA of state 2 passes in every world: the prerequisite names no zone.
  list.each([3460, 22, 51, 426, 870, 990, 1061, 1387], fn(world_id) {
    assert_starts(
      world_id,
      False,
      0,
      "no duel and state 0 in world " <> int.to_string(world_id),
    )
  })
  // The states the client's check passes: type 269's comparison refuses only the state 2.
  assert_starts(3460, False, 1, "state 1")
  // A duel in progress refuses (type 204: set by 0x895, cleared by 0x894).
  list.each([3460, 22, 51], fn(world_id) {
    assert_refused(world_id, True, 0, "a duel in progress")
  })
  // The Healthy Gaming state 2 refuses (type 269: the 0x4DA the server never sent holds 0).
  assert_refused(3460, False, 2, "Healthy Gaming state 2")
  assert_refused(51, True, 2, "a duel and Healthy Gaming state 2")
  // Spell4 49882 holds the same prerequisite as 49881, so the house recall is judged as the
  // bind recall is.
  let assert Ok(bind_row) =
    spell4.get(tables: fixture_tables.shared(), id: Spell4Id(49_881))
    as "the fixture holds Spell4 49881"
  let assert Ok(house_row) =
    spell4.get(tables: fixture_tables.shared(), id: Spell4Id(49_882))
    as "the fixture holds Spell4 49882"
  assert bind_row.prerequisite_id_caster_cast == 37_809
    && house_row.prerequisite_id_caster_cast == 37_809
    as "both recall spells name Prerequisite 37809 as the caster's cast prerequisite"
}

pub fn a_second_recall_inside_the_cooldown_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4 49881 and 8568 name the cooldown group 168 (SpellCoolDown 168: 1200000 ms), so a
  // cast of either would keep the other, and itself, from starting for the 1,200,000 ms.
  let group = cooldown.Group(id: 168, time_ms: 1_200_000)
  let assert Ok(Planned(spell: bind_recall, ..)) =
    activate.planned_of(activations: activations(), spell4_id: 49_881)
    as "Spell4 49881, the bind recall's spell, is planned"
  assert bind_recall.cooldown_groups == [group]
    as "Spell4 49881 runs the cooldown group 168 for 1200000 ms from its go"
  let assert Ok(Planned(spell: other_recall, ..)) =
    activate.planned_of(activations: activations(), spell4_id: 8568)
    as "Spell4 8568, the other Teleport spell, is planned"
  assert other_recall.cooldown_groups == [group]
    as "Spell4 8568 runs the same group, so the two share one cooldown"
  // The first cast ends at 11000 ms: its go starts the group.
  let #(state, started) = first_press()
  let go_ms = pressed_at + cast_ms
  let #(went, steps) =
    support.run_timers_until(
      state:,
      effects: started,
      from_ms: pressed_at,
      until_ms: go_ms,
    )
  assert recalls_of(steps:) == [#(go_ms, RecallBind)]
    as "the first recall's go is at the end of the cast"
  let again = fn(action, client_cast_id, at) {
    pressed(
      state: went,
      caster: support.caster(),
      action:,
      client_cast_id:,
      at:,
    )
  }
  let group_cooldown = [cast_result.to_value(cast_result.SpellGroupCooldown)]
  // Inside the 1,200,000 ms a second recall is refused with the group's result, 16, and
  // starts nothing.
  list.each([go_ms + 1000, go_ms + 1_199_000], fn(at) {
    let #(_, effects) = again(RecallBind, client_cast_id + 1, at)
    assert support.refusal_results(effects:) == group_cooldown
      as "a second bind recall inside the cooldown is refused with SpellGroupCooldown"
    assert support.started_timers(effects:) == []
      && !confirms(effects:, client_cast_id: client_cast_id + 1)
      as "and starts no cast"
  })
  // When the 1,200,000 ms have run, the recall starts again.
  let #(_, ready) = again(RecallBind, client_cast_id + 1, go_ms + 1_200_000)
  assert confirms(effects: ready, client_cast_id: client_cast_id + 1)
    && support.refusal_results(effects: ready) == []
    as "1,200,000 ms after the go the group is ready and the recall starts"
}

pub fn the_house_recall_press_runs_spell_49882_for_10_seconds_and_its_go_raises_the_house_recall_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(effect_row) =
    spell4_effects.get(
      tables: fixture_tables.shared(),
      id: Spell4EffectsId(118_453),
    )
    as "the fixture holds Spell4Effects 118453, the house recall's effect"
  assert effect_row.effect_type == 22
    as "Spell4Effects 118453 is type 22, HousingTeleport: no rule of the server reads the type"
  let assert Ok(Planned(spell: house_recall, effects: [], ..)) =
    activate.planned_of(activations: activations(), spell4_id: 49_882)
    as "Spell4 49882 is planned, and its type 22 row is left out: the plan holds no effect for it"
  assert house_recall.cast_time_ms == cast_ms
    as "Spell4 49882's castTime is 10000"
  assert house_recall.cooldown_groups
    == [cooldown.Group(id: 169, time_ms: 1_200_000)]
    as "Spell4 49882 runs the cooldown group 169 for 1200000 ms from its go"
  let #(state, started) =
    pressed(
      state: cast_state.new(),
      caster: support.caster(),
      action: RecallHouse,
      client_cast_id:,
      at: pressed_at,
    )
  assert confirms(effects: started, client_cast_id:)
    as "the press is accepted with one 0x7fd under the client's own cast id"
  assert started_spells(effects: started) == [49_882]
    as "the cast is of Spell4 49882, the house recall's spell (GameFormula 972), told to the map"
  assert recalls(effects: started) == []
    as "the press moves nobody: the teleport is the cast's last go"
  assert support.goes_asked(effects: started) == []
    as "the type 22 row asks for no strike"
  // One millisecond short of the cast's 10000 ms nothing has moved.
  let #(_, early) =
    support.run_timers_until(
      state:,
      effects: started,
      from_ms: pressed_at,
      until_ms: pressed_at + cast_ms - 1,
    )
  assert recalls_of(steps: early) == []
    as "Spell4 49882's castTime is 10000: nothing moves before it has run"
  // At its end the cast's go raises the recall, once, with the action.
  let #(_, all) =
    support.run_timers_until(
      state:,
      effects: started,
      from_ms: pressed_at,
      until_ms: pressed_at + cast_ms,
    )
  assert recalls_of(steps: all) == [#(pressed_at + cast_ms, RecallHouse)]
    as "the last go, at the end of the 10000 ms, raises one recall of the house action"
  assert list.flat_map(all, fn(step) { support.goes_asked(effects: step.1) })
    == []
    as "and no step of the cast asks for a strike"
}

pub fn spell_38408_plans_with_a_lasting_row_and_no_type_22_effect_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let assert Ok(teleport_row) =
    spell4_effects.get(tables:, id: Spell4EffectsId(82_307))
    as "the fixture holds Spell4Effects 82307, the House item's teleport row"
  assert teleport_row.effect_type == 22
    as "Spell4Effects 82307 is type 22, HousingTeleport: no rule of the server reads the type"
  let assert Ok(fluff_row) =
    spell4_effects.get(tables:, id: Spell4EffectsId(201_794))
    as "the fixture holds Spell4Effects 201794, the House item's other row"
  assert fluff_row.effect_type == 17 && fluff_row.duration_time == 500
    as "Spell4Effects 201794 is type 17 (Fluff), 500 ms: a row that gives the caster a life"
  let assert Ok(spell_row) = spell4.get(tables:, id: Spell4Id(38_408))
    as "the fixture holds Spell4 38408, GameFormula 778's spell"
  assert spell_row.prerequisite_id_caster_cast == 37_806
    as "Spell4 38408's caster cast prerequisite is 37806, the Healthy Gaming state test"
  // The type 22 row is left out of the plan, as Spell4 49882's is.
  let assert Ok(Planned(effects: [], ..)) =
    activate.planned_of(activations: activations(), spell4_id: 38_408)
    as "Spell4 38408 is planned, and its type 22 row is left out: the plan holds no effect for it"
  // The activations hold the spell under its House item.
  let assert Ok(house_item) =
    activate.house_item_spell(activations: activations())
    as "the activations hold Spell4 38408 as the House item's spell"
  assert house_item.spell4_id == Spell4Id(38_408)
    && house_item.spell4_base_id == Spell4BaseId(recall_spells.house_item_base)
    as "the House item's spell is Spell4 38408 of the Spell4Base 22919"
  assert house_item.cast_time_ms == cast_ms
    as "Spell4 38408's castTime is 10000"
  assert house_item.cooldown_groups
    == [cooldown.Group(id: 169, time_ms: 1_200_000)]
    as "Spell4 38408 runs the cooldown group 169 for 1200000 ms from its go"
  let assert CastGate(..) = house_item.caster_cast
    as "the prerequisite 37806 gates the press"
  // The type 17 row is the one effect: a lasting row on the caster, 500 ms, from the go.
  let assert [PlannedEffect(kind: LastingEffect(lasting:), ..)] =
    house_item.effects
    as "the plan's one effect is the type 17 row, a lasting row"
  assert lasting.effect_id == Spell4EffectsId(201_794)
    && lasting.aim == AimsAtCaster
    && lasting.row
    == LastingRow(delay_ms: 0, lasts: lasts.For(duration_ms: 500))
    as "the lasting row is Spell4Effects 201794 aimed at the caster, from the go, for 500 ms"
}

pub fn a_second_house_press_inside_1200000_ms_is_refused_while_the_bind_press_is_not_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4 49881 runs the group 168 and Spell4 49882 the group 169, each for 1,200,000 ms
  // from its go, so a recall keeps only its own kind from starting.
  let go_ms = pressed_at + cast_ms
  let went_after = fn(action: RecallAction) {
    let #(state, started) =
      pressed(
        state: cast_state.new(),
        caster: support.caster(),
        action:,
        client_cast_id:,
        at: pressed_at,
      )
    let #(went, steps) =
      support.run_timers_until(
        state:,
        effects: started,
        from_ms: pressed_at,
        until_ms: go_ms,
      )
    assert recalls_of(steps:) == [#(go_ms, action)]
      as "the first recall's go is at the end of the cast"
    went
  }
  let again = fn(went: State, action: RecallAction, at: Int) {
    pressed(
      state: went,
      caster: support.caster(),
      action:,
      client_cast_id: client_cast_id + 1,
      at:,
    )
  }
  let group_cooldown = [cast_result.to_value(cast_result.SpellGroupCooldown)]
  let assert_refused = fn(effects: List(Effect), why: String) {
    assert support.refusal_results(effects:) == group_cooldown
      as said(why, ": the press is refused with SpellGroupCooldown")
    assert support.started_timers(effects:) == []
      && !confirms(effects:, client_cast_id: client_cast_id + 1)
      as said(why, ": and starts no cast")
  }
  let assert_starts = fn(effects: List(Effect), why: String) {
    assert confirms(effects:, client_cast_id: client_cast_id + 1)
      && support.refusal_results(effects:) == []
      as said(why, ": the recall starts")
  }
  // A house recall has run: a second house press is refused, a bind press is not.
  let house_went = went_after(RecallHouse)
  let #(_, house_again) = again(house_went, RecallHouse, go_ms + 1)
  assert_refused(house_again, "a second house press 1 ms after the go")
  // The last 500 ms of a cooldown are the queue window (`cast_state.queue_window_ms`), in which
  // a press is held, not refused for the group: 501 ms before the end is the last refusal for it.
  let #(_, house_late) = again(house_went, RecallHouse, go_ms + 1_199_499)
  assert_refused(
    house_late,
    "a second house press 501 ms before the cooldown's end",
  )
  let #(_, bind_during_house) = again(house_went, RecallBind, go_ms + 1)
  assert_starts(bind_during_house, "a bind press while the house cooldown runs")
  let #(_, house_ready) = again(house_went, RecallHouse, go_ms + 1_200_000)
  assert_starts(house_ready, "a house press 1,200,000 ms after the go")
  // A bind recall has run: a bind press is refused, a house press is not.
  let bind_went = went_after(RecallBind)
  let #(_, bind_again) = again(bind_went, RecallBind, go_ms + 1)
  assert_refused(bind_again, "a second bind press 1 ms after the go")
  let #(_, house_during_bind) = again(bind_went, RecallHouse, go_ms + 1)
  assert_starts(house_during_bind, "a house press while the bind cooldown runs")
}

pub fn a_bag_press_of_the_house_item_runs_spell_38408_for_10_seconds_and_its_go_raises_the_house_recall_test() -> Nil {
  use <- owned_test.run(60_000)
  let caster = support.house_item_caster()
  let plans = support.house_item_plans()
  // Spell4 38408's row (GameFormula 778 dataint0): castTime 10000, spellCoolDown 1200000 and
  // the cooldown group 169 (SpellCoolDown 169: 1200000 ms).
  let house_item_spell =
    support.ability_in(plans:, base: recall_spells.house_item_base)
  assert house_item_spell.spell4_id == Spell4Id(38_408)
    as "the House item's spell is Spell4 38408"
  assert house_item_spell.cast_time_ms == cast_ms
    as "Spell4 38408's castTime is 10000"
  assert house_item_spell.cooldown_groups
    == [cooldown.Group(id: 169, time_ms: 1_200_000)]
    as "Spell4 38408 runs the cooldown group 169 for 1200000 ms from its go"
  let #(state, started) =
    bag_press_of_the_bag_item(
      plans:,
      bag_index: support.house_item_bag_index,
      state: cast_state.new(),
      caster:,
      at: pressed_at,
    )
  assert confirms(effects: started, client_cast_id: bag_cast_id)
    as "the press is accepted with one 0x7fd under the client's own cast id"
  assert started_spells(effects: started) == [38_408]
    as "the cast is of Spell4 38408, told to the map"
  assert recalls(effects: started) == []
    as "the press moves nobody: the teleport is the cast's last go"
  let go_ms = pressed_at + cast_ms
  // One millisecond short of the cast's 10000 ms nothing has moved.
  let #(_, early) =
    support.run_timers_until_as(
      caster:,
      state:,
      effects: started,
      from_ms: pressed_at,
      until_ms: go_ms - 1,
    )
  assert recalls_of(steps: early) == []
    as "Spell4 38408's castTime is 10000: nothing moves before it has run"
  // At its end the cast's go raises the house recall, as the Stuck window's does, and lists
  // the lasting row alone: the type 22 row is left out of the plan (guess: the client's
  // reading of a go without it is open).
  let #(_, steps) =
    support.run_timers_until_as(
      caster:,
      state:,
      effects: started,
      from_ms: pressed_at,
      until_ms: go_ms,
    )
  assert recalls_of(steps:) == [#(go_ms, RecallHouse)]
    as "the last go, at the end of the 10000 ms, raises one recall of the house action"
  assert list.flat_map(steps, fn(step) {
      support.listed_effect_ids(effects: step.1)
    })
    == [201_794]
    as "the go lists the lasting row 201794 and not the type 22 row 82307"
  // Either wire form of the press casts the same spell and ends in the same recall.
  list.each(
    wire_forms_of(plans:, bag_index: support.house_item_bag_index),
    fn(form) {
      let #(wire, pressed_by_form) = form
      let #(form_state, effects) = pressed_by_form(caster)
      assert started_spells(effects:) == [38_408]
        as said(wire, ": the cast is of Spell4 38408, never another spell")
      let #(_, form_steps) =
        support.run_timers_until_as(
          caster:,
          state: form_state,
          effects:,
          from_ms: pressed_at,
          until_ms: go_ms,
        )
      assert recalls_of(steps: form_steps) == [#(go_ms, RecallHouse)]
        as said(
          wire,
          ": the last go, at the end of the 10000 ms, raises one recall of the house action",
        )
    },
  )
}

pub fn a_house_press_on_the_bar_and_one_from_the_stuck_window_share_the_cooldown_group_169_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4 38408 (the bar) and Spell4 49882 (the Stuck window) both run the group 169 for
  // 1,200,000 ms from their go, so each press keeps the other from starting (guess: the client
  // may show one timer for it, which the live check looks at).
  let caster = support.house_item_caster()
  let go_ms = pressed_at + cast_ms
  let group_cooldown = [cast_result.to_value(cast_result.SpellGroupCooldown)]
  let bar_press = fn(state: State, at: Int) {
    bag_press_of_the_bag_item(
      plans: support.house_item_plans(),
      bag_index: support.house_item_bag_index,
      state:,
      caster:,
      at:,
    )
  }
  let window_press = fn(state: State, action: RecallAction, at: Int) {
    pressed(state:, caster:, action:, client_cast_id: client_cast_id + 1, at:)
  }
  // The bar's press runs to its go, which raises the house recall.
  let #(bar_state, bar_started) = bar_press(cast_state.new(), pressed_at)
  let #(bar_went, bar_steps) =
    support.run_timers_until_as(
      caster:,
      state: bar_state,
      effects: bar_started,
      from_ms: pressed_at,
      until_ms: go_ms,
    )
  assert recalls_of(steps: bar_steps) == [#(go_ms, RecallHouse)]
    as "the bar's press goes at the end of the cast and raises the house recall"
  let #(_, window_after_bar) = window_press(bar_went, RecallHouse, go_ms + 1)
  assert support.refusal_results(effects: window_after_bar) == group_cooldown
    && support.started_timers(effects: window_after_bar) == []
    as "the Stuck window's house press 1 ms after the bar's go is refused with SpellGroupCooldown"
  let #(_, bar_after_bar) = bar_press(bar_went, go_ms + 1)
  assert support.refusal_results(effects: bar_after_bar) == group_cooldown
    && support.started_timers(effects: bar_after_bar) == []
    as "a second bar press 1 ms after the go is refused with SpellGroupCooldown"
  let #(_, bind_after_bar) = window_press(bar_went, RecallBind, go_ms + 1)
  assert confirms(effects: bind_after_bar, client_cast_id: client_cast_id + 1)
    && support.refusal_results(effects: bind_after_bar) == []
    as "the bind recall of the group 168 starts while the group 169 runs"
  let #(_, window_ready) =
    window_press(bar_went, RecallHouse, go_ms + 1_200_000)
  assert confirms(effects: window_ready, client_cast_id: client_cast_id + 1)
    as "1,200,000 ms after the go the group is ready and the Stuck window's press starts"
  // The Stuck window's press runs to its go: the bar's press is then refused the same way.
  let #(window_state, window_started) =
    pressed(
      state: cast_state.new(),
      caster:,
      action: RecallHouse,
      client_cast_id:,
      at: pressed_at,
    )
  let #(window_went, window_steps) =
    support.run_timers_until_as(
      caster:,
      state: window_state,
      effects: window_started,
      from_ms: pressed_at,
      until_ms: go_ms,
    )
  assert recalls_of(steps: window_steps) == [#(go_ms, RecallHouse)]
    as "the Stuck window's press goes at the end of the cast"
  let #(_, bar_after_window) = bar_press(window_went, go_ms + 1)
  assert support.refusal_results(effects: bar_after_window) == group_cooldown
    && support.started_timers(effects: bar_after_window) == []
    as "the bar's press 1 ms after the Stuck window's go is refused with SpellGroupCooldown"
  let #(_, bar_ready) = bar_press(window_went, go_ms + 1_200_000)
  assert started_spells(effects: bar_ready) == [38_408]
    as "1,200,000 ms after the go the group is ready and the bar's press starts"
}

pub fn a_death_recall_is_refused_as_not_built_test() -> Nil {
  use <- owned_test.run(10_000)
  // Spell4 52577 (death, effect type 130, which no rule reads) would run a 10 s cast that
  // moves nobody and arms its cooldown group, so the press is refused with IllegalSpellCast,
  // starts no timer and confirms no cast.
  let #(after, effects) =
    pressed(
      state: cast_state.new(),
      caster: support.caster(),
      action: RecallDeath,
      client_cast_id:,
      at: pressed_at,
    )
  assert support.refusal_results(effects:)
    == [cast_result.to_value(cast_result.IllegalSpellCast)]
    as "the press of an action whose effect is not built is refused with IllegalSpellCast"
  assert support.started_timers(effects:) == [] as "and no timer starts"
  assert !confirms(effects:, client_cast_id:) as "and no cast is confirmed"
  // Nothing was armed: the bind recall starts at once after it.
  let #(_, bind) =
    pressed(
      state: after,
      caster: support.caster(),
      action: RecallBind,
      client_cast_id: client_cast_id + 1,
      at: pressed_at + 1,
    )
  assert confirms(effects: bind, client_cast_id: client_cast_id + 1)
    as "a refused press holds no cast and no cooldown: the bind recall starts"
}

/// The client's cast id of the bag press of the recall item (`cast_support.pressed_raw_in`
/// sends 9).
const bag_cast_id = 9

/// The key of the item at the bag index goes down (`held` 1) or up (`held` 0): the client's
/// 0x4DB, taken by the rule for this caster.
fn key_of_the_bag_item(
  plans plans: Plans,
  bag_index bag_index: Int,
  state state: State,
  caster caster: cast_state.Caster,
  held held: Int,
  at ms: Int,
) -> #(State, List(Effect)) {
  support.key_raw_in(plans:, state:, caster:, bag_index:, held:, at: ms)
}

/// The client's 0x9A press of the item at the bag index, taken by the rule for this caster.
fn bag_press_of_the_bag_item(
  plans plans: Plans,
  bag_index bag_index: Int,
  state state: State,
  caster caster: cast_state.Caster,
  at ms: Int,
) -> #(State, List(Effect)) {
  support.pressed_raw_in(plans:, state:, caster:, bag_index:, target: 0, at: ms)
}

/// The key of the recall item goes down (`held` 1) or up (`held` 0).
fn key_of_the_recall_item(
  state state: State,
  caster caster: cast_state.Caster,
  held held: Int,
  at ms: Int,
) -> #(State, List(Effect)) {
  key_of_the_bag_item(
    plans: support.recall_item_plans(),
    bag_index: support.recall_item_bag_index,
    state:,
    caster:,
    held:,
    at: ms,
  )
}

/// The client's 0x9A press of the recall item.
fn bag_press_of_the_recall_item(
  state state: State,
  caster caster: cast_state.Caster,
  at ms: Int,
) -> #(State, List(Effect)) {
  bag_press_of_the_bag_item(
    plans: support.recall_item_plans(),
    bag_index: support.recall_item_bag_index,
    state:,
    caster:,
    at: ms,
  )
}

/// The Spell4 ids the effects start casts of, in order.
fn started_spells(effects effects: List(Effect)) -> List(Int) {
  list.map(support.started_told(effects:), fn(start) { start.0 })
}

pub fn a_bag_press_of_the_recall_item_runs_the_recall_test() -> Nil {
  use <- owned_test.run(60_000)
  let caster = support.recall_item_caster()
  // Spell4 8568's row (GameFormula 777 dataint0): castTime 10000, spellCoolDown 1200000 and
  // the cooldown group 168 (SpellCoolDown 168: 1200000 ms).
  let recall_item_spell =
    support.ability_in(
      plans: support.recall_item_plans(),
      base: recall_spells.recall_item_base,
    )
  assert recall_item_spell.spell4_id == Spell4Id(8568)
    as "the recall item's spell is Spell4 8568"
  assert recall_item_spell.cast_time_ms == cast_ms
    as "Spell4 8568's castTime is 10000"
  assert recall_item_spell.cooldown_groups
    == [cooldown.Group(id: 168, time_ms: 1_200_000)]
    as "Spell4 8568 runs the cooldown group 168 for 1200000 ms from its go"
  let #(state, started) =
    bag_press_of_the_recall_item(
      state: cast_state.new(),
      caster:,
      at: pressed_at,
    )
  assert confirms(effects: started, client_cast_id: bag_cast_id)
    as "the press is accepted with one 0x7fd under the client's own cast id"
  assert started_spells(effects: started) == [8568]
    as "the cast is of Spell4 8568, told to the map"
  assert recalls(effects: started) == []
    as "the press moves nobody: the teleport is the cast's last go"
  let go_ms = pressed_at + cast_ms
  // One millisecond short of the cast's 10000 ms nothing has moved.
  let #(_, early) =
    support.run_timers_until_as(
      caster:,
      state:,
      effects: started,
      from_ms: pressed_at,
      until_ms: go_ms - 1,
    )
  assert recalls_of(steps: early) == []
    as "Spell4 8568's castTime is 10000: nothing moves before it has run"
  // At its end the cast's go raises the bind recall, as Part B's recall does.
  let #(went, steps) =
    support.run_timers_until_as(
      caster:,
      state:,
      effects: started,
      from_ms: pressed_at,
      until_ms: go_ms,
    )
  assert recalls_of(steps:) == [#(go_ms, RecallBind)]
    as "the last go, at the end of the 10000 ms, raises one recall of the bind action"
  // The group's 1,200,000 ms run from the go: a second press inside them is refused with
  // the group's result, 16, and one at their end starts again.
  let again = fn(at) { bag_press_of_the_recall_item(state: went, caster:, at:) }
  let #(_, inside) = again(go_ms + 1_199_000)
  assert support.refusal_results(effects: inside)
    == [cast_result.to_value(cast_result.SpellGroupCooldown)]
    as "a second press inside the cooldown is refused with SpellGroupCooldown"
  assert started_spells(effects: inside) == [] as "and starts no cast"
  let #(_, ready) = again(go_ms + 1_200_000)
  assert started_spells(effects: ready) == [8568]
    as "1,200,000 ms after the go the group is ready and the recall starts"
}

pub fn a_bag_press_of_the_recall_item_without_a_bind_point_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  // The Recall frame shows its button only with a bind point (RecallFrame.lua:98-101), so the
  // client never sends the press: the server's own choice is to refuse it as it refuses a bag
  // index that holds no ability (guess).
  let refused_unknown = [cast_result.to_value(cast_result.SpellUnknown)]
  let without = support.recall_item_caster_without_a_bind()
  let #(_, pressed) =
    bag_press_of_the_recall_item(
      state: cast_state.new(),
      caster: without,
      at: pressed_at,
    )
  assert support.refusal_results(effects: pressed) == refused_unknown
    as "a 0x9a press with no bind point is refused as an unknown spell"
  assert started_spells(effects: pressed) == []
    && support.started_timers(effects: pressed) == []
    && !confirms(effects: pressed, client_cast_id: bag_cast_id)
    as "and nothing is cast"
  let #(_, key_down) =
    key_of_the_recall_item(
      state: cast_state.new(),
      caster: without,
      held: 1,
      at: pressed_at,
    )
  assert support.refusal_results(effects: key_down) == refused_unknown
    as "a 0x4db key down with no bind point is refused as an unknown spell"
  assert started_spells(effects: key_down) == []
    && support.started_timers(effects: key_down) == []
    as "and nothing is cast"
  // The same presses of a player that holds a bind point start the cast: the bind point is
  // the only difference.
  let #(_, with_bind) =
    bag_press_of_the_recall_item(
      state: cast_state.new(),
      caster: support.recall_item_caster(),
      at: pressed_at,
    )
  assert started_spells(effects: with_bind) == [8568]
    as "a player with a bind point is not refused"
}

pub fn a_press_of_the_house_slot_by_a_non_owner_is_refused_as_unknown_test() -> Nil {
  use <- owned_test.run(60_000)
  // A non-owner's bag ends at the Recall Ability item (index 21), so the slot after it holds
  // no ability. The client never sends the press (the House button needs the item); the
  // server refuses it as it refuses a bag index that holds no ability (guess).
  let refused_unknown = [cast_result.to_value(cast_result.SpellUnknown)]
  let non_owner = support.recall_item_caster()
  let owner = support.house_item_caster()
  let forms =
    wire_forms_of(
      plans: support.house_item_plans(),
      bag_index: support.house_item_bag_index,
    )
  list.each(forms, fn(form) {
    let #(wire, pressed_by_form) = form
    let #(_, refused) = pressed_by_form(non_owner)
    assert list.unique(support.refusal_results(effects: refused))
      == refused_unknown
      as said(wire, ": a non-owner's press is refused as an unknown spell")
    assert started_spells(effects: refused) == []
      && support.started_timers(effects: refused) == []
      as said(wire, ": and nothing is cast")
    // The same press by an owner, whose bag holds the item at that index, casts it and goes
    // to the house: the bag is the only difference.
    let #(state, started) = pressed_by_form(owner)
    assert started_spells(effects: started) == [38_408]
      as said(wire, ": an owner's press casts Spell4 38408")
    let #(_, steps) =
      support.run_timers_until_as(
        caster: owner,
        state:,
        effects: started,
        from_ms: pressed_at,
        until_ms: pressed_at + cast_ms,
      )
    assert recalls_of(steps:) == [#(pressed_at + cast_ms, RecallHouse)]
      as said(wire, ": and its go raises the house recall")
  })
}

/// The wire forms of a press of the recall item, each as the effects of its presses and the
/// state after them, for a caster: the default hold-to-continue sends a key down and a key up
/// (0x4DB); hold off sends the press (0x9A).
fn wire_forms() -> List(
  #(String, fn(cast_state.Caster) -> #(State, List(Effect))),
) {
  wire_forms_of(
    plans: support.recall_item_plans(),
    bag_index: support.recall_item_bag_index,
  )
}

/// The wire forms of a press of the item at the bag index.
fn wire_forms_of(
  plans plans: Plans,
  bag_index bag_index: Int,
) -> List(#(String, fn(cast_state.Caster) -> #(State, List(Effect)))) {
  [
    #("0x4db: the key goes down, then up", fn(caster) {
      let #(down_state, down) =
        key_of_the_bag_item(
          plans:,
          bag_index:,
          state: cast_state.new(),
          caster:,
          held: 1,
          at: pressed_at,
        )
      let #(up_state, up) =
        key_of_the_bag_item(
          plans:,
          bag_index:,
          state: down_state,
          caster:,
          held: 0,
          at: pressed_at + 100,
        )
      #(up_state, list.append(down, up))
    }),
    #("0x9a: the press bit", fn(caster) {
      bag_press_of_the_bag_item(
        plans:,
        bag_index:,
        state: cast_state.new(),
        caster:,
        at: pressed_at,
      )
    }),
  ]
}

pub fn a_press_of_the_recall_item_on_either_wire_form_runs_the_recall_test() -> Nil {
  use <- owned_test.run(60_000)
  let caster = support.recall_item_caster()
  list.each(wire_forms(), fn(form) {
    let #(wire, pressed_by_form) = form
    let #(state, effects) = pressed_by_form(caster)
    assert started_spells(effects:) == [8568]
      as said(wire, ": the cast is of Spell4 8568, never another spell")
    let #(_, steps) =
      support.run_timers_until_as(
        caster:,
        state:,
        effects:,
        from_ms: pressed_at,
        until_ms: pressed_at + cast_ms,
      )
    assert recalls_of(steps:) == [#(pressed_at + cast_ms, RecallBind)]
      as said(
        wire,
        ": the last go, at the end of the 10000 ms, raises one recall",
      )
  })
}
