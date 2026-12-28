//// The character's rule (`genesis_prime/character/character_rule`) while a place save waits to
//// be asked again (`genesis_prime/shared/player/save_retry`): what may start a save then, and
//// what a new save does to the wait. Expected values come from these places.
//// - The design table: an end's save that got no answer is asked again after the wait while the
////   end has time (`Rules.ending_by_ms`), and nothing else may save the place in the wait: a
////   second save of the same stay would take a higher number and supersede the request the
////   end's retry asks, which the end's notice waits for.
//// - A periodic save's wait is replaced by any new save, which takes the next number
////   (`character.next_save`) and cancels the timer of the wait first, as a started timer id that
////   is running ends the connection (`StartsSaveRetry`).
//// - A camp's save that got no answer is asked again as a periodic one is, five asks in all, and
////   the player is held in the stay: only an end replaces it (the step's failure table).

import character/event_pay_support as pay
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/message as character_message
import genesis_prime/character/vendor/vendor_repair
import genesis_prime/data/message/disconnect_reason
import genesis_prime/data/world/event_medal.{Gold, Speed}
import genesis_prime/platform/step/step
import genesis_prime/platform/store/store
import genesis_prime/shared/player/after_save
import genesis_prime/shared/unit/unit_carried
import genesis_prime/shared/unit/unit_report
import genesis_prime/unit/message as unit_message
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/character_rule_driver_support as driver
import support/durability_support
import support/facts_support
import support/game_connection_support
import support/quest_support
import tools/owned_test

/// The end's budget: 5000 ms from the monotonic time 1000 ms at which the tests' end begins.
const ends_by_ms = 5000

fn asks(outs outs: List(Out)) -> List(Out) {
  list.filter(outs, fn(out) {
    case out {
      character_out.Ask(..) -> True
      _ -> False
    }
  })
}

fn pulls(outs outs: List(Out)) -> List(Out) {
  list.filter(outs, fn(out) {
    case out {
      character_out.ToUnit(unit_message.ReportNow(..)) -> True
      _ -> False
    }
  })
}

fn starts_a_wait(outs outs: List(Out)) -> Bool {
  list.any(outs, fn(out) {
    case out {
      character_out.StartsSaveRetry(..) -> True
      _ -> False
    }
  })
}

fn cancels_the_wait(outs outs: List(Out)) -> Bool {
  list.contains(outs, character_out.CancelsSaveRetry)
}

fn the_report(
  player player: driver.Player,
  revision revision: Int,
) -> unit_report.Report {
  unit_report.Report(
    revision:,
    place: player.unit.entered_at,
    health: Some(100),
  )
}

/// The save the step asks, as its request.
fn asked_request(outs outs: List(Out)) -> store.Request {
  let assert [character_out.Ask(request:, ..)] = asks(outs:)
    as "the step asks one save"
  request
}

fn unavailable() -> character_message.Message {
  character_message.Answered(outcome: character_ask.Answered(
    answer: store.Unavailable,
  ))
}

/// The save `started` begins at `ms`, its pull answered by the unit's report: the state with the
/// ask out and the request asked.
fn saving_after(
  player player: driver.Player,
  rules rules: Rules,
  at ms: Int,
  started started: character_message.Message,
) -> #(State, store.Request) {
  let #(pulling, _) =
    driver.steps_at(state: player.character, rules:, ms:, messages: [started])
  let assert Some(character.Pulling(request:, ..)) = pulling.pulling
  let #(saving, outs) =
    driver.steps_at(state: pulling, rules:, ms:, messages: [
      character_message.Reported(
        from: player.unit.address,
        request:,
        report: the_report(player:, revision: 1),
      ),
    ])
  #(saving, asked_request(outs:))
}

/// The save `started` begins at `ms` and that got no answer: the state the character is in while
/// the wait runs, the request it asked and the outs of the answer.
fn wait_after(
  player player: driver.Player,
  rules rules: Rules,
  at ms: Int,
  started started: character_message.Message,
) -> #(State, store.Request, List(Out)) {
  let #(saving, asked) = saving_after(player:, rules:, at: ms, started:)
  let #(waiting, outs) =
    driver.steps_at(state: saving, rules:, ms:, messages: [unavailable()])
  #(waiting, asked, outs)
}

/// A periodic save of the player's place that got no answer at `ms`.
fn periodic_wait(
  player player: driver.Player,
  rules rules: Rules,
  at ms: Int,
) -> #(State, store.Request, List(Out)) {
  wait_after(
    player:,
    rules:,
    at: ms,
    started: character_message.Timer(timer: character_message.SaveTimer),
  )
}

/// An end's save that got no answer at 1000 ms, with the unit still alive: the pull answered, the
/// save asked and answered `Unavailable`.
fn end_wait(
  player player: driver.Player,
  rules rules: Rules,
) -> #(State, Rules, store.Request) {
  let rules = character_settings.Rules(..rules, ending_by_ms: Some(ends_by_ms))
  let #(waiting, asked, outs) =
    wait_after(
      player:,
      rules:,
      at: 1000,
      started: character_message.Save(then: after_save.Leaving(notice: None)),
    )
  assert starts_a_wait(outs:)
    && !list.any(outs, fn(out) {
      case out {
        character_out.SaveDone(..) -> True
        _ -> False
      }
    })
    as "an end's save that got no answer waits to be asked again and is not done"
  #(waiting, rules, asked)
}

fn the_carried() -> unit_carried.Carried {
  unit_carried.Carried(..game_connection_support.carried(), report_seq: 5)
}

pub fn a_save_tick_a_quest_botch_a_camp_a_lost_map_and_the_units_last_message_start_no_save_during_the_end_retry_wait_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- quest_support.with_time_limits(limits: [#(1872, 60_000)])
  let #(player, rules) =
    driver.a_player_in(tables:, level: 1, quests: [
      quest_support.timed(1872, progress: [], quest_ms_left: 0),
    ])
  let #(waiting, rules, request) = end_wait(player:, rules:)
  let unit = player.unit.address
  let report = the_report(player:, revision: 1)
  let rows = [
    #(
      "a save tick",
      character_message.Timer(timer: character_message.SaveTimer),
    ),
    #(
      "a quest botch",
      character_message.Timer(timer: character_message.QuestDeadlineTimer),
    ),
    #("a camp", character_message.Camped(from: unit, report:)),
    #(
      "a lost map",
      character_message.MapLost(from: unit, carried: the_carried(), report:),
    ),
    #(
      "the unit's last message",
      character_message.UnitEnded(
        from: unit,
        carried: the_carried(),
        report: Some(report),
      ),
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, message) = row
    // The botch is due at 60,000 ms; the others are taken in the wait.
    let at = case message {
      character_message.Timer(character_message.QuestDeadlineTimer) -> 61_000
      _ -> 1500
    }
    let #(after, outs) =
      driver.steps_at(state: waiting, rules:, ms: at, messages: [message])
    assert asks(outs:) == [] && pulls(outs:) == []
      as {
        name <> ": no save is asked and no report is pulled while the end waits"
      }
    assert after.pulling == None as { name <> ": no pull is out" }
    assert !list.any(outs, fn(out) {
      case out {
        character_out.SaveDone(..) | character_out.Joins(..) -> True
        _ -> False
      }
    })
      as { name <> ": the end's save is not ended or replaced" }
    assert !cancels_the_wait(outs:) as { name <> ": the end's wait is kept" }
    assert !list.contains(outs, character_out.CancelsStayTimers)
      as {
        name <> ": the stay's timers are not given up: the end's wait goes on"
      }
    assert !list.any(outs, fn(out) {
      case out {
        character_out.Log(text:, ..) -> string.contains(text, "is saved")
        _ -> False
      }
    })
      as {
        name <> ": no line says a report is saved, for the end's save is held"
      }
    // The wait's request is still the one that is asked when its timer fires.
    let #(_, fired) =
      driver.steps_at(state: after, rules:, ms: 2000, messages: [
        character_message.SaveRetry,
      ])
    assert asked_request(outs: fired) == request
      as {
        name <> ": the end's retry asks the same request, with the same number"
      }
  })
}

pub fn a_new_save_of_any_kind_cancels_the_pending_periodic_retry_and_takes_a_higher_number_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- quest_support.with_time_limits(limits: [#(1872, 60_000)])
  let #(player, rules) =
    driver.a_player_in(tables:, level: 1, quests: [
      quest_support.timed(1872, progress: [], quest_ms_left: 0),
    ])
  let number_of = fn(request) {
    let assert store.Move(store.SavePlace(save_sequence:, ..)) = request
      as "a save of the place"
    save_sequence
  }
  let rows = [
    #(
      "a save tick",
      character_message.Timer(timer: character_message.SaveTimer),
    ),
    #(
      "a quest botch",
      character_message.Timer(timer: character_message.QuestDeadlineTimer),
    ),
    #("a camp", character_message.Save(then: after_save.Camped)),
    #("an end", character_message.Save(then: after_save.Leaving(notice: None))),
  ]
  list.each(rows, fn(row) {
    let #(name, message) = row
    let #(waiting, request, _) = periodic_wait(player:, rules:, at: 1000)
    let at = case message {
      character_message.Timer(character_message.QuestDeadlineTimer) -> 61_000
      _ -> 1500
    }
    let #(pulling, outs) =
      driver.steps_at(state: waiting, rules:, ms: at, messages: [message])
    assert cancels_the_wait(outs:)
      as { name <> ": the new save cancels the timer of the wait" }
    assert !starts_a_wait(outs:)
      as { name <> ": and the cancel is not followed by a start" }
    assert pulling.retry == None
      as { name <> ": the request that waited is dropped" }
    let assert Some(character.Pulling(request: pulled, ..)) = pulling.pulling
      as { name <> ": the new save pulls the report" }
    let #(_, outs) =
      driver.steps_at(state: pulling, rules:, ms: at, messages: [
        character_message.Reported(
          from: player.unit.address,
          request: pulled,
          report: the_report(player:, revision: 2),
        ),
      ])
    assert number_of(asked_request(outs:)) > number_of(request)
      as {
        name <> ": its save takes a higher number than the request that waited"
      }
  })
}

/// A state in which an end's retry waits and another ask, of a kind no frame of the client
/// started, is out: the cash of a loot taken.
fn with_another_ask_out(state state: State) -> State {
  character.State(
    ..state,
    asking: Some(character_ask.TakingCash(
      loot_id: 1,
      currency_type_id: 1,
      held: 0,
      looter_unit_id: 1,
      taxing: None,
    )),
  )
}

pub fn an_end_retry_that_fires_while_another_ask_is_out_starts_its_wait_again_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(player, rules) = driver.a_player_with(quests: [])
  let #(waiting, rules, request) = end_wait(player:, rules:)
  let #(busy, outs) =
    driver.steps_at(
      state: with_another_ask_out(state: waiting),
      rules:,
      ms: 2000,
      messages: [character_message.SaveRetry],
    )
  assert asks(outs:) == [] as "the retry asks nothing while another ask is out"
  assert starts_a_wait(outs:)
    as "and its wait starts again, for the end's notice waits for the save and no timer is left"
  assert busy.retry == waiting.retry as "the end's request is kept"
  // The other ask ends and the wait's next firing asks the same request.
  let #(free, _) =
    driver.steps_at(state: busy, rules:, ms: 2500, messages: [
      character_message.Answered(outcome: character_ask.NoAnswerInTime),
    ])
  let #(_, fired) =
    driver.steps_at(state: free, rules:, ms: 3000, messages: [
      character_message.SaveRetry,
    ])
  assert asked_request(outs: fired) == request
    as "the next firing asks the end's request again"
}

pub fn an_ask_of_another_kind_that_fails_in_the_end_retry_wait_ends_nothing_and_the_wait_goes_on_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(player, rules) = driver.a_player_with(quests: [])
  let #(waiting, rules, request) = end_wait(player:, rules:)
  let rows = [
    #("no answer in time", character_ask.NoAnswerInTime),
    #("ended before it answered", character_ask.EndedBeforeAnswer),
    #("not running", character_ask.NotRunning),
    #("the shell stopped waiting", character_ask.StoppedWaiting),
  ]
  list.each(rows, fn(row) {
    let #(name, outcome) = row
    let #(after, outs) =
      driver.steps_at(
        state: with_another_ask_out(state: waiting),
        rules:,
        ms: 1500,
        messages: [character_message.Answered(outcome:)],
      )
    assert !list.any(outs, fn(out) {
      case out {
        character_out.Ends(..)
        | character_out.StopsWaiting
        | character_out.SaveDone(..) -> True
        _ -> False
      }
    })
      as { name <> ": the failed ask does not end the connection or the save" }
    assert after.asking == None && after.retry == waiting.retry
      as { name <> ": no ask is out and the end's request waits" }
    let #(_, fired) =
      driver.steps_at(state: after, rules:, ms: 2000, messages: [
        character_message.SaveRetry,
      ])
    assert asked_request(outs: fired) == request
      as { name <> ": the retry asks the end's request again" }
  })
}

// ---- a repair and a death's wear while a save waits ----

/// The one item of these tests, made whole by the repair.
const repaired_item = store.DurabilityChange(item_guid: 1, lost: 0)

/// The player's own repair of the item.
fn own_repair() -> character_ask.Kind {
  character_ask.Repairing(
    repair: vendor_repair.Repair(held: 100, cost: 1, repaired: [repaired_item]),
    facts: facts_support.none(),
    seq: 1,
  )
}

/// The repair of the item on a guild's money.
fn guild_repair() -> character_ask.Kind {
  character_ask.BankingGuild(
    guild: store.GuildId(7),
    seq: 1,
    facts: facts_support.none(),
    paying: Some([store.DurabilityChange(..repaired_item, lost: 3)]),
  )
}

/// The character once the repair `asking` ended with `outcome`.
fn repair_ended(
  state state: State,
  rules rules: Rules,
  asking asking: character_ask.Kind,
  outcome outcome: character_ask.Outcome,
) -> State {
  let asking = character.State(..state, asking: Some(asking))
  driver.steps_at(state: asking, rules:, ms: 2000, messages: [
    character_message.Answered(outcome:),
  ]).0
}

/// The wear a place save holds, as each item's points lost by guid.
fn wear_of(request request: store.Request) -> List(#(Int, Int)) {
  let assert store.Move(store.SavePlace(wear:, ..)) = request as "a place save"
  list.map(wear, fn(worn) { #(worn.item_guid, worn.lost) })
}

/// The store ends a save's statement before the asker stops waiting for it
/// (`platform/store/unit_of_work`), so a save asked again is the last word on an item's loss:
/// with the losses of its first asking it would undo a repair paid for in the wait, or lose a
/// death met in it.
pub fn a_save_asked_again_holds_the_wear_the_character_has_now_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(player, rules) = driver.a_player_with(quests: [])
  // An armor of 25 points at the most, 3 of them lost.
  let player =
    driver.Player(
      ..player,
      character: character.State(..player.character, items: [
        durability_support.item(
          guid: 1,
          item2_id: 13_154,
          location: 0,
          bag_index: 0,
          lost: 3,
        ),
      ]),
    )
  let repaired = fn(answer) {
    fn(state, rules) {
      let outcome = character_ask.Answered(answer: store.ForItems(answer:))
      repair_ended(state:, rules:, asking: own_repair(), outcome:)
    }
  }
  let unanswered = fn(asking) {
    fn(state, rules) {
      let outcome = character_ask.NoAnswerInTime
      repair_ended(state:, rules:, asking:, outcome:)
    }
  }
  let died = fn(state, rules) {
    let #(state, outs) =
      driver.steps_at(state:, rules:, ms: 2000, messages: [
        character_message.Event(
          from: player.unit.address,
          facts: facts_support.none(),
          event: character_message.Died,
        ),
      ])
    assert asks(outs:) == [] as "a death asks the store nothing"
    state
  }
  // The repair may have been paid. While a periodic save waits, the lost answer ends the
  // connection, whose own save leaves the item out (`game_connection_repair_test`).
  let lost_answers = [
    #("a guild's repair with no answer", unanswered(guild_repair()), []),
    #("the player's repair with no answer", unanswered(own_repair()), []),
  ]
  let #(periodic, first, _) = periodic_wait(player:, rules:, at: 1000)
  let #(ending, ending_rules, last) = end_wait(player:, rules:)
  let #(camping, camped, _) = camp_wait(player:, rules:)
  list.each(
    [
      #("a periodic save", periodic, rules, first, []),
      #("a camp's save", camping, rules, camped, lost_answers),
      #("an end's save", ending, ending_rules, last, lost_answers),
    ],
    fn(save) {
      let #(which, waiting, rules, asked, more) = save
      assert wear_of(request: asked) == [#(1, 3)] as which
      list.each(
        [
          #("nothing", fn(state, _) { state }, [#(1, 3)]),
          #("a repair", repaired(store.ItemsSaved), [#(1, 0)]),
          #("a repair that was not saved", repaired(store.ItemsNotSaved), [
            #(1, 3),
          ]),
          #("a death", died, [#(1, 4)]),
          ..more
        ],
        fn(row) {
          let #(what, happens, wear) = row
          let why = which <> " asked again after " <> what
          let #(_, outs) =
            driver.steps_at(
              state: happens(waiting, rules),
              rules:,
              ms: 3000,
              messages: [character_message.SaveRetry],
            )
          let again = asked_request(outs:)
          assert wear_of(request: again) == wear as why
          let assert store.Move(store.SavePlace(..) as first) = asked
          let assert store.Move(store.SavePlace(..) as second) = again
          assert store.SavePlace(..second, wear: first.wear) == first
            as { why <> ": all else is the save first asked, its number too" }
        },
      )
    },
  )
}

/// A turn-in saves the place under a higher number, so the save that waits then writes nothing
/// (`save_place.sql`): a camp leaves with that answer, and the turn-in's own save is the last
/// that can write what a death took before it.
pub fn a_turn_in_paid_while_a_camps_save_waits_holds_the_wear_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(player, rules) = pay.a_player(level: 10)
  // An armor of 25 points at the most, 3 of them lost before the camp.
  let player =
    driver.Player(
      ..player,
      character: character.State(..player.character, items: [
        durability_support.item(
          guid: 1,
          item2_id: 13_154,
          location: 0,
          bag_index: 0,
          lost: 3,
        ),
      ]),
    )
  let #(waiting, _, _) = camp_wait(player:, rules:)
  let #(died, _) =
    driver.steps_at(state: waiting, rules:, ms: 1500, messages: [
      character_message.Event(
        from: player.unit.address,
        facts: facts_support.none(),
        event: character_message.Died,
      ),
    ])
  let #(_, request) =
    pay.paid(state: died, rules:, unit: player.unit, kind: Speed, tier: Gold)
  let assert store.TurnInQuest(wear:, ..) = request as "the pay is a turn-in"
  assert wear == [store.DurabilityChange(item_guid: 1, lost: 4)]
    as "the 3 points lost before the camp and the 1 the death took in its wait"
}

/// A camp's save that got no answer at 1000 ms.
fn camp_wait(
  player player: driver.Player,
  rules rules: Rules,
) -> #(State, store.Request, List(Out)) {
  wait_after(
    player:,
    rules:,
    at: 1000,
    started: character_message.Save(then: after_save.Camped),
  )
}

fn leaves_the_map(outs outs: List(Out)) -> Bool {
  list.any(outs, fn(out) {
    case out {
      character_out.AskMap(..) -> True
      _ -> False
    }
  })
}

fn warns_of_the_place(outs outs: List(Out)) -> Bool {
  list.any(driver.warnings(outs:), fn(line) {
    string.contains(line, "the place was not saved")
  })
}

fn the_save_landed() -> character_message.Message {
  character_message.Answered(
    outcome: character_ask.Answered(answer: store.ForMove(store.PlaceSaved)),
  )
}

pub fn a_camp_save_with_no_answer_is_asked_again_and_the_leave_follows_its_answer_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(player, rules) = driver.a_player_with(quests: [])
  list.each(driver.no_answers(), fn(row) {
    let #(name, outcome) = row
    let #(saving, request) =
      saving_after(
        player:,
        rules:,
        at: 1000,
        started: character_message.Save(then: after_save.Camped),
      )
    let #(waiting, outs) =
      driver.steps_at(state: saving, rules:, ms: 1000, messages: [
        character_message.Answered(outcome:),
      ])
    assert starts_a_wait(outs:) && !leaves_the_map(outs:)
      as { name <> ": the camp waits to ask again and does not leave yet" }
    let #(again, outs) =
      driver.steps_at(state: waiting, rules:, ms: 2000, messages: [
        character_message.SaveRetry,
      ])
    assert asked_request(outs:) == request
      as { name <> ": the same request, with the same epoch and number" }
    let #(_, outs) =
      driver.steps_at(state: again, rules:, ms: 2000, messages: [
        the_save_landed(),
      ])
    assert leaves_the_map(outs:) as { name <> ": the leave follows the answer" }
  })
  // The fifth ask with no answer gives the save up: a warning, and the camp goes on.
  let #(waiting, request, _) = camp_wait(player:, rules:)
  let last =
    list.fold([2, 3, 4, 5], waiting, fn(waiting, ask) {
      let #(again, outs) =
        driver.steps_at(state: waiting, rules:, ms: ask * 1000, messages: [
          character_message.SaveRetry,
        ])
      assert asked_request(outs:) == request as "each ask is the same request"
      let #(after, outs) =
        driver.steps_at(state: again, rules:, ms: ask * 1000, messages: [
          unavailable(),
        ])
      case ask {
        5 -> {
          assert warns_of_the_place(outs:)
            as "the fifth unanswered ask warns that the place was not saved"
          assert leaves_the_map(outs:) && !starts_a_wait(outs:)
            as "and the camp goes on"
        }
        _ -> {
          assert starts_a_wait(outs:) && !leaves_the_map(outs:)
            as "an ask short of the fifth waits"
        }
      }
      after
    })
  assert last.retry == None as "nothing waits after the fifth ask"
}

pub fn a_camp_save_that_waits_is_replaced_only_by_an_end_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(player, rules) = driver.a_player_with(quests: [])
  let #(waiting, request, _) = camp_wait(player:, rules:)
  let unit = player.unit.address
  let report = the_report(player:, revision: 2)
  let rows = [
    #(
      "a periodic save tick already on its way",
      character_message.Timer(timer: character_message.SaveTimer),
    ),
    #(
      "the unit's map is lost",
      character_message.MapLost(from: unit, carried: the_carried(), report:),
    ),
    #(
      "the unit's last message",
      character_message.UnitEnded(
        from: unit,
        carried: the_carried(),
        report: Some(report),
      ),
    ),
    #("the link is lost", character_message.Pause),
    #(
      "a move of the unit's own",
      character_message.MapChange(
        from: unit,
        move: character_message.Move(
          place: player.unit.entered_at,
          health: Some(100),
          told: None,
          kind: character_message.Ordered,
        ),
      ),
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, message) = row
    let #(after, outs) =
      driver.steps_at(state: waiting, rules:, ms: 1500, messages: [message])
    assert asks(outs:) == [] && pulls(outs:) == []
      as { name <> ": no new save is made" }
    assert !leaves_the_map(outs:)
      && !list.any(outs, fn(out) {
        case out {
          character_out.Joins(..) | character_out.SaveDone(..) -> True
          _ -> False
        }
      })
      as { name <> ": no rejoin or leave" }
    // A tick the rule is given starts its timer again, as any tick does: the leave cancels the
    // stay's timers when the unit is gone, so it runs no further than the camp.
    assert list.contains(outs, character_out.StartsSaveTimer)
      == {
        message == character_message.Timer(timer: character_message.SaveTimer)
      }
      as { name <> ": only the save tick starts its timer" }
    assert !cancels_the_wait(outs:) && after.retry == waiting.retry
      as { name <> ": the camp's wait stays" }
    let #(again, outs) =
      driver.steps_at(state: after, rules:, ms: 2000, messages: [
        character_message.SaveRetry,
      ])
    assert asked_request(outs:) == request
      as { name <> ": the camp's request is the one asked again" }
    let #(_, outs) =
      driver.steps_at(state: again, rules:, ms: 2000, messages: [
        the_save_landed(),
      ])
    assert leaves_the_map(outs:) as { name <> ": and the leave still follows" }
  })
  // A logout or a server stop is an end, and its save supersedes the camp's.
  let #(ending, outs) =
    driver.steps_at(state: waiting, rules:, ms: 1500, messages: [
      character_message.Save(then: after_save.Leaving(notice: None)),
    ])
  assert cancels_the_wait(outs:) && ending.retry == None
    as "an end drops the camp's wait"
  let assert [_] = pulls(outs:) as "and pulls the report for its own save"
  // The timer fires while another ask is out: the wait starts again.
  let #(busy, outs) =
    driver.steps_at(
      state: with_another_ask_out(state: waiting),
      rules:,
      ms: 2000,
      messages: [character_message.SaveRetry],
    )
  assert asks(outs:) == []
    && starts_a_wait(outs:)
    && busy.retry == waiting.retry
    as "a retry that finds another ask out waits again"
}

/// The end's pull is out when the unit fails: the unit stopped before it took the pull, so its
/// failure's report is the one saved, for the end that began first.
pub fn a_unit_that_fails_with_an_ends_pull_out_answers_the_pull_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(player, rules) = driver.a_player_with(quests: [])
  let rules = character_settings.Rules(..rules, ending_by_ms: Some(ends_by_ms))
  // A death's wear that no save holds yet.
  let worn =
    character.State(..player.character, items: [
      durability_support.item(
        guid: 1,
        item2_id: 13_154,
        location: 0,
        bag_index: 0,
        lost: 3,
      ),
    ])
  let then = after_save.Leaving(notice: None)
  let #(pulling, _) =
    driver.steps_at(state: worn, rules:, ms: 1000, messages: [
      character_message.Save(then:),
    ])
  let #(saving, outs) =
    driver.steps_at(state: pulling, rules:, ms: 1000, messages: [
      character_message.UnitFailed(
        from: player.unit.address,
        text: "the unit failed",
        notice: Some(disconnect_reason.LostUserServer),
        report: the_report(player:, revision: 5),
      ),
    ])
  let assert store.Move(store.SavePlace(place:, ..)) = asked_request(outs:)
  assert place == player.unit.entered_at
  assert wear_of(request: asked_request(outs:)) == [#(1, 3)]
    as "the wear is saved with the place"
  assert saving.asking == Some(character_ask.SavingPlace(then:))
    as "the first end's own notice stands"
  assert list.contains(
    outs,
    character_out.Log(level: step.LogError, text: "the unit failed"),
  )
    as "the failure is still an error in the log"
}
