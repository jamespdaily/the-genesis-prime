//// The step onto the pad of quest 6970, whose first goal is the pad's own marker
//// (`unit/take`). Expected values come from these places.
//// - `WorldLocation2` 25383: the pad and the marker of goal 12971, radius 1 m.
//// - `WorldLocation2` 26552: the landing.
//// - The pad's circle is 2 m (genesis_prime/unit/movement/pad `teleporter_reach`).

import genesis_prime/character/message as character_message
import genesis_prime/character/quest/place_objective
import genesis_prime/data/table/id.{WorldLocation2Id}
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/start_place
import genesis_prime/unit/movement/movement
import genesis_prime/unit/out
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings.{UnitSettings}
import gleam/dict
import gleam/list
import root/unit_take_support
import support/fixture_tables
import support/place_support
import support/portal_support
import tools/owned_test
import unit/movement/pad_support

pub fn a_step_onto_the_pad_of_6970_ends_at_the_landing_from_half_a_metre_and_from_one_and_a_half_test() -> Nil {
  use <- owned_test.run(30_000)
  let tables = fixture_tables.shared()
  let location = fn(id) {
    let assert Ok(row) = world_location2.get(tables:, id: WorldLocation2Id(id))
      as "the tables hold the marker"
    row
  }
  let marker = location(25_383)
  let landing = location(26_552)
  let pads = pad_support.stored_teleporters()
  let settings =
    UnitSettings(..unit_take_support.the_unit_settings(), cave_pads: pads)
  // #(how far from the marker the move ends, whether the goal counts at the pad's place)
  list.each([#(0.5, True), #(1.5, False)], fn(row) {
    let #(metres, counts_on_the_pad) = row
    let at = fn(x) {
      place_support.at(
        world_id: marker.world_id,
        world_zone_id: marker.world_zone_id,
        x: marker.position0 +. x,
        y: marker.position1,
        z: marker.position2,
      )
    }
    let player = portal_support.player(level: 10)
    let player =
      unit_state.State(
        ..player,
        movement: movement.placed(state: player.movement, place: at(10.0)),
      )
    let #(moved, outs) =
      portal_support.walked_under(
        unit: player,
        to: at(metres),
        unit_settings: settings,
      )
    let assert [told, ..] =
      list.filter_map(outs, fn(effect) {
        case effect {
          out.ToCharacter(character_message.Event(
            event: character_message.Moved,
            facts:,
            ..,
          )) -> Ok(facts.place)
          _ -> Error(Nil)
        }
      })
      as "the quest rule is told of the move, at the pad"
    assert start_place.x(told) == start_place.x(at(metres))
    assert place_objective.at_marker(
        tables:,
        stored: dict.new(),
        objective_id: 12_971,
        place: told,
      )
      == counts_on_the_pad
    let placed = movement.place(state: moved.movement)
    assert start_place.x(placed) == landing.position0
      && start_place.z(placed) == landing.position2
      as "the player is placed at the landing"
  })
}
