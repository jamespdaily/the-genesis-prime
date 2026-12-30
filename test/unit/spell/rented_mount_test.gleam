//// A rented mount on the unit: the licence's buff the unit casts at an entry, and the summon
//// that asks for it. Expected values come from these places.
//// - Spell4 77504 and 80222 are rented mounts, of the UnlockMount rows of the licences 77503
////   (7,200,000 ms) and 80223 (3,600,000 ms).
//// - 77504's caster condition is Prerequisite 36098, which asks for a spell of group 576 on the
////   player; 80222's is 37819, which asks for that and for world 3335 (37821).
//// - Spell4 77505 is the buff of the licence 77503 alone, its one row the Fluff row 202579.
////   That it is the buff cast again for 77503, and 80223 itself for its own licence, is from
////   bezgelor.
//// - A go's lifetime above 0 replaces the row's own time (`buff.part_time_left`).
//// - `Spell4CastResult` 151 is the refusal of a caster condition that does not hold.

import character/world_entry_support
import genesis_prime/platform/store/store.{CollectedSpell}
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/ability_book
import genesis_prime/shared/spell/ride
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/out.{type Out, StartTimer}
import genesis_prime/unit/player/copies
import genesis_prime/unit/spell/casting
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings
import gleam/list
import gleam/option.{None, Some}
import root/unit_take_support
import support/game_connection_support
import support/ride_support
import tools/owned_test
import unit/cast/cast_support as support

const velocirex = 77_358

const velocirex_buff = 77_501

const equivar = 77_504

const equivar_buff = 77_505

const equivar_buff_row = 202_579

const arcterra_mount = 80_222

const arcterra_licence = 80_223

const arcterra = 3335

/// The bag index of the first collected spell.
const first_mount = 256

const hour_ms = 3_600_000

/// A unit that enters the world holding the rented mount `mount` with `left_ms` of its rental
/// still to run, and what its entry wrote.
fn entering_with(
  mount mount: Int,
  left_ms left_ms: Int,
) -> #(unit_state.State, List(Out)) {
  let assert Ok(collected) =
    ability_book.collected_of(
      tables: unit_take_support.the_unit_settings().tables,
      stored: [
        CollectedSpell(
          spell4_id: mount,
          position: 0,
          ends_at_unix_ms: Some(world_entry_support.saved_at_entry() + left_ms),
        ),
      ],
    )
    as "the mount has a row"
  let unit = unit_take_support.entering()
  unit_take_support.take(
    state: unit_state.State(
      ..unit,
      copies: copies.Copies(..unit.copies, collected:),
    ),
    input: unit_input.FromCharacter(message: unit_message.Begin(
      from: unit_take_support.the_character(),
      block: [],
      quests: unit_take_support.loaded_quests(),
    )),
  )
}

/// A press of the unit's first mount in the world `world_id`: the spells whose casts start, and
/// the refusals.
fn summoned(
  unit unit: unit_state.State,
  world_id world_id: Int,
) -> #(List(Int), List(Int)) {
  let settings = unit_take_support.the_unit_settings()
  let caster = casting.caster_of(tables: settings.tables, entered: unit)
  let #(_, effects) =
    support.press_by(
      plans: unit_settings.held_plans(unit_settings: settings, entered: unit),
      state: unit.cast,
      caster: cast_state.Caster(
        ..caster,
        player: prerequisite.Player(..caster.player, world_id:),
      ),
      bag: first_mount,
      at: 1000,
    )
  #(
    list.map(support.started_told(effects:), fn(start) { start.0 }),
    support.refusal_results(effects:),
  )
}

fn here(unit unit: unit_state.State) -> Int {
  unit.map.world_id
}

/// The spells the entry's 0x7ff frames start, and the lifetime each go lists for each effect.
fn told(outs outs: List(Out)) -> #(List(Int), List(#(Int, Int))) {
  let frames = out.frames(outs:)
  #(
    list.map(game_connection_support.starts_in(frames:), fn(start) {
      start.spell4_id
    }),
    list.flat_map(game_connection_support.gos_in(frames:), fn(go) {
      list.flat_map(go.targets, fn(target) {
        list.map(target.effects, fn(effect) {
          #(effect.spell4_effects_id, effect.lifetime_ms)
        })
      })
    }),
  )
}

pub fn a_renter_can_summon_after_a_map_change_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(unit, outs) = entering_with(mount: equivar, left_ms: hour_ms)
  let #(started, lifetimes) = told(outs:)
  assert list.contains(started, equivar_buff) as "the licence's buff is back"
  assert list.contains(lifetimes, #(equivar_buff_row, hour_ms))
    as "for the time left"
  assert summoned(unit:, world_id: here(unit)) == #([equivar], [])

  // Its time is over, so no buff is cast and the mount's own condition refuses it.
  let #(unit, outs) = entering_with(mount: equivar, left_ms: 0)
  assert !list.contains(told(outs:).0, equivar_buff)
  assert summoned(unit:, world_id: here(unit)) == #([], [151])
}

/// The one licence no other test here uses, 77357, gives 77358, whose buff is 77501.
pub fn the_velocirex_renter_has_the_buff_too_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(_, outs) = entering_with(mount: velocirex, left_ms: hour_ms)
  assert list.contains(told(outs:).0, velocirex_buff)
}

/// The Arcterra mount's condition asks for the world 3335 beside the licence's buff, which is the
/// licence spell 80223 itself.
pub fn the_arcterra_mount_is_refused_outside_its_world_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(unit, outs) = entering_with(mount: arcterra_mount, left_ms: hour_ms)
  assert list.contains(told(outs:).0, arcterra_licence)
  assert summoned(unit:, world_id: arcterra) == #([arcterra_mount], [])
  assert summoned(unit:, world_id: here(unit)) == #([], [151])
}

pub fn a_rental_that_ends_in_a_ride_leaves_the_ride_on_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(unit, outs) = entering_with(mount: equivar, left_ms: 1000)
  let assert [timer] =
    list.filter_map(outs, fn(written) {
      case written {
        StartTimer(timer:, after_ms: 1000) -> Ok(timer)
        _ -> Error(Nil)
      }
    })
    as "the buff's node ends with the rental"
  let #(riding, _) = ride_support.mounted(unit:, spell4_id: equivar)
  let #(after, _) =
    unit_take_support.take_at(
      state: riding,
      input: unit_input.TimerFired(timer: unit_input.CastTimer(timer:)),
      monotonic_ms: 1000,
    )
  assert !cast.spell_stands(
    cast: after.cast,
    spell: ride_support.instant(spell4_id: equivar_buff),
  )
    as "the buff ended"
  assert ride.riding(state: after.cast.ride) != None as "and the ride goes on"
}

/// The server's choice, as bezgelor does: a licence's buff is not one of the casts a death ends.
pub fn a_licence_buff_outlasts_a_death_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(unit, _) = entering_with(mount: equivar, left_ms: hour_ms)
  let buff = ride_support.instant(spell4_id: equivar_buff)
  assert cast.spell_stands(cast: unit.cast, spell: buff)
  let settings = unit_take_support.the_unit_settings()
  let #(died, _) =
    cast.died(
      cast: unit.cast,
      caster: casting.caster_of(tables: settings.tables, entered: unit),
      now: world_entry_support.now(),
    )
  assert cast.spell_stands(cast: died, spell: buff)
}
