//// The right-click (`cast.activate`, the client's 0x97, `opcode.0x97`) of the objects of the
//// dungeons' optional goals, by a player told the goals as the map's event rule tells them.
//// Expected values come from these places.
//// - `Prerequisite.12049`: the Data Storage (Creature2 33155, its
////   prerequisiteIdActivateSpell00) is offered while the status of goal 456 is Active
////   (type 118).
//// - `Prerequisite.12376`: a Forge (Creature2 33302) is offered while the status of goal 461
////   is Active (type 118) and the goal has not counted the forge's own checklist index
////   (type 119).
//// - The other objects' rows hold no prerequisite, so a right-click takes them at once; the
////   Totem of Flame (Creature2 43173) is a creature of unit type 0.

import connection/intent_support
import genesis_prime/data/message/cast_activate.{CastActivate}
import genesis_prime/data/message/interaction_result
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id, PublicEventId}
import genesis_prime/data/table/public_event_objective
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/target_group
import genesis_prime/map/public_event.{Dead, UsedUnit} as events
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/shared/public_event/goals
import genesis_prime/shared/public_event/news.{type News}
import genesis_prime/shared/spell/activate.{Body, Usable}
import genesis_prime/shared/unit/player_faction.{Exile}
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state as cast_state
import gleam/list
import gleam/option.{None}
import gleam/result
import gleam/set
import map/map_support
import support/fixture_tables
import support/place_support
import support/public_event_support as news_of
import tools/owned_test
import unit/cast/cast_support as support

const its_unit = 5000

/// The goals player 1 holds after all the news told it.
fn held(news: List(#(UnitAddress, News))) -> goals.Goals {
  list.key_filter(news, map_support.address(1))
  |> list.fold(goals.none(), fn(goals, one) {
    goals.told(goals:, news: one, event_of: fn(objective) {
      public_event_objective.get(tables: fixture_tables.shared(), id: objective)
      |> result.map(fn(row) { PublicEventId(row.public_event_id) })
    })
  })
}

/// The right-click of a unit of the creature, 2 m east of the caster, which holds the goals:
/// whether the server takes it and the go names the unit as used.
fn used_by_a_click(
  creature_id creature_id: Int,
  checklist_index checklist_index: Int,
  goals goals: goals.Goals,
) -> Bool {
  let tables = fixture_tables.shared()
  let assert Ok(row) = creature2.get(tables:, id: Creature2Id(creature_id))
  let caster = cast_state.Caster(..support.activating_caster(), goals:)
  let assert Ok(body) =
    cast_activate.encode(CastActivate(
      client_cast_id: 9,
      target_unit_id: its_unit,
    ))
    as "the message fits"
  let assert Ok(#(state, pressed)) =
    cast.activate(
      cast: cast_state.new(),
      press: intent_support.activation(body:),
      caster:,
      activations: activate.activations(tables:),
      target_of: fn(_) {
        Usable(
          spawn_id: SpawnId(1),
          faction_id: 0,
          creature_id:,
          creature: activate.creature_of(row:),
          checklist_index:,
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
    as "the right-click is decided"
  case support.refusal_results(effects: pressed) {
    [] -> {
      let went = finished(state:, pressed:, caster:)
      support.activated_count(
        effects: went,
        unit_id: its_unit,
        creature_id:,
        by_item: False,
      )
      == 1
    }
    _ -> False
  }
}

/// The effects of the press's cast as it runs to its end: its timers fire, and an interaction
/// the client answers is answered with success.
fn finished(
  state state: cast_state.State,
  pressed pressed: List(cast_state.Effect),
  caster caster: cast_state.Caster,
) -> List(cast_state.Effect) {
  let #(state, fired) =
    list.fold(
      support.due_of(effects: pressed, now_ms: 1000),
      #(state, pressed),
      fn(run, due) {
        let #(state, effects) = run
        let #(state, more) =
          support.fired_raw_as(caster:, state:, timer: due.1, at: due.0)
        #(state, list.append(effects, more))
      },
    )
  support.interaction_answered(
    state:,
    cast_id: support.pressed_id(effects: pressed),
    result: interaction_result.Succeeded,
    word: 0,
    caster:,
    at: 9000,
  )
  // A press with no interaction to answer has done all it does once its timers fired.
  |> result.map(fn(answered) { list.append(fired, answered.1) })
  |> result.unwrap(or: fired)
}

/// Kel Voreth with the pit, its three bosses, six Data Storages and six Forges stored, and
/// the news of its first player.
fn kel_voreth() -> #(events.State, List(#(UnitAddress, News))) {
  let unit = fn(creature_id, race) {
    news_of.kel_voreth_unit(creature_id, race:)
  }
  let stored =
    list.flatten([
      [unit(32_531, 184), unit(32_534, 278), unit(32_536, 184)],
      list.repeat(unit(51_068, 184), 3),
      list.repeat(unit(33_155, 0), 6),
      list.repeat(unit(33_302, 0), 6),
    ])
  let state =
    events.new(
      tables: fixture_tables.shared(),
      events: [news_of.kel_voreth()],
      records: [],
      stored: news_of.stored(stored),
      found: set.new(),
    )
  news_of.run(state, [
    #(
      1000,
      events.Loaded(
        player: map_support.address(1),
        place: place_support.at(
          world_id: 1336,
          world_zone_id: 1660,
          x: 0.0,
          y: 0.0,
          z: 0.0,
        ),
        faction: Exile,
        who: news_of.who(1),
      ),
    ),
  ])
}

fn pit() -> List(target_group.Unit) {
  list.repeat(news_of.kel_voreth_unit(51_068, 184), 3)
}

fn grond() -> target_group.Unit {
  news_of.kel_voreth_unit(32_534, race: 278)
}

fn drokk() -> target_group.Unit {
  news_of.kel_voreth_unit(32_536, race: 184)
}

/// The uses of the units of the creature with these checklist indexes.
fn uses(
  creature_id: Int,
  indexes: List(Int),
  at at_ms: Int,
) -> List(#(Int, events.Input)) {
  list.map(indexes, fn(index) {
    #(
      at_ms + index,
      UsedUnit(
        spawn: SpawnId(1000 * creature_id + index),
        unit: news_of.kel_voreth_unit(creature_id, race: 0),
        index:,
      ),
    )
  })
}

pub fn a_forge_is_usable_only_while_its_goal_asks_for_it_test() -> Nil {
  use <- owned_test.run(30_000)
  let forge = fn(news, index) {
    used_by_a_click(33_302, checklist_index: index, goals: held(news))
  }
  let storage = fn(news) {
    used_by_a_click(33_155, checklist_index: 0, goals: held(news))
  }
  let #(state, news) = kel_voreth()
  assert !forge(news, 0) as "before goal 461 opens"
  assert !storage(news) as "before goal 456 opens"

  let #(state, told) = news_of.run(state, [#(2000, Dead([grond(), ..pit()]))])
  let news = list.append(news, told)
  assert !forge(news, 0) as "461 opens only after Drokk"
  assert storage(news) as "456 is open after Grond"

  let #(state, told) =
    news_of.run(state, [#(3000, Dead([drokk(), grond(), ..pit()]))])
  let news = list.append(news, told)
  assert forge(news, 0)

  let #(state, told) = news_of.run(state, uses(33_302, [0], at: 4000))
  let news = list.append(news, told)
  assert !forge(news, 0) as "the forge's own bit is counted"
  assert forge(news, 1) as "another forge is still asked for"

  let #(state, told) =
    news_of.run(state, uses(33_302, [1, 2, 3, 4, 5], at: 5000))
  let news = list.append(news, told)
  assert !forge(news, 6) as "goal 461 has succeeded"

  let #(_, told) =
    news_of.run(state, uses(33_155, [0, 1, 2, 3, 4, 5], at: 6000))
  assert !storage(list.append(news, told)) as "goal 456 has succeeded"
}

pub fn each_other_object_of_a_goal_takes_a_click_test() -> Nil {
  use <- owned_test.run(30_000)
  // War Supplies, Cage, Stem, Data Altar, Tech Cluster, Totem of Flame, Treasure, Foe Sack,
  // Missile Panel.
  use creature_id <- list.each([
    33_334,
    17_191,
    24_307,
    24_314,
    43_171,
    43_173,
    24_675,
    24_679,
    25_230,
  ])
  assert used_by_a_click(creature_id, checklist_index: 0, goals: goals.none())
}
