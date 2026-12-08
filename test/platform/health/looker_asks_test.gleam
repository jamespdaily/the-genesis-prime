//// The looker (`genesis_prime/platform/health/looker`): what one tick asks of the maps it is
//// listed, what it writes of their answers, and what it keeps between ticks (one outstanding ask
//// for each map run, a monitor for each, nothing of a late answer). The ticks and the deadlines of
//// the looker's waits are driven by hand (`look_support`), so no test names a period or a bound
//// that is waited out, and every wait is for an event, with a test deadline a passing test never
//// reaches. The stand-in maps are processes that take a `Look` as a map does
//// and answer it from the test's data; what a real map answers is tested in `map_look_test`, and
//// the real Maps in `looker_world_test`. Expected values come from these places.
//// - The record's own rules (`genesis_prime/platform/health/look`): a map is listed answered,
////   not answering or ended before answer, the list is none when the registry gave no list and
////   empty when no map runs, and the times are the node's uptime.
//// - The registry's list and the map's ask (`genesis_prime/map/registry`, `service.call_subject`):
////   a running map is asked through the subject and the incarnation the listing gave, and a
////   service that has ended drops the message, so the asker's monitor is the end of the wait.
//// - OTP's `erlang:monitor` and the mailbox: a monitor that is held shows in the process's
////   monitors, and a message that nobody takes stays in the mailbox.
//// - The sampler's tick (`genesis_prime/platform/health/sampler`): the next tick is asked for
////   after the write, and the notices of a failed write are one warning and one line at info.
//// - A late answer's data is never written into a later record (the parent issue's decision).

import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/health/health.{
  Deadline, ForAnswers, ForListing, LookSettings,
}
import genesis_prime/platform/health/look.{
  Answered, EndedBeforeAnswer, MapEntry, NotAnswering, Totals,
}
import gleam/erlang/atom
import gleam/erlang/process
import gleam/list
import gleam/option.{None, Some}
import root/ask_support
import simplifile
import support/already_there
import support/event_wait
import support/look_support
import support/mailbox_support
import support/recording_support
import tools/log_capture
import tools/open_wait
import tools/owned_test
import unitest

/// The map of World 3460 (the ship) and the map of World 426, in the order of their ids.
const ship = MapId(world_id: 3460, instance: 0)

const other = MapId(world_id: 426, instance: 0)

const no_totals =
  Totals(players: 0, spawns: 0, answered: 0, not_answering: 0, ended: 0)

/// Waits until the stand-in, which a test holds suspended, has been sent one `Look` (a `Look`
/// is a message that came by a subject).
fn holds_one_look(held: look_support.Standin) -> Nil {
  event_wait.until("the held stand-in holds the Look", fn() {
    mailbox_support.tagged_by_reference(held.pid) == 1
  })
}

// ── Asking and writing ──────────────────────────────────────────────────────

pub fn a_tick_asks_each_listed_map_once_through_the_subject_the_listing_gave_and_writes_every_answer_test() -> Nil {
  use <- owned_test.run(30_000)
  recording_support.in_folder(fn(folder) {
    let rig = look_support.rig(folder:)
    let first = look_support.standin(map: other, incarnation: 4)
    let second = look_support.standin(map: ship, incarnation: 9)
    look_support.give_listing(rig, [first, second])
    let #(_looker, _ticks) = look_support.start(rig)
    let written = look_support.record(rig, seq: 1, generation: 1)
    assert written.maps
      == Some([
        MapEntry(
          map: other,
          outcome: look_support.answer(incarnation: 4, nth: 1),
        ),
        MapEntry(
          map: ship,
          outcome: look_support.answer(incarnation: 9, nth: 1),
        ),
      ])
      as "each listed map is answered, in the order of the list, with the players and the spawns its stand-in told and the incarnation the listing gave"
    assert written.totals
      == Totals(
        players: 2,
        spawns: 2 * look_support.spawns_in_an_answer,
        answered: 2,
        not_answering: 0,
        ended: 0,
      )
      as "the totals are the sums of the two answers"
    assert look_support.looks_taken(first) == [1]
      as "the first stand-in took exactly one Look"
    assert look_support.looks_taken(second) == [1]
      as "the second stand-in took exactly one Look"
  })
}

pub fn a_tick_writes_the_spawns_of_an_answer_in_the_order_of_their_ids_when_the_map_answers_in_another_order_test() -> Nil {
  use <- owned_test.run(30_000)
  recording_support.in_folder(fn(folder) {
    let rig = look_support.rig(folder:)
    let standin =
      look_support.standin_with_spawns(map: ship, incarnation: 2, spawn_ids: [
        30,
        5,
        12,
        1,
        99,
        7,
      ])
    look_support.give_listing(rig, [standin])
    let #(_looker, _ticks) = look_support.start(rig)
    let written = look_support.record(rig, seq: 1, generation: 1)
    let assert Some([MapEntry(map: _, outcome: Answered(spawns:, ..))]) =
      written.maps
      as "the one listed map answered"
    assert list.map(spawns, fn(spawn) { #(spawn.id, spawn.x) })
      == [
        #(1, 100.0),
        #(5, 500.0),
        #(7, 700.0),
        #(12, 1200.0),
        #(30, 3000.0),
        #(99, 9900.0),
      ]
      as "the file lists the six spawns in ascending order of their ids, each at the place its own id gave it, though the map answered 30, 5, 12, 1, 99, 7"
    assert written.totals.spawns == 6 as "the totals count the six spawns once"
    assert look_support.looks_taken(standin) == [1]
      as "the stand-in took the one Look of the tick"
  })
}

pub fn a_tick_with_no_map_running_writes_a_look_of_no_maps_with_its_own_seq_and_times_test() -> Nil {
  use <- owned_test.run(30_000)
  recording_support.in_folder(fn(folder) {
    let rig = look_support.rig(folder:)
    look_support.give_listing(rig, [])
    let #(_looker, looker) = look_support.start(rig)
    let first = look_support.record(rig, seq: 1, generation: 1)
    assert first.maps == Some([])
      as "no map runs: an empty list, which is not the no list of a registry that gave none"
    assert first.totals == no_totals as "nothing is held, so every total is 0"
    assert first.began_ms == look_support.clock_starts_at
      as "the collection began when the clock was read before the listing"
    assert first.ended_ms
      == look_support.clock_starts_at + look_support.listing_takes
      as "it ended when the clock was read after the listing, which moved it"
    let _looker = look_support.tick(rig, looker)
    let second = look_support.record(rig, seq: 2, generation: 1)
    assert second.maps == Some([]) as "the next tick writes its own record"
    assert second.began_ms == first.ended_ms
      as "the clock is read at the start of each collection, where the last one left it"
  })
}

pub fn a_listing_that_fails_writes_a_look_whose_maps_are_not_listed_and_asks_no_map_test() -> Nil {
  use <- owned_test.run(30_000)
  recording_support.in_folder(fn(folder) {
    let rig = look_support.rig(folder:)
    let standin = look_support.standin(map: ship, incarnation: 1)
    look_support.list_fails(rig)
    let #(_looker, looker) = look_support.start(rig)
    let failed = look_support.record(rig, seq: 1, generation: 1)
    assert failed.maps == None
      as "the registry gave no list, which a page must not read as no map running"
    assert failed.totals == no_totals as "no map is listed, so every total is 0"

    look_support.give_listing(rig, [standin])
    let looker = look_support.tick(rig, looker)
    let listed = look_support.record(rig, seq: 2, generation: 1)
    assert listed.maps
      == Some([
        MapEntry(
          map: ship,
          outcome: look_support.answer(incarnation: 1, nth: 1),
        ),
      ])
      as "the next tick lists the map that the registry gives again"

    look_support.list_fails(rig)
    let _looker = look_support.tick(rig, looker)
    let failed_again = look_support.record(rig, seq: 3, generation: 1)
    assert failed_again.maps == None
      as "a registry that fails again gives no list again"
    assert look_support.looks_taken(standin) == [1]
      as "the stand-in took the one Look of the tick that had a list, and none of the ticks that had none"
  })
}

// ── A map that gives no answer, or ends ─────────────────────────────────────

pub fn a_map_that_gives_no_answer_by_the_ask_bound_is_not_answering_and_the_other_answers_are_kept_test() -> Nil {
  use <- owned_test.run(30_000)
  recording_support.in_folder(fn(folder) {
    let registry_ms = 500
    let ask_ms = 700
    let rig =
      look_support.rig(folder:)
      |> look_support.with_bounds(registry_ms:, ask_ms:)
    let answering = look_support.standin(map: other, incarnation: 1)
    let held = look_support.standin(map: ship, incarnation: 1)
    let #(listing_asked, answers_asked, written) =
      ask_support.while_suspended(process: held.pid, body: fn() {
        look_support.give_listing(rig, [answering, held])
        let looker = look_support.begin(rig.settings)
        let listing_asked =
          look_support.deadline_asked(rig, Deadline(tick: 1, wait: ForListing))
        let answers_asked =
          look_support.deadline_asked(rig, Deadline(tick: 1, wait: ForAnswers))
        // The stand-in cannot answer while it is suspended, so the wait for it ends when the
        // test fires the deadline, once the other answer has been taken.
        let _ticks =
          look_support.run_out(rig, asked: answers_asked, looker:, held: [
            held.pid,
          ])
        #(
          listing_asked,
          answers_asked,
          look_support.record(rig, seq: 1, generation: 1),
        )
      })
    assert listing_asked.bound_ms == registry_ms
      as "the wait for the list was begun with the registry's bound"
    assert answers_asked.bound_ms == ask_ms
      as "the wait for the answers was begun with the ask bound"
    assert written.maps
      == Some([
        MapEntry(
          map: other,
          outcome: look_support.answer(incarnation: 1, nth: 1),
        ),
        MapEntry(map: ship, outcome: NotAnswering),
      ])
      as "the held map is listed not answering and not as an empty one, and the map that answered keeps its answer"
    assert written.totals
      == Totals(
        players: 1,
        spawns: look_support.spawns_in_an_answer,
        answered: 1,
        not_answering: 1,
        ended: 0,
      )
      as "the held map adds no player and no spawn"
    assert written.took_ms == look_support.listing_takes
      as "the times are the settings' clock's, which the listing moved and the waits did not"
  })
}

pub fn a_map_that_ends_after_the_look_was_sent_or_before_it_is_ended_before_answer_and_the_tick_does_not_wait_out_the_bound_test() -> Nil {
  use <- owned_test.run(30_000)
  // The ask bound is the test's own hour (`look_support.rig`): only the monitor, or the dead
  // owner of the subject, can end the wait, so a looker that waits out its bound fails the
  // test's deadline.
  recording_support.in_folder(fn(folder) {
    let rig = look_support.rig(folder:)
    let held = look_support.standin(map: ship, incarnation: 1)
    let assert True = ask_support.suspend_process(held.pid)
      as "the stand-in is held, so it takes no Look"
    look_support.give_listing(rig, [held])
    let _looker = look_support.begin(rig.settings)
    holds_one_look(held)
    process.kill(held.pid)
    let _looker = look_support.await_tick(rig)
    let ended_while_held = look_support.record(rig, seq: 1, generation: 1)
    assert ended_while_held.maps
      == Some([MapEntry(map: ship, outcome: EndedBeforeAnswer)])
      as "a map that ended with the Look in its mailbox is ended before answer"
    assert ended_while_held.totals == Totals(..no_totals, ended: 1)
      as "it is counted once, as ended"
  })
  recording_support.in_folder(fn(folder) {
    let rig = look_support.rig(folder:)
    let gone = look_support.standin(map: ship, incarnation: 1)
    process.kill(gone.pid)
    event_wait.until("the stand-in has ended", fn() {
      !process.is_alive(gone.pid)
    })
    look_support.give_listing(rig, [gone])
    let #(_looker, _ticks) = look_support.start(rig)
    let ended_before = look_support.record(rig, seq: 1, generation: 1)
    assert ended_before.maps
      == Some([MapEntry(map: ship, outcome: EndedBeforeAnswer)])
      as "a map that ended before the Look was sent is ended before answer"
  })
}

pub fn a_map_that_holds_its_look_across_three_periods_is_asked_once_and_listed_not_answering_each_period_test() -> Nil {
  use <- owned_test.run(30_000)
  recording_support.in_folder(fn(folder) {
    let rig = look_support.rig(folder:)
    let held = look_support.standin(map: ship, incarnation: 1)
    let #(first, second, third) =
      ask_support.while_suspended(process: held.pid, body: fn() {
        look_support.give_listing(rig, [held])
        let looker = look_support.begin(rig.settings)
        let asked =
          look_support.deadline_asked(rig, Deadline(tick: 1, wait: ForAnswers))
        let ticks = look_support.run_out(rig, asked:, looker:, held: [held.pid])
        let first = look_support.record(rig, seq: 1, generation: 1)
        let ticks = look_support.tick(rig, ticks)
        let second = look_support.record(rig, seq: 2, generation: 1)
        let _ticks = look_support.tick(rig, ticks)
        let third = look_support.record(rig, seq: 3, generation: 1)
        assert list.map(
            already_there.drained(
              from: rig.armed,
              because: "the looker asks for each deadline when its wait begins, before the tick ends",
            ),
            fn(asked) { asked.deadline },
          )
          == [
            Deadline(tick: 2, wait: ForListing),
            Deadline(tick: 3, wait: ForListing),
          ]
          as "the held map's ask is outstanding from the first tick, so the second and the third tick wait for the list and for no answer"
        // The three ticks have ended, so every Look they sent is in the stand-in's mailbox; a
        // second one would make the count 2, and the wait would end by its deadline, naming this.
        holds_one_look(held)
        #(first, second, third)
      })
    list.each([first, second, third], fn(written) {
      assert written.maps == Some([MapEntry(map: ship, outcome: NotAnswering)])
        as "the held map is listed not answering in each of the three periods"
    })
  })
}

// ── A late answer, a restart, the monitors ──────────────────────────────────

pub fn a_late_answer_is_taken_off_the_loopers_mailbox_and_its_data_is_never_written_and_the_map_is_asked_again_test() -> Nil {
  use <- owned_test.run(30_000)
  recording_support.in_folder(fn(folder) {
    let rig = look_support.rig(folder:)
    let held = look_support.standin(map: ship, incarnation: 1)
    let #(looker_pid, looker) =
      ask_support.while_suspended(process: held.pid, body: fn() {
        look_support.give_listing(rig, [held])
        let looker_pid = look_support.begin(rig.settings)
        let asked =
          look_support.deadline_asked(rig, Deadline(tick: 1, wait: ForAnswers))
        let looker =
          look_support.run_out(rig, asked:, looker: looker_pid, held: [held.pid])
        let blocked = look_support.record(rig, seq: 1, generation: 1)
        assert blocked.maps
          == Some([MapEntry(map: ship, outcome: NotAnswering)])
          as "the blocked tick lists the held map not answering"
        #(looker_pid, looker)
      })
    // The stand-in is resumed: it takes the Look it was sent in the blocked tick and answers it
    // late, to a looker that is between ticks.
    let _held = mailbox_support.settled(held.pid)
    assert mailbox_support.queued(mailbox_support.settled(looker_pid)) == 0
      as "the late answer was taken off the looker's mailbox, not left in it"
    assert look_support.looks_taken(held) == [1]
      as "the stand-in took the one Look of the blocked tick"

    let _looker = look_support.tick(rig, looker)
    let again = look_support.record(rig, seq: 2, generation: 1)
    assert again.maps
      == Some([
        MapEntry(
          map: ship,
          outcome: look_support.answer(incarnation: 1, nth: 2),
        ),
      ])
      as "the next tick wrote the answer to its own Look, two players, and not the late answer of the first, which held one"
    assert look_support.looks_taken(held) == [2]
      as "the map was asked again: the stand-in has taken two Looks in all"
  })
}

pub fn a_map_that_restarts_with_a_new_incarnation_is_asked_at_once_and_the_dead_runs_ask_is_gone_test() -> Nil {
  use <- owned_test.run(30_000)
  recording_support.in_folder(fn(folder) {
    let rig = look_support.rig(folder:)
    let before = look_support.standin(map: ship, incarnation: 1)
    let assert True = ask_support.suspend_process(before.pid)
      as "the first run is held, so it takes no Look"
    look_support.give_listing(rig, [before])
    let looker_pid = look_support.begin(rig.settings)
    let asked =
      look_support.deadline_asked(rig, Deadline(tick: 1, wait: ForAnswers))
    let looker =
      look_support.run_out(rig, asked:, looker: looker_pid, held: [before.pid])
    let held = look_support.record(rig, seq: 1, generation: 1)
    assert held.maps == Some([MapEntry(map: ship, outcome: NotAnswering)])
      as "the first run holds its Look until its deadline, so its ask is outstanding when the tick ends"

    // The first run is still alive and held when the listing gives the map's new run.
    let after = look_support.standin(map: ship, incarnation: 2)
    look_support.give_listing(rig, [after])
    let _looker = look_support.tick(rig, looker)
    let listed = look_support.record(rig, seq: 2, generation: 1)
    assert listed.maps
      == Some([
        MapEntry(
          map: ship,
          outcome: look_support.answer(incarnation: 2, nth: 1),
        ),
      ])
      as "the new run of the same map was asked in the next tick and answered, though the first run's ask is outstanding"
    assert look_support.looks_taken(after) == [1] as "the new run took one Look"
    assert mailbox_support.monitored(mailbox_support.settled(looker_pid))
      == [before.pid]
      as "the first run's ask is its own: the looker still holds its monitor"

    process.kill(before.pid)
    event_wait.until("the looker holds no monitor of the dead run", fn() {
      mailbox_support.monitored(looker_pid) == []
    })
  })
}

pub fn the_looker_holds_a_monitor_only_for_an_ask_that_is_outstanding_test() -> Nil {
  use <- owned_test.run(30_000)
  recording_support.in_folder(fn(folder) {
    let rig = look_support.rig(folder:)
    let answering = look_support.standin(map: other, incarnation: 1)
    let held = look_support.standin(map: ship, incarnation: 1)
    look_support.give_listing(rig, [answering])
    let #(looker_pid, looker) = look_support.start(rig)
    let _answered = look_support.record(rig, seq: 1, generation: 1)
    assert mailbox_support.monitored(mailbox_support.settled(looker_pid)) == []
      as "every ask was answered and the registry answered, so the looker holds no monitor"

    let assert True = ask_support.suspend_process(held.pid)
      as "the stand-in is held, so it takes no Look"
    look_support.give_listing(rig, [answering, held])
    look_support.send_tick(looker)
    let asked =
      look_support.deadline_asked(rig, Deadline(tick: 2, wait: ForAnswers))
    let _looker =
      look_support.run_out(rig, asked:, looker: looker_pid, held: [held.pid])
    let outstanding = look_support.record(rig, seq: 2, generation: 1)
    assert outstanding.maps
      == Some([
        MapEntry(
          map: other,
          outcome: look_support.answer(incarnation: 1, nth: 2),
        ),
        MapEntry(map: ship, outcome: NotAnswering),
      ])
      as "the answering map answered again and the held one did not"
    assert mailbox_support.monitored(mailbox_support.settled(looker_pid))
      == [held.pid]
      as "the looker holds a monitor of the held map's ask and of nothing else"

    process.kill(held.pid)
    event_wait.until("the looker holds no monitor of the ended map", fn() {
      mailbox_support.monitored(looker_pid) == []
    })
  })
}

pub fn a_deadline_that_is_not_the_one_a_wait_is_for_ends_no_wait_and_is_taken_off_the_mailbox_test() -> Nil {
  use <- owned_test.run(30_000)
  recording_support.in_folder(fn(folder) {
    let rig = look_support.rig(folder:)
    let answering = look_support.standin(map: other, incarnation: 1)
    let held = look_support.standin(map: ship, incarnation: 1)
    look_support.give_listing(rig, [answering])
    let #(looker_pid, ticks) = look_support.start(rig)
    // Every wait of the first tick ended by its answer, so no deadline of it was fired.
    let listing_1 =
      look_support.deadline_asked(rig, Deadline(tick: 1, wait: ForListing))
    let answers_1 =
      look_support.deadline_asked(rig, Deadline(tick: 1, wait: ForAnswers))
    let _first = look_support.record(rig, seq: 1, generation: 1)

    // The second tick waits for a stand-in that answers once the test releases it, after the
    // three deadlines that are not the one it waits for: those of the tick before, and the one
    // of its own wait for the list, which has ended.
    let answers_2 =
      ask_support.while_suspended(process: held.pid, body: fn() {
        look_support.give_listing(rig, [held])
        look_support.send_tick(ticks)
        let listing_2 =
          look_support.deadline_asked(rig, Deadline(tick: 2, wait: ForListing))
        let answers_2 =
          look_support.deadline_asked(rig, Deadline(tick: 2, wait: ForAnswers))
        list.each([listing_1, answers_1, listing_2], look_support.fire)
        answers_2
      })
    let ticks = look_support.await_tick(rig)
    let written = look_support.record(rig, seq: 2, generation: 1)
    assert written.maps
      == Some([
        MapEntry(
          map: ship,
          outcome: look_support.answer(incarnation: 1, nth: 1),
        ),
      ])
      as "the wait went on past the three deadlines and took the answer that came after them"
    assert look_support.looks_taken(held) == [1]
      as "the stand-in took the one Look of the tick"

    // The wait has ended, so its own deadline and the first tick's come to an idle looker.
    look_support.fire(answers_2)
    look_support.fire(answers_1)
    assert mailbox_support.queued(mailbox_support.settled(looker_pid)) == 0
      as "a deadline that comes between ticks was taken off the looker's mailbox"
    let _ticks = look_support.tick(rig, ticks)
    let third = look_support.record(rig, seq: 3, generation: 1)
    assert third.maps
      == Some([
        MapEntry(
          map: ship,
          outcome: look_support.answer(incarnation: 1, nth: 2),
        ),
      ])
      as "the next tick asks again and takes its own answer"
  })
}

// ── An answer that is no look ───────────────────────────────────────────────

pub fn an_answer_that_is_no_look_ends_the_looker_and_not_the_map_that_gave_it_test() -> Nil {
  use <- owned_test.run(30_000)
  recording_support.in_folder(fn(folder) {
    let rig = look_support.rig(folder:)
    let confused = look_support.confused_standin(map: ship, incarnation: 1)
    let watched =
      ask_support.while_suspended(process: confused.pid, body: fn() {
        look_support.give_listing(rig, [confused])
        let looker_pid = look_support.begin(rig.settings)
        // The looker ends with a panic by design; the link would take the test with it.
        process.unlink(looker_pid)
        let watched = mailbox_support.monitor_in_place(looker_pid)
        holds_one_look(confused)
        watched
      })
    let ended =
      ask_support.ended(
        watched:,
        what: "the looker to end on an answer that is no look",
      )
    assert ask_support.panic_message(ask_support.raised(ended))
      == look_support.no_look_panic
      as "the looker ended with the panic of the answer that is no look"
    assert process.is_alive(mailbox_support.settled(confused.pid))
      as "the map that gave the answer goes on: the panic is the looker's, not the map's"
  })
}

// ── The write and the next tick ─────────────────────────────────────────────

pub fn the_next_tick_is_asked_for_only_after_the_write_has_ended_so_a_slow_collection_stretches_the_period_test() -> Nil {
  use <- owned_test.run(30_000)
  recording_support.in_folder(fn(folder) {
    let rig = look_support.rig(folder:)
    let held = look_support.standin(map: ship, incarnation: 1)
    // The seam reads the file at the moment the looker asks for its next tick.
    let reads = process.new_subject()
    let settings =
      LookSettings(..rig.settings, schedule: fn(looker, _delay_ms) {
        process.send(reads, #(looker, simplifile.read(rig.file)))
      })
    ask_support.while_suspended(process: held.pid, body: fn() {
      look_support.give_listing(rig, [held])
      let _looker = look_support.begin(settings)
      holds_one_look(held)
      already_there.nothing(
        on: reads,
        because: "the looker is inside its first tick: the stand-in holds its Look and no deadline was fired, so the collection has not ended and no tick is asked for",
      )
    })
    // The stand-in is resumed and answers; the collection ends, the record is written and only
    // then is the next tick asked for.
    let #(_looker, read) =
      open_wait.received(reads, "the looker's request for its next tick")
    let assert Ok(text) = read
      as "the file was there when the next tick was asked for: nothing had written it before this tick"
    let assert Ok(written) = look.decode(text)
      as "the file held one whole record when the next tick was asked for"
    assert written.seq == 1 as "it was this tick's record"
    assert written.maps
      == Some([
        MapEntry(
          map: ship,
          outcome: look_support.answer(incarnation: 1, nth: 1),
        ),
      ])
      as "it held the answer that ended the slow collection"
  })
}

pub fn the_record_carries_when_its_collection_began_and_ended_on_the_clock_the_settings_give_test() -> Nil {
  use <- owned_test.run(30_000)
  recording_support.in_folder(fn(folder) {
    let rig = look_support.rig(folder:)
    let held = look_support.standin(map: ship, incarnation: 1)
    ask_support.while_suspended(process: held.pid, body: fn() {
      look_support.give_listing(rig, [held])
      let _looker = look_support.begin(rig.settings)
      holds_one_look(held)
      // The looker waits for the stand-in's answer, which the held stand-in does not give, so it
      // has read its clock for the start of the collection and not for its end.
      look_support.set_clock(rig, to: 5000)
    })
    let looker = look_support.await_tick(rig)
    let first = look_support.record(rig, seq: 1, generation: 1)
    assert first.began_ms == look_support.clock_starts_at
      as "the start was read before the listing, which moved the clock by its own time"
    assert first.ended_ms == 5000
      as "the end was read after the answers were gathered"
    assert first.took_ms == 5000 - look_support.clock_starts_at
      as "the time taken is the difference of the two"
    let _looker = look_support.tick(rig, looker)
    let second = look_support.record(rig, seq: 2, generation: 1)
    assert second.began_ms >= first.ended_ms
      as "the next collection began no earlier than the last one ended"
  })
}

pub fn a_looker_whose_write_fails_logs_one_warning_goes_on_and_logs_once_when_it_writes_again_test() -> Nil {
  use <- owned_test.run(30_000)
  // The test VM's primary level is notice, which drops the info line; the server's start sets
  // info (`show_info_lines`). The level is the node's, so the test is serial.
  use <- unitest.tag("serial")
  use <- log_capture.at_level(level: atom.create("info"))
  let rows = [
    #(
      "the file is a directory",
      fn(rig: look_support.Rig) {
        let assert Ok(Nil) = simplifile.delete(rig.file)
          as "the file is removed"
        let assert Ok(Nil) = simplifile.create_directory(rig.file)
          as "a directory is made in its place"
        Nil
      },
      fn(rig: look_support.Rig) {
        let assert Ok(Nil) = simplifile.delete(rig.file)
          as "the directory is removed"
        Nil
      },
    ),
    #(
      "the folder is gone",
      fn(rig: look_support.Rig) {
        let assert Ok(Nil) = simplifile.delete(rig.folder)
          as "the folder is removed"
        Nil
      },
      fn(rig: look_support.Rig) {
        let assert Ok(Nil) = simplifile.create_directory(rig.folder)
          as "the folder is made again"
        Nil
      },
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, break, restore) = row
    recording_support.in_folder(fn(folder) {
      let rig = look_support.rig(folder:)
      look_support.give_listing(rig, [])
      let #(looker_pid, looker) = look_support.start(rig)
      let _first = look_support.record(rig, seq: 1, generation: 1)
      let logged = process.new_subject()
      let capture = log_capture.start(from: looker_pid, into: logged)

      break(rig)
      let looker = look_support.tick(rig, looker)
      let looker = look_support.tick(rig, looker)
      let assert [#("warning", _)] =
        already_there.drained(
          from: logged,
          because: "the looker logs before it asks for its next tick, and the test took that ask",
        )
        as { name <> ": two failed ticks give one warning" }
      assert process.is_alive(looker_pid)
        as { name <> ": the looker is alive and ticks on" }

      restore(rig)
      let looker = look_support.tick(rig, looker)
      let _written = look_support.record(rig, seq: 4, generation: 1)
      let assert [#("info", _)] =
        already_there.drained(
          from: logged,
          because: "the looker logs before it asks for its next tick, and the test took that ask",
        )
        as { name <> ": the tick that writes again says so once" }
      let _looker = look_support.tick(rig, looker)
      assert already_there.drained(
          from: logged,
          because: "the looker logs before it asks for its next tick, and the test took that ask",
        )
        == []
        as { name <> ": a second write that works says nothing" }
      log_capture.stop(capture)
    })
  })
}
