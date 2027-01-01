//// The route bot and the goals a player meets by moving through a creature: what the
//// planner asks for quest 7759's shards, and the two moves the bot makes for each. Expected
//// values come from `support/touch_support`: the quest, Creature2 58900 and the stored
//// places of the five shards and of the charger, which the bot presses first.

import bots/quest_plan
import bots/route_bot/moving
import genesis_prime/character/quest/objective
import genesis_prime/data/world/spawn_id.{type SpawnId, SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/quest/objective_event
import genesis_prime/unit/movement/movement
import genesis_prime/unit/movement/touch
import genesis_prime/unit/sight/shown
import genesis_prime/unit/state as unit_state
import gleam/dict
import gleam/list
import support/character_tables
import support/quest_plan_support
import support/touch_support
import tools/owned_test

/// The planner's sources with the shards' goal.
fn sources() -> quest_plan.Sources {
  let sources = quest_plan_support.sources()
  let scripts = sources.scripts
  quest_plan.Sources(
    ..sources,
    scripts: quest_plan.Scripts(
      ..scripts,
      rows: objective.ScriptRows(..scripts.rows, touches: touch_support.goals()),
    ),
  )
}

/// `unit` shown the five shards at their stored places, as units 70 to 74.
fn seeing_all(unit: unit_state.State) -> unit_state.State {
  let assert Ok(shown.ShownCreature(..) as one) = dict.get(unit.shown, 70)
    as "the player is shown a shard"
  unit_state.State(
    ..unit,
    shown: dict.from_list(
      list.index_map(touch_support.stored, fn(at, index) {
        #(
          70 + index,
          shown.ShownCreature(
            ..one,
            spawn_id: SpawnId(700 + index),
            path: creature_path.Standing(at: place(at)),
          ),
        )
      }),
    ),
  )
}

fn place(at: #(Float, Float, Float)) -> Place {
  touch_support.at(x: at.0, y: at.1, z: at.2)
}

/// The spawns of the shards a move from `from` to `to` crosses.
fn crossed(
  unit: unit_state.State,
  from: #(Float, Float, Float),
  to: #(Float, Float, Float),
) -> List(SpawnId) {
  touch.crossed(
    entered: unit,
    tables: character_tables.content_tables(),
    goals: touch_support.goals(),
    from: movement.entered(place: place(from)),
    to: movement.entered(place: place(to)),
    now_ms: 0,
  )
  |> list.filter_map(fn(event) {
    case event {
      objective_event.Touched(unit:, ..) -> Ok(unit.spawn_id)
      _ -> Error(Nil)
    }
  })
}

pub fn the_bot_walks_through_each_shard_test() -> Nil {
  use <- owned_test.run(60_000)
  assert quest_plan_support.plan_at(
      sources: sources(),
      quest: touch_support.quest,
      slot: touch_support.slot,
    )
    == quest_plan.PassThrough(
      quest_id: touch_support.quest,
      slot: touch_support.slot,
      creature: touch_support.shard,
    )

  let unit =
    touch_support.player(
      place: touch_support.beside(dx: -6.0, dz: 0.0),
      counted: 0,
      creature: touch_support.shard,
    )
    |> seeing_all
  let charger = #(1437.323, -685.33, -3466.234)
  let starts =
    [charger, ..touch_support.stored]
    |> list.index_map(fn(at, index) { #(700 + index - 1, at) })
  list.each(starts, fn(start) {
    let #(stood_at, here) = start
    list.index_map(touch_support.stored, fn(at, index) { #(700 + index, at) })
    |> list.filter(fn(shard) { shard.0 != stood_at })
    |> list.each(fn(shard) {
      let #(spawn, at) = shard
      let #(over, into) = moving.through(at:)
      assert list.append(crossed(unit, here, over), crossed(unit, over, into))
        == [SpawnId(spawn)]
    })
  })
}
