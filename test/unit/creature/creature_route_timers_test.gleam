//// The timer ids of a creature (`genesis_prime/unit/creature/creature`): the route's restart timer is 0 and no other
//// timer of the creature is. Expected values come from these places.
//// - The ids the rule documents: the fixed ones 1 (corpse) to 6 (shield), a fight timer 7 times its generation plus
////   0, 1, 2, 3 or 6, a control's 4 above a multiple of 7 from 11, a guard's 5 above one from 12; the generations
////   start at 1, so 0 is the one id nothing issues.
//// - The shell: a timer id that runs is not started again (the process would end), so each arming of the route
////   timer is a cancel then a start.
//// - The held unit state of the tests is state 6 for 8,500 ms (`inbound_support.rows`).

import genesis_prime/data/table/loader/store
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/platform/address/generation
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/address/spawn_source
import genesis_prime/platform/step/step.{
  type QuietServiceStep, CreatureStart, OwnEffect, OwnEvent, ServiceTimerFired,
  Started, TimerId, Told,
}
import genesis_prime/shared/creature/creature_path
import genesis_prime/unit/creature/creature.{type State, Settings}
import genesis_prime/unit/creature/creature_fight
import genesis_prime/unit/creature/creature_guard
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import map/map_support
import shared/creature/spawn_support
import support/connection_rule_support as support
import support/creature_news_support
import support/inbound_support
import support/map_spawn_support
import support/route_walk_support as route_support
import tools/owned_test

const ship = MapId(world_id: 3460, instance: 0)

pub fn every_creature_timer_id_has_one_meaning_test() -> Nil {
  use <- owned_test.run(60_000)
  // The fixed ids first, then every id to 5,000 classifies, and each class's own functions give back the id.
  assert list.map([0, 1, 2, 3, 4, 5, 6], fn(number) {
      creature.timer_kind(timer: TimerId(number))
    })
    == [
      creature.RouteRestart,
      creature.Corpse,
      creature.ArmorRefill,
      creature.DelayedDespawn,
      creature.UnitStateEnds,
      creature.ChaseArrives,
      creature.ShieldRecovers,
    ]
    as "ids 0 to 6 are the route's, the corpse's, the refill's, the despawn's, the held states', the chase's and the shield's"
  list.each(numbers(from: 7, to: 5000), fn(number) {
    let id = TimerId(number)
    let again = case creature.timer_kind(timer: id) {
      creature.Fight(timer:) -> creature.timer_id(timer:)
      creature.Control(number:) -> creature.control_timer(control: number)
      creature.Guard(timer:) -> creature.guard_timer_id(timer:)
      creature.RouteRestart
      | creature.Corpse
      | creature.ArmorRefill
      | creature.DelayedDespawn
      | creature.UnitStateEnds
      | creature.ChaseArrives
      | creature.ShieldRecovers -> panic as "an id from 7 is no fixed one"
    }
    assert again == id
      as {
        "id "
        <> int.to_string(number)
        <> " is one feature's and its own function gives it back"
      }
  })
  // No generated id is a fixed id 0 to 6, and none of two features is equal.
  let generated =
    list.flat_map(numbers(from: 1, to: 501), fn(number) {
      [
        #(
          "attack tick",
          creature.timer_id(timer: creature_fight.AttackTick(number)),
        ),
        #(
          "home arrival",
          creature.timer_id(timer: creature_fight.HomeArrival(number)),
        ),
        #(
          "strike deadline",
          creature.timer_id(timer: creature_fight.StrikeDeadline(number)),
        ),
        #(
          "cast ends",
          creature.timer_id(timer: creature_fight.CastEnds(number)),
        ),
        #(
          "flight ends",
          creature.timer_id(timer: creature_fight.FlightEnds(number)),
        ),
        #("control", creature.control_timer(control: number)),
        #(
          "guard",
          creature.guard_timer_id(timer: creature_guard.OpeningEnds(
            generation: number,
          )),
        ),
      ]
    })
  assert list.all(generated, fn(entry) {
    let TimerId(number) = entry.1
    number >= 7
  })
    as "no generated id is one of the fixed 0 to 6"
  let ids =
    list.map(generated, fn(entry) {
      let TimerId(number) = entry.1
      number
    })
  assert list.length(list.unique(ids)) == list.length(ids)
    as "no two generated ids are equal, whatever their features and generations"
}

fn numbers(from from: Int, to to: Int) -> List(Int) {
  int.range(from: to - 1, to: from - 1, with: [], run: fn(all, number) {
    [number, ..all]
  })
}

/// A creature of spawn 1 of the book's route (or of none), the clock starting at 0, started at 0.
fn started(
  book book: Option(store.Key),
) -> #(State, QuietServiceStep(creature.Outgoing)) {
  let state =
    creature.new(Settings(
      creature: CreatureStart(
        map: ship,
        incarnation: 1,
        unit_id: 7,
        life: 3,
        spawn: spawn_source.Stored(id: SpawnId(1)),
        clock_origin_ms: 0,
        viewers: [#(map_support.address(number: 1), generation.first())],
        ring: [],
      ),
      spawn: spawn_support.battle_beast(number: 1, x: 0.0),
      kind: map_spawn_support.default_kinds().default,
      numbers: spawn_support.numbers,
      route: option.map(book, fn(content) {
        route_support.key_of(content:, spawn: 1)
      }),
    ))
  creature.step(state, support.input_at_ms(ms: 0, event: OwnEvent(Started)))
}

fn told(
  state state: State,
  at_ms at_ms: Int,
  message message: creature.Message,
) -> State {
  creature.step(
    state,
    support.input_at_ms(ms: at_ms, event: OwnEvent(Told(message))),
  ).0
}

fn fired(
  state state: State,
  at_ms at_ms: Int,
  timer timer: Int,
) -> #(State, QuietServiceStep(creature.Outgoing)) {
  creature.step(
    state,
    support.input_at_ms(
      ms: at_ms,
      event: OwnEvent(ServiceTimerFired(timer: TimerId(timer))),
    ),
  )
}

/// What a firing sends the map (by name) and the timers it starts and cancels other than the route's own. A
/// creature that leaves its route stands its viewers first (`0x638(placed)`): that line is the route's own.
fn outcome(taken taken: QuietServiceStep(creature.Outgoing)) -> List(String) {
  list.append(
    list.filter(creature_news_support.said_to_the_map(taken), fn(line) {
      line != "0x638(placed) to all"
    }),
    list.filter_map(support.effects_of(taken), fn(effect) {
      case effect {
        OwnEffect(step.StartServiceTimer(timer: TimerId(id), after_ms:))
          if id != 0
        ->
          Ok(
            "start "
            <> int.to_string(id)
            <> " after "
            <> int.to_string(after_ms),
          )
        OwnEffect(step.CancelServiceTimer(timer: TimerId(id))) if id != 0 ->
          Ok("cancel " <> int.to_string(id))
        _ -> Error(Nil)
      }
    }),
  )
}

/// A creature with a delayed despawn (timer 3) and a held unit state (timer 4) pending, on a one-way route of 10 s
/// or on none: the despawn due at `despawn_ms`, the state ending at `state_ends_ms`.
fn busy(
  book book: Option(store.Key),
  despawn_ms despawn_ms: Int,
  state_ends_ms state_ends_ms: Int,
) -> State {
  let #(state, _) = started(book:)
  let state =
    told(
      state:,
      at_ms: 1000,
      message: creature.UnitStates(
        rows: inbound_support.rows(),
        went_at_ms: state_ends_ms - 8500,
      ),
    )
  told(
    state:,
    at_ms: 1000,
    message: creature.Despawn(delay_ms: despawn_ms - 1000, went_at_ms: 1000),
  )
}

pub fn route_restart_runs_beside_despawn_and_held_state_expiry_test() -> Nil {
  use <- owned_test.run(60_000)
  let book =
    route_support.installed([
      route_support.plain(spawn: 1, mode: 0, speed: 10.0),
    ])
  // In turn: the held state ends at 9,500, the route restarts at 10,000, the despawn is due at 12,000. Each
  // firing reaches its own handler: the state's and the despawn's effects equal those of the same creature with no
  // route (the differential), and the restart sends one 0x638 and re-arms.
  let routed = busy(book: Some(book), despawn_ms: 12_000, state_ends_ms: 9500)
  let plain = busy(book: None, despawn_ms: 12_000, state_ends_ms: 9500)
  let #(routed, state_end) = fired(state: routed, at_ms: 9500, timer: 4)
  let #(plain, plain_state_end) = fired(state: plain, at_ms: 9500, timer: 4)
  assert outcome(taken: state_end) == outcome(taken: plain_state_end)
    as "the held state's end is the same with a route"
  let #(routed, restart) = fired(state: routed, at_ms: 10_000, timer: 0)
  assert creature_news_support.said_to_the_map(restart) == ["0x638 to all"]
    as "the restart sends one 0x638"
  let #(routed, despawn) = fired(state: routed, at_ms: 12_000, timer: 3)
  let #(_, plain_despawn) = fired(state: plain, at_ms: 12_000, timer: 3)
  assert outcome(taken: despawn) == outcome(taken: plain_despawn)
    as "the despawn is the same with a route"
  let _ = routed
  // At the same millisecond, in every order: 10,000 for all three.
  list.each(
    [[0, 3, 4], [0, 4, 3], [3, 0, 4], [3, 4, 0], [4, 0, 3], [4, 3, 0]],
    fn(order) {
      let start =
        busy(book: Some(book), despawn_ms: 10_000, state_ends_ms: 10_000)
      let twin = busy(book: None, despawn_ms: 10_000, state_ends_ms: 10_000)
      let #(_, _, restarts) =
        list.fold(order, #(start, twin, 0), fn(held, timer) {
          let #(state, twin, restarts) = held
          let #(state, taken) = fired(state:, at_ms: 10_000, timer:)
          case timer {
            0 -> #(
              state,
              twin,
              restarts
                + list.count(
                creature_news_support.said_to_the_map(taken),
                fn(line) { line == "0x638 to all" },
              ),
            )
            _ -> {
              let #(twin, twin_taken) =
                fired(state: twin, at_ms: 10_000, timer:)
              assert outcome(taken:) == outcome(taken: twin_taken)
                as {
                  "timer "
                  <> int.to_string(timer)
                  <> " in order "
                  <> string.inspect(order)
                }
              #(state, twin, restarts)
            }
          }
        })
      assert restarts <= 1 as "the route restarts at most once"
    },
  )
}

pub fn a_route_timer_firing_after_its_path_left_the_route_does_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let book =
    route_support.installed([
      route_support.plain(spawn: 1, mode: 0, speed: 10.0),
    ])
  // The despawn at 5,000 leaves the route (its timer is cancelled with it); a firing already waiting is dropped by
  // the shell, and one that is not does nothing.
  let state = busy(book: Some(book), despawn_ms: 5000, state_ends_ms: 9500)
  let #(state, despawned) = fired(state:, at_ms: 5000, timer: 3)
  assert list.contains(
    support.effects_of(despawned),
    OwnEffect(step.CancelServiceTimer(timer: TimerId(0))),
  )
    as "the despawn cancels the route timer"
  let #(state, late) = fired(state:, at_ms: 10_000, timer: 0)
  assert creature_news_support.said_to_the_map(late) == []
    && support.effects_of(late) == []
    as "a late firing changes and sends nothing"
  let assert creature_path.Standing(..) =
    creature_fight.path_of(state: creature.fight(state))
    as "the creature stays where it is"
  Nil
}
