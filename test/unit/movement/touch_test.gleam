//// A move through an energy shard (`genesis_prime/unit/movement/touch`), by the pure rule
//// and by the unit's own step. Expected values come from these places.
//// - `support/touch_support`: quest 7759, Creature2 58900 and the shards' stored places.
//// - The space of a shard is a sphere of radius 4 whose centre is 2 above it: this server's
////   guess. The client's Creature2 58900 row names no size.
//// - `opcode.0x636`: the client drops its own moves until it takes the placement, and the
////   server drops what it sends before the echo.

import genesis_prime/character/message as character_message
import genesis_prime/data/message/client_control_echoed
import genesis_prime/data/message/float32
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/shared/quest/objective_event.{SpawnedUnit}
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/movement/in_world_move
import genesis_prime/unit/movement/movement
import genesis_prime/unit/movement/touch
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings.{type UnitSettings, UnitSettings}
import gleam/list
import gleam/option.{Some}
import root/unit_take_support
import support/character_tables
import support/portal_support
import support/touch_support
import tools/owned_test
import unit/life/player_life_support

/// The shard and the unit each Touched among the events names.
fn crossings(
  events: List(objective_event.Event),
) -> List(#(Int, objective_event.SpawnedUnit)) {
  list.filter_map(events, fn(event) {
    case event {
      objective_event.Touched(target:, unit:) ->
        Ok(#(target.creature_id.value, unit))
      _ -> Error(Nil)
    }
  })
}

/// One Touched of the shard the player of `touch_support.player` is shown.
fn one_shard() -> List(#(Int, objective_event.SpawnedUnit)) {
  [#(touch_support.shard, SpawnedUnit(unit_id: 70, spawn_id: SpawnId(700)))]
}

pub fn a_move_through_a_shard_crosses_it_test() -> Nil {
  use <- owned_test.run(30_000)
  let at = fn(dx, dz) { touch_support.beside(dx:, dz:) }
  let open =
    touch_support.player(
      place: at(-6.0, 0.0),
      counted: 0,
      creature: touch_support.shard,
    )
  let closed =
    touch_support.player(
      place: at(-6.0, 0.0),
      counted: 5,
      creature: touch_support.shard,
    )
  // #(case, unit, from, to, what is crossed)
  let rows = [
    #("ends inside", open, at(-6.0, 0.0), at(-1.0, 0.0), one_shard()),
    #("passes right through", open, at(-6.0, 0.0), at(6.0, 0.0), one_shard()),
    #("passes 5 m beside", open, at(-6.0, 5.0), at(6.0, 5.0), []),
    #("starts inside", open, at(-1.0, 0.0), at(2.0, 0.0), []),
    #("the goal is closed", closed, at(-6.0, 0.0), at(6.0, 0.0), []),
  ]
  list.each(rows, fn(row) {
    let #(name, unit, from, to, expected) = row
    let crossed =
      touch.crossed(
        entered: unit,
        tables: character_tables.content_tables(),
        goals: touch_support.goals(),
        from: movement.entered(place: from),
        to: movement.entered(place: to),
        now_ms: 0,
      )
    assert crossings(crossed) == expected as name
  })
}

pub fn a_step_off_a_platform_crosses_nothing_on_its_way_test() -> Nil {
  use <- owned_test.run(30_000)
  let boarded = touch_support.beside(dx: -6.0, dz: 0.0)
  let player =
    touch_support.player(
      place: boarded,
      counted: 0,
      creature: touch_support.shard,
    )
  let assert Ok(platform) = movement.footing(unit_id: 9) as "a unit's frame"
  let assert Ok(one) = float32.bits(number: float32.to_bits(value: 1.0))
    as "a float"
  let assert Ok(riding) =
    movement.moved(
      state: movement.entered(place: boarded),
      moves: movement.Moves(client_clock: 0, commands: [
        movement.Standing(footing: platform),
        movement.Position(x: one, y: one, z: one),
      ]),
    )
    as "the player stands on the platform"
  let crossed = fn(from) {
    touch.crossed(
      entered: player,
      tables: character_tables.content_tables(),
      goals: touch_support.goals(),
      from:,
      to: movement.entered(place: touch_support.beside(dx: 6.0, dz: 0.0)),
      now_ms: 0,
    )
    |> crossings
  }
  assert crossed(riding) == []
    as "the held place is where the player boarded, 12 from where they step off"
  assert crossed(movement.entered(place: boarded)) == one_shard()
    as "the same way on foot"
}

/// The unit settings of the take tests, with the shards' goal.
fn settings() -> UnitSettings {
  UnitSettings(
    ..unit_take_support.the_unit_settings(),
    touch_goals: touch_support.goals(),
  )
}

/// The unit after the client's move to `to`, and the shards the character is told it
/// crossed.
fn moved(
  unit unit: unit_state.State,
  to to: Place,
) -> #(unit_state.State, List(#(Int, objective_event.SpawnedUnit))) {
  let #(unit, outs) =
    portal_support.walked_under(unit:, to:, unit_settings: settings())
  #(unit, crossings(told(outs)))
}

/// The events of the unit's messages to its character that count for objectives.
fn told(outs: List(Out)) -> List(objective_event.Event) {
  list.filter_map(outs, fn(one) {
    case one {
      out.ToCharacter(message: character_message.Event(
        event: character_message.Counted(event:),
        ..,
      )) -> Ok(event)
      _ -> Error(Nil)
    }
  })
}

pub fn a_placement_past_a_shard_crosses_nothing_test() -> Nil {
  use <- owned_test.run(30_000)
  let before = touch_support.beside(dx: -6.0, dz: 0.0)
  let past = touch_support.beside(dx: 6.0, dz: 0.0)
  let further = touch_support.beside(dx: 8.0, dz: 0.0)
  let player =
    touch_support.player(
      place: before,
      counted: 0,
      creature: touch_support.shard,
    )

  // The server places the player past the shard.
  let placed = in_world_move.fenced(player, place: past, echo_value: 1)
  let #(waiting, crossed) = moved(unit: placed, to: past)
  assert crossed == [] as "a move sent before the echo"
  let #(echoed, _) =
    unit_take_support.take_under(
      state: waiting,
      monotonic_ms: 0,
      unit_settings: settings(),
      input: unit_input.Intended(
        intent: intent_unit.Moving(
          movement: intent_unit.ControlEchoed(
            echoed: client_control_echoed.ClientControlEchoed(echo_value: 1),
          ),
        ),
      ),
    )
  let #(landed, crossed) = moved(unit: echoed, to: further)
  assert crossed == [] as "the first move after the placement"
  let #(_, crossed) = moved(unit: landed, to: before)
  assert crossed == one_shard() as "the walk back is a move through the shard"

  let dead = unit_state.State(..player, life: player_life_support.dead())
  assert moved(unit: dead, to: past).1 == [] as "a dead player"
  let leaving = unit_state.State(..player, departing: Some(past))
  assert moved(unit: leaving, to: past).1 == [] as "a departing player"
}
