//// The game connection's rule (`genesis_prime/connection/connection`) when a save of the player's
//// place gets no answer: the same request is asked again after a wait
//// (`genesis_prime/shared/player/save_retry`), as the pure function the rule is, with the time
//// of each input given. Expected values come from these places.
//// - The step's design table (`save_retry`): an end asks again while more than the wait is left
////   of its budget, a periodic save asks again until its fifth ask, a refusal is never asked
////   again, and a saved answer ends the save.
//// - The budget: an end has `settings.ask_deadline_ms` (4000 ms in these tests) from the input
////   that began it, and a stop's deadline can be sooner; the connection writes 0x036A after the
////   save lands or the budget ends (`state.end_with`), and writes it once, for the first cause.
//// - The same request is asked again: the same epoch and the same save number, so a request that
////   committed answers `NothingSaved` and one that did not commits now (`place_save`).
//// - 0x036A's reasons: opcode 0x1400168a0, 19 is 'This account has been disconnected', 8
////   the lost user server.
//// - A camp's save is asked again five times in all with the player held: the client's frames
////   wait, as during the ask itself.
//// - The delete of an item that ran out holds no player: with no answer the item stays and its
////   timer asks again a save period later (`place_save.save_period_ms`). `delete_character_item.sql`
////   deletes no row when an earlier ask did, or when a newer login holds the character, whose load
////   deletes the item (`delete_expired_character_items.sql`), so "not saved" is the item gone.
//// - An end the unit's last message brings gets the settings' ask deadline as its budget, from
////   the input that asked its save.

import character/world_entry_support
import genesis_prime/character/character_rule
import genesis_prime/character/message as character_message
import genesis_prime/connection/connection as game_connection
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/disconnect_reason.{
  AccountDisconnected, LostUserServer,
}
import genesis_prime/data/world/start_place
import genesis_prime/map/message as map_message
import genesis_prime/platform/socket/exchange as connection_exchange
import genesis_prime/platform/step/step.{
  type ConnectionEvent, type ConnectionStep, type Event, type TimerId,
  CancelTimer, LogInfo, LogWarning, OwnEffect, OwnEvent, StartTimer, TimerFired,
  TimerId, WatchEnded, WatchId,
}
import genesis_prime/platform/store/store
import genesis_prime/shared/player/after_save
import genesis_prime/shared/player/place_save
import genesis_prime/shared/unit/unit_report
import genesis_prime/unit/exchange.{
  type Answer, type Message, type Request, FromMap, SentToCharacter,
}
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import shared/item/item_expiry_support
import support/character_rule_driver_support as driver
import support/connection_rule_support as support
import support/facts_support
import support/game_connection_support as game
import tools/owned_test
import unit/life/player_life_support

type Taken =
  #(game_connection.State, ConnectionStep(Request))

/// The end's budget: the input's time and the settings' ask deadline.
const ends_by_ms = 5000

/// The causes that end the connection in the world and write a notice or none: a client's
/// close writes none, a takeover writes 0x036A with reason 19.
fn end_causes() -> List(#(String, Event(ConnectionEvent(Message, Answer)))) {
  [
    #("a client close", OwnEvent(step.PeerClosed)),
    #("a takeover", game.taken_over()),
  ]
}

fn begun(event: Event(ConnectionEvent(Message, Answer))) -> Taken {
  game.feed(game.in_world(), event)
}

fn at(
  state state: game_connection.State,
  ms ms: Int,
  event event: Event(ConnectionEvent(Message, Answer)),
) -> Taken {
  game.step(
    state:,
    input: step.Input(
      now: step.Now(monotonic_ms: ms, filetime: game.filetime),
      event:,
    ),
  )
}

/// The answer to the ask `from` ends in, which reaches the connection at `ms`.
fn answered_at(
  from from: Taken,
  ms ms: Int,
  outcome outcome: step.Outcome(Answer),
) -> Taken {
  let assert Some(ask) = support.asked(from.1) as "the step ends in an ask"
  at(state: from.0, ms:, event: OwnEvent(step.Answered(ask: ask.ask, outcome:)))
}

/// `timer` fired at `ms`, at the tests' system time: `game.fired_at` gives system time 0, at
/// which no item has run out.
fn timer_at(
  state state: game_connection.State,
  timer timer: TimerId,
  ms ms: Int,
) -> Taken {
  at(state:, ms:, event: OwnEvent(TimerFired(timer)))
}

fn retry_timer_at(from from: Taken, ms ms: Int) -> Taken {
  timer_at(state: from.0, timer: connection_state.save_retry_timer, ms:)
}

fn after_a_tick() -> Taken {
  timer_at(state: game.in_world(), timer: TimerId(2), ms: 1000)
}

fn tick_at(from from: Taken, ms ms: Int) -> Taken {
  timer_at(state: from.0, timer: TimerId(2), ms:)
}

fn first_save() -> Request {
  game.save_asked(1, game.entry_place())
}

fn unavailable() -> step.Outcome(Answer) {
  let assert [outcome, ..] = game.no_answers()
  outcome
}

fn no_answer_in_time() -> step.Outcome(Answer) {
  step.NoAnswerInTime
}

/// Whether the step cancels the retry timer and then starts it for the wait: the shell ends a
/// connection that starts a timer id already running, so the start follows a cancel.
fn waits_to_ask_again(taken: ConnectionStep(Request)) -> Bool {
  let cancel = OwnEffect(CancelTimer(timer: connection_state.save_retry_timer))
  let start =
    OwnEffect(StartTimer(
      timer: connection_state.save_retry_timer,
      after_ms: 1000,
    ))
  let effects = support.effects_of(taken)
  list.contains(effects, start)
  && list.contains(
    list.take_while(effects, fn(effect) { effect != start }),
    cancel,
  )
}

fn starts_no_retry(taken: ConnectionStep(Request)) -> Bool {
  !list.contains(
    support.timers_started(taken),
    connection_state.save_retry_timer,
  )
}

fn warned(taken: ConnectionStep(Request), words: String) -> Bool {
  list.any(support.logs_of(step: taken, level: LogWarning), fn(line) {
    support.says(line:, words:)
  })
}

/// An end that has ended: nothing asked, the connection stopped, and a 0x036A of reason 19 for a
/// takeover and none for a close.
fn ended_with_notice(taken: ConnectionStep(Request), notice: Bool) -> Nil {
  assert support.asked(taken) == None as "an ended connection asks nothing more"
  assert support.stops(taken) as "the connection stops"
  assert starts_no_retry(taken) as "no wait is started for an end that is over"
  case notice {
    True -> {
      assert game.disconnect(taken, game.keyed()) == AccountDisconnected
        as "0x1400168a0: 19 is 'This account has been disconnected'"
    }
    False -> {
      assert support.writes(taken) == []
        as "a client that is gone is written nothing"
    }
  }
}

// ---- an end's save that got no answer ----

pub fn an_end_save_answered_unavailable_is_asked_again_with_the_same_number_after_the_wait_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(end_causes(), fn(cause) {
    let #(name, event) = cause
    list.each(game.no_answers(), fn(outcome) {
      let first = begun(event)
      assert game.ask_request(first.1) == first_save()
        as { name <> ": the end asks the save, numbered 1" }
      let waiting = answered_at(from: first, ms: 1000, outcome:)
      assert support.asked(waiting.1) == None
        as { name <> ": nothing is asked while the end waits" }
      assert !support.stops(waiting.1) && support.writes(waiting.1) == []
        as {
          name <> ": the notice is not written and the connection does not stop"
        }
      assert waits_to_ask_again(waiting.1)
        as {
          name
          <> ": the retry timer is cancelled and started for the wait of 1000 ms"
        }
      let again = retry_timer_at(from: waiting, ms: 2000)
      assert game.ask_request(again.1) == first_save()
        as {
          name <> ": the same request is asked again, with the same save number"
        }
      let assert Some(ask) = support.asked(again.1)
      assert ask.deadline_ms == ends_by_ms
        as {
          name
          <> ": the ask's deadline is the end's budget, not a whole ask deadline"
        }
    })
  })
}

pub fn an_end_save_answered_after_a_retry_writes_the_notice_and_stops_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(end_causes(), fn(cause) {
    let #(name, event) = cause
    let waiting =
      answered_at(from: begun(event), ms: 1000, outcome: unavailable())
    let again = retry_timer_at(from: waiting, ms: 2000)
    let done = answered_at(from: again, ms: 2000, outcome: game.place_saved())
    ended_with_notice(done.1, name == "a takeover")
  })
}

pub fn an_end_save_answered_nothing_saved_after_a_retry_ends_with_a_note_and_no_more_asks_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(end_causes(), fn(cause) {
    let #(name, event) = cause
    let waiting =
      answered_at(from: begun(event), ms: 1000, outcome: unavailable())
    let again = retry_timer_at(from: waiting, ms: 2000)
    let done =
      answered_at(
        from: again,
        ms: 2000,
        outcome: game.move_answered(store.NothingSaved),
      )
    ended_with_notice(done.1, name == "a takeover")
    assert list.any(support.logs_of(step: done.1, level: LogInfo), fn(line) {
      support.says(line:, words: "changed nothing")
    })
      as { name <> ": a request that already committed is a note, not a fault" }
  })
}

pub fn an_end_whose_time_is_spent_in_an_ask_or_in_the_retry_wait_warns_and_writes_the_notice_test() -> Nil {
  use <- owned_test.run(10_000)
  let takeover = game.taken_over()
  // The first ask spends the budget: no answer in time, at the budget's end.
  let spent_in_the_ask =
    answered_at(
      from: begun(takeover),
      ms: ends_by_ms,
      outcome: no_answer_in_time(),
    )
  ended_with_notice(spent_in_the_ask.1, True)
  assert warned(spent_in_the_ask.1, "unknown")
    as "an ask that gave no answer in time says whether the place was saved is unknown"
  // The answer leaves no more than the wait: asking again could not be answered.
  let little_left =
    answered_at(from: begun(takeover), ms: 4500, outcome: unavailable())
  ended_with_notice(little_left.1, True)
  assert warned(little_left.1, "was not saved")
    as "a place the store could not take says it was not saved"
  // The wait spends the budget: the timer fires with nothing left, so nothing is asked.
  let waiting =
    answered_at(from: begun(takeover), ms: 1000, outcome: unavailable())
  assert waits_to_ask_again(waiting.1)
  let spent_in_the_wait = retry_timer_at(from: waiting, ms: ends_by_ms)
  ended_with_notice(spent_in_the_wait.1, True)
  assert warned(spent_in_the_wait.1, "was not saved")
    as "a retry that fires with no time left asks nothing and warns"
}

fn refusals() -> List(#(String, store.MoveAnswer)) {
  [
    #("the place", store.PlaceRefused(constraint: "place_check")),
    #("a quest row", store.QuestLogRefused(constraint: "quest_check")),
    #("an action set", store.ActionSetRefused(constraint: "action_check")),
    #("the health", store.HealthRefused),
    #("the experience", store.ExperienceRefused),
  ]
}

pub fn a_refused_end_save_is_never_asked_again_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(refusals(), fn(refusal) {
    let #(name, answer) = refusal
    let done =
      answered_at(
        from: begun(game.taken_over()),
        ms: 1000,
        outcome: game.move_answered(answer),
      )
    ended_with_notice(done.1, True)
    assert list.length(support.logs_of(step: done.1, level: step.LogError)) == 1
      as { name <> ": the database's refusal is the one error line" }
    assert warned(done.1, "was not saved")
      as {
        name <> ": the end gives the save up and says the place was not saved"
      }
  })
}

pub fn an_end_save_answered_stopped_waiting_is_asked_again_after_the_wait_test() -> Nil {
  use <- owned_test.run(10_000)
  let waiting =
    answered_at(
      from: begun(game.taken_over()),
      ms: 1000,
      outcome: step.StoppedWaiting,
    )
  assert support.asked(waiting.1) == None && !support.stops(waiting.1)
    as "an end that the stop interrupted waits, as one that got no answer"
  assert waits_to_ask_again(waiting.1)
  let again = retry_timer_at(from: waiting, ms: 2000)
  assert game.ask_request(again.1) == first_save()
    as "the same request is asked again once the stop is delivered"
  let done = answered_at(from: again, ms: 2000, outcome: game.place_saved())
  ended_with_notice(done.1, True)
  // No time left: the stop's own budget is spent, so the end warns and writes its notice.
  let spent =
    answered_at(
      from: begun(game.taken_over()),
      ms: 4500,
      outcome: step.StoppedWaiting,
    )
  ended_with_notice(spent.1, True)
  assert warned(spent.1, "was not saved")
    as "an end with no time to ask again says the place was not saved"
}

pub fn a_periodic_save_answered_stopped_waiting_goes_on_and_the_stop_that_follows_saves_the_place_test() -> Nil {
  use <- owned_test.run(10_000)
  let ticked = after_a_tick()
  let stopped =
    answered_at(from: ticked, ms: 1000, outcome: step.StoppedWaiting)
  assert support.asked(stopped.1) == None && !support.stops(stopped.1)
    as "the player goes on in the world until the stop comes"
  assert starts_no_retry(stopped.1)
    as "a periodic save the stop interrupted is not asked again: the stop saves fresh"
  let stopping =
    at(state: stopped.0, ms: 1000, event: step.Stopping(deadline_ms: 4000))
  assert game.ask_request(stopping.1) == game.save_asked(2, game.entry_place())
    as "the stop saves the place, numbered after the save it interrupted"
  // A periodic save that got no answer waits to be asked again, and the stop that comes in the
  // wait takes a new number, which supersedes the request that waits.
  let waiting =
    answered_at(from: after_a_tick(), ms: 1000, outcome: unavailable())
  assert waits_to_ask_again(waiting.1)
  let stopping =
    at(state: waiting.0, ms: 2000, event: step.Stopping(deadline_ms: 5000))
  assert game.ask_request(stopping.1) == game.save_asked(2, game.entry_place())
    as "the stop's save takes the next number"
  assert list.contains(
    support.timers_cancelled(stopping.1),
    connection_state.save_retry_timer,
  )
    as "and cancels the wait of the request it supersedes"
}

// ---- a second cause while the end waits ----

pub fn a_second_stop_keeps_the_earlier_deadline_and_makes_no_new_pull_test() -> Nil {
  use <- owned_test.run(10_000)
  // The first end's budget is 5000 ms. A second stop whose deadline is later or equal changes
  // nothing; an earlier one shortens the budget. Each row's answer comes when 500 ms of the
  // budget the row ends with are left, so the row says whether the budget kept or shortened.
  let rows = [
    #("a later deadline", 9000, 4500, False),
    #("an equal deadline", 5000, 4500, False),
    #("an earlier deadline", 3000, 2500, False),
  ]
  list.each(rows, fn(row) {
    let #(name, deadline_ms, answered_ms, asks_again) = row
    let waiting =
      answered_at(
        from: begun(game.taken_over()),
        ms: 1000,
        outcome: unavailable(),
      )
    let second =
      at(state: waiting.0, ms: 1500, event: step.Stopping(deadline_ms:))
    assert support.asked(second.1) == None
      as { name <> ": a second stop makes no new save while the end waits" }
    assert !support.stops(second.1) && support.writes(second.1) == []
      as {
        name <> ": and ends nothing: the first end's notice is still to come"
      }
    let again = retry_timer_at(from: #(second.0, second.1), ms: 2000)
    let answered = case support.asked(again.1) {
      Some(_) ->
        answered_at(from: again, ms: answered_ms, outcome: unavailable())
      None -> again
    }
    assert { support.asked(answered.1) != None } == asks_again
      as { name <> ": the budget the end ends with is the earlier of the two" }
    ended_with_notice(answered.1, True)
  })
  // An earlier deadline that leaves no more time than the wait between asks: the retry waiting
  // for its timer is given up at the stop, so the end stops at its bound with the first notice.
  let waiting =
    answered_at(
      from: begun(game.taken_over()),
      ms: 1000,
      outcome: unavailable(),
    )
  let passed =
    at(state: waiting.0, ms: 1500, event: step.Stopping(deadline_ms: 1500))
  assert support.asked(passed.1) == None
    as "a stop whose deadline has passed asks nothing again"
  ended_with_notice(passed.1, True)
  // The pull phase: a second `Save` for an end while the first end's pull is out makes no new
  // pull (the character's guard) and no new number.
  let #(entered, rules) = driver.a_player_with(quests: [])
  let leaving =
    after_save.Leaving(notice: Some(disconnect_reason.LostUserServer))
  let #(pulling, pulled) =
    driver.steps(state: entered.character, rules:, messages: [
      character_message.Save(then: leaving),
    ])
  assert list.any(pulled, is_pull) as "the first end pulls the unit's report"
  let #(again, outs) =
    driver.steps(state: pulling, rules:, messages: [
      character_message.Save(then: leaving),
    ])
  assert !list.any(outs, is_pull) && !list.any(outs, is_ask)
    as "a second end pulls and asks nothing"
  assert again.pulling == pulling.pulling
    as "the pull out is the first's, with its number"
}

fn is_pull(out: character_rule.Out) -> Bool {
  case out {
    character_rule.ToUnit(..) -> True
    character_rule.Ask(..)
    | character_rule.AskMap(..)
    | character_rule.AskCopy(..)
    | character_rule.AsksReady(..)
    | character_rule.AskBy(..)
    | character_rule.ToLink(..)
    | character_rule.Log(..)
    | character_rule.Draw(..)
    | character_rule.SaveDone(..)
    | character_rule.Ends(..)
    | character_rule.StopsWaiting
    | character_rule.WaitsForTheStop
    | character_rule.Joins(..)
    | character_rule.CancelsStayTimers
    | character_rule.StartsSaveTimer
    | character_rule.StartsSaveRetry(..)
    | character_rule.CancelsSaveRetry
    | character_rule.StartsQuestResetTimer(..)
    | character_rule.StartsDailyLoginTimer(..)
    | character_rule.Invited(..)
    | character_rule.Grouped(..)
    | character_rule.Guilded(..)
    | character_rule.Channelled(..)
    | character_rule.Traded(..)
    | character_rule.Listed(..)
    | character_rule.MovesDeadline(..)
    | character_rule.Chatted(..)
    | character_rule.Online(..)
    | character_rule.ReadFriends(..)
    | character_rule.StartsFriendRound(..)
    | character_rule.RunCommand(..)
    | character_rule.Goes(..)
    | character_rule.StartsReportDeadline(..)
    | character_rule.CancelsReportDeadline(..)
    | character_rule.Fails(..)
    | character_rule.LooksUpInvited(..)
    | character_rule.Breaks(..) -> False
  }
}

fn is_ask(out: character_rule.Out) -> Bool {
  case out {
    character_rule.Ask(..) -> True
    _ -> False
  }
}

pub fn a_second_end_cause_during_the_end_retry_wait_writes_the_first_notice_and_one_save_only_test() -> Nil {
  use <- owned_test.run(10_000)
  let second_causes = [
    #("a client close", OwnEvent(step.PeerClosed)),
    #("a bug-class end", OwnEvent(step.Read(first_refused_message()))),
  ]
  list.each(second_causes, fn(cause) {
    let #(name, event) = cause
    let waiting =
      answered_at(
        from: begun(game.taken_over()),
        ms: 1000,
        outcome: unavailable(),
      )
    let second = at(state: waiting.0, ms: 1500, event:)
    assert support.asked(second.1) == None && !support.stops(second.1)
      as {
        name
        <> ": a second cause starts no save and stops nothing while the end waits"
      }
    let again = retry_timer_at(from: #(second.0, second.1), ms: 2000)
    assert game.ask_request(again.1) == first_save()
      as { name <> ": the one save is the same request asked again" }
    let done = answered_at(from: again, ms: 2000, outcome: game.place_saved())
    ended_with_notice(done.1, True)
  })
}

fn first_refused_message() -> BitArray {
  let assert [#(bytes, _), ..] = game.refused_messages()
  bytes
}

// ---- a periodic save that got no answer ----

pub fn a_periodic_save_answered_unavailable_is_asked_again_with_the_same_number_after_the_wait_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(game.no_answers(), fn(outcome) {
    let ticked = after_a_tick()
    assert game.ask_request(ticked.1) == first_save()
    let waiting = answered_at(from: ticked, ms: 1000, outcome:)
    assert support.asked(waiting.1) == None && !support.stops(waiting.1)
      as "the player goes on while the save waits"
    assert waits_to_ask_again(waiting.1)
    let again = retry_timer_at(from: waiting, ms: 2000)
    assert game.ask_request(again.1) == first_save()
      as "the same request is asked again, with the same save number"
    let done = answered_at(from: again, ms: 2000, outcome: game.place_saved())
    assert support.asked(done.1) == None && starts_no_retry(done.1)
      as "a save that landed needs nothing more"
  })
}

pub fn a_periodic_retry_gives_up_after_five_tries_and_the_player_goes_on_test() -> Nil {
  use <- owned_test.run(10_000)
  let ticked = after_a_tick()
  let #(last, asks) =
    list.fold([1, 2, 3, 4], #(ticked, 1), fn(so_far, _) {
      let #(asked, count) = so_far
      let waiting =
        answered_at(
          from: asked,
          ms: 1000 + count * 1000,
          outcome: unavailable(),
        )
      assert waits_to_ask_again(waiting.1)
        as "an ask short of the fifth waits to be asked again"
      let again = retry_timer_at(from: waiting, ms: 2000 + count * 1000)
      assert game.ask_request(again.1) == first_save()
        as "each ask is the same request"
      #(again, count + 1)
    })
  assert asks == 5 as "the request is asked five times in all"
  let given_up = answered_at(from: last, ms: 6000, outcome: unavailable())
  assert support.asked(given_up.1) == None && !support.stops(given_up.1)
    as "the fifth answer gives the save up and the player goes on"
  assert starts_no_retry(given_up.1) as "no sixth ask is waited for"
  assert warned(given_up.1, "was not saved")
    as "the give-up is a warning that says the place was not saved"
  let next = tick_at(from: given_up, ms: 61_000)
  assert game.ask_request(next.1) == game.save_asked(2, game.entry_place())
    as "the next save timer's tick saves with the next number"
}

pub fn a_periodic_retry_timer_that_fires_after_it_was_cancelled_asks_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  let waiting =
    answered_at(from: after_a_tick(), ms: 1000, outcome: unavailable())
  let again = retry_timer_at(from: waiting, ms: 1500)
  assert game.ask_request(again.1) == first_save()
    as "a retry timer that fires while its request waits asks it again"
  let waiting = answered_at(from: again, ms: 1500, outcome: unavailable())
  // The tick's save takes a new number and cancels the wait; its answer comes; the cancelled
  // timer's firing, already queued, reaches the connection afterwards.
  let saving =
    at(state: waiting.0, ms: 2000, event: OwnEvent(TimerFired(TimerId(2))))
  let saved = answered_at(from: saving, ms: 2000, outcome: game.place_saved())
  let late = retry_timer_at(from: saved, ms: 2500)
  assert support.asked(late.1) == None && !support.stops(late.1)
    as "a retry timer that fires after its request was superseded asks nothing"
  assert support.writes(late.1) == []
}

pub fn the_player_plays_on_while_a_periodic_save_waits_to_be_asked_again_test() -> Nil {
  use <- owned_test.run(10_000)
  let waiting =
    answered_at(from: after_a_tick(), ms: 1000, outcome: unavailable())
  let #(state, heard) = game.read(state: waiting.0, bytes: support.ping(4))
  assert support.writes(heard) == [support.pong(4)]
    as "a frame in the wait is routed at once, as no ask is out"
  let moved = game.moved_to(state:, x: 7.5, y: 8.5, z: 9.5)
  let again =
    at(
      state: moved,
      ms: 2000,
      event: OwnEvent(TimerFired(connection_state.save_retry_timer)),
    )
  assert game.ask_request(again.1) == first_save()
    as "the request waiting is the one asked, not a new save of the place the player moved to"
}

pub fn a_pause_during_a_periodic_retry_wait_clears_the_retry_and_cancels_its_timer_test() -> Nil {
  use <- owned_test.run(10_000)
  let waiting =
    answered_at(from: after_a_tick(), ms: 1000, outcome: unavailable())
  // The claim made again: Sessions ends its watch, the character is paused.
  let paused =
    at(state: waiting.0, ms: 1500, event: WatchEnded(WatchId(1), step.Crashed))
  assert list.contains(
    support.timers_cancelled(paused.1),
    connection_state.save_retry_timer,
  )
    as "the pause cancels the retry timer with the stay's other timers"
  // The wait to claim again ends: the claim is asked, and answered.
  let claiming =
    at(state: paused.0, ms: 1600, event: OwnEvent(TimerFired(TimerId(1))))
  let #(state, resumed) = game.claimed(state: claiming.0, taken: claiming.1)
  assert starts_no_retry(resumed)
    as "the resume starts no retry: the pause cleared it"
  let late =
    at(
      state:,
      ms: 2000,
      event: OwnEvent(TimerFired(connection_state.save_retry_timer)),
    )
  assert support.asked(late.1) == None
    as "a firing of the cancelled timer asks nothing"
}

pub fn a_pause_during_the_end_retry_wait_keeps_the_retry_timer_test() -> Nil {
  use <- owned_test.run(10_000)
  // A bug-class end leaves the link at Playing, so Sessions' end of watch still pauses the
  // character while the end's save waits to be asked again.
  let waiting =
    answered_at(
      from: begun(OwnEvent(step.Read(first_refused_message()))),
      ms: 1000,
      outcome: unavailable(),
    )
  assert waits_to_ask_again(waiting.1)
  let paused =
    at(state: waiting.0, ms: 1500, event: WatchEnded(WatchId(1), step.Crashed))
  assert !list.contains(
    support.timers_cancelled(paused.1),
    connection_state.save_retry_timer,
  )
    as "the pause leaves the timer of an end's wait running: the end's notice waits for it"
  let again = retry_timer_at(from: paused, ms: 2000)
  assert game.ask_request(again.1) == first_save()
    as "the timer fires and the end's request is asked again"
}

pub fn an_end_whose_retry_timer_is_lost_still_ends_by_its_deadline_with_the_first_notice_test() -> Nil {
  use <- owned_test.run(10_000)
  let first = begun(game.taken_over())
  assert list.contains(
    support.timers_started(first.1),
    connection_state.end_deadline_timer,
  )
    as "an end's save starts the timer of the end's deadline"
  let waiting = answered_at(from: first, ms: 1000, outcome: unavailable())
  assert waits_to_ask_again(waiting.1)
  // The retry timer never fires: the deadline's timer ends the end.
  let spent =
    at(
      state: waiting.0,
      ms: ends_by_ms,
      event: OwnEvent(TimerFired(connection_state.end_deadline_timer)),
    )
  ended_with_notice(spent.1, True)
  assert warned(spent.1, "was not saved")
    as "the end that ran out of time says its place was not saved"
}

pub fn a_second_cause_with_an_earlier_deadline_while_the_end_save_is_out_writes_the_first_notice_test() -> Nil {
  use <- owned_test.run(10_000)
  // A takeover's end has its save out; the server's stop gives the end an earlier deadline.
  let first = begun(game.taken_over())
  let stopped =
    at(state: first.0, ms: 1500, event: step.Stopping(deadline_ms: 3000))
  ended_with_notice(stopped.1, True)
}

// ---- a camp's save that got no answer ----

/// A message of the tests' unit for the player's character, taken at `ms`.
fn from_the_unit(
  state state: game_connection.State,
  ms ms: Int,
  message message: character_message.Message,
) -> Taken {
  at(
    state:,
    ms:,
    event: OwnEvent(
      step.Woken(message: SentToCharacter(
        stamp: step.Now(monotonic_ms: ms, filetime: game.filetime),
        from: game.own_address(),
        message:,
      )),
    ),
  )
}

pub fn a_camp_save_that_waits_holds_the_clients_frames_test() -> Nil {
  use <- owned_test.run(10_000)
  let camping =
    from_the_unit(
      state: game.in_world(),
      ms: 1000,
      message: character_message.Save(then: after_save.Camped),
    )
  let request = game.ask_request(camping.1)
  let waiting = answered_at(from: camping, ms: 1000, outcome: unavailable())
  assert waits_to_ask_again(waiting.1) && !support.stops(waiting.1)
    as "the camp's save waits to be asked again and the player stays"
  let #(state, heard) = game.read(state: waiting.0, bytes: support.ping(4))
  assert support.writes(heard) == []
    as "a frame sent in the wait is held, not answered"
  let again = retry_timer_at(from: #(state, heard), ms: 2000)
  assert game.ask_request(again.1) == request
    as "the same request is asked again"
  // The retry gets no answer either: the connection waits once more, and does not crash.
  let waiting = answered_at(from: again, ms: 2000, outcome: unavailable())
  assert waits_to_ask_again(waiting.1) && !support.stops(waiting.1)
  assert support.writes(waiting.1) == [] as "the frame is still held"
  let again = retry_timer_at(from: waiting, ms: 3000)
  let leaving = answered_at(from: again, ms: 3000, outcome: game.place_saved())
  let assert Some(ask) = support.asked(leaving.1)
    as "the save that lands is followed by the map's leave"
  assert ask.request != request && !support.stops(leaving.1)
}

pub fn a_unit_lost_in_a_camps_wait_begins_an_end_whose_save_replaces_the_camps_test() -> Nil {
  use <- owned_test.run(10_000)
  let camping =
    from_the_unit(
      state: game.in_world(),
      ms: 1000,
      message: character_message.Save(then: after_save.Camped),
    )
  let request = game.ask_request(camping.1)
  let waiting = answered_at(from: camping, ms: 1000, outcome: unavailable())
  let ending =
    from_the_unit(
      state: waiting.0,
      ms: 1500,
      message: character_message.UnitLost(from: game.own_address()),
    )
  assert game.ask_request(ending.1) != request as "a save of its own number"
  assert list.contains(
    support.timers_cancelled(ending.1),
    connection_state.save_retry_timer,
  )
    as "the camp's wait is over"
  assert list.contains(
    support.timers_started(ending.1),
    connection_state.end_deadline_timer,
  )
    as "the end has its deadline"
  let done = answered_at(from: ending, ms: 1500, outcome: game.place_saved())
  assert game.disconnect(done.1, game.keyed()) == LostUserServer
    as "the notice follows the save"
}

// ---- the save of an end the unit's last message brings ----

fn the_units_last_message() -> Taken {
  let assert character_message.UnitEnded(..) as ended =
    driver.unit_ended(game.own_address())
  let report =
    unit_report.Report(
      revision: 1_000_000,
      place: player_life_support.place(),
      health: Some(100),
    )
  from_the_unit(
    state: game.in_world(),
    ms: 1000,
    message: character_message.UnitEnded(..ended, report: Some(report)),
  )
}

fn not_saved_warnings(taken: ConnectionStep(Request)) -> Int {
  support.logs_of(step: taken, level: LogWarning)
  |> list.count(fn(line) { support.says(line:, words: "was not saved") })
}

pub fn a_save_the_units_last_message_brought_is_asked_again_before_the_notice_test() -> Nil {
  use <- owned_test.run(10_000)
  let first = the_units_last_message()
  let request = game.ask_request(first.1)
  assert list.contains(
    support.timers_started(first.1),
    connection_state.end_deadline_timer,
  )
    as "the save begins the end, with its deadline's timer"
  let waiting = answered_at(from: first, ms: 1000, outcome: unavailable())
  assert waits_to_ask_again(waiting.1)
  assert support.writes(waiting.1) == [] && !support.stops(waiting.1)
    as "no notice before the save lands"
  let again = retry_timer_at(from: waiting, ms: 2000)
  assert game.ask_request(again.1) == request as "the same request"
  let done = answered_at(from: again, ms: 2000, outcome: game.place_saved())
  assert game.disconnect(done.1, game.keyed()) == LostUserServer
    as "the notice follows the save that lands"
  assert not_saved_warnings(done.1) == 0
  // The budget spent: the answer leaves no more time than the wait between asks.
  let waiting =
    answered_at(
      from: the_units_last_message(),
      ms: 1000,
      outcome: unavailable(),
    )
  let again = retry_timer_at(from: waiting, ms: 2000)
  let spent = answered_at(from: again, ms: 4500, outcome: unavailable())
  assert game.disconnect(spent.1, game.keyed()) == LostUserServer
    as "one notice"
  assert not_saved_warnings(spent.1) == 1 as "one warning"
}

pub fn a_unit_that_fails_saves_the_place_it_reported_before_the_notice_test() -> Nil {
  use <- owned_test.run(10_000)
  let assert Ok(stood) =
    start_place.place(
      world_id: 3460,
      world_zone_id: 5967,
      x: 100.0,
      y: 0.0,
      z: 0.0,
      facing: start_place.unturned,
    )
    as "a place that is not the one the player entered at"
  let rows = [
    #("a failure told to the client", Some(LostUserServer)),
    #("a failure not told", None),
  ]
  list.each(rows, fn(row) {
    let #(name, notice) = row
    let failed =
      from_the_unit(
        state: game.in_world(),
        ms: 1000,
        message: character_message.UnitFailed(
          from: game.own_address(),
          text: "the unit failed",
          notice:,
          report: unit_report.Report(
            revision: 1_000_000,
            place: stood,
            health: Some(70),
          ),
        ),
      )
    let assert connection_exchange.AskStore(store.Move(store.SavePlace(
      place:,
      health:,
      ..,
    ))) = game.ask_request(failed.1)
      as name
    assert place == stood && health == Some(70)
      as {
        name <> ": the report of the failure is saved, and no unit is asked"
      }
    assert support.writes(failed.1) == []
      as { name <> ": nothing is told before the save lands" }
    let done = answered_at(from: failed, ms: 1000, outcome: game.place_saved())
    assert support.stops(done.1) as name
    case notice {
      Some(reason) -> {
        assert game.disconnect(done.1, game.keyed()) == reason as name
      }
      None -> {
        assert support.writes(done.1) == [] as name
      }
    }
  })
}

// ---- an item that runs out while the store does not answer ----

/// The connection in the world with the Novice set, one item of which ran out long ago.
fn with_an_item_run_out() -> game_connection.State {
  let character = game.world_character()
  let assert [first, ..rest] = world_entry_support.novice_items(character:)
  let expired =
    store.HeldItem(
      ..first,
      words: store.ItemWords(..first.words, expires_at_unix_ms: Some(1)),
    )
  game.entered_with_items(character:, saved_experience: None, items: [
    expired,
    ..rest
  ])
}

/// The step the item timer's firing ends in: the delete of the item that ran out is asked.
fn an_item_runs_out() -> Taken {
  timer_at(
    state: with_an_item_run_out(),
    timer: connection_state.item_expiry_timer,
    ms: 1000,
  )
}

fn items_answered(answer: store.ItemsAnswer) -> step.Outcome(Answer) {
  step.Answer(connection_exchange.FromStore(store.ForItems(answer)))
}

fn removes_the_item(taken: Taken) -> Bool {
  list.contains(game.written_ids(taken.1), 0x0148)
}

fn asks_the_item_again_later(taken: ConnectionStep(Request)) -> Bool {
  item_expiry_support.timers(taken:)
  == [#("cancel", 0), #("start", place_save.save_period_ms)]
}

pub fn an_item_that_runs_out_in_an_outage_is_asked_again_and_the_player_stays_test() -> Nil {
  use <- owned_test.run(10_000)
  // No answer to the delete, in each of the four ways: the player stays and is heard, the item
  // stays, and the item's timer asks the same delete a save period later. That ask's answer is
  // the item gone, "not saved" too: the first ask deleted the row and its answer was lost.
  let later_ms = 1000 + place_save.save_period_ms
  let ways = [
    "the store unavailable", "no store running", "no answer in time",
    "the store ended",
  ]
  let later = [
    #("then saved", store.ItemsSaved),
    #("then no row", store.ItemsNotSaved),
  ]
  list.each(list.zip(ways, game.no_answers()), fn(unsaved) {
    let #(way, outcome) = unsaved
    list.each(later, fn(row) {
      let #(said, answer) = row
      let name = way <> ", " <> said
      let first = an_item_runs_out()
      let request = game.ask_request(first.1)
      let unanswered = answered_at(from: first, ms: 1000, outcome:)
      assert !support.stops(unanswered.1) && support.asked(unanswered.1) == None
        as { name <> ": the player stays and nothing is asked at once" }
      assert !removes_the_item(unanswered) as { name <> ": the item stays" }
      assert warned(unanswered.1, "was not deleted") as name
      assert asks_the_item_again_later(unanswered.1)
        && starts_no_retry(unanswered.1)
        as { name <> ": the item's timer is what asks again" }
      let #(state, heard) =
        game.read(state: unanswered.0, bytes: support.ping(4))
      assert support.writes(heard) != []
        as { name <> ": a frame of the client is taken" }
      let again =
        timer_at(
          state:,
          timer: connection_state.item_expiry_timer,
          ms: later_ms,
        )
      assert game.ask_request(again.1) == request
        as { name <> ": the delete of the same item is asked again" }
      let done =
        answered_at(from: again, ms: later_ms, outcome: items_answered(answer))
      assert removes_the_item(done) && !support.stops(done.1)
        as { name <> ": the client is told the item is gone" }
    })
  })
  // A first ask answered "not saved": a newer login holds the character, so the item leaves,
  // with one warning.
  let gone =
    answered_at(
      from: an_item_runs_out(),
      ms: 1000,
      outcome: items_answered(store.ItemsNotSaved),
    )
  assert removes_the_item(gone) && !support.stops(gone.1)
  let assert [line] = support.logs_of(step: gone.1, level: LogWarning)
    as "one warning"
  assert support.says(line:, words: "ran out")
  // A refusal of the database's keeps the item, and it is asked again a save period later.
  let refused =
    answered_at(
      from: an_item_runs_out(),
      ms: 1000,
      outcome: items_answered(store.SaveRefused(
        constraint: "character_item_one_per_slot",
      )),
    )
  assert !removes_the_item(refused) && !support.stops(refused.1)
  assert asks_the_item_again_later(refused.1)
  // The delete is asked only of a player who plays: the next entry's load deletes the item of
  // one who does not.
  let playing = with_an_item_run_out()
  let unanswered = fn(taken) {
    answered_at(from: taken, ms: 1000, outcome: unavailable()).0
  }
  let paused =
    at(state: playing, ms: 1000, event: WatchEnded(WatchId(1), step.Crashed))
  assert !support.stops(paused.1)
    && list.contains(
      support.timers_cancelled(paused.1),
      connection_state.item_expiry_timer,
    )
    as "the watch is Sessions', so the character is paused"
  let rows = [
    #("a player who plays", playing, True),
    #("a paused player", paused.0, False),
    #(
      "a camp's save that waits",
      unanswered(from_the_unit(
        state: playing,
        ms: 1000,
        message: character_message.Save(then: after_save.Camped),
      )),
      False,
    ),
    #(
      "an end's save that waits",
      unanswered(at(state: playing, ms: 1000, event: game.taken_over())),
      False,
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, state, asks) = row
    let told =
      from_the_unit(
        state:,
        ms: 1500,
        message: character_message.Expiring(facts: facts_support.none()),
      )
    assert option.is_some(support.asked(told.1)) == asks
      && !support.stops(told.1)
      as name
  })
}

// ---- the leave that follows a claim made again in a camp's wait ----

/// The stay's timers running after `steps`, as a shell holds them: a start adds one and a cancel
/// takes it away.
fn stay_timers_running(steps steps: List(Taken)) -> List(TimerId) {
  let stay_timers =
    support.timers_cancelled(
      step.Effects(effects: connection_state.stay_timers_cancelled()),
    )
  list.flat_map(steps, fn(taken) { support.effects_of(taken.1) })
  |> list.fold(set.new(), fn(running, effect) {
    case effect {
      OwnEffect(StartTimer(timer:, ..)) -> set.insert(running, timer)
      OwnEffect(CancelTimer(timer:)) -> set.delete(running, timer)
      _ -> running
    }
  })
  |> set.to_list
  |> list.filter(list.contains(stay_timers, _))
}

pub fn a_camp_after_a_resume_leaves_no_stay_timer_running_at_character_select_test() -> Nil {
  use <- owned_test.run(10_000)
  let camping =
    from_the_unit(
      state: game.in_world(),
      ms: 1000,
      message: character_message.Save(then: after_save.Camped),
    )
  let waiting = answered_at(from: camping, ms: 1000, outcome: unavailable())
  // Sessions ends in the camp's wait and is claimed again: the stay's timers start again.
  let paused =
    at(state: waiting.0, ms: 1100, event: WatchEnded(WatchId(1), step.Crashed))
  let claiming = timer_at(state: paused.0, timer: TimerId(1), ms: 1200)
  let resumed = game.claimed(state: claiming.0, taken: claiming.1)
  assert list.contains(
    support.timers_started(resumed.1),
    connection_state.save_timer,
  )
    as "the resume starts the stay's timers"
  let again = retry_timer_at(from: resumed, ms: 2000)
  let leaving = answered_at(from: again, ms: 2000, outcome: game.place_saved())
  let selected =
    answered_at(
      from: leaving,
      ms: 2000,
      outcome: step.Answer(
        connection_exchange.FromGame(FromMap(map_message.Left)),
      ),
    )
  assert list.contains(game.written_ids(selected.1), 0x0594)
    as "the client is at character select"
  assert stay_timers_running([
      camping,
      waiting,
      paused,
      claiming,
      resumed,
      again,
      leaving,
      selected,
    ])
    == []
    as "no stay timer runs where no player is"
}
