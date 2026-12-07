//// The looker (`genesis_prime/platform/health/looker`) against the real Maps and a real map, the
//// two cases a stand-in cannot show: Maps that does not answer, and a map that ends between the
//// listing and the look. The looker is started by the test, with no supervisor and no setting;
//// its ticks are driven by hand (`look_support`). Expected values come from these places.
//// - The registry's list (`genesis_prime/map/registry`): `ask_running` sends Maps one `Running`
////   and gives Maps' pid to watch, `Error(Nil)` when no process holds the name, and Maps answers a
////   `Running` to the reply subject it was given, in the order of its mailbox. The record says
////   `not listed` for a list that did not come, and never an empty list.
//// - The service's ask (`service.call_subject`): a service that has ended drops the message, so
////   the asker's monitor is the end of the wait; a map that ended is listed `ended before answer`.
//// - OTP's `erlang:suspend_process` and the mailbox: a suspended process takes nothing and what is
////   sent to it queues in the order sent, so the looker's `Running` and Maps' own monitor message
////   of the map's exit stay in that order.

import genesis_prime/platform/health/health.{Deadline, ForListing}
import genesis_prime/platform/health/look.{
  Answered, EndedBeforeAnswer, MapEntry, Totals,
}
import gleam/erlang/process
import gleam/list
import gleam/option.{None, Some}
import root/ask_support
import support/already_there
import support/driven_time
import support/event_wait
import support/look_support
import support/mailbox_support
import support/recording_support
import support/world_support.{type World}
import support/world_watch_support
import tools/owned_test

/// A world with no spawn on the driven clock, whose Maps runs the ship's map once the test has
/// found it.
fn driven_world() -> World {
  world_support.start(
    time: driven_time.new(),
    spawns: [],
    respawn_ms: 1000,
    idle_stop_ms: world_watch_support.idle_stop_ms,
    sweep_ms: world_watch_support.sweep_ms,
  )
}

pub fn maps_that_does_not_answer_gives_a_record_of_no_list_and_one_running_ask_and_its_late_reply_leaves_nothing_in_the_looker_test() -> Nil {
  use <- owned_test.run(30_000)
  recording_support.in_folder(fn(folder) {
    let world = driven_world()
    let run = world_watch_support.started(world)
    let assert Ok(maps) = process.named(world.maps) as "Maps runs"
    let rig = look_support.rig(folder:)
    let waiting = mailbox_support.queued(mailbox_support.settled(maps))

    // Maps is held across three ticks: the first ends when the test fires its deadline for the
    // list, and no tick sends a second `Running` while the first has no answer.
    let #(looker, ticks, records) =
      ask_support.while_suspended(maps, fn() {
        let looker =
          look_support.begin(look_support.world_settings(rig, maps: world.maps))
        let asked =
          look_support.deadline_asked(rig, Deadline(tick: 1, wait: ForListing))
        let ticks = look_support.run_out(rig, asked:, looker:, held: [maps])
        let first = look_support.record(rig, seq: 1, generation: 1)
        let ticks = look_support.tick(rig, ticks)
        let second = look_support.record(rig, seq: 2, generation: 1)
        let ticks = look_support.tick(rig, ticks)
        let third = look_support.record(rig, seq: 3, generation: 1)
        already_there.nothing(
          on: rig.armed,
          because: "Maps' ask is outstanding from the first tick, so the second and the third send no Running and begin no wait",
        )
        // The three ticks have ended, so every `Running` they sent is in Maps' mailbox; a second
        // one would make the count one more, and the wait would end by its deadline, naming this.
        event_wait.until(
          "Maps' mailbox holds exactly one Running, the first tick's",
          fn() { mailbox_support.queued(maps) == waiting + 1 },
        )
        assert mailbox_support.monitored(mailbox_support.settled(looker))
          == [maps]
          as "the looker holds one monitor, on Maps, for the one ask that is outstanding"
        #(looker, ticks, [first, second, third])
      })
    assert list_of_maps(records) == [None, None, None]
      as "each of the three records says the maps are not listed, which a page must not read as no map running"

    // Maps is resumed: it answers the one `Running` to the looker, which is idle, and the
    // looker takes the late list off its mailbox and keeps nothing of it.
    let _maps = mailbox_support.settled(maps)
    assert mailbox_support.queued(mailbox_support.settled(looker)) == 0
      as "the late list was taken off the looker's mailbox: Maps sent it before it was settled, and the looker took what was sent before it answered the settle"
    assert mailbox_support.monitored(mailbox_support.settled(looker)) == []
      as "the looker holds no monitor once the late reply has settled the ask"

    let _ticks = look_support.tick(rig, ticks)
    let listed = look_support.record(rig, seq: 4, generation: 1)
    assert listed.maps
      == Some([
        MapEntry(
          map: world_watch_support.ship,
          outcome: Answered(
            incarnation: run.incarnation,
            players: [],
            spawns: [],
          ),
        ),
      ])
      as "the next tick lists the running map, which has no player and no spawn, and nothing of the late list is in it"
    assert listed.totals
      == Totals(players: 0, spawns: 0, answered: 1, not_answering: 0, ended: 0)
      as "the totals count the one answered map"

    // A name no process holds: no list, no crash.
    let absent_rig = look_support.rig(folder:)
    let absent = process.new_name("maps_that_is_not_registered")
    let absent_looker =
      look_support.begin(look_support.world_settings(absent_rig, maps: absent))
    let _absent_ticks = look_support.await_tick(absent_rig)
    let none = look_support.record(absent_rig, seq: 1, generation: 1)
    assert none.maps == None
      as "a Maps that is not registered gives no list, the same as one that does not answer"
    assert process.is_alive(absent_looker)
      as "a looker whose Maps is not registered goes on"
    world_support.stop(world:)
  })
}

pub fn a_map_that_ends_between_the_listing_and_the_look_is_listed_ended_before_answer_test() -> Nil {
  use <- owned_test.run(30_000)
  recording_support.in_folder(fn(folder) {
    let world = driven_world()
    let run = world_watch_support.started(world)
    let assert Ok(maps) = process.named(world.maps) as "Maps runs"
    // No deadline is fired, so the only thing that can end the wait for the map is its death.
    let rig = look_support.rig(folder:)
    let waiting = mailbox_support.queued(mailbox_support.settled(maps))

    // The looker's `Running` queues in Maps first; the map is killed after it, so Maps' monitor
    // message of the exit queues behind it: Maps answers with the dead map still in its list.
    ask_support.while_suspended(maps, fn() {
      let _looker =
        look_support.begin(look_support.world_settings(rig, maps: world.maps))
      event_wait.until("the looker's Running waits in Maps' mailbox", fn() {
        mailbox_support.queued(maps) == waiting + 1
      })
      process.kill(run.pid)
      event_wait.until(
        "Maps' mailbox holds the map's exit behind the Running",
        fn() { mailbox_support.queued(maps) == waiting + 2 },
      )
    })
    let _ticks = look_support.await_tick(rig)
    let ended = look_support.record(rig, seq: 1, generation: 1)
    assert ended.maps
      == Some([
        MapEntry(map: world_watch_support.ship, outcome: EndedBeforeAnswer),
      ])
      as "the map Maps listed is dead when the Look reaches it: it is listed ended before answer, by its death and not by the bound"
    assert ended.totals
      == Totals(players: 0, spawns: 0, answered: 0, not_answering: 0, ended: 1)
      as "the totals count the one ended map"
    world_support.stop(world:)
  })
}

fn list_of_maps(
  records: List(look.Look),
) -> List(option.Option(List(look.MapEntry))) {
  list.map(records, fn(record) { record.maps })
}
