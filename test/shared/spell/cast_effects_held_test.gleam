//// The cast rule's reading of the effects the caster holds (`genesis_prime/unit/cast/tick`'s
//// `subject_of`), for a prerequisite of type 102. Expected values come from these places.
//// - `0x1404a4fe0` (prerequisite type 102) walks the unit's effect list (word 0x15d0); the
////   client lists an effect on a go's effect info for the target and keeps it until the
////   cast's node on that unit is destroyed (0x7fe, 0x7f9, 0x811, the unit's removal), and an
////   effect's own time ending removes nothing (`cast.target_node_end`).
//// - An ability restriction is told by the 0x87f and a heal applied at once by the go's
////   own value, so neither is a row of the unit's list; the node keeps them as `LifeOnly`
////   (`lasting.NodeEffect`). This is a guess of the server's, marked in
////   `prerequisite.gaps`.
//// - A cast of another unit's effects on a unit is not the caster's own: the subject is the
////   caster, and the list it holds is the effects of the nodes its casts hold on its own
////   unit (a guess, marked the same way).

import genesis_prime/data/table/id.{Spell4EffectsId}
import genesis_prime/shared/spell/lasting.{LastingRow, LifeOnly, Listed}
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/spell/spell_plan.{
  type Plans, type Spell, Always, Lasting,
}
import genesis_prime/shared/spell/spend
import genesis_prime/unit/cast/state.{type State} as cast_state
import genesis_prime/unit/cast/tick as cast_tick
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import shared/quest/prerequisite_support
import tools/owned_test
import unit/cast/cast_support as support

const bag_of_base_1 = 8

const bag_of_base_3 = 11

/// A spell of base 3 whose go lists these Fluff effects on its aim, each lasting as long as
/// its pair says.
fn buff(
  spell4_id spell4_id: Int,
  base base: Int,
  effects effects: List(#(Int, spell_plan.Aim, Int)),
) -> Spell {
  support.with_effects(
    spell: support.child(spell4_id:, base:),
    kinds: list.map(effects, fn(entry) {
      let #(id, aim, duration_ms) = entry
      spell_plan.LastingEffect(Lasting(
        effect_id: Spell4EffectsId(id),
        phase_flags: -1,
        aim:,
        row: LastingRow(delay_ms: 0, lasts: lasts.For(duration_ms:)),
        condition: Always,
        tag: spend.always,
      ))
    }),
  )
}

/// The effects the caster of the state holds, as its subject lists them, sorted.
fn held_by(state state: State) -> option.Option(List(Int)) {
  cast_tick.subject_of(cast: state, caster: support.caster()).effects_held
  |> option.map(list.sort(_, int.compare))
}

/// The state with each cast, live or lingering, holding one node on the unit 7, with these
/// effects.
fn holding_only_a_node(
  state state: State,
  effects effects: List(lasting.NodeEffect),
) -> State {
  let nodes =
    dict.from_list([
      #(
        7,
        lasting.Node(
          unit_id: 7,
          count: 1,
          life: lasting.EndsAt(ms: 4000),
          effects:,
          armed_ms: 1000,
          held_until_ms: Some(4000),
          struck: None,
        ),
      ),
    ])
  cast_state.State(
    ..state,
    casts: dict.map_values(state.casts, fn(_, cast) {
      cast_state.Live(..cast, nodes:)
    }),
    lingering: dict.map_values(state.lingering, fn(_, cast) {
      cast_state.Lingering(..cast, nodes:)
    }),
  )
}

fn pressed(
  plans plans: Plans,
  state state: State,
  bag bag: Int,
  at ms: Int,
) -> #(State, List(cast_state.Effect)) {
  support.press(plans:, state:, bag:, at: ms)
}

pub fn the_caster_holds_the_effects_its_own_nodes_list_test() -> Nil {
  use <- owned_test.run(5000)
  assert held_by(state: cast_state.new()) == Some([])
    as "a caster that holds no node holds an empty list, which is read and decides"
  let plans =
    support.plans_of([
      buff(spell4_id: 77_116, base: 3, effects: [
        #(200_468, spell_plan.AimsAtCaster, 8000),
        #(200_469, spell_plan.AimsAtCaster, 8000),
      ]),
    ])
  let #(state, _) =
    pressed(plans:, state: cast_state.new(), bag: bag_of_base_3, at: 1000)
  assert held_by(state:) == Some([200_468, 200_469])
    as "the Spell4Effects ids of the effects its go listed on the caster"
}

pub fn a_heal_applied_at_once_and_a_restriction_are_not_held_test() -> Nil {
  use <- owned_test.run(5000)
  let row = LastingRow(delay_ms: 0, lasts: lasts.For(duration_ms: 3000))
  let plans =
    support.plans_of([
      buff(spell4_id: 77_116, base: 3, effects: [
        #(200_468, spell_plan.AimsAtCaster, 8000),
      ]),
    ])
  let #(state, _) =
    pressed(plans:, state: cast_state.new(), bag: bag_of_base_3, at: 1000)
  list.each(
    [
      #(
        "a heal applied at once, whose life is its delay",
        [
          LifeOnly(row: LastingRow(
            delay_ms: 500,
            lasts: lasts.For(duration_ms: 0),
          )),
        ],
        Some([]),
      ),
      #("an ability restriction", [LifeOnly(row:)], Some([])),
      #(
        "a Fluff row beside one that only gives the node its life",
        [LifeOnly(row:), Listed(effect_id: Spell4EffectsId(5), row:)],
        Some([5]),
      ),
    ],
    fn(entry) {
      let #(why, effects, expected) = entry
      assert held_by(state: holding_only_a_node(state:, effects:)) == expected
        as why
    },
  )
}

pub fn an_effect_whose_node_ended_is_not_held_test() -> Nil {
  use <- owned_test.run(5000)
  let plans =
    support.plans_of([
      buff(spell4_id: 77_116, base: 3, effects: [
        #(200_468, spell_plan.AimsAtCaster, 8000),
      ]),
    ])
  let #(state, effects) =
    pressed(plans:, state: cast_state.new(), bag: bag_of_base_3, at: 1000)
  assert held_by(state:) == Some([200_468]) as "held from its go"
  let assert [#(timer, 8000)] = support.started_timers(effects:)
  let #(early, _) = support.fired(state:, timer:, at: 8999)
  assert held_by(state: early) == Some([200_468])
    as "held while the node has life left"
  let #(ended, _) = support.fired(state:, timer:, at: 9000)
  assert held_by(state: ended) == Some([])
    as "not held once the node ends and the cast with it"
}

pub fn the_effects_of_every_cast_the_caster_holds_on_itself_are_held_test() -> Nil {
  use <- owned_test.run(5000)
  let plans =
    support.plans_of([
      buff(spell4_id: 77_116, base: 3, effects: [
        #(200_468, spell_plan.AimsAtCaster, 8000),
      ]),
      buff(spell4_id: 77_117, base: 1, effects: [
        #(200_470, spell_plan.AimsAtCaster, 8000),
      ]),
    ])
  let #(state, _) =
    pressed(plans:, state: cast_state.new(), bag: bag_of_base_3, at: 1000)
  let #(state, _) = pressed(plans:, state:, bag: bag_of_base_1, at: 3000)
  assert held_by(state:) == Some([200_468, 200_470])
    as "each of the two casts' effects, whichever cast lists it"
}

pub fn a_cast_on_another_unit_is_not_held_on_the_caster_test() -> Nil {
  use <- owned_test.run(5000)
  let plans =
    support.plans_of([
      buff(spell4_id: 77_116, base: 3, effects: [
        #(200_468, spell_plan.AimsAtArea, 8000),
      ]),
    ])
  let #(state, _) =
    support.pressed_striking_in(
      plans:,
      state: cast_state.new(),
      bag_index: bag_of_base_3,
      struck: support.hits([20]),
      at: 1000,
    )
  assert cast_state.holds_on(cast: state, unit_id: 20) != []
    as "the cast holds a node on the struck unit 20"
  assert held_by(state:) == Some([])
    as "the effect it lists on unit 20 is not in the caster's own list"
}

pub fn a_press_reads_the_casters_effects_held_test() -> Nil {
  use <- owned_test.run(5000)
  let gate =
    prerequisite_support.single(id: 900, condition: #(102, 1, 200_468, 0))
  let plans =
    support.plans_of([
      buff(spell4_id: 77_116, base: 3, effects: [
        #(200_468, spell_plan.AimsAtCaster, 8000),
      ]),
      support.gated(
        caster_cast: spell_plan.CastGate(prerequisite: gate),
        target_cast: None,
      ),
    ])
  let press_gated = fn(state, at) {
    let #(_, effects) =
      support.pressed_raw_in(
        plans:,
        state:,
        caster: support.caster(),
        bag_index: support.gated_bag_index,
        target: 0,
        at:,
      )
    support.refusal_results(effects:)
  }
  let refused = [151]
  assert press_gated(cast_state.new(), 1000) == refused
    as "the caster holds no such effect: the caster's cast prerequisite refuses with 151"
  let #(held, effects) =
    pressed(plans:, state: cast_state.new(), bag: bag_of_base_3, at: 2000)
  assert press_gated(held, 5000) == []
    as "the caster holds the effect from its go: the press passes the gate"
  let assert [#(timer, 8000)] = support.started_timers(effects:)
  let #(ended, _) = support.fired(state: held, timer:, at: 10_000)
  assert press_gated(ended, 11_000) == refused
    as "the node ended: the press is refused again"
}
