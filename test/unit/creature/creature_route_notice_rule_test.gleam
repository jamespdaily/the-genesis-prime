//// A patroller's notice of a player who stands still, as the creature's rule decides it
//// (`genesis_prime/unit/creature/creature_fight` through `creature.step`): the entry each eligible player has, the
//// one timer at the earliest, and the check after every step. Expected values come from these places.
//// - The route: a loop of 100 along x at 10 units a second (mode 2) with the creature's clock starting at 0, so it
////   is at x = 0.01 t; a one-way route is the same leg with a pass of 10 s. A player at x = 50.255 is within the
////   aggro range 10 from x = 40.255, at 4,026 ms (`creature_route_notice_test`: the 1 ms scan of `drawn_at`); one
////   at x = 80.255 at 7,026 ms; a loop's next entry is a period (10,000 ms) later.
//// - The notice has no client rule: the range is the project's own choice (aggro 10, three dimensions, inclusive,
////   `creature_route_fight_test`).
//// - The timer: id -1, started only for the earliest entry, cancelled before it is started again, and never
////   restarted for an earliest entry that has not changed (`start -1 after N` is the entry minus now).

import genesis_prime/data/table/id.{UnitProperty2Id}
import genesis_prime/data/table/loader/store
import genesis_prime/platform/address/generation
import genesis_prime/platform/step/step.{
  type QuietServiceStep, OwnEvent, Started, TimerId,
}
import genesis_prime/shared/creature/creature_combat
import genesis_prime/shared/creature/creature_spawn.{Spawn}
import genesis_prime/shared/unit/unit_properties.{Change}
import genesis_prime/unit/creature/creature.{type State}
import genesis_prime/unit/creature/creature_fight
import gleam/dict
import gleam/list
import gleam/option.{type Option, None, Some}
import map/map_support
import shared/creature/spawn_support
import support/connection_rule_support as support
import support/route_walk_support as route_support
import tools/owned_test
import unit/cast/cast_support

/// The loop of 10 s over 100 units.
fn loop() -> store.Key {
  route_support.installed([route_support.plain(spawn: 1, mode: 2, speed: 10.0)])
}

/// A patroller of spawn 1 on the loop at its start, started at 0, seen by the players of these connections.
fn patrolling(
  viewers viewers: List(Int),
) -> #(State, QuietServiceStep(creature.Outgoing)) {
  started(
    spawn: spawn_support.battle_beast(number: 1, x: 0.0),
    book: Some(loop()),
    viewers:,
  )
}

fn started(
  spawn spawn: creature_spawn.Spawn,
  book book: Option(store.Key),
  viewers viewers: List(Int),
) -> #(State, QuietServiceStep(creature.Outgoing)) {
  creature.step(
    route_support.creature_of(spawn:, book:, unit_id: 7, origin_ms: 0, viewers:),
    support.input_at_ms(ms: 0, event: OwnEvent(Started)),
  )
}

fn entry_of(state state: State, number number: Int) -> Option(Option(Int)) {
  case
    dict.get(
      creature_fight.entries(state: creature.fight(state)),
      map_support.address(number:),
    )
  {
    Ok(entry) -> Some(entry)
    Error(Nil) -> None
  }
}

fn entries_held(state state: State) -> Int {
  dict.size(creature_fight.entries(state: creature.fight(state)))
}

fn unseen(number number: Int) -> creature.Message {
  creature.Unseen(
    by: map_support.address(number:),
    generation: generation.first(),
  )
}

pub fn no_eligible_player_arms_no_timer_and_no_loop_test() -> Nil {
  use <- owned_test.run(60_000)
  // The control: a player on the line is eligible and the notice is armed for its entry.
  let #(state, _) = patrolling(viewers: [1])
  let #(armed, told) =
    route_support.tell(
      state:,
      at_ms: 1000,
      message: route_support.approached(
        number: 1,
        place: route_support.at(50.255),
        seq: 1,
      ),
    )
  assert creature.notice_armed(state: armed) == Some(4026)
    && route_support.timer_lines(taken: told) == ["start -1 after 3026"]
    as "a player the route reaches arms the notice at its entry"
  // Rows: what the creature and the player are, and the steps that follow its start. After each no entry is held,
  // nothing is armed or wanted, and no timer -1 ever runs.
  let player = route_support.at(50.255)
  let beast = spawn_support.battle_beast(number: 1, x: 0.0)
  let rows = [
    #("a player that is not near (only a move of a viewer)", {
      let #(state, begun) = patrolling(viewers: [1])
      let #(state, moved) =
        route_support.tell(
          state:,
          at_ms: 1000,
          message: route_support.moved(number: 1, x: 50.255, seq: 1),
        )
      #(state, [begun, moved])
    }),
    #("a player that is not a viewer", {
      let #(state, begun) = patrolling(viewers: [1])
      let #(state, noticed) =
        route_support.tell(
          state:,
          at_ms: 1000,
          message: route_support.approached(number: 2, place: player, seq: 1),
        )
      #(state, [begun, noticed])
    }),
    #("a player that died", {
      let #(state, begun) = patrolling(viewers: [1])
      let #(state, noticed) =
        route_support.tell(
          state:,
          at_ms: 1000,
          message: route_support.approached(number: 1, place: player, seq: 1),
        )
      let #(state, died) =
        route_support.tell(
          state:,
          at_ms: 1500,
          message: creature.PlayerDied(by: map_support.address(number: 1)),
        )
      #(state, [begun, noticed, died])
    }),
    #("a player that entered stealth", {
      let #(state, begun) = patrolling(viewers: [1])
      let #(state, noticed) =
        route_support.tell(
          state:,
          at_ms: 1000,
          message: route_support.approached(number: 1, place: player, seq: 1),
        )
      let #(state, gone) =
        route_support.tell(
          state:,
          at_ms: 1500,
          message: creature.Withdrew(by: map_support.address(number: 1)),
        )
      #(state, [begun, noticed, gone])
    }),
    #("a player that left its sight", {
      let #(state, begun) = patrolling(viewers: [1])
      let #(state, noticed) =
        route_support.tell(
          state:,
          at_ms: 1000,
          message: route_support.approached(number: 1, place: player, seq: 1),
        )
      let #(state, gone) =
        route_support.tell(state:, at_ms: 1500, message: unseen(number: 1))
      #(state, [begun, noticed, gone])
    }),
    #("a creature that walks no route", {
      let #(state, begun) = started(spawn: beast, book: None, viewers: [1])
      let #(state, noticed) =
        route_support.tell(
          state:,
          at_ms: 1000,
          message: route_support.approached(
            number: 1,
            place: route_support.at(500.0),
            seq: 1,
          ),
        )
      #(state, [begun, noticed])
    }),
    #("a creature that does not fight", {
      let #(state, begun) =
        started(
          spawn: Spawn(
            ..beast,
            combat: creature_combat.Combat(..beast.combat, fights: False),
          ),
          book: Some(loop()),
          viewers: [1],
        )
      let #(state, noticed) =
        route_support.tell(
          state:,
          at_ms: 1000,
          message: route_support.approached(number: 1, place: player, seq: 1),
        )
      #(state, [begun, noticed])
    }),
    #("a creature that was killed", {
      let #(state, begun) = patrolling(viewers: [1])
      let #(state, killed) =
        route_support.tell(
          state:,
          at_ms: 1000,
          message: route_support.strike(
            from_x: 12.0,
            damage: 1000,
            controls: [],
          ),
        )
      let #(state, noticed) =
        route_support.tell(
          state:,
          at_ms: 1500,
          message: route_support.approached(number: 1, place: player, seq: 2),
        )
      #(state, [begun, killed, noticed])
    }),
  ]
  list.each(rows, fn(row) {
    let #(name, #(state, steps)) = row
    assert creature.notice_armed(state:) == None
      && creature.notice_wanted(state:, now_ms: 1600) == None
      as { name <> ": nothing is armed or wanted" }
    assert entries_held(state:) == 0
      && !list.contains(route_support.running(steps:), -1)
      as { name <> ": no entry is held and timer -1 does not run" }
    // A notice firing that is waiting does nothing and arms nothing: no loop.
    let #(state, late) =
      route_support.fire(state:, at_ms: 20_000, timer: TimerId(-1))
    assert route_support.timer_lines(taken: late) == []
      && creature.notice_armed(state:) == None
      as { name <> ": a firing finds nothing to do and starts no timer" }
  })
}

pub fn a_moved_player_searches_that_player_only_and_an_unchanged_earliest_makes_no_restart_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, _) = patrolling(viewers: [1, 2])
  // The first player's entry arms the timer for it.
  let #(state, first) =
    route_support.tell(
      state:,
      at_ms: 1000,
      message: route_support.approached(
        number: 1,
        place: route_support.at(50.255),
        seq: 1,
      ),
    )
  assert entry_of(state:, number: 1) == Some(Some(4026))
    && route_support.timer_lines(taken: first) == ["start -1 after 3026"]
    as "the first player: an entry, and the timer started for it"
  // A second player whose entry is later: held, and the timer is not restarted.
  let #(state, second) =
    route_support.tell(
      state:,
      at_ms: 1100,
      message: route_support.approached(
        number: 2,
        place: route_support.at(80.255),
        seq: 1,
      ),
    )
  assert entry_of(state:, number: 2) == Some(Some(7026))
    && entry_of(state:, number: 1) == Some(Some(4026))
    && route_support.timer_lines(taken: second) == []
    && creature.notice_armed(state:) == Some(4026)
    as "a later entry of another player makes no cancel and no start"
  // The first player moves 10 along: its entry moves, the second's does not, and the timer follows.
  let #(state, moved) =
    route_support.tell(
      state:,
      at_ms: 1200,
      message: route_support.moved(number: 1, x: 60.255, seq: 2),
    )
  assert entry_of(state:, number: 1) == Some(Some(5026))
    && entry_of(state:, number: 2) == Some(Some(7026))
    && route_support.timer_lines(taken: moved)
    == ["cancel -1", "start -1 after 3826"]
    as "only the moved player's entry changes; the earliest moved, so the timer restarts once"
  // The second player moves: its entry changes and the earliest is the same, so nothing restarts.
  let #(state, moved) =
    route_support.tell(
      state:,
      at_ms: 1300,
      message: route_support.moved(number: 2, x: 90.255, seq: 2),
    )
  assert entry_of(state:, number: 2) == Some(Some(8026))
    && entry_of(state:, number: 1) == Some(Some(5026))
    && route_support.timer_lines(taken: moved) == []
    && creature.notice_armed(state:) == Some(5026)
    as "the other player's move leaves the earliest entry and the timer alone"
  // An older move (a lower seq) changes no place, so no entry.
  let #(state, stale) =
    route_support.tell(
      state:,
      at_ms: 1400,
      message: route_support.moved(number: 1, x: 20.0, seq: 1),
    )
  assert entry_of(state:, number: 1) == Some(Some(5026))
    && route_support.timer_lines(taken: stale) == []
    as "a move older than the one held changes nothing"
  // The same notice again (the same seq): the same entry, no restart.
  let #(state, again) =
    route_support.tell(
      state:,
      at_ms: 1500,
      message: route_support.approached(
        number: 1,
        place: route_support.at(60.255),
        seq: 2,
      ),
    )
  assert entry_of(state:, number: 1) == Some(Some(5026))
    && route_support.timer_lines(taken: again) == []
    && creature.notice_armed(state:) == Some(5026)
    as "a repeated notice with an unchanged earliest entry restarts nothing"
}

pub fn withdrew_died_and_unseen_take_the_entry_out_and_the_timer_follows_the_rest_test() -> Nil {
  use <- owned_test.run(60_000)
  let leaving = [
    #("Withdrew", creature.Withdrew(by: map_support.address(number: 1))),
    #("PlayerDied", creature.PlayerDied(by: map_support.address(number: 1))),
    #("Unseen", unseen(number: 1)),
  ]
  list.each(leaving, fn(row) {
    let #(name, message) = row
    let #(state, _) = patrolling(viewers: [1, 2])
    let #(state, _) =
      route_support.tell(
        state:,
        at_ms: 1000,
        message: route_support.approached(
          number: 1,
          place: route_support.at(50.255),
          seq: 1,
        ),
      )
    let #(state, _) =
      route_support.tell(
        state:,
        at_ms: 1100,
        message: route_support.approached(
          number: 2,
          place: route_support.at(80.255),
          seq: 1,
        ),
      )
    assert creature.notice_armed(state:) == Some(4026)
      as { name <> ": the earliest entry is armed" }
    // The earliest player leaves: its entry goes, the timer moves to the rest.
    let #(state, left) = route_support.tell(state:, at_ms: 2000, message:)
    assert entry_of(state:, number: 1) == None
      && entry_of(state:, number: 2) == Some(Some(7026))
      && route_support.timer_lines(taken: left)
      == ["cancel -1", "start -1 after 5026"]
      as { name <> ": the entry leaves and the timer follows the later one" }
    // The last leaves: the timer is cancelled and nothing is armed.
    let #(state, last) =
      route_support.tell(state:, at_ms: 2500, message: case name {
        "Withdrew" -> creature.Withdrew(by: map_support.address(number: 2))
        "PlayerDied" -> creature.PlayerDied(by: map_support.address(number: 2))
        _ -> unseen(number: 2)
      })
    assert entries_held(state:) == 0
      && creature.notice_armed(state:) == None
      && route_support.timer_lines(taken: last) == ["cancel -1"]
      as { name <> ": the last entry leaves and the timer is cancelled" }
  })
}

pub fn a_late_notice_firing_after_the_creature_walked_past_arms_the_next_entry_without_a_tight_loop_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, _) = patrolling(viewers: [1])
  let #(state, _) =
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
    as "the entry is armed for 4,026"
  // The firing comes at 7,000, long after: the creature is at x = 70, 20 from the player.
  let #(state, late) =
    route_support.fire(state:, at_ms: 7000, timer: TimerId(-1))
  assert !route_support.fights(state:)
    && route_support.notice_news(taken: late) == []
    as "it walked past: no fight"
  assert creature.notice_armed(state:) == Some(14_026)
    && route_support.timer_lines(taken: late) == ["start -1 after 7026"]
    && entry_of(state:, number: 1) == Some(Some(14_026))
    as "the next entry, a period on, is armed from now: strictly later than the firing"
  // The same firing again in the same millisecond finds the same: it arms once more for a later time and never for now.
  let #(state, again) =
    route_support.fire(state:, at_ms: 7000, timer: TimerId(-1))
  assert creature.notice_armed(state:) == Some(14_026)
    && route_support.timer_lines(taken: again) == ["start -1 after 7026"]
    as "a firing never arms the timer for the time it fired at"
  // The firing at the second entry's time strikes.
  let #(state, struck) =
    route_support.fire(state:, at_ms: 14_026, timer: TimerId(-1))
  assert route_support.fights(state:)
    && list.contains(route_support.notice_news(taken: struck), "0x908(10, 1)")
    as "and at the next entry the player is struck"
}

/// A creature with a player at x = 50.255 and one at x = 100 away from it, each noticed, the first due at 4,026.
fn two_players() -> State {
  let #(state, _) = patrolling(viewers: [1, 2])
  let #(state, _) =
    route_support.tell(
      state:,
      at_ms: 1000,
      message: route_support.approached(
        number: 1,
        place: route_support.at(50.255),
        seq: 1,
      ),
    )
  let #(state, _) =
    route_support.tell(
      state:,
      at_ms: 1100,
      message: route_support.approached(
        number: 2,
        place: route_support.at(-60.0),
        seq: 1,
      ),
    )
  state
}

pub fn another_players_message_at_the_due_millisecond_still_strikes_the_still_player_test() -> Nil {
  use <- owned_test.run(60_000)
  let other_moves = [
    #(
      "a move of the other player",
      route_support.moved(number: 2, x: -61.0, seq: 2),
    ),
    #(
      "a notice of the other player",
      route_support.approached(
        number: 2,
        place: route_support.at(-62.0),
        seq: 2,
      ),
    ),
  ]
  list.each(other_moves, fn(row) {
    let #(name, message) = row
    // The control: one millisecond before the entry the same message strikes nobody.
    let #(before, _) =
      route_support.tell(state: two_players(), at_ms: 4025, message:)
    assert !route_support.fights(state: before)
      as { name <> " at the entry minus 1 ms: the player is 10.005 away" }
    // At the entry the still player is struck at that step.
    let #(state, struck) =
      route_support.tell(state: two_players(), at_ms: 4026, message:)
    assert route_support.fights(state:)
      && list.contains(route_support.notice_news(taken: struck), "0x908(10, 1)")
      as { name <> " at the entry: the still player is the target" }
    assert list.contains(route_support.timer_lines(taken: struck), "cancel -1")
      && creature.notice_armed(state:) == None
      as { name <> ": the timer is cancelled with the route" }
    // The firing that was waiting arrives after: it does nothing.
    let #(_, late) = route_support.fire(state:, at_ms: 4026, timer: TimerId(-1))
    assert route_support.timer_lines(taken: late) == []
      && route_support.said(taken: late) == []
      as { name <> ": the waiting firing finds a fight and does nothing" }
  })
}

pub fn withdrew_or_unseen_of_another_player_at_the_due_millisecond_still_strikes_the_still_player_test() -> Nil {
  use <- owned_test.run(60_000)
  let leaving = [
    #("Withdrew", creature.Withdrew(by: map_support.address(number: 2))),
    #("Unseen", unseen(number: 2)),
    #("PlayerDied", creature.PlayerDied(by: map_support.address(number: 2))),
  ]
  list.each(leaving, fn(row) {
    let #(name, message) = row
    let #(before, _) =
      route_support.tell(state: two_players(), at_ms: 4025, message:)
    assert !route_support.fights(state: before)
      as { name <> " at the entry minus 1 ms: no fight" }
    let #(state, struck) =
      route_support.tell(state: two_players(), at_ms: 4026, message:)
    assert route_support.fights(state:)
      && list.contains(route_support.notice_news(taken: struck), "0x908(10, 1)")
      as {
        name <> " of the other player at the entry: the still player is struck"
      }
  })
}

pub fn a_still_player_at_a_one_way_start_node_is_struck_at_the_restart_test() -> Nil {
  use <- owned_test.run(60_000)
  // A one-way route of 10 s over 100: the walk ends at x = 100 and the next pass starts at x = 0 at 10,000 ms. A
  // player 8 behind the start node is never within 10 of the walk, which is at 30 when it is noticed.
  let book =
    route_support.installed([
      route_support.plain(spawn: 1, mode: 0, speed: 10.0),
    ])
  let #(state, begun) =
    started(
      spawn: spawn_support.battle_beast(number: 1, x: 0.0),
      book: Some(book),
      viewers: [1],
    )
  let #(state, noticed) =
    route_support.tell(
      state:,
      at_ms: 3000,
      message: route_support.approached(
        number: 1,
        place: route_support.at(-8.0),
        seq: 1,
      ),
    )
  assert !route_support.fights(state:)
    && creature.notice_armed(state:) == None
    && !list.contains(route_support.running(steps: [begun, noticed]), -1)
    as "within the pass no entry is held: the end of the pass is not searched and the player is not in range"
  let #(state, restarted) =
    route_support.fire(state:, at_ms: 10_000, timer: TimerId(0))
  assert route_support.fights(state:)
    && list.contains(
      route_support.notice_news(taken: restarted),
      "0x908(10, 1)",
    )
    as "at the restart the creature stands at the start node and the player is within range: struck at that step"
  assert !list.contains(
      route_support.running(steps: [begun, noticed, restarted]),
      0,
    )
    && !list.contains(
      route_support.running(steps: [begun, noticed, restarted]),
      -1,
    )
    as "the fight leaves no route timer and no notice timer running"
}

pub fn a_speed_change_on_a_routed_path_changes_nothing_and_arms_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, _) = patrolling(viewers: [1])
  let #(state, _) =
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
    as "the control: the entry is armed"
  let before = creature_fight.entries(state: creature.fight(state))
  let #(state, changed) =
    route_support.tell(
      state:,
      at_ms: 2000,
      message: creature.ModifierStarts(
        by: map_support.address(number: 9),
        source: cast_support.source_of(cast_id: 1, effect_id: 1901),
        modifier: Change(
          property: UnitProperty2Id(100),
          mode: 1,
          multiplier: 0.5,
          flat: 0.0,
          per_level: 0.0,
        ),
      ),
    )
  assert route_support.timer_lines(taken: changed) == []
    && creature_fight.entries(state: creature.fight(state)) == before
    && creature.notice_armed(state:) == Some(4026)
    && !route_support.fights(state:)
    as "a snare leaves the walk, the entries and the timer as they were"
}
