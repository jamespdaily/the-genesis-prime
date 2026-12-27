//// What the cast rule reads and keeps for a ride: the training hoverboard's ability block, the
//// ride's end condition and the caster condition bits of a press. Expected values come from
//// these places:
//// - Spell4 85562 casts 85563 by its Proxy, Spell4Effects 224969; 85563 holds Ability
////   Restriction under Prerequisite 41771, "under Spell4 85562".
//// - Spell4Effects 224965, the SummonMount of 85562, holds Prerequisite 29564 as its target
////   persistence: not under spell group 343.
//// - Spell4Conditions rows 1 and 9 and `0x1403afb10` (CheckCastCaster): bit 2 is combat, bit 8
////   moving, bit 0x20 piloting, whose refusals are CastResult 59, 63 and 67.

import genesis_prime/data/message/cast_result
import genesis_prime/data/table/id.{Creature2Id, Spell4EffectsId, Spell4Id}
import genesis_prime/shared/spell/activate
import genesis_prime/shared/spell/ride
import genesis_prime/shared/spell/spell_plan.{type Spell, Spell}
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state.{type Caster, type State} as cast_state
import gleam/list
import gleam/option.{None}
import support/client_tables
import tools/owned_test
import unit/cast/cast_support as support
import unitest

fn planned(spell4_id: Int) -> Spell {
  let tables = client_tables.shared()
  let assert Ok(spell) =
    spell_plan.spell_alone(
      tables:,
      sources: spell_plan.sources_of(tables:),
      spell4_id:,
      chain: [],
    )
    as "the spell is planned"
  spell
}

fn started(state: State, spell: Spell, at ms: Int) -> State {
  let #(state, effects) =
    cast.level_up_started(
      cast: state,
      caster: support.caster(),
      spell:,
      now: support.at(ms:),
    )
  let #(state, effects) =
    support.answered_with_no_targets(state:, effects:, at: ms)
  // The goes of the delayed rows: 85563's Proxy is 1 ms behind.
  support.started_timers(effects:)
  |> list.filter(fn(timer) { timer.1 <= 10 })
  |> list.fold(state, fn(state, timer) {
    support.fired(state:, timer: timer.0, at: ms + timer.1).0
  })
}

fn settled(state: State, at ms: Int) -> State {
  cast.persisted(
    cast: state,
    caster: support.caster(),
    now: support.at(ms:),
    place_of: fn(_) { Error(Nil) },
  ).0
}

fn holds(state: State, spell4_id: Int) -> Bool {
  list.any(cast_state.holders(cast: state), fn(entry) {
    { entry.1 }.spell.spell4_id == Spell4Id(spell4_id)
  })
}

pub fn the_training_boards_ability_block_lasts_with_the_ride_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let state = started(cast_state.new(), planned(85_562), at: 1000)
  let state = settled(state, at: 2000)
  assert ride.riding(state: state.ride) != None as "the caster rides"
  assert holds(state, 85_563) as "the block lasts while the board is ridden"
  let #(state, _) =
    cast.ride_stepped(
      cast: state,
      input: ride.LeaveAsked,
      caster: support.caster(),
      now: support.at(ms: 3000),
    )
  assert ride.riding(state: state.ride) == None
  // The persistences are checked at the end of each input (`cast.persisted`).
  let state = settled(state, at: 3000)
  assert !holds(state, 85_563) && !holds(state, 85_562)
    as "the block ends in the input that ends the ride"
}

pub fn a_ride_ends_under_spell_group_343_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let state = started(cast_state.new(), planned(85_562), at: 1000)
  assert ride.riding(state: state.ride) != None as "the caster rides"
  let carried =
    Spell(..support.child(spell4_id: 101, base: 3), cast_time_ms: 60_000)
  let elsewhere = started(state, Spell(..carried, groups: [342]), at: 2000)
  assert ride.riding(state: settled(elsewhere, at: 2000).ride) != None
    as "another group leaves the ride"
  let under = started(state, Spell(..carried, groups: [343]), at: 2000)
  let under = settled(under, at: 2000)
  assert ride.riding(state: under.ride) == None
  assert !holds(under, 85_562) as "and the ride's cast ends"
}

/// The result a press of the spell is refused with, `Ok(Nil)` for an accepted one.
fn pressed(
  state: State,
  caster: Caster,
  spell: Spell,
) -> Result(Nil, cast_state.PressRefusal) {
  case support.sprint_pressed(state:, caster:, spell:, at: 1000) {
    Ok(_) -> Ok(Nil)
    Error(refusal) -> Error(refusal)
  }
}

fn riding() -> State {
  let cast = cast_state.new()
  let #(on, _) =
    ride.step(
      state: cast.ride,
      input: ride.Mounted(
        owner: support.caster().unit_id,
        key: ride.Key(cast_id: 100, effect_id: Spell4EffectsId(224_965)),
        mount: ride.Mount(
          creature_id: Creature2Id(58_424),
          vehicle_id: 411,
          board_display_id: 8581,
        ),
        alive: True,
      ),
    )
  cast_state.State(..cast, ride: on)
}

pub fn a_press_reads_the_caster_condition_bits_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let mount = planned(2823)
  let caster = support.caster()
  let refused = fn(result) { Error(cast_state.PressRefused(result:)) }
  assert pressed(cast_state.new(), caster, mount) == Ok(Nil)
  assert pressed(
      cast_state.new(),
      cast_state.Caster(..caster, in_combat: True),
      mount,
    )
    == refused(cast_result.CasterCannotBeInCombat)
  assert pressed(
      cast_state.new(),
      cast_state.Caster(..caster, state_flags: 2),
      mount,
    )
    == refused(cast_result.CasterCannotBeMoving)
  assert pressed(riding(), caster, mount)
    == refused(cast_result.CasterCannotBePiloting)
  let assert Ok(activate.Planned(spell: projector, ..)) =
    activate.planned_of(
      activations: activate.activations(tables: client_tables.shared()),
      spell4_id: 86_744,
    )
    as "the Hoverboard Projector's activate spell is planned"
  assert pressed(cast_state.new(), caster, projector) == Ok(Nil)
  assert pressed(riding(), caster, projector)
    == refused(cast_result.CasterCannotBePiloting)
}
