//// The hunt rule of the sitting bot (`--hunt`): what it sends for the creatures the bot is
//// shown and what the server tells it. Each case is one rule call: state and input in, new
//// state and sends out; the sending is the shell's.
////
//// Expected sends come from the client's own senders (opcode.0x185 target, opcode.0xe3 default
//// attack, opcode.0x177 weapons toggle); the one-second cadence and the 120-second deadline
//// are this project's marked guesses.

import bots/sitting_bot/creature_book
import bots/sitting_bot/hunt.{
  type Hunt, Attack, ClearTarget, DrawWeapons, SetTarget, SheatheWeapons,
}
import gleam/list
import gleam/option.{None, Some}
import tools/owned_test

/// The Creature2 id of the Battlebot, the creature the tests hunt.
const hunted = 24_099

/// A creature that is not hunted.
const other_creature = 36_884

/// The book that holds these units, each with its Creature2 id.
fn book_of(units units: List(#(Int, Int))) -> creature_book.Book {
  list.fold(units, creature_book.new(), fn(book, unit) {
    let #(book, _) =
      creature_book.shown(book, unit_id: unit.0, creature_id: unit.1)
    book
  })
}

/// A hunt of the Battlebot that ends after `kills` kills.
fn hunting(kills kills: Int) -> Hunt {
  hunt.new(creature_id: hunted, kills_wanted: kills)
}

/// The hunt after the server told it each of these.
fn told(hunt running: Hunt, heard heard: List(hunt.Heard)) -> Hunt {
  list.fold(heard, running, fn(running, heard) {
    hunt.took(hunt: running, heard:)
  })
}

/// The hunt after a step at `at_ms`, and what it sent.
fn stepped(
  hunt running: Hunt,
  book book: creature_book.Book,
  at_ms at_ms: Int,
) -> #(Hunt, List(hunt.Send)) {
  hunt.step(hunt: running, creatures: book, at_ms:)
}

pub fn a_shown_creature_of_the_hunted_id_is_targeted_test() -> Nil {
  use <- owned_test.run(5000)
  let #(none, sent) =
    stepped(
      hunting(kills: 1),
      book_of(units: [#(11, other_creature)]),
      at_ms: 0,
    )
  assert sent == [] as "a creature of another id is not targeted"
  assert hunt.target(hunt: none) == None as "and no target is held"
  let two =
    book_of(units: [#(12, hunted), #(11, hunted), #(10, other_creature)])
  let #(held, sent) = stepped(hunting(kills: 1), two, at_ms: 0)
  assert sent == [DrawWeapons, SetTarget(unit_id: 11)]
    as "of the hunted id's units the lowest-numbered is targeted"
  assert hunt.target(hunt: held) == Some(11) as "and it is the one held"
  let more = book_of(units: [#(9, hunted), #(11, hunted), #(12, hunted)])
  let #(still, sent) = stepped(held, more, at_ms: 0)
  assert !list.contains(sent, SetTarget(unit_id: 9))
    as "a lower unit shown while one is held does not swap the target"
  assert hunt.target(hunt: still) == Some(11) as "the held target stays"
  let dead_first = told(hunting(kills: 1), [hunt.Died(unit_id: 11)])
  let #(held, sent) = stepped(dead_first, two, at_ms: 0)
  assert sent == [DrawWeapons, SetTarget(unit_id: 12)]
    as "a unit shown dead is not chosen"
  assert hunt.target(hunt: held) == Some(12) as "the living unit is held"
  let revived = told(dead_first, [hunt.Revived(unit_id: 11)])
  let #(_, sent) = stepped(revived, two, at_ms: 0)
  assert sent == [DrawWeapons, SetTarget(unit_id: 11)]
    as "a unit told alive again is chosen again"
}

pub fn weapons_are_drawn_before_the_first_target_and_sheathed_after_the_last_kill_test() -> Nil {
  use <- owned_test.run(5000)
  let empty = creature_book.new()
  let #(waiting, sent) = stepped(hunting(kills: 2), empty, at_ms: 0)
  let #(waiting, later) = stepped(waiting, empty, at_ms: 5000)
  assert sent == [] && later == [] as "no creature shown: nothing is sent"
  let book = book_of(units: [#(11, hunted), #(12, hunted)])
  let #(first, sent) = stepped(waiting, book, at_ms: 6000)
  assert sent == [DrawWeapons, SetTarget(unit_id: 11)]
    as "the first creature: the weapons are drawn, then it is targeted"
  let killed_one = told(first, [hunt.Died(unit_id: 11)])
  let #(killed_one, sent) = stepped(killed_one, book, at_ms: 6500)
  assert sent == [ClearTarget]
    as "a kill that is not the last clears the target and keeps the weapons drawn"
  let #(second, sent) = stepped(killed_one, book, at_ms: 6500)
  assert sent == [SetTarget(unit_id: 12)]
    as "the next creature is targeted without drawing again"
  let killed_two = told(second, [hunt.Died(unit_id: 12)])
  let #(done, sent) = stepped(killed_two, book, at_ms: 7000)
  assert sent == [ClearTarget, SheatheWeapons]
    as "the last kill clears the target and sheathes the weapons"
  assert hunt.ending(hunt: done) == Some(hunt.Killed)
    as "and the hunt has ended"
  assert hunt.kills(hunt: done) == 2 as "after two kills"
}

pub fn the_first_auto_attack_follows_the_target_and_none_goes_before_it_test() -> Nil {
  use <- owned_test.run(5000)
  let empty = creature_book.new()
  let #(running, first) = stepped(hunting(kills: 1), empty, at_ms: 0)
  let #(running, second) = stepped(running, empty, at_ms: 1000)
  let #(running, third) = stepped(running, empty, at_ms: 2000)
  assert first == [] && second == [] && third == []
    as "with no target no press goes, however many seconds pass"
  let book = book_of(units: [#(11, hunted)])
  let #(running, targeting) = stepped(running, book, at_ms: 3000)
  assert targeting == [DrawWeapons, SetTarget(unit_id: 11)]
    as "the step that targets sends no press with it"
  let #(_, next) = stepped(running, book, at_ms: 3000)
  assert next == [Attack] as "the first press is the next step's"
}

pub fn an_auto_attack_repeats_each_second_until_the_target_dies_test() -> Nil {
  use <- owned_test.run(5000)
  let book = book_of(units: [#(11, hunted)])
  let #(running, _) = stepped(hunting(kills: 1), book, at_ms: 0)
  let #(running, pressed) = stepped(running, book, at_ms: 0)
  assert pressed == [Attack] as "the first press"
  let #(running, early) = stepped(running, book, at_ms: 999)
  assert early == [] as "999 ms after it nothing goes"
  let #(running, due) = stepped(running, book, at_ms: 1000)
  assert due == [Attack] as "1000 ms after it one press goes"
  let #(running, early) = stepped(running, book, at_ms: 1999)
  assert early == [] as "and again 999 ms after that, nothing"
  let #(running, due) = stepped(running, book, at_ms: 2000)
  assert due == [Attack] as "and 1000 ms after, one"
  let dead = told(running, [hunt.Died(unit_id: 11)])
  let #(dead, sent) = stepped(dead, book, at_ms: 3500)
  assert !list.contains(sent, Attack) as "no press follows the death"
  let #(_, later) = stepped(dead, book, at_ms: 9000)
  assert later == [] as "and none ever after"
}

pub fn a_dead_target_is_cleared_with_target_zero_once_test() -> Nil {
  use <- owned_test.run(5000)
  // The 0x088C dead of the target and the 0x0937 with health 0 are both `Died`; the second
  // news of one death sends no second clear.
  let book = book_of(units: [#(11, hunted), #(12, hunted)])
  let #(running, _) = stepped(hunting(kills: 2), book, at_ms: 0)
  let running = told(running, [hunt.Died(unit_id: 11), hunt.Died(unit_id: 11)])
  let #(running, sent) = stepped(running, book, at_ms: 100)
  assert sent == [ClearTarget] as "the death clears the target"
  assert hunt.kills(hunt: running) == 1 as "and counts one kill"
  let running = told(running, [hunt.Died(unit_id: 11)])
  let #(running, sent) = stepped(running, book, at_ms: 100)
  assert !list.contains(sent, ClearTarget)
    as "a third death message of the same unit sends no second zero"
  assert hunt.kills(hunt: running) == 1 as "and counts no second kill"
  let #(_, sent) = stepped(running, book, at_ms: 200)
  assert !list.contains(sent, ClearTarget) as "nor does a later step"
}

pub fn a_target_removed_from_sight_is_dropped_and_the_hunt_looks_again_test() -> Nil {
  use <- owned_test.run(5000)
  // The 0x0355 of the held target while it is alive: the client holds no unit to target, so
  // nothing is sent for it and the hunt chooses again at the next step.
  let book = book_of(units: [#(11, hunted), #(12, hunted)])
  let #(running, _) = stepped(hunting(kills: 1), book, at_ms: 0)
  let gone = creature_book.gone(book, unit_id: 11)
  let #(running, sent) = stepped(running, gone, at_ms: 100)
  assert sent == [] as "the removal sends nothing"
  assert hunt.target(hunt: running) == None as "and the target is dropped"
  assert hunt.kills(hunt: running) == 0 as "it was no kill"
  let #(running, sent) = stepped(running, gone, at_ms: 100)
  assert sent == [SetTarget(unit_id: 12)]
    as "the next step targets the other unit, without drawing the weapons again"
  assert hunt.target(hunt: running) == Some(12) as "which is now held"
}

pub fn a_refused_auto_attack_is_counted_by_its_result_and_the_hunt_goes_on_test() -> Nil {
  use <- owned_test.run(5000)
  // Results of the client's CastResult: 14 to 16 cooldowns, 91 no target, 105 range, 106 target
  // dead, 285 an attack the server has not built.
  let book = book_of(units: [#(11, hunted)])
  let #(running, _) = stepped(hunting(kills: 1), book, at_ms: 0)
  let running =
    told(
      running,
      list.map([15, 15, 14, 91, 105, 106, 285], fn(result) {
        hunt.Refused(result:)
      }),
    )
  assert hunt.refusals(hunt: running)
    == [#(14, 1), #(15, 2), #(91, 1), #(105, 1), #(106, 1), #(285, 1)]
    as "each result is counted, in order of the result"
  let #(running, sent) = stepped(running, book, at_ms: 0)
  assert sent == [Attack] as "the hunt presses on after the refusals"
  assert hunt.ending(hunt: running) == None as "and has not ended"
  assert hunt.target(hunt: running) == Some(11) as "and keeps its target"
}

pub fn the_bots_own_death_ends_the_hunt_and_sends_nothing_while_dead_test() -> Nil {
  use <- owned_test.run(5000)
  let book = book_of(units: [#(11, hunted)])
  let #(running, _) = stepped(hunting(kills: 1), book, at_ms: 0)
  let running = told(running, [hunt.OwnDied])
  assert hunt.ending(hunt: running) == Some(hunt.OwnDeath)
    as "the hunt ends with the death"
  let #(running, sent) = stepped(running, book, at_ms: 5000)
  assert sent == [] as "a dead bot sends no clear, no sheathe and no press"
  let #(_, sent) = stepped(running, book, at_ms: 130_000)
  assert sent == [] as "and none at the deadline"
  let early = told(hunting(kills: 1), [hunt.OwnDied])
  let #(early, sent) = stepped(early, book, at_ms: 0)
  assert sent == [] as "a death before any target sends nothing either"
  assert hunt.ending(hunt: early) == Some(hunt.OwnDeath)
    as "and ends the hunt as well"
}

pub fn the_hunt_ends_after_its_kills_or_a_deadline_test() -> Nil {
  use <- owned_test.run(5000)
  let book = book_of(units: [#(11, hunted)])
  // The 120 s deadline is a marked guess; the sitting's clock counts it.
  assert hunt.deadline_ms == 120_000 as "the deadline is 120 s"
  // A unit that dies before the hunt holds it is no kill of the hunt's, so the target comes
  // first.
  let #(targeting, _) = stepped(hunting(kills: 1), book, at_ms: 0)
  let killed = told(targeting, [hunt.Died(unit_id: 11)])
  let #(killed, _) = stepped(killed, book, at_ms: 10)
  assert hunt.ending(hunt: killed) == Some(hunt.Killed) as "one kill ends it"
  let #(running, _) = stepped(hunting(kills: 1), book, at_ms: 0)
  let #(running, _) = stepped(running, book, at_ms: 0)
  let #(running, _) = stepped(running, book, at_ms: 119_000)
  let #(running, sent) = stepped(running, book, at_ms: 119_999)
  assert hunt.ending(hunt: running) == None
    as "no kill by 119 999 ms: it goes on"
  assert sent == [] as "its press of 119 000 ms is the last due"
  let #(running, sent) = stepped(running, book, at_ms: 120_000)
  assert hunt.ending(hunt: running) == Some(hunt.TimedOut)
    as "no kill by 120 s: it times out"
  assert sent == [ClearTarget, SheatheWeapons]
    as "with the target cleared and the weapons sheathed, and no press"
  let #(running, sent) = stepped(running, book, at_ms: 125_000)
  assert sent == [] as "and then it sends nothing"
  assert hunt.ending(hunt: running) == Some(hunt.TimedOut)
    as "and keeps its ending"
  let empty = creature_book.new()
  let #(waiting, _) = stepped(hunting(kills: 1), empty, at_ms: 119_999)
  assert hunt.ending(hunt: waiting) == None as "no creature shown by 119 999 ms"
  let #(waiting, sent) = stepped(waiting, empty, at_ms: 120_000)
  assert hunt.ending(hunt: waiting) == Some(hunt.TimedOut)
    as "no creature shown by 120 s: it times out"
  assert sent == [] as "with nothing to clear and nothing drawn to sheathe"
}

pub fn a_hunt_of_two_kills_clears_the_target_after_the_first_and_sheathes_after_the_second_test() -> Nil {
  use <- owned_test.run(5000)
  assert hunt.kills_for(looting: True) == 2
    as "the loot bot kills twice: one drop is taken after the first, the rest vacuumed after the second"
  let book = book_of(units: [#(11, hunted), #(12, hunted)])
  let looting =
    hunt.new(creature_id: hunted, kills_wanted: hunt.kills_for(looting: True))
  let #(first, sent) = stepped(looting, book, at_ms: 0)
  assert sent == [DrawWeapons, SetTarget(unit_id: 11)]
    as "the first creature is targeted"
  let #(first, sent) =
    stepped(told(first, [hunt.Died(unit_id: 11)]), book, at_ms: 500)
  assert sent == [ClearTarget]
    as "the first kill clears the target and keeps the weapons drawn"
  assert hunt.ending(hunt: first) == None as "and the hunt goes on"
  let #(second, sent) = stepped(first, book, at_ms: 600)
  assert sent == [SetTarget(unit_id: 12)] as "the second creature is targeted"
  let #(done, sent) =
    stepped(told(second, [hunt.Died(unit_id: 12)]), book, at_ms: 900)
  assert sent == [ClearTarget, SheatheWeapons]
    as "the second kill clears the target and sheathes the weapons"
  assert hunt.ending(hunt: done) == Some(hunt.Killed) as "and ends the hunt"
}

pub fn a_hunt_without_the_loot_flag_still_ends_after_one_kill_test() -> Nil {
  use <- owned_test.run(5000)
  assert hunt.kills_for(looting: False) == hunt.kills_wanted
    as "a hunt that is not looting makes the one kill it always made"
  let book = book_of(units: [#(11, hunted), #(12, hunted)])
  let plain =
    hunt.new(creature_id: hunted, kills_wanted: hunt.kills_for(looting: False))
  let #(running, _) = stepped(plain, book, at_ms: 0)
  let #(done, sent) =
    stepped(told(running, [hunt.Died(unit_id: 11)]), book, at_ms: 500)
  assert sent == [ClearTarget, SheatheWeapons]
    as "the first kill clears the target and sheathes the weapons"
  assert hunt.ending(hunt: done) == Some(hunt.Killed) as "and ends the hunt"
  let #(_, later) = stepped(done, book, at_ms: 600)
  assert later == [] as "no second creature is targeted"
}

pub fn a_hunted_creature_that_dies_after_the_press_is_a_kill_though_it_is_not_the_target_test() -> Nil {
  use <- owned_test.run(5000)
  // The default attack strikes every creature in the bot's reach, so a second hunted creature
  // can die while the hunt holds the first: the death is told by its own message and counts.
  let book = book_of(units: [#(11, hunted), #(12, hunted)])
  let looting =
    hunt.new(creature_id: hunted, kills_wanted: hunt.kills_for(looting: True))
  let #(running, _) = stepped(looting, book, at_ms: 0)
  let #(running, sent) = stepped(running, book, at_ms: 0)
  assert sent == [Attack] as "the hunt holds unit 11 and has pressed"
  let running = told(running, [hunt.Died(unit_id: 12)])
  assert hunt.kills(hunt: running) == 1
    as "the death of unit 12, which is not the target, is one kill"
  assert hunt.killed(hunt: running) == [12] as "and the unit is named"
  let #(running, sent) = stepped(running, book, at_ms: 100)
  assert sent == []
    as "the target is alive: it is not cleared, and no press is due"
  assert hunt.target(hunt: running) == Some(11)
    as "the hunt still holds unit 11"
  assert hunt.ending(hunt: running) == None
    as "and it has made one of its two kills"
  let running = told(running, [hunt.Died(unit_id: 12), hunt.Died(unit_id: 11)])
  assert hunt.killed(hunt: running) == [12, 11]
    as "the second news of unit 12 counts no second kill; unit 11 is the second"
  let #(done, sent) = stepped(running, book, at_ms: 200)
  assert sent == [ClearTarget, SheatheWeapons]
    as "the second kill clears the held target and sheathes the weapons"
  assert hunt.ending(hunt: done) == Some(hunt.Killed) as "and ends the hunt"
}

pub fn the_last_kill_may_be_a_creature_that_is_not_the_target_test() -> Nil {
  use <- owned_test.run(5000)
  // A held target that is still alive when the kills are made is cleared, and the hunt ends.
  let book = book_of(units: [#(11, hunted), #(12, hunted)])
  let #(running, _) = stepped(hunting(kills: 1), book, at_ms: 0)
  let #(running, _) = stepped(running, book, at_ms: 0)
  let running = told(running, [hunt.Died(unit_id: 12)])
  let #(done, sent) = stepped(running, book, at_ms: 100)
  assert sent == [ClearTarget, SheatheWeapons]
    as "one kill is wanted and made: the live target is cleared and the weapons sheathed"
  assert hunt.target(hunt: done) == None as "no target is held"
  assert hunt.ending(hunt: done) == Some(hunt.Killed)
    as "and the hunt has ended"
}

pub fn a_hunted_creature_dead_before_the_press_and_not_held_is_no_kill_test() -> Nil {
  use <- owned_test.run(5000)
  // A creature shown dead, or killed by another player before the hunt struck, is not the
  // hunt's kill.
  let book = book_of(units: [#(11, hunted), #(12, hunted)])
  let #(running, _) = stepped(hunting(kills: 1), book, at_ms: 0)
  let running = told(running, [hunt.Died(unit_id: 12)])
  assert hunt.kills(hunt: running) == 0
    as "unit 12 died before any press and is not held: no kill"
  let #(running, sent) = stepped(running, book, at_ms: 100)
  assert sent == [Attack] as "the hunt presses on at unit 11"
  assert hunt.ending(hunt: running) == None as "and has not ended"
}
