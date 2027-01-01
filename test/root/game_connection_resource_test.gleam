//// The class resource on the game connection (`genesis_prime/unit/life/resource`):
//// a cast's cost paid at its first go and written to the player's own client as
//// 0x935, and the refill's timer run by the connection. Expected values come from
//// the client (`opcode.0x935`: a 32-bit unit, a 5-bit stat, a float; stat n + 2
//// is slot n, `opcode.0x262.resource_stats`), the client's row
//// (`table_rows -- Spell4 38779`: Impale costs 35 of type 8, slot 3) and the step's
//// design (the Stalker's 100 Suit Power, +7 each second) and its
//// Impale, which goes at once and pays at its accept, and Gamma Rays (a cast time of
//// 1250 ms), which pays at its go (`Spell4.innateCost0.timing`). The seed's draws are those of `genesis_prime/platform/random` (each draw takes
//// whole 32-byte blocks of HMAC-SHA256 of the seed), and a strike's rolls are 12
//// bytes (`hit.roll_bytes`) and one 4-byte multi-hit word.

import bots/game_client
import character/world_entry_support
import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/float32
import genesis_prime/data/message/unit_float_stat_changed.{
  type UnitFloatStatChanged, UnitFloatStatChanged,
}
import genesis_prime/data/table/id.{ClassId}
import genesis_prime/platform/random
import genesis_prime/platform/step/step.{
  type ConnectionStep, Now, OwnEvent, TimerFired,
}
import genesis_prime/platform/store/store.{Character}
import genesis_prime/root/server
import genesis_prime/shared/combat/hit
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/spell/class_resource
import genesis_prime/shared/spell/lasting
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/spell/spell_plan
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/exchange.{type Request}
import genesis_prime/unit/out as unit_out
import genesis_prime/unit/spell/casting
import genesis_prime/unit/state as unit_state
import gleam/list
import gleam/result
import support/connection_rule_support as support
import support/game_connection_support
import support/resource_frames_support
import tools/owned_test
import unit/cast/cast_support

/// The press of the ability at this bag index, as a client sends it.
fn press(
  state state: game_connection.State,
  bag_index bag_index: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  game_connection_support.read(
    state:,
    bytes: game_connection_support.world_message(
      message_id: 0x009A,
      body: cast_support.press_body(
        client_cast_id: 9,
        bag_index:,
        target: 0,
        press: 1,
      ),
    ),
  )
}

pub fn a_stalkers_impale_writes_its_suit_power_at_65_as_0x935_and_the_refill_writes_72_a_second_later_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(state, unit_id, bag_index) =
    game_connection_support.entered_with_spell_trees(
      class_id: 5,
      ability: 23_161,
    )
  let #(state, pressed) = press(state:, bag_index:)
  assert resource_frames_support.changes_written(pressed)
    == [
      UnitFloatStatChanged(unit_id:, stat_id: 5, value: float32.to_bits(65.0)),
    ]
    as "100 less 35, paid at the accept of a spell that goes at once, as 0x935 of stat 5 (slot 3) to the player's own client"
  let #(_, ticked) =
    game_connection_support.feed(
      state,
      OwnEvent(TimerFired(timer: class_resource.regen_timer)),
    )
  assert resource_frames_support.changes_written(ticked)
    == [
      UnitFloatStatChanged(unit_id:, stat_id: 5, value: float32.to_bits(72.0)),
    ]
    as "the refill's tick, a timer of the connection: +7"
}

fn all_changes(
  steps: List(ConnectionStep(Request)),
) -> List(UnitFloatStatChanged) {
  list.flat_map(steps, resource_frames_support.changes_written)
}

/// Relentless Strikes and Rampage, the Warrior's (Spell4Base 18309 and 37968).
const relentless_strikes_base = 18_309

const rampage_base = 37_968

pub fn a_warriors_relentless_strikes_on_a_beast_fills_kinetic_energy_and_rampage_then_casts_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(state, unit_id, strikes_index) =
    game_connection_support.entered_with_spell_trees(
      class_id: 1,
      ability: relentless_strikes_base,
    )
  let #(_, _, rampage_index) =
    game_connection_support.entered_with_spell_trees(
      class_id: 1,
      ability: rampage_base,
    )
  let #(state, _) =
    game_connection_support.at(
      state:,
      ms: 1000,
      event: game_connection_support.beast_appears(unit_id: 40),
    )
  let #(state, first) =
    game_connection_support.pressed_until(
      state:,
      bag_index: strikes_index,
      client_cast_id: 1,
      ms: 1000,
      until_ms: 1749,
    )
  assert all_changes(first)
    == [
      UnitFloatStatChanged(unit_id:, stat_id: 3, value: float32.to_bits(180.0)),
    ]
    as "the first tap's stage spell 70033 strikes the Beast 3 m ahead and gives +180 Kinetic Energy (Spell4Effects 127603), one 0x935 of stat 3 (slot 1) to the Warrior's own client"
  let #(state, second) =
    game_connection_support.pressed_until(
      state:,
      bag_index: strikes_index,
      client_cast_id: 2,
      ms: 1750,
      until_ms: 2499,
    )
  assert all_changes(second)
    == [
      UnitFloatStatChanged(unit_id:, stat_id: 3, value: float32.to_bits(360.0)),
    ]
    as "the second tap's 70045 strikes it again: 360"
  let #(_, rampage) =
    game_connection_support.pressed_until(
      state:,
      bag_index: rampage_index,
      client_cast_id: 3,
      ms: 2500,
      until_ms: 2500,
    )
  let frames =
    list.flat_map(rampage, fn(taken) {
      game_connection_support.heard(taken, game_connection_support.keyed())
    })
  let events = game_client.casts_in(frames:)
  assert result.is_ok(game_client.confirmed_cast_of(frames:, client_cast_id: 3))
    && !list.any(events, fn(event) {
      case event {
        game_client.CastRefused(..) -> True
        game_client.CastConfirmed(..)
        | game_client.CastStarted(..)
        | game_client.CastWent(..)
        | game_client.ThresholdOpened(..)
        | game_client.ThresholdIndex(..)
        | game_client.ThresholdClosed(..)
        | game_client.ThresholdEnded(..)
        | game_client.CastFinished(..) -> False
      }
    })
    as "Rampage needs at least 250 of slot 1 (0x1403b1780, Spell4 58524): at 360 it is accepted with 0x7fd, not refused 51"
}

/// Gamma Rays, the Medic's first ability that costs Actuators (Spell4Base 16322,
/// 2 of type 18, `table_rows -- Spell4 29874`).
const gamma_rays_base = 16_322

pub fn a_medic_struck_and_spending_actuators_is_refilled_to_4_three_seconds_after_the_combat_flag_clears_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(state, unit_id, bag_index) =
    game_connection_support.entered_with_spell_trees(
      class_id: 4,
      ability: gamma_rays_base,
    )
  let #(state, threatened) =
    game_connection_support.feed(
      state,
      game_connection_support.foe(strike_tell.Threatened(unit_id: 7, life: 3)),
    )
  assert resource_frames_support.resource_timers_started(threatened) == []
    as "a Medic starts nothing while it is full"
  let #(state, pressed) =
    game_connection_support.pressed_until(
      state:,
      bag_index:,
      client_cast_id: 1,
      ms: 1000,
      until_ms: 1000,
    )
  assert all_changes(pressed) == []
    as "Spell4.innateCost0.timing: the press takes no Actuator and sends no 0x935"
  let #(state, going) =
    game_connection_support.casts_run(
      state:,
      pending: game_connection_support.cast_timers(steps: pressed, ms: 1000),
      until_ms: 2250,
      steps: [],
    )
  assert all_changes(going)
    == [
      UnitFloatStatChanged(unit_id:, stat_id: 3, value: float32.to_bits(2.0)),
    ]
    as "Gamma Rays' go, 1250 ms after the press, pays: 4 Actuators less 2, as 0x935 of stat 3 (slot 1)"
  assert list.flat_map(going, resource_frames_support.resource_timers_started)
    == []
    as "in combat the Medic's refill waits (500710: regenerate while out of combat)"
  let #(state, released) =
    game_connection_support.feed(
      state,
      game_connection_support.foe(strike_tell.Released(unit_id: 7)),
    )
  assert resource_frames_support.resource_timers_started(released)
    == [#(class_resource.refill_timer, 3000)]
    as "the combat flag clears: the refill starts, 3 seconds (the server's choice)"
  assert resource_frames_support.changes_written(released) == []
  let #(state, refilled) =
    game_connection_support.feed(
      state,
      OwnEvent(TimerFired(timer: class_resource.refill_timer)),
    )
  assert resource_frames_support.changes_written(refilled)
    == [
      UnitFloatStatChanged(unit_id:, stat_id: 3, value: float32.to_bits(4.0)),
    ]
    as "the timer fires: all 4 back, one 0x935"
  let #(_, again) =
    game_connection_support.feed(
      state,
      OwnEvent(TimerFired(timer: class_resource.refill_timer)),
    )
  assert resource_frames_support.changes_written(again) == []
    as "a full slot sends nothing"
}

pub fn a_player_killed_and_brought_back_gets_each_slot_at_its_start_in_one_0x935_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(state, unit_id, bag_index) =
    game_connection_support.entered_with_spell_trees(
      class_id: 4,
      ability: gamma_rays_base,
    )
  let #(state, _) =
    game_connection_support.feed(
      state,
      game_connection_support.foe(strike_tell.Threatened(unit_id: 7, life: 3)),
    )
  let #(state, _) =
    game_connection_support.pressed_until(
      state:,
      bag_index:,
      client_cast_id: 1,
      ms: 1000,
      until_ms: 2250,
    )
  let #(state, killed) =
    game_connection_support.feed(
      state,
      game_connection_support.a_killing_strike(),
    )
  assert resource_frames_support.changes_written(killed) == []
    as "death writes no resource change"
  let #(state, back) =
    game_connection_support.read(
      state:,
      bytes: game_connection_support.wake_here(),
    )
  assert resource_frames_support.changes_written(back)
    == [
      UnitFloatStatChanged(unit_id:, stat_id: 3, value: float32.to_bits(4.0)),
    ]
    as "the Medic's slot 1 comes back to its start, 4 (500710), the one slot that moved"
  let #(_, warrior_back) = warrior_killed_and_back()
  assert resource_frames_support.changes_written(warrior_back) == []
    as "a Warrior spent nothing and its slot is at its start, 0 (500714): nothing moved"
  let #(_, refilled) =
    game_connection_support.feed(
      state,
      OwnEvent(TimerFired(timer: class_resource.refill_timer)),
    )
  assert resource_frames_support.changes_written(refilled) == []
    as "a refill timer that fires after the player came back changes nothing"
}

/// A Warrior struck dead and woken where its body lies.
fn warrior_killed_and_back() -> #(
  game_connection.State,
  ConnectionStep(Request),
) {
  let state =
    game_connection_support.entered_as(
      Character(
        ..game_connection_support.world_character(),
        class_id: ClassId(1),
      ),
    ).0
  let #(state, _) = game_connection_support.killed(state)
  game_connection_support.read(
    state:,
    bytes: game_connection_support.wake_here(),
  )
}

pub fn a_refill_timer_that_fires_after_the_player_left_sends_nothing_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(state, _, bag_index) =
    game_connection_support.entered_with_spell_trees(
      class_id: 4,
      ability: gamma_rays_base,
    )
  let #(state, pressed) =
    game_connection_support.pressed_until(
      state:,
      bag_index:,
      client_cast_id: 1,
      ms: 1000,
      until_ms: 2250,
    )
  assert list.flat_map(pressed, resource_frames_support.resource_timers_started)
    == [#(class_resource.refill_timer, 3000)]
    as "out of combat the Medic's payment, at the go, starts the refill (the server's choice)"
  let #(state, camp) = game_connection_support.camp_steps(state:)
  assert list.contains(
    list.flat_map(camp, resource_frames_support.resource_timers_cancelled),
    class_resource.refill_timer,
  )
    as "leaving the stay cancels the refill timer"
  let #(_, late) =
    game_connection_support.feed(
      state,
      OwnEvent(TimerFired(timer: class_resource.refill_timer)),
    )
  assert resource_frames_support.changes_written(late) == []
  assert game_connection_support.effects_but_logs(late) == []
    as "a timer of a player no longer in the world does nothing"
  let assert [line] = support.logs_of(step: late, level: step.LogDebug)
    as "the unit that has ended says it drops the timer"
  assert support.says(line:, words: "an input for a unit that has ended")
}

/// The rolls of `count` strikes that each take `hit.roll_bytes` and a multi-hit word of the
/// seed in turn:
/// a unit that draws nothing else (`random.bytes` of the unit's own stream,
/// `game_connection_support.unit_stream`).
fn rolls_of_the_seed(count count: Int) -> List(hit.Rolls) {
  let #(_, rolls) =
    list.fold(
      list.repeat(Nil, count),
      #(game_connection_support.unit_stream(), []),
      fn(so_far, _) {
        let #(source, rolls) = so_far
        // The 12 bytes of the rolls, then the 4-byte multi-hit word.
        let #(source, bytes) = random.bytes(source, hit.roll_bytes + 4)
        let assert <<hit_rolls:bytes-size(12), multi:size(32)>> = bytes
          as "the draw is a strike's rolls and its multi-hit word"
        let assert Ok(next) = hit.rolls_of(bytes: hit_rolls)
          as "the first 12 bytes are the rolls"
        #(source, [hit.Rolls(..next, multi: random.fraction(multi)), ..rolls])
      },
    )
  list.reverse(rolls)
}

pub fn a_go_with_no_type_37_condition_draws_no_bytes_so_the_next_strikes_rolls_follow_the_last_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(state, _) =
    game_connection_support.at(
      state: game_connection_support.medic_in_world(),
      ms: 1000,
      event: game_connection_support.beast_appears(unit_id: 40),
    )
  let #(state, first) =
    game_connection_support.press_paralytic_surge_at(
      state:,
      ms: 1000,
      client_cast_id: 1,
    )
  let assert [#(40, key)] = game_connection_support.strikes_told(first)
    as "the press strikes the Beast"
  let #(state, landed) =
    game_connection_support.at(
      state:,
      ms: 1100,
      event: game_connection_support.landed(key:),
    )
  assert list.any(
    game_client.casts_in(frames: game_connection_support.heard(
      landed,
      game_connection_support.keyed(),
    )),
    fn(event) {
      case event {
        game_client.CastWent(..) -> True
        game_client.CastRefused(..)
        | game_client.CastConfirmed(..)
        | game_client.CastStarted(..)
        | game_client.ThresholdOpened(..)
        | game_client.ThresholdIndex(..)
        | game_client.ThresholdClosed(..)
        | game_client.ThresholdEnded(..)
        | game_client.CastFinished(..) -> False
      }
    },
  )
    as "the answer closes the round and the cast's go is written (0x7f4); no gate of Paralytic Surge is of type 37"
  // Paralytic Surge recharges for 25000 ms from the first go, at 1100 (Spell4
  // 42352 spellCoolDown), so the second press is made after that.
  let #(_, second) =
    game_connection_support.press_paralytic_surge_at(
      state:,
      ms: 30_000,
      client_cast_id: 2,
    )
  assert game_connection_support.strikes_told(second) != []
    as "the second press strikes the Beast too"
  assert game_connection_support.strike_rolls([first, second])
    == rolls_of_the_seed(count: 2)
    as "each strike takes the next 16 bytes of the seed: the go between them drew none, which a draw of a roll (4 bytes, a block of the seed) would shift"
}

pub fn a_gain_of_a_fired_cast_moves_the_resource_and_raises_no_resource_event_test() -> Nil {
  use <- owned_test.run(10_000)
  // A Warrior's Kinetic Energy (slot 1, 500714) starts at 0, so a gain of 180 moves it, and a
  // move of the class resource is the event of a ResourceCrosses row (`cast.raised`) unless the
  // cast that gained it was fired by a proc (`Spell4Effects.effectType.14.chaining`). The
  // Warrior holds an ungated ResourceCrosses row on its own cast; the starts of
  // Spell4 39127, the spell the row casts, that the step writes are the row's fires.
  let #(_, entered) = world_entry_support.entering(class_id: 1, level: 1)
  let row =
    spell_plan.ProcRow(
      ..cast_support.held_proc_row(
        id: 90_001,
        holder: spell_plan.HeldByCaster,
        row: lasting.LastingRow(delay_ms: 0, lasts: lasts.UntilRemoved),
      ),
      trigger: spell_plan.ResourceCrosses,
      limit: spell_plan.ForLife(count: 1000),
    )
  let holder =
    cast_support.with_effects(
      spell: cast_support.child(spell4_id: 250_101, base: 250_101),
      kinds: [spell_plan.ProcEffect(row)],
    )
  let plans = cast_support.plans_of([holder])
  let caster = cast_support.caster()
  let #(standing, started) =
    cast_support.standing_started(
      cast: cast_state.new(),
      caster:,
      plans:,
      base: holder.spell4_base_id,
      now: cast_support.at(ms: 500),
    )
  let #(held, _) =
    cast_support.answered_as(
      caster:,
      state: standing,
      effects: started,
      at: 500,
      struck: [],
      rolls: [],
    )
  let rows = [
    #("a gain of a cast a press made", False, 1),
    #("a gain of a cast a proc fired", True, 0),
  ]
  let failures =
    list.filter_map(rows, fn(row) {
      let #(name, fired, fires) = row
      let now = Now(monotonic_ms: 1000, filetime: 0)
      let #(after, outs) =
        casting.cast_effects(
          entered: unit_state.State(..entered, cast: held),
          unit_settings: server.unit_settings_of(
            settings: game_connection_support.settings(),
          ),
          now:,
          effects: [
            cast_state.Gain(
              gains: [class_resource.Gain(slot: 1, amount: 180)],
              fired:,
            ),
          ],
        )
      let moved = class_resource.value(resources: after.resources, slot: 1)
      let started =
        game_connection_support.started_spells(frames: unit_out.frames(outs:))
        |> list.count(fn(spell4_id) { spell4_id == 39_127 })
      case moved == 180.0 && started == fires {
        True -> Error(Nil)
        False -> Ok(#(name, moved, started))
      }
    })
  assert failures == []
    as "each row: its name, the Kinetic Energy after the gain (180 whether or not the cast is fired) and the casts the row started"
}
