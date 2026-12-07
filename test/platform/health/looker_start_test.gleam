//// What the server's start gives the looker: nothing when `GENESIS_RECORD_DIR` is unset or empty,
//// and `look.rec` in the folder, Maps' name, and the period and the two bounds when it is set.
//// The lookup is planted here, since the environment is shared by every test. The dashboard is a
//// development tool, so the client has no say: the evidence is `sitting.record_folder` (which
//// reads the variable) and `genesis_prime.with_health`; the period and the bounds are this
//// project's own marked guesses, until a load run sets them.

import genesis_prime
import genesis_prime/platform/health/health
import genesis_prime/platform/health/tree
import gleam/list
import gleam/option.{None, Some}
import gleam/otp/supervision
import gleam/string
import root/ask_support
import support/driven_time
import support/event_wait
import support/factory_support
import support/login_support
import support/mailbox_support
import support/recording_support
import tools/owned_test

/// Source: `genesis_prime.with_health` (the folder is `GENESIS_RECORD_DIR`; unset and empty are no
/// folder, `sitting.record_folder`); the file is `look.rec` (`look_file.gleam`: the file holds one
/// whole record, not lines of a log, so its name does not end in `.jsonl`); the period of 2,000 ms
/// and the two bounds of 200 ms are marked guesses. The looker the settings give asks
/// Maps' own name, which the test shows by a process that holds the name and takes the looker's
/// ask; the five supervisors the sampler watches are as they were.
pub fn the_servers_settings_give_the_looker_maps_name_a_file_in_the_sitting_folder_and_guessed_period_and_bounds_and_no_look_when_there_is_no_folder_test() -> Nil {
  use <- owned_test.run(10_000)
  recording_support.in_folder(fn(folder) {
    let settings = login_support.servers_settings_on(time: driven_time.new())

    assert genesis_prime.with_health(settings:, read: list.key_find([], _)).health
      == None
      as "no GENESIS_RECORD_DIR, no health report and no look"
    assert genesis_prime.with_health(settings:, read: list.key_find(
        [#("GENESIS_RECORD_DIR", "")],
        _,
      )).health
      == None
      as "an empty GENESIS_RECORD_DIR is no folder, so no look"

    let set =
      genesis_prime.with_health(settings:, read: list.key_find(
        [#("GENESIS_RECORD_DIR", folder)],
        _,
      ))
    let assert Some(health.Settings(
      look: Some(look),
      supervisors:,
      period_ms: sampler_period_ms,
      ..,
    )) = set.health
      as "a folder gives the health settings, and they hold a look"
    assert look.file == folder <> "/look.rec"
      as "the one file is look.rec in the folder"
    assert !string.ends_with(look.file, ".jsonl")
      as "the file holds one whole record, not lines of a log"
    assert look.period_ms == 2000 as "the period is 2 seconds"
    assert look.registry_bound_ms == 200
      as "the bound of the registry's list is 200 ms"
    assert look.ask_bound_ms == 200 as "the bound of a map's answer is 200 ms"
    assert look.period_ms != sampler_period_ms
      as "the looker's period is its own, not the sampler's"

    // The five watched supervisors are the sampler's, as they were; a process holds each name,
    // and the looker's ask goes to the one that holds Maps' name, which is not among the five.
    let world = settings.world
    let holders = [
      factory_support.hold(settings.store),
      factory_support.hold(settings.writers),
      factory_support.hold(world.creature_supervisor),
      factory_support.hold(world.unit_supervisor),
      factory_support.hold(world.map_supervisor),
    ]
    let maps = factory_support.hold(world.maps)
    assert list.map(supervisors, fn(watched) { watched.key })
      == [tree.Store, tree.Writers, tree.Creatures, tree.Units, tree.Maps]
      as "the watched report keys are the same five, in the same order"
    assert list.map(supervisors, fn(watched) { watched.find() })
      == list.map(holders, Ok)
      as "each key leads to the process holding the setting's name"

    // The looker is started alone, as the status supervisor starts it, with the settings' own
    // seams: its first tick sends Maps' name one `Running`, which the holder keeps.
    let tree =
      ask_support.start_tree(
        look.supervised(1000) |> supervision.map_data(fn(_ticks) { Nil }),
      )
    event_wait.until(
      "Maps' name holds the looker's one Running, the first tick's",
      fn() { mailbox_support.queued(maps) == 1 },
    )
    // The looker ends before the folder is removed, so no tick writes into a removed folder.
    let _reason = ask_support.stop_tree(tree)
    Nil
  })
}
