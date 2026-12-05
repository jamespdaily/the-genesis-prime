//// The timer ids of a creature (`genesis_prime/unit/creature/creature`) and the timers beside a route. Expected
//// values come from these places.
//// - The ids the rule documents: the fixed ones 1 (corpse) to 6 (shield), a fight timer 7 times its generation plus
////   0, 1, 2, 3 or 6, a control's 4 above a multiple of 7 from 11, a guard's 5 above one from 12; the generations
////   start at 1, so 0 is the one id nothing issues. A creature on a route has no timer of its own: the client
////   repeats the route (`creature_route_book.walked_mode` builds none that ends).
//// - The held unit state of the tests is state 6 for 8,500 ms (`inbound_support.rows`).

import genesis_prime/data/message/crowd_control_state
import genesis_prime/data/table/loader/store
import genesis_prime/platform/address/generation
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
import map/map_support
import qcheck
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
  // The notice's id is -1, then the fixed ids, then every id to 5,000 classifies, and each class's own functions
  // give back the id.
  assert creature.timer_kind(timer: TimerId(-1)) == creature.NoticeDue
    as "id -1 is the notice's"
  assert creature.notice_timer == TimerId(-1) as "the notice timer is id -1"
  assert list.map([1, 2, 3, 4, 5, 6], fn(number) {
      creature.timer_kind(timer: TimerId(number))
    })
    == [
      creature.Corpse,
      creature.ArmorRefill,
      creature.DelayedDespawn,
      creature.UnitStateEnds,
      creature.ChaseArrives,
      creature.ShieldRecovers,
    ]
    as "ids 1 to 6 are the corpse's, the refill's, the despawn's, the held states', the chase's and the shield's"
  list.each(numbers(from: 7, to: 5000), fn(number) {
    let id = TimerId(number)
    let again = case creature.timer_kind(timer: id) {
      creature.Fight(timer:) -> creature.timer_id(timer:)
      creature.Control(number:) -> creature.control_timer(control: number)
      creature.Guard(timer:) -> creature.guard_timer_id(timer:)
      creature.NoticeDue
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
    as "no generated id is one of the fixed ones (0 to 6)"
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

/// What a firing sends the map (by name) and the timers it starts and cancels. A creature that leaves its route
/// stands its viewers first (`0x638(placed)`): that line is the route's own.
fn outcome(taken taken: QuietServiceStep(creature.Outgoing)) -> List(String) {
  list.append(
    list.filter(creature_news_support.said_to_the_map(taken), fn(line) {
      line != "0x638(placed) to all"
    }),
    list.filter_map(support.effects_of(taken), fn(effect) {
      case effect {
        OwnEffect(step.StartServiceTimer(timer: TimerId(id), after_ms:)) ->
          Ok(
            "start "
            <> int.to_string(id)
            <> " after "
            <> int.to_string(after_ms),
          )
        OwnEffect(step.CancelServiceTimer(timer: TimerId(id))) ->
          Ok("cancel " <> int.to_string(id))
        _ -> Error(Nil)
      }
    }),
  )
}

/// A creature with a delayed despawn (timer 3) and a held unit state (timer 4) pending, on a back and forth route
/// of 20 s or on none: the despawn due at `despawn_ms`, the state ending at `state_ends_ms`.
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

/// The despawn and the held state's end of a creature on a route, beside those of the same creature on none: a
/// route adds no timer and no effect to either.
pub fn a_routed_creature_despawns_and_ends_a_held_state_as_a_plain_one_does_test() -> Nil {
  use <- owned_test.run(60_000)
  let book =
    route_support.installed([
      route_support.plain(spawn: 1, mode: 1, speed: 10.0),
    ])
  let routed = busy(book: Some(book), despawn_ms: 12_000, state_ends_ms: 9500)
  let plain = busy(book: None, despawn_ms: 12_000, state_ends_ms: 9500)
  assert route_support.running(steps: [started(book: Some(book)).1]) == []
    as "walking a route, no timer runs"
  let #(routed, state_end) = fired(state: routed, at_ms: 9500, timer: 4)
  let #(plain, plain_state_end) = fired(state: plain, at_ms: 9500, timer: 4)
  assert outcome(taken: state_end) == outcome(taken: plain_state_end)
    as "the held state's end is the same with a route"
  let #(_, despawn) = fired(state: routed, at_ms: 12_000, timer: 3)
  let #(_, plain_despawn) = fired(state: plain, at_ms: 12_000, timer: 3)
  assert outcome(taken: despawn) == outcome(taken: plain_despawn)
    as "the despawn is the same with a route"
}

pub fn the_shield_and_armor_timers_start_only_after_the_strike_that_left_the_route_test() -> Nil {
  use <- owned_test.run(60_000)
  let book =
    route_support.installed([
      route_support.plain(spawn: 1, mode: 1, speed: 10.0),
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
  assert route_support.running(steps: [started]) == []
    as "walking: no timer runs, no shield or armor timer"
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
  let after = route_support.running(steps: [started, struck])
  assert list.contains(after, 2) && list.contains(after, 6)
    as "the strike starts the armor refill (2) and the shield's reboot (6)"
  assert list.contains(
    route_support.timer_lines(taken: struck),
    "start 2 after 10000",
  )
    as "the refill waits its 10 s from the strike"
  let #(state, _) = fired(state:, at_ms: 15_000, timer: 2)
  let assert creature_path.Standing(..) =
    creature_fight.path_of(state: creature.fight(state))
    as "a refill or a shield tick does not put the fighting creature back on its route"
  let #(state, _) = fired(state:, at_ms: 20_000, timer: 6)
  let assert creature_path.Standing(..) =
    creature_fight.path_of(state: creature.fight(state))
    as "nor does the shield's"
  Nil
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

pub fn an_approached_that_starts_a_fight_stands_the_viewers_at_the_walked_place_first_test() -> Nil {
  use <- owned_test.run(60_000)
  // A back and forth route of 100 units (10 s a pass): a notice at 5 s, with the creature at x = 50 and the player
  // at 55.
  let book =
    route_support.installed([
      route_support.plain(spawn: 1, mode: 1, speed: 10.0),
    ])
  let #(state, begun) = started(book: Some(book))
  assert route_support.running(steps: [begun]) == [] as "walking: no timer runs"
  let #(state, noticed) =
    creature.step(
      state,
      support.input_at_ms(
        ms: 5000,
        event: OwnEvent(Told(creature.Approached(member: player_at(x: 55.0)))),
      ),
    )
  // The news first: the viewers placed at the walked place with the reset, the threat, the combat state.
  let assert [first, ..] = creature_news_support.said_to_the_map(noticed)
    as "the notice sends news"
  assert first == "0x638(placed) to all"
    as "the first news stands the viewers at the walked place"
  // A fight timer of the first generation that fires late changes nothing.
  let #(_, late) = fired(state:, at_ms: 12_000, timer: 8)
  assert creature_news_support.said_to_the_map(late) == []
    as "a home arrival that fires late changes nothing"
  // A creature the map respawns (a `RingAtStart` ring, a clock phase of 5 s) with the player in its ring: it fights from
  // its start. (A crash restart takes the `Approached` path, which test 9 covers.)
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
  assert list.contains(
    creature_news_support.said_to_the_map(restarted),
    "0x638(placed) to all",
  )
    as "a respawned creature with a player in range starts its fight"
  // The same creature with the player 100 from where it is: no fight.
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
  assert !list.contains(
    creature_news_support.said_to_the_map(unmoved),
    "0x638(placed) to all",
  )
    as "a player out of range of where the rebuilt creature is starts no fight"
}

// The notice timer (id -1) of a patroller of a still player: it runs while the creature rests on its route, and
// ends with every exit from the route.

/// A patroller on a loop of 10 s over 100 units (mode 2, 10 units a second; the creature is at x = 0.01 t), seen by
/// the players of connections 1 and 2, started at 0; the player of connection 1 stands at x = 50.255 from 1,000 ms,
/// so the notice timer runs for the entry at 4,026 ms. The steps that got it there.
fn noticing() -> #(State, List(QuietServiceStep(creature.Outgoing))) {
  let book =
    route_support.installed([
      route_support.plain(spawn: 1, mode: 2, speed: 10.0),
    ])
  let #(state, begun) =
    creature.step(
      route_support.creature(
        book: Some(book),
        x: 0.0,
        unit_id: 7,
        origin_ms: 0,
        viewers: [1, 2],
      ),
      support.input_at_ms(ms: 0, event: OwnEvent(Started)),
    )
  let #(state, arrived) =
    route_support.tell(
      state:,
      at_ms: 1000,
      message: route_support.approached(
        number: 1,
        place: route_support.at(50.255),
        seq: 1,
      ),
    )
  assert creature.notice_armed(state:) == Some(4026)
    && list.contains(route_support.running(steps: [begun, arrived]), notice_id)
    as "the notice timer runs for the still player's entry"
  #(state, [begun, arrived])
}

const notice_id = -1

pub fn a_first_strike_leaves_the_route_and_cancels_the_notice_timer_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, steps) = noticing()
  let #(state, struck) =
    route_support.tell(
      state:,
      at_ms: 2000,
      message: route_support.strike(from_x: 25.0, damage: 1, controls: []),
    )
  assert list.contains(route_support.timer_lines(taken: struck), "cancel -1")
    as "the strike that leaves the route cancels the notice timer"
  assert !list.contains(
    route_support.running(steps: list.append(steps, [struck])),
    notice_id,
  )
    as "no notice timer runs after it"
  assert creature.notice_armed(state:) == None && route_support.fights(state:)
    as "the creature fights and holds no armed notice"
}

pub fn a_notice_firing_after_a_cancel_does_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, steps) = noticing()
  // The control: the same firing, with no strike before it, strikes the still player.
  let #(_, noticed) =
    route_support.fire(state:, at_ms: 4026, timer: creature.notice_timer)
  assert route_support.notice_news(taken: noticed) != []
    as "the firing at the entry notices the player"
  let #(state, struck) =
    route_support.tell(
      state:,
      at_ms: 2000,
      message: route_support.strike(from_x: 25.0, damage: 1, controls: []),
    )
  assert list.contains(
      route_support.running(steps: list.append(steps, [struck])),
      notice_id,
    )
    == False
    as "the strike cancelled the timer"
  let #(late_state, late) =
    route_support.fire(state:, at_ms: 4026, timer: creature.notice_timer)
  assert route_support.said(taken: late) == []
    && route_support.timer_lines(taken: late) == []
    as "a firing that was already waiting sends nothing and starts no timer"
  assert creature.notice_armed(state: late_state) == None
    && route_support.fights(state: late_state) == route_support.fights(state:)
    as "and changes nothing"
}

pub fn a_creature_killed_while_patrolling_cancels_the_notice_and_starts_no_fight_test() -> Nil {
  use <- owned_test.run(60_000)
  // Rows: a killing strike (the fight takes `Killed`, with no `StruckBy` before it) and a despawn.
  let rows = [
    #(
      "a killing strike",
      route_support.strike(from_x: 25.0, damage: 1000, controls: []),
    ),
    #("a despawn", creature.Despawn(delay_ms: 0, went_at_ms: 2000)),
  ]
  list.each(rows, fn(row) {
    let #(state, steps) = noticing()
    let #(state, ended) =
      route_support.tell(state:, at_ms: 2000, message: row.1)
    assert list.contains(route_support.timer_lines(taken: ended), "cancel -1")
      && !list.contains(
        route_support.running(steps: list.append(steps, [ended])),
        notice_id,
      )
      as { row.0 <> " cancels the notice timer" }
    let #(state, late) =
      route_support.fire(state:, at_ms: 4026, timer: creature.notice_timer)
    assert !route_support.fights(state:)
      && route_support.notice_news(taken: late) == []
      as { row.0 <> ": a firing already waiting starts no fight" }
  })
}

pub fn a_still_fighter_held_while_patrolling_cancels_the_notice_and_a_running_one_keeps_it_test() -> Nil {
  use <- owned_test.run(60_000)
  // A state of another creature's strike lands with no `StruckBy`, so the patroller is held while it is still on its
  // route. Root's CCStates flags hold the value 2, which stops a run, and Polymorph's do not
  // (`crowd_control.stopping_mask`): the first stands the creature, the second leaves it walking.
  let #(rooted, steps) = noticing()
  let #(rooted, held) =
    route_support.tell(
      state: rooted,
      at_ms: 2000,
      message: route_support.strike_from_no_unit(controls: [
        crowd_control_support.holding(
          state: crowd_control_state.Root,
          duration_ms: 5000,
          instance_id: 28_673,
        ),
      ]),
    )
  assert list.contains(route_support.timer_lines(taken: held), "cancel -1")
    && !list.contains(
      route_support.running(steps: list.append(steps, [held])),
      notice_id,
    )
    as "a Root cancels the notice timer"
  let assert creature_path.Standing(..) = route_support.path_of(state: rooted)
    as "and the creature stands"
  let #(polymorphed, steps) = noticing()
  let #(polymorphed, held) =
    route_support.tell(
      state: polymorphed,
      at_ms: 2000,
      message: route_support.strike_from_no_unit(controls: [
        crowd_control_support.holding(
          state: crowd_control_state.Polymorph,
          duration_ms: 5000,
          instance_id: 28_673,
        ),
      ]),
    )
  assert !list.contains(route_support.timer_lines(taken: held), "cancel -1")
    && list.contains(
      route_support.running(steps: list.append(steps, [held])),
      notice_id,
    )
    && creature.notice_armed(state: polymorphed) == Some(4026)
    as "a Polymorph leaves the notice timer running for the same entry"
  let assert creature_path.Routed(..) =
    route_support.path_of(state: polymorphed)
    as "on the route"
  Nil
}

pub fn a_creature_thrown_while_patrolling_cancels_the_notice_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, steps) = noticing()
  let #(state, thrown) =
    route_support.tell(
      state:,
      at_ms: 2000,
      message: route_support.knockback(from_x: 15.0),
    )
  let assert creature_path.Timed(..) = route_support.path_of(state:)
    as "a throw is a flight"
  assert list.contains(route_support.timer_lines(taken: thrown), "cancel -1")
    && !list.contains(
      route_support.running(steps: list.append(steps, [thrown])),
      notice_id,
    )
    && creature.notice_armed(state:) == None
    as "the flight cancels the notice timer"
}

/// One generated input of the property: a kind of message, a place along the route, and the time since the last.
type Input {
  Input(kind: Int, x: Int, gap_ms: Int)
}

fn inputs() -> qcheck.Generator(List(Input)) {
  qcheck.generic_list(
    qcheck.map(
      qcheck.tuple3(
        qcheck.bounded_int(from: 0, to: 9),
        qcheck.bounded_int(from: 0, to: 199),
        qcheck.bounded_int(from: 1, to: 3000),
      ),
      fn(drawn) { Input(kind: drawn.0, x: drawn.1, gap_ms: drawn.2) },
    ),
    qcheck.bounded_int(from: 1, to: 14),
  )
}

/// The state after the notice timer fired at each time it was armed for up to `at_ms`, as the shell delivers it.
fn fired_by(state state: State, at_ms at_ms: Int) -> State {
  case creature.notice_armed(state:) {
    Some(due) if due <= at_ms -> {
      let #(state, _) =
        route_support.fire(state:, at_ms: due, timer: creature.notice_timer)
      fired_by(state:, at_ms:)
    }
    Some(..) | None -> state
  }
}

pub fn the_armed_notice_timer_equals_the_wanted_one_after_every_step_of_random_inputs_test() -> Nil {
  use <- owned_test.run(120_000)
  use inputs <- qcheck.run(
    qcheck.default_config() |> qcheck.with_test_count(100),
    inputs(),
  )
  let #(state, _) = noticing()
  let player = fn(number) { map_support.address(number:) }
  let #(_, last_ms) =
    list.index_fold(inputs, #(state, 1000), fn(held, input, index) {
      let #(state, now_ms) = held
      let seq = index + 2
      // A firing of the notice timer comes at its armed time, as the shell delivers it.
      let at_ms = case input.kind, creature.notice_armed(state:) {
        9, Some(due) if due > now_ms -> due
        _, _ -> now_ms + input.gap_ms
      }
      let along = int.to_float(input.x) +. 0.255
      // The shell fires the notice timer at its time, before any input that comes after it.
      let state = fired_by(state:, at_ms:)
      let #(state, _) = case input.kind {
        0 ->
          route_support.tell(
            state:,
            at_ms:,
            message: route_support.approached(
              number: 1,
              place: route_support.at(along),
              seq:,
            ),
          )
        1 ->
          route_support.tell(
            state:,
            at_ms:,
            message: route_support.moved(number: 1, x: along, seq:),
          )
        2 ->
          route_support.tell(
            state:,
            at_ms:,
            message: route_support.approached(
              number: 2,
              place: route_support.at(along),
              seq:,
            ),
          )
        3 ->
          route_support.tell(
            state:,
            at_ms:,
            message: creature.Withdrew(by: player(1)),
          )
        4 ->
          route_support.tell(
            state:,
            at_ms:,
            message: creature.PlayerDied(by: player(2)),
          )
        5 ->
          route_support.tell(
            state:,
            at_ms:,
            message: creature.Unseen(
              by: player(2),
              generation: generation.first(),
            ),
          )
        6 ->
          route_support.tell(
            state:,
            at_ms:,
            message: route_support.strike(
              from_x: along,
              damage: 1,
              controls: [],
            ),
          )
        7 ->
          route_support.tell(
            state:,
            at_ms:,
            message: route_support.knockback(from_x: along),
          )
        8 ->
          route_support.tell(
            state:,
            at_ms:,
            message: route_support.strike(
              from_x: along,
              damage: 1000,
              controls: [],
            ),
          )
        _ -> route_support.fire(state:, at_ms:, timer: creature.notice_timer)
      }
      let armed = creature.notice_armed(state:)
      assert armed == creature.notice_wanted(state:, now_ms: at_ms)
        as "the armed notice timer is the wanted one after every step"
      case armed {
        Some(due) -> {
          assert due > at_ms as "an armed notice is ahead of now"
          assert !route_support.fights(state:)
            && case route_support.path_of(state:) {
              creature_path.Routed(..) -> True
              _ -> False
            }
            as "a notice is armed only for a resting creature on its route"
        }
        None -> Nil
      }
      #(state, at_ms)
    })
  assert last_ms >= 1000 as "the clock moved on"
}
