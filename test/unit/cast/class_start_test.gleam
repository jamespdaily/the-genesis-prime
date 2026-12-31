//// A class's start passive (`genesis_prime/shared/spell/class_start`) and the abilities that
//// wait for it, on the client's rows. Expected values come from these places.
//// - `Spell4Effects` 175756 (Spell4 69704): a Proc of kind 145 (a critical hit) that casts
////   69706, held while Flame Burst is on the bar (Prerequisite 31497, type 221); 112765
////   (Spell4 46707): the same kind casting 54378, held while Breaching Strikes is (25977).
//// - Spell4.prerequisiteIdCasterCast: Flame Burst (46690) asks 29143 (type 50, the effect of
////   69706) and Breaching Strikes (32353) asks 22726 (type 15, a cast of 54378 among others).
//// - `Spell4Effects` 175759 and 128639: the two effects last 5000 and 6000 ms.
//// - Spell4CastResult 151: the client's answer to a failed cast condition (`0x1403ace00`).

import genesis_prime/data/message/combat_result
import genesis_prime/data/message/damage_type
import genesis_prime/data/table/id.{Spell4BaseId}
import genesis_prime/data/table/loader/store
import genesis_prime/shared/combat/hit
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/class_start
import genesis_prime/shared/spell/spell_plan.{type Plans}
import genesis_prime/unit/cast/state.{type Caster, type State} as cast_state
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/string
import support/fixture_tables
import tools/owned_test
import unit/cast/cast_support as support

/// A class, a level-1 ability that strikes, the ability that waits (its Spell4Base) and
/// the effect it waits for, with the time the effect lasts.
type Waiting {
  Waiting(
    name: String,
    class_id: Int,
    striker: Int,
    waits: Int,
    effect: Int,
    lasts_ms: Int,
  )
}

fn waiting() -> List(Waiting) {
  [
    Waiting(
      name: "Flame Burst",
      class_id: 7,
      striker: 27_638,
      waits: 30_666,
      effect: 69_706,
      lasts_ms: 5000,
    ),
    Waiting(
      name: "Breaching Strikes",
      class_id: 1,
      striker: 18_309,
      waits: 18_580,
      effect: 54_378,
      lasts_ms: 6000,
    ),
  ]
}

/// The player of the class with the striking ability at bag index 0 and the waiting one at
/// 1, and the waiting one on its action bar when `on_bar`.
fn player(row: Waiting, on_bar on_bar: Bool) -> Caster {
  let caster = support.caster()
  let abilities = [Spell4BaseId(row.striker), Spell4BaseId(row.waits)]
  let bar = case on_bar {
    True -> [Some(Spell4BaseId(row.waits))]
    False -> [Some(Spell4BaseId(row.striker))]
  }
  cast_state.Caster(
    ..caster,
    abilities:,
    book: abilities,
    player: prerequisite.Player(..caster.player, class_id: row.class_id),
    checker: prerequisite.Checker(..caster.checker, bar: Some(bar)),
  )
}

fn plans() -> Plans {
  spell_plan.pressable_plans(tables: fixture_tables.shared())
}

/// The state once the class's start passive stands, started at 500.
fn standing(row: Waiting, caster caster: Caster) -> State {
  let tables = fixture_tables.shared()
  let assert Ok(passive) = class_start.passive(tables:, class_id: row.class_id)
    as "the class has a start passive"
  let #(state, effects) =
    support.standing_started(
      cast: cast_state.new(),
      caster:,
      plans: plans(),
      base: passive.spell4_base_id,
      now: support.at(ms: 500),
    )
  let #(state, _) =
    support.answered_as(
      caster:,
      state:,
      effects:,
      at: 500,
      struck: [],
      rolls: [],
    )
  state
}

/// A press of the striking ability at `ms` whose first hit on creature 31 is critical, with
/// the procs it fires, and every effect of it. Both abilities strike through a cast they
/// start after a wait, so the shortest wait the press asks for is run too; the casts that
/// hit (43498 of Quick Draw, Kick 58591) are in spell group 333, which both Proc rows ask
/// of the hit (dataBits07 2, dataBits08 333).
fn critical_hit(
  state: State,
  caster caster: Caster,
  at ms: Int,
) -> #(State, List(cast_state.Effect)) {
  let struck =
    cast_state.Hit(
      unit_id: 31,
      unit: support.first_life,
      descriptions: [
        hit.Description(
          spell4_effects_id: 1,
          delay_ms: 0,
          damage: support.landed_damage(
            amount: 8,
            killed: 0,
            combat_result: combat_result.Critical,
            damage_type: damage_type.Tech,
          ),
        ),
      ],
      controls: [],
      armor_removed: 0,
      ticking: [],
    )
  let strike = fn(step: #(State, List(cast_state.Effect))) {
    support.answered_each(
      caster:,
      state: step.0,
      effects: step.1,
      at: ms,
      struck_of: fn(_) { [struck] },
      rolls: [],
      poses: dict.new(),
    )
    |> support.then_procs(caster:, at: ms)
  }
  let #(state, pressed) =
    support.pressed_raw_in(
      plans: plans(),
      state:,
      caster:,
      bag_index: 0,
      target: 0,
      at: ms,
    )
    |> strike
  let waits =
    support.started_timers(effects: pressed)
    |> list.sort(fn(first, second) { int.compare(first.1, second.1) })
  let #(state, waited) = case waits {
    [#(timer, after_ms), ..] ->
      support.fired_raw_as(caster:, state:, timer:, at: ms + after_ms)
      |> strike
    [] -> #(state, [])
  }
  #(state, list.append(pressed, waited))
}

/// The Spell4 ids of the casts the effects start.
fn started(effects: List(cast_state.Effect)) -> List(Int) {
  list.map(support.started_in(effects:), fn(start) { start.spell4_id })
}

/// The cast results of the refusals a press of the waiting ability at `ms` is answered with,
/// and whether the press is confirmed (0x7fd).
fn press_waiting(
  state: State,
  caster caster: Caster,
  at ms: Int,
) -> #(List(Int), Bool) {
  let #(_, effects) =
    support.pressed_raw_in(
      plans: plans(),
      state:,
      caster:,
      bag_index: 1,
      target: 0,
      at: ms,
    )
  #(
    support.refusal_results(effects:),
    list.contains(support.written_ids(effects:), 0x07FD),
  )
}

pub fn a_critical_hit_lights_the_ability_that_waits_for_it_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(waiting(), fn(row) {
    let caster = player(row, on_bar: True)
    let #(state, effects) =
      critical_hit(standing(row, caster:), caster:, at: 1000)
    assert list.contains(started(effects), row.effect)
      as {
        row.name
        <> ": the critical hit fires the passive's "
        <> int.to_string(row.effect)
      }
    assert press_waiting(state, caster:, at: 3000) == #([], True)
      as { row.name <> " goes off" }
  })
}

type Before {
  NoCriticalHit
  EffectRunOut
  NotOnTheBar
}

/// The state a press of the waiting ability finds before its effect is held, and the time
/// of that press.
fn unlit(row: Waiting, before: Before, caster caster: Caster) -> #(State, Int) {
  let state = standing(row, caster:)
  case before {
    NoCriticalHit -> #(state, 3000)
    NotOnTheBar -> {
      let #(state, effects) = critical_hit(state, caster:, at: 1000)
      assert !list.contains(started(effects), row.effect)
        as { row.name <> ": off the bar, the passive does not fire on the hit" }
      #(state, 3000)
    }
    EffectRunOut -> {
      let #(state, effects) = critical_hit(state, caster:, at: 1000)
      let assert Ok(#(end, _)) =
        list.find(support.started_timers(effects:), fn(timer) {
          timer.1 == row.lasts_ms
        })
        as "the effect's cast waits for its end"
      let #(state, _) =
        support.fired_raw_as(
          caster:,
          state:,
          timer: end,
          at: 1000 + row.lasts_ms + 1000,
        )
      #(state, 1000 + row.lasts_ms + 2000)
    }
  }
}

pub fn an_ability_that_waits_for_a_critical_hit_is_refused_before_one_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(waiting(), fn(row) {
    list.each(
      [
        #(NoCriticalHit, "before a critical hit"),
        #(EffectRunOut, "once the effect has run out"),
        #(NotOnTheBar, "off the action bar"),
      ],
      fn(case_) {
        let #(before, when) = case_
        let caster = player(row, on_bar: before != NotOnTheBar)
        let #(state, at) = unlit(row, before, caster:)
        assert press_waiting(state, caster:, at:) == #([151], False)
          as { row.name <> " is refused with 151 " <> when }
      },
    )
  })
}

pub fn a_start_passive_with_no_spell_row_fails_the_load_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(rows) =
    fixture_tables.remove(
      rows: fixture_tables.rows(),
      table: "Spell4",
      id: 69_704,
    )
    as "the rows hold Spell4 69704"
  let assert Error(error) =
    fixture_tables.load_deriving(rows:, derivations: [
      spell_plan.derivation(area_checked: fn(_) { fn(_, _) { Ok(Nil) } }),
    ])
    as "the load is refused"
  assert string.contains(store.describe(error), "69704")
    as "and names the Spell4 row"
}
