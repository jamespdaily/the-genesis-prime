//// The timer ids of a creature (`genesis_prime/unit/creature/creature`): the route's restart timer is 0 and no other
//// timer of the creature is. Expected values come from these places.
//// - The ids the rule documents: the fixed ones 1 (corpse) to 6 (shield), a fight timer 7 times its generation plus
////   0, 1, 2, 3 or 6, a control's 4 above a multiple of 7 from 11, a guard's 5 above one from 12; the generations
////   start at 1, so 0 is the one id nothing issues.
//// - The shell: a timer id that runs is not started again (the process would end), so each arming of the route
////   timer is a cancel then a start.
//// - The held unit state of the tests is state 6 for 8,500 ms (`inbound_support.rows`).

import genesis_prime/data/table/loader/store
import genesis_prime/platform/step/step.{
  type QuietServiceStep, OwnEffect, OwnEvent, ServiceTimerFired, Started,
  TimerId, Told,
}
import genesis_prime/shared/creature/creature_combat
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/creature/creature_spawn.{Spawn}
import genesis_prime/unit/creature/creature.{type State}
import genesis_prime/unit/creature/creature_fight
import genesis_prime/unit/creature/creature_guard
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import map/map_support
import shared/creature/spawn_support
import shared/spell/crowd_control_support
import support/connection_rule_support as support
import support/creature_news_support
import support/inbound_support
import support/map_spawn_support
import support/place_support
import support/route_walk_support as route_support
import tools/owned_test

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
  creature.step(
    route_support.creature(book:, x: 0.0, unit_id: 7, origin_ms: 0, viewers: [1]),
    support.input_at_ms(ms: 0, event: OwnEvent(Started)),
  )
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

/// The route restart beside the despawn and the held state's end. The shield (6) and refill (2) timers cannot run
/// beside a live route timer (the strike that starts them ends the route), so their rows are in
/// `the_shield_and_armor_timers_start_only_after_the_strike_that_cancelled_the_route_timer_test`.
pub fn route_restart_runs_beside_despawn_shield_refill_and_held_state_expiry_test() -> Nil {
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
  let #(_, despawn) = fired(state: routed, at_ms: 12_000, timer: 3)
  let #(_, plain_despawn) = fired(state: plain, at_ms: 12_000, timer: 3)
  assert outcome(taken: despawn) == outcome(taken: plain_despawn)
    as "the despawn is the same with a route"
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

/// The ids of the timers running after these steps: a start adds its id, a cancel removes it (the shell's timer
/// book, which ends a process that starts an id that still runs).
fn running(
  steps steps: List(QuietServiceStep(creature.Outgoing)),
) -> List(Int) {
  list.fold(steps, [], fn(held, taken) {
    list.fold(support.effects_of(taken), held, fn(held, effect) {
      case effect {
        OwnEffect(step.StartServiceTimer(timer: TimerId(id), ..)) -> [
          id,
          ..list.filter(held, fn(other) { other != id })
        ]
        OwnEffect(step.CancelServiceTimer(timer: TimerId(id))) ->
          list.filter(held, fn(other) { other != id })
        _ -> held
      }
    })
  })
  |> list.sort(int.compare)
}

pub fn the_shield_and_armor_timers_start_only_after_the_strike_that_cancelled_the_route_timer_test() -> Nil {
  use <- owned_test.run(60_000)
  let book =
    route_support.installed([
      route_support.plain(spawn: 1, mode: 0, speed: 10.0),
    ])
  // A shielded creature (the level 3 Megatech Battlebot, at the route's first node) that wears 2 points of armor.
  let shielded = spawn_support.megatech_battlebot()
  let armored =
    Spawn(
      ..shielded,
      combat: creature_combat.Combat(
        ..shielded.combat,
        interrupt_armor: creature_combat.Armor(points: 2),
      ),
    )
  let #(state, started) =
    creature.step(
      route_support.creature_of(
        spawn: armored,
        book: Some(book),
        unit_id: 7,
        origin_ms: 0,
        viewers: [1],
      ),
      support.input_at_ms(ms: 0, event: OwnEvent(Started)),
    )
  assert running(steps: [started]) == [0]
    as "walking: only the route's restart timer runs, no shield or armor timer"
  let #(state, struck) =
    creature.step(
      state,
      support.input_at_ms(
        ms: 5000,
        event: OwnEvent(
          Told(
            route_support.strike(from_x: 52.0, damage: 3, controls: [
              crowd_control_support.stagger_stun(instance_id: 28_673),
            ]),
          ),
        ),
      ),
    )
  let after = running(steps: [started, struck])
  assert !list.contains(after, 0) as "the strike cancelled the route timer"
  assert list.contains(after, 2) && list.contains(after, 6)
    as "and the armor refill (2) and the shield's reboot (6) run in its place, so the three never ran together"
  assert list.contains(
    route_support.timer_lines(taken: struck),
    "start 2 after 10000",
  )
    as "the refill waits its 10 s from the strike"
  let #(state, refilled) = fired(state:, at_ms: 15_000, timer: 2)
  assert !list.any(route_support.timer_lines(taken: refilled), fn(line) {
    string.starts_with(line, "start 0")
  })
    as "the refill's firing starts no route timer"
  let assert creature_path.Standing(..) =
    creature_fight.path_of(state: creature.fight(state))
    as "a refill or a shield tick does not put the fighting creature back on its route"
  let #(state, shield) = fired(state:, at_ms: 20_000, timer: 6)
  let assert creature_path.Standing(..) =
    creature_fight.path_of(state: creature.fight(state))
    as "nor does the shield's"
  assert !list.contains(running(steps: [started, struck, refilled, shield]), 0)
    as "no route timer starts again"
}

/// The player of connection 1, ready at x = `x`, as the map's ring names it.
fn player_at(x x: Float) -> step.RingMember {
  step.RingMember(
    by: map_support.address(number: 1),
    unit_id: 10,
    place: map_spawn_support.at(x),
    seq: 1,
    hit_radius: place_support.player_hit_radius,
  )
}

/// What the step does in order: the news the creature sends the map (by name) and the route timer's own start and
/// cancel (`start 0 after ..`, `cancel 0`); the other timers are left out.
fn news_and_route_timer(
  taken taken: QuietServiceStep(creature.Outgoing),
) -> List(String) {
  list.flat_map(support.effects_of(taken), fn(effect) {
    case effect {
      OwnEffect(step.Send(to: step.Map(..), ..)) ->
        creature_news_support.said_to_the_map(step.Effects([effect]))
      OwnEffect(step.StartServiceTimer(timer: TimerId(0), after_ms:)) -> [
        "start 0 after " <> int.to_string(after_ms),
      ]
      OwnEffect(step.CancelServiceTimer(timer: TimerId(0))) -> ["cancel 0"]
      _ -> []
    }
  })
}

pub fn an_approached_that_starts_a_fight_cancels_the_route_timer_after_its_news_test() -> Nil {
  use <- owned_test.run(60_000)
  // A one-way route of 100 units (10 s): a notice at 5 s, with the creature at x = 50 and the player at 55.
  let book =
    route_support.installed([
      route_support.plain(spawn: 1, mode: 0, speed: 10.0),
    ])
  let #(state, begun) = started(book: Some(book))
  assert running(steps: [begun]) == [0] as "walking: the route's timer runs"
  let #(state, noticed) =
    creature.step(
      state,
      support.input_at_ms(
        ms: 5000,
        event: OwnEvent(Told(creature.Approached(member: player_at(x: 55.0)))),
      ),
    )
  // The news first (the viewers placed at the walked place with the reset, the threat, the combat state), the
  // timer's cancel after it, once, in the one step.
  let lines = news_and_route_timer(taken: noticed)
  let assert [first, ..] = lines as "the notice sends news"
  assert first == "0x638(placed) to all"
    as "the first news stands the viewers at the walked place"
  assert list.filter(lines, fn(line) { string.starts_with(line, "cancel") })
    == ["cancel 0"]
    as "the route timer is cancelled once"
  let assert Ok(last_news) =
    list.last(
      list.filter(lines, fn(line) { !string.starts_with(line, "cancel") }),
    )
  assert list.last(lines) == Ok("cancel 0") && last_news != "cancel 0"
    as "and last: after the news, in the same step"
  assert !list.contains(running(steps: [begun, noticed]), 0)
    as "no route timer runs after the fight (G-8)"
  // Rows: a route timer that fires late, a fight timer of the first generation that fires late.
  list.each([#("the route timer", 0), #("a home arrival", 8)], fn(row) {
    let #(_, late) = fired(state:, at_ms: 12_000, timer: row.1)
    assert creature_news_support.said_to_the_map(late) == []
      && !list.contains(running(steps: [begun, noticed, late]), 0)
      as {
        row.0 <> " that fires late changes nothing and starts no route timer"
      }
  })
  // A creature the map respawns (a `RingAtStart` ring, a clock phase of 5 s) with the player in its ring: it fights from
  // its start, and no route timer runs when the step ends. (A crash restart takes the `Approached` path, which test 9 covers.)
  let rebuilt =
    route_support.creature_ringed(
      spawn: spawn_support.battle_beast(number: 1, x: 0.0),
      book: Some(book),
      unit_id: 7,
      origin_ms: 0,
      viewers: [1],
      ring: [player_at(x: 55.0)],
    )
  let #(_, restarted) =
    creature.step(
      rebuilt,
      support.input_at_ms(ms: 5000, event: OwnEvent(Started)),
    )
  assert !list.contains(running(steps: [restarted]), 0)
    && list.contains(
      news_and_route_timer(taken: restarted),
      "0x638(placed) to all",
    )
    as "a respawned creature with a player in range starts its fight and leaves no route timer running"
  // The same creature with the player 50 from where it is: no fight, and the route timer keeps running.
  let #(_, unmoved) =
    creature.step(
      route_support.creature_ringed(
        spawn: spawn_support.battle_beast(number: 1, x: 0.0),
        book: Some(book),
        unit_id: 7,
        origin_ms: 0,
        viewers: [1],
        ring: [player_at(x: 100.0)],
      ),
      support.input_at_ms(ms: 5000, event: OwnEvent(Started)),
    )
  assert list.contains(running(steps: [unmoved]), 0)
    && !list.contains(
      news_and_route_timer(taken: unmoved),
      "0x638(placed) to all",
    )
    as "a player out of range of where the rebuilt creature is starts no fight: its route timer runs"
}
