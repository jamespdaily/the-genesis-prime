//// The activate cast (`cast.activate`, the client's 0x97, `opcode.0x97`) at a quest object
//// whose spell holds a row aimed at the used unit that the cast does not strike: the press
//// runs to its go and names the unit as used, which the character counts for the objective.

import connection/intent_support
import genesis_prime/data/message/cast_activate.{CastActivate}
import genesis_prime/data/message/interaction_result
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/shared/quest/objective_link
import genesis_prime/shared/spell/activate.{Body, Usable}
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state as cast_state
import gleam/list
import gleam/option.{None}
import support/fixture_tables
import tools/owned_test
import unit/cast/cast_support as support

const its_unit = 5000

/// What the right-click of a unit of the creature, 2 m east of the caster, comes to.
fn right_clicked(
  creature_id creature_id: Int,
  creature creature: activate.Creature,
) {
  let assert Ok(body) =
    cast_activate.encode(CastActivate(
      client_cast_id: 9,
      target_unit_id: its_unit,
    ))
    as "the message fits"
  let assert Ok(taken) =
    cast.activate(
      cast: cast_state.new(),
      press: intent_support.activation(body:),
      caster: standing(),
      activations: activate.activations(tables: fixture_tables.shared()),
      target_of: fn(_) {
        Usable(
          spawn_id: SpawnId(1),
          creature_id:,
          creature:,
          checklist_index: 0,
          link: activate.NoLink,
          body: Body(
            place: support.standing_at(
              caster: support.caster(),
              x: 4098.0,
              y: 0.0,
              z: 512.0,
            ).place,
            radius: 0.25,
          ),
          alive: True,
          in_combat: False,
          held: [],
          unit_states: [],
          withheld: None,
          barred: False,
        )
      },
      caster_radius: 0.5,
      now: support.at(ms: 1000),
    )
    as "the right-click is taken"
  taken
}

fn standing() -> cast_state.Caster {
  support.standing_at(caster: support.caster(), x: 4096.0, y: 0.0, z: 512.0)
}

pub fn a_press_of_such_an_object_counts_its_objective_test() -> Nil {
  use <- owned_test.run(10_000)
  // Creature2 21237, linked to quest 4515's objective, casts Spell4 63250, of Spell4Base
  // 41397 (castMethod 5), whose SpellForceRemove row 159028 aims at the used unit
  // (targetFlags 2): the go comes with the client's Succeeded (0x805).
  let tables = fixture_tables.shared()
  let assert Ok(row) = creature2.get(tables:, id: Creature2Id(21_237))
    as "Creature2 21237 is a root of the fixture"
  assert list.any(
    objective_link.links(tables:, creature_id: Creature2Id(21_237)),
    fn(link) { link.0 == 4515 },
  )
    as "the object's row links an objective of 4515"
  let #(state, pressed) =
    right_clicked(creature_id: 21_237, creature: activate.creature_of(row:))
  assert support.refusal_results(effects: pressed) == []
    as "the press is not refused"
  let assert Ok(#(_, went)) =
    support.interaction_answered(
      state:,
      cast_id: support.pressed_id(effects: pressed),
      result: interaction_result.Succeeded,
      word: 41_398,
      caster: standing(),
      at: 2000,
    )
    as "the answer is taken"
  assert support.activated_count(
      effects: went,
      unit_id: its_unit,
      creature_id: 21_237,
      by_item: False,
    )
    == 1
    as "the go names the object as used"
  // A plan refused for another reason counts nothing: Spell4 45264's DisguiseOutfit row
  // 105219 has an outfit, which no activate cast draws.
  let #(_, refused) =
    right_clicked(
      creature_id: 21_237,
      creature: activate.Creature(..activate.creature_of(row:), columns: [
        activate.Column(prerequisite_id: 0, spell4_id: 45_264),
      ]),
    )
  assert support.refusal_results(effects: refused) != []
    as "the press of a spell with no plan is refused"
  assert support.activations(effects: refused) == [] as "and uses nothing"
}
