//// What the map does to start the unit of each join and to end it, run as the pure rule it is
//// (the Design, 4.2 and D9): the join ends its step in `StartUnit`, the answer and the
//// sends are the step that takes the unit's start, a start that failed is answered
//// `UnitFailedToStart` with nobody told, a leave and a second join tell the unit `Left`, and a
//// unit that ends is removed as a connection that ended was. Expected values are the Design's
//// sequences; the unit's launch is read against what the join carried.

import genesis_prime/map/message.{Joined} as map_message
import genesis_prime/platform/step/step.{
  type QuietServiceStep, OwnEvent, WatchEnded,
}
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import support/connection_rule_support as support
import support/join_support
import support/map_spawn_support as spawns
import support/recording_support
import tools/owned_test

/// The kind of each effect of a step, in order.
fn kinds(taken: QuietServiceStep(map_message.Outgoing)) -> List(String) {
  list.map(support.effects_of(taken), fn(effect) {
    case effect {
      step.OwnEffect(step.StartUnit(..)) -> "StartUnit"
      step.Watch(..) -> "Watch"
      step.Unwatch(..) -> "Unwatch"
      step.OwnEffect(step.Reply(answer: Joined(..), ..)) -> "Joined"
      step.OwnEffect(step.Reply(answer: map_message.Left, ..)) -> "Left"
      step.OwnEffect(step.Reply(answer: map_message.UnitFailedToStart(..), ..)) ->
        "UnitFailedToStart"
      step.OwnEffect(step.Reply(..)) -> "Reply"
      step.OwnEffect(step.Send(to: step.Unit(_), message: map_message.Left)) ->
        "Left to a unit"
      step.OwnEffect(step.Send(to: step.Unit(_), ..)) -> "Send to a unit"
      step.OwnEffect(step.Send(..)) -> "Send"
      step.OwnEffect(step.StartCreature(..))
      | step.OwnEffect(step.StartServiceTimer(..))
      | step.OwnEffect(step.CancelServiceTimer(..)) -> "other"
      step.Log(..) -> "Log"
      step.Stop -> "Stop"
    }
  })
}

pub fn a_join_starts_the_unit_before_its_answer_and_its_sends_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) =
    spawns.join(
      state: spawns.started_with_spawns(spawns: []),
      at_ms: 6000,
      connection: 1,
      x: 0.0,
    )
  let #(state, first) =
    spawns.join_unstarted(
      state:,
      at_ms: 6100,
      connection: 2,
      x: 10.0,
      alive: True,
      hidden: set.new(),
    )
  assert kinds(first) == ["StartUnit"]
    as "the join's own step ends in the unit's start: nothing is answered or sent yet"
  let assert Ok(#(watch, address)) = spawns.started_unit(first)
  let assert [
    step.OwnEffect(step.StartUnit(launch: map_message.StartsUnit(launch:), ..)),
  ] = support.effects_of(first)
  assert launch.link == step.ConnectionId(2)
    as "the unit's link is the joiner's connection"
  assert launch.ordinal == 1 as "the accept ordinal the join carried"
  assert launch.start == join_support.start() as "the start the join carried"
  assert launch.placement.address == address
    as "the placement names the address the map issued"
  let #(_, second) =
    spawns.feed(state:, at_ms: 6100, event: OwnEvent(step.UnitStarted(watch:)))
  assert kinds(second) == ["Joined", "Send to a unit", "Send to a unit"]
    as "the step that takes the start answers the join, then sends each pair's notice"
  assert spawns.joined_address(second) == Ok(address)
    as "the answer names the unit that runs"
}

pub fn a_join_whose_unit_does_not_start_is_answered_unit_failed_to_start_and_never_joined_and_leaves_the_players_and_the_viewers_sight_as_they_were_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) =
    spawns.join(
      state: spawns.started_with_spawns(spawns: []),
      at_ms: 6000,
      connection: 1,
      x: 0.0,
    )
  let #(state, first) =
    spawns.join_unstarted(
      state:,
      at_ms: 6100,
      connection: 2,
      x: 10.0,
      alive: True,
      hidden: set.new(),
    )
  let assert Ok(#(watch, _)) = spawns.started_unit(first)
  let #(state, failed) =
    spawns.feed(
      state:,
      at_ms: 6100,
      event: OwnEvent(step.UnitNotStarted(watch:, reason: "no supervisor")),
    )
  assert kinds(failed) == ["Log", "UnitFailedToStart"]
    as "an error line and the answer: no Joined, no notice to the player in sight"
  let assert [#(_, map_message.UnitFailedToStart(reason:))] =
    support.replies(failed)
  assert reason == "no supervisor"
  let #(_, moved) = spawns.move(state:, at_ms: 6200, connection: 1, x: 20.0)
  assert spawns.sends(moved) == []
    as "the player in sight was told nothing of the joiner, so its move is told to no one"
}

pub fn a_second_join_of_one_link_ends_the_first_unit_with_left_and_starts_another_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, first) =
    spawns.join(
      state: spawns.started_with_spawns(spawns: []),
      at_ms: 6000,
      connection: 1,
      x: 0.0,
    )
  let assert Ok(first_address) = spawns.joined_address(first)
  let #(_, again) =
    spawns.join_unstarted(
      state:,
      at_ms: 6100,
      connection: 1,
      x: 0.0,
      alive: True,
      hidden: set.new(),
    )
  assert kinds(again) == ["Left to a unit", "Unwatch", "StartUnit"]
    as "the first unit is told it was taken out and unwatched before the second is started"
  let assert Ok(#(_, second_address)) = spawns.started_unit(again)
  assert second_address != first_address
    as "the second unit has an address the map never gave"
}

pub fn a_leave_tells_the_unit_left_and_answers_left_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, joined) =
    spawns.join(
      state: spawns.started_with_spawns(spawns: []),
      at_ms: 6000,
      connection: 1,
      x: 0.0,
    )
  let assert Ok(address) = spawns.joined_address(joined)
  let #(_, left) = spawns.leave(state:, at_ms: 6100, connection: 1)
  assert kinds(left) == ["Left to a unit", "Unwatch", "Left"]
    as "the unit is told it was taken out, its watch dropped, and the leave answered last"
  assert spawns.sends(left) == [#(step.Unit(address), map_message.Left)]
    as "the notice is for the leaver's unit"
}

pub fn a_unit_that_ends_removes_its_player_as_a_connection_that_ended_did_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, joined) =
    spawns.join(
      state: spawns.started_with_spawns(spawns: []),
      at_ms: 6000,
      connection: 1,
      x: 0.0,
    )
  let assert Ok(watch) = spawns.watch_of(joined)
  let #(state, second) =
    spawns.join(state:, at_ms: 6100, connection: 2, x: 10.0)
  let assert Ok(second_address) = spawns.joined_address(second)
  let #(state, ended) =
    spawns.feed(state:, at_ms: 6200, event: WatchEnded(watch, step.Crashed))
  assert !list.contains(kinds(ended), "Left to a unit")
    as "a unit that ended is told nothing"
  assert list.map(spawns.sends(ended), fn(sent) { sent.0 })
    == [
      step.Unit(second_address),
      step.Unit(second_address),
      step.Unit(second_address),
    ]
    as "the player that saw it is told, in three notices, that it is unwatched, unseen and gone"
  let #(_, again) = spawns.leave(state:, at_ms: 6300, connection: 1)
  assert kinds(again) == ["Log", "Left"]
    as "the ended unit's player is no longer in the map"
}

pub fn a_start_outcome_no_join_waits_for_is_logged_and_changes_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  let state = spawns.started_with_spawns(spawns: [])
  let #(_, started) =
    spawns.feed(
      state:,
      at_ms: 6000,
      event: OwnEvent(step.UnitStarted(watch: step.WatchId(99))),
    )
  assert kinds(started) == ["Log"]
  let #(_, failed) =
    spawns.feed(
      state:,
      at_ms: 6000,
      event: OwnEvent(step.UnitNotStarted(watch: step.WatchId(99), reason: "x")),
    )
  assert kinds(failed) == ["Log"]
  Nil
}

pub fn a_join_carries_its_writer_into_the_units_launch_test() -> Nil {
  use <- owned_test.run(5000)
  use folder <- recording_support.in_folder
  // Rows: a join of a recorded connection carries its writer and the unit's launch holds it; a
  // join of one that is not recorded carries none and the launch holds none. The map only
  // copies it: it never calls it.
  let #(writer, _path) =
    recording_support.started_writer(
      folder:,
      answer_ms: recording_support.answer_ms,
      failed: fn(_error) { Nil },
    )
  list.each([Some(writer), None], fn(carried) {
    let #(_state, first) =
      spawns.join_unstarted_recorded(
        state: spawns.started_with_spawns(spawns: []),
        at_ms: 6100,
        connection: 2,
        x: 10.0,
        alive: True,
        hidden: set.new(),
        writer: carried,
      )
    let assert [
      step.OwnEffect(step.StartUnit(launch: map_message.StartsUnit(launch:), ..)),
    ] = support.effects_of(first)
      as "the join's step ends in the unit's start"
    assert launch.writer == carried
      as "the launch holds the writer the join carried"
  })
}
