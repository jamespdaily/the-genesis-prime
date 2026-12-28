//// A vanity pet on the owner's unit: the press of its button, the 0x82f that summons and
//// dismisses it, and its follow. Expected values come from these places.
//// - Item2 53776 teaches the Vind pup, Spell4 78503 of Spell4Base 54313 (Spell4Effects
////   206746, creature 69515), which casts for 2,000 ms and wants its caster still at the press
////   (Spell4Conditions 21).
//// - `VanityPets.xml`: the collection window's Summon and Dismiss buttons send the same 0x82f.
//// - `VanityPets.lua`: a pet is dragged to an action bar, and the press there is 0x9a of its
////   bag index; the index 256 plus the place in the collection is the server's choice.
//// - `Spell4CastResult`: the moving bit of the state flags is 0x2.

import character/world_entry_support
import genesis_prime/character/ability/ability_book_frame
import genesis_prime/data/message/cast_result
import genesis_prime/data/table/id.{Creature2Id, Spell4BaseId, Spell4Id}
import genesis_prime/data/world/start_place
import genesis_prime/platform/step/step.{LogDebug, Now}
import genesis_prime/platform/store/store.{CollectedSpell}
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/spell/ability_book.{Collected, Mount, Pet}
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/spell/summon
import genesis_prime/shared/unit/unit_news
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/movement/movement
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/summon/bot_step
import genesis_prime/unit/summon/drive
import genesis_prime/unit/summon/summoned_unit
import genesis_prime/unit/unit_settings
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import shared/spell/ability_book_support
import support/character_tables
import support/event_record_support
import support/game_connection_support as connection_support
import support/pet_support
import support/spell_tables
import support/unit_driver
import tools/owned_test
import unit/cast/cast_support as support

const vind_pup_base = 54_313

const vind_pup = 78_503

/// The state flags of a player who is moving.
const moving = 2

/// A caster who holds the Vind pup at place 0 and the mount of Spell4 18990 at place 1.
fn owner() -> cast_state.Caster {
  cast_state.Caster(..support.caster(), collected: [
    Collected(
      spell4_id: vind_pup,
      position: 0,
      base: Spell4BaseId(vind_pup_base),
      kind: Pet,
    ),
    Collected(
      spell4_id: 18_990,
      position: 1,
      base: Spell4BaseId(8740),
      kind: Mount,
    ),
  ])
}

fn plans() -> spell_plan.Plans {
  support.plans_of([spell_tables.client_spell(vind_pup)])
}

/// The request of `caster` for the pet of `base` at `ms`, and the timers of what it starts.
fn asked(
  state state: cast_state.State,
  caster caster: cast_state.Caster,
  base base: Int,
  at ms: Int,
) -> #(cast_state.State, List(cast_state.Effect)) {
  let #(state, effects) =
    cast.pet_asked(
      cast: state,
      caster:,
      base: Spell4BaseId(base),
      plans: plans(),
      now: support.at(ms:),
    )
  let #(state, steps) =
    support.run_timers_until_as(
      caster:,
      state:,
      effects:,
      from_ms: ms,
      until_ms: ms + 3000,
    )
  #(state, list.append(effects, list.flat_map(steps, fn(step) { step.1 })))
}

fn out(state: cast_state.State) -> option.Option(Int) {
  summon.pet(cast_state.summons(state))
  |> option.map(fn(pet) { pet.spell4_id.value })
}

fn logged(effects: List(cast_state.Effect)) -> Int {
  list.count(effects, fn(effect) {
    case effect {
      cast_state.Log(level: LogDebug, ..) -> True
      _ -> False
    }
  })
}

pub fn a_pet_is_summoned_from_the_action_bar_test() -> Nil {
  use <- owned_test.run(60_000)
  let played =
    world_entry_support.entry_collecting(
      tables: character_tables.shared(),
      character: world_entry_support.character(
        class: 4,
        faction: 167,
        level: 12,
      ),
      collected: [CollectedSpell(spell4_id: vind_pup, position: 2)],
    )
  let collected = played.unit.copies.collected
  let assert [added] =
    ability_book_support.added_in(frames: ability_book_frame.collected(
      character_number: 1,
      collected:,
    ))
    as "the pet's ability item"
  assert #(added.bag_index, added.base) == #(258, vind_pup_base)
  let plans =
    unit_settings.held_plans(
      unit_settings: world_entry_support.unit_settings(),
      entered: played.unit,
    )
  let caster = cast_state.Caster(..support.caster(), collected:)
  let #(state, effects) =
    support.press_by(
      plans:,
      state: cast_state.new(),
      caster:,
      bag: 258,
      at: 1000,
    )
  let #(state, _) =
    support.run_timers_until_as(
      caster:,
      state:,
      effects:,
      from_ms: 1000,
      until_ms: 4000,
    )
  assert out(state) == Some(vind_pup)
}

pub fn the_same_request_summons_and_then_dismisses_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, _) =
    asked(
      state: cast_state.new(),
      caster: owner(),
      base: vind_pup_base,
      at: 1000,
    )
  assert out(state) == Some(vind_pup)
  let #(state, effects) =
    asked(state:, caster: owner(), base: vind_pup_base, at: 5000)
  assert out(state) == None
  assert list.any(effects, fn(effect) {
    case effect {
      cast_state.SummonGone(..) -> True
      _ -> False
    }
  })
  assert cast_state.views(cast: state, caster_unit_id: 7) == []
    as "its cast is over"
}

pub fn an_unknown_pet_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  // A pet the character does not hold, and a held spell that is no pet: the probebot's base
  // and the mount's.
  list.each([54_451, 8740], fn(base) {
    let #(state, effects) =
      asked(state: cast_state.new(), caster: owner(), base:, at: 1000)
    assert out(state) == None
    assert logged(effects) == 1 as int.to_string(base)
    assert list.length(effects) == 1 as "nothing to the client"
  })
}

pub fn a_moving_owners_request_starts_no_cast_test() -> Nil {
  use <- owned_test.run(60_000)
  let caster = cast_state.Caster(..owner(), state_flags: moving)
  let #(state, effects) =
    asked(state: cast_state.new(), caster:, base: vind_pup_base, at: 1000)
  assert out(state) == None
  assert logged(effects) == 1
  assert list.length(effects) == 1 as "nothing to the client"
}

pub fn a_running_pet_cast_outlives_a_move_and_ends_with_the_clients_cancel_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, effects) =
    cast.pet_asked(
      cast: cast_state.new(),
      caster: owner(),
      base: Spell4BaseId(vind_pup_base),
      plans: plans(),
      now: support.at(ms: 1000),
    )
  let cast_id = support.started_cast_id(effects:, spell4_id: vind_pup)
  let #(moved, _) =
    support.run_timers_until_as(
      caster: cast_state.Caster(..owner(), state_flags: moving),
      state:,
      effects:,
      from_ms: 1000,
      until_ms: 4000,
    )
  assert out(moved) == Some(vind_pup) as "the owner moved during the cast"
  // A jump ends the cast by the client's own 0x801.
  let assert Ok(#(cancelled, _)) =
    support.cancelled_in(
      plans: plans(),
      state:,
      cast_id:,
      reason: cast_result.SpellCancelled,
      bit: 1,
      at: 1500,
    )
  let #(cancelled, _) =
    support.run_timers_until_as(
      caster: owner(),
      state: cancelled,
      effects:,
      from_ms: 1500,
      until_ms: 4000,
    )
  assert out(cancelled) == None
}

/// The pet of a unit's test, out: its summon and the id of the first pet of the owner 7.
const pet_unit_id = 1_073_749_504

pub fn a_pet_keeps_a_riders_pace_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(entered, _, _, _) =
    connection_support.entered_burst_with_spell_trees(
      class_id: 2,
      level: 50,
      ability: 27_002,
    )
  let assert Some(unit) = unit_driver.unit_of(entered)
  let start = movement.place(state: unit.movement)
  let pet =
    summon.Summon(
      ..pet_support.summon(pet_unit_id, vind_pup_base),
      spell4_id: Spell4Id(vind_pup),
      bot: summon.Bot(creature_id: Creature2Id(69_515), attack: None),
      limiter: Some(1),
    )
  let unit =
    unit_state.State(
      ..unit,
      summoned: summoned_unit.added(
        state: unit.summoned,
        summon: pet,
        pet: unit_news.Pet(..pet_support.pet(), place: start),
      ),
    )
  // The owner runs 5 m every quarter second, 20 m/s, for 10 s.
  list.fold(event_record_support.int_range(1, 40), unit, fn(unit, tick) {
    let now_ms = tick * 250
    let owner =
      start_place.moved(
        place: start,
        x: start_place.x(start) +. int.to_float(tick) *. 5.0,
        y: start_place.y(start),
        z: start_place.z(start),
      )
    let unit =
      unit_state.State(
        ..unit,
        movement: movement.placed(state: unit.movement, place: owner),
      )
    let assert Ok(running) =
      summoned_unit.running(state: unit.summoned, unit_id: pet_unit_id)
      as "the pet is out"
    let here = bot_step.place(bot: running.bot, now_ms:)
    assert creature_path.distance(from: here, to: owner) <=. 40.0
      as { "tick " <> int.to_string(tick) }
    drive.settled(
      entered: unit,
      unit_settings: world_entry_support.unit_settings(),
      now: Now(monotonic_ms: now_ms, filetime: 0),
    ).0
  })
  Nil
}
