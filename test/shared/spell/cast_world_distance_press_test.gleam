//// A caster's cast gate on the player's distance to a map place (prerequisite type 16),
//// decided at the shortcut press. Expected values come from these places.
//// - `Prerequisite.prerequisiteTypeId.16`, `0x14049e490`: the measured number is the
////   straight distance from the first unit's position to the row's position, in the row's
////   world; the row's worldId must be the current world.
//// - Spell4 34448's prerequisiteIdCasterCast is Prerequisite 11700 (`0x1403ace00`), which
////   the test edits into a gate of type 16 on the WorldLocation2 row 51596 (the world 3460
////   the default caster is in), comparison 6 (at most), value 10: the shape of the 13
////   Spell4 CasterCast rows of the client's table that hold a type 16 gate (Spell4 22868,
////   24656, 26908, 32581, 33300, 34328, 41548, 41560, 41561, 41562, 66444, 73031 and 74792).
//// - `0x1403ace00`: a failed caster gate refuses the press with 151.

import genesis_prime/data/message/cast_objective_ability.{CastObjectiveAbility}
import genesis_prime/data/message/cast_result
import genesis_prime/data/table/id.{WorldLocation2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/world_location2
import genesis_prime/shared/spell/activate
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state.{type Effect, type State} as cast_state
import genesis_prime/unit/spell/shortcut_spell
import gleam/set
import support/fixture_tables
import support/place_support
import support/planted_table.{Integer}
import tools/owned_test
import unit/cast/cast_support as support

const the_spell = 34_448

const the_row = 51_596

/// The press of Spell4 34448 by this caster, who holds its button and sees nothing.
fn press_by(
  caster caster: cast_state.Caster,
  tables tables: table_store.Tables,
) -> List(Effect) {
  let state: State = cast_state.new()
  let assert Ok(#(_, effects)) =
    cast.shortcut(
      cast: state,
      press: CastObjectiveAbility(
        client_cast_id: 7,
        spell4_id: the_spell,
        target_unit_id: 0,
        position_x: 0,
        position_y: 0,
        position_z: 0,
      ),
      caster:,
      shortcuts: shortcut_spell.shortcuts(tables:),
      held: set.from_list([the_spell]),
      activations: activate.activations(tables:),
      target_of: fn(_) { activate.Unseen },
      in_cast_group: fn(_, _) { False },
      caster_radius: place_support.player_hit_radius,
      now: support.at(ms: 1000),
    )
    as "a press the rule takes, started or refused"
  effects
}

pub fn type_16_caster_cast_gate_passes_and_fails_by_the_casters_place_test() -> Nil {
  use <- owned_test.run(10_000)
  use tables <- fixture_tables.changes(edits: [
    #("Prerequisite", 11_700, [
      #("flags", Integer(0)),
      #("prerequisiteTypeId0", Integer(16)),
      #("prerequisiteTypeId1", Integer(0)),
      #("prerequisiteComparisonId0", Integer(6)),
      #("prerequisiteComparisonId1", Integer(0)),
      #("objectId0", Integer(the_row)),
      #("value0", Integer(10)),
      #("value1", Integer(0)),
    ]),
  ])
  let assert Ok(place) =
    world_location2.get(tables:, id: WorldLocation2Id(the_row))
    as "the fixture holds the row"
  assert place.world_id == 3460
    as "the row is in the default caster's world, which the gate compares"
  let at = fn(dx, dy, dz) {
    support.standing_at(
      caster: support.caster(),
      x: place.position0 +. dx,
      y: place.position1 +. dy,
      z: place.position2 +. dz,
    )
  }
  let pressed = fn(caster) { press_by(caster:, tables:) }
  let on_the_spot = pressed(at(0.0, 0.0, 0.0))
  assert support.refusal_results(effects: on_the_spot) == []
    && support.tells(effects: on_the_spot) != []
    as "a caster at the place is 0 from it: the gate at most 10 passes and the cast starts"
  assert support.refusal_results(effects: pressed(at(0.0, 9.0, 0.0))) == []
    as "9 above it is within 10"
  assert support.refusal_results(effects: pressed(at(0.0, 11.0, 0.0)))
    == [cast_result.to_value(cast_result.PrereqCasterCast)]
    as "11 above it is out of reach: the height counts, so the press is refused 151"
  assert support.refusal_results(effects: pressed(at(8.0, 8.0, 0.0)))
    == [cast_result.to_value(cast_result.PrereqCasterCast)]
    as "8 east and 8 up is 11.3 away: refused 151, though each part is within 10"
  assert support.refusal_results(effects: pressed(at(0.0, 0.0, -11.0)))
    == [cast_result.to_value(cast_result.PrereqCasterCast)]
    as "11 along the ground is out of reach"
}
