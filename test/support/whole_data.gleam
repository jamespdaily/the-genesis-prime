//// Whether a whole-data sweep runs: a test that reads every row of the world database to count or compare them
//// (tagged `world_data`) runs where `GENESIS_WHOLE_DATA` is `1` (the nightly job, and the two spawn count
//// tests of `./check part spawn-counts`) and is skipped where it is unset (a world-data part run without it).
//// Where it is `1` and something the sweep reads is missing, the sweep fails naming it: a green run must have
//// checked everything.

import data/world/terrain_support
import envoy
import gleam/bool
import gleam/list
import support/client_tables
import support/route_world_data
import support/world_content_support
import unitest

/// Something a sweep reads, with the question that says it is there.
pub type Need {
  Need(name: String, present: fn() -> Bool)
}

/// What a sweep does in this run.
pub type Decision {
  /// The run does not ask for the whole-data sweeps.
  Skip
  /// The run asks for them and everything the sweep reads is there.
  Run
  /// The run asks for them and the first need, in the order given, is not there.
  Missing(need: String)
}

/// Whether the variable's value asks for the whole-data sweeps: `1` does, anything else, or no variable, does not.
pub fn wanted(variable variable: Result(String, Nil)) -> Bool {
  variable == Ok("1")
}

/// What a sweep does for the variable's value and its needs; a need is asked only when the sweep is asked for.
pub fn decide(
  variable variable: Result(String, Nil),
  needs needs: List(Need),
) -> Decision {
  use <- bool.guard(when: !wanted(variable:), return: Skip)
  case list.find(needs, fn(need) { !need.present() }) {
    Ok(need) -> Missing(need: need.name)
    Error(Nil) -> Run
  }
}

/// The body of a whole-data sweep: skipped where `GENESIS_WHOLE_DATA` is not `1`, a failure naming the need where
/// it is `1` and a need is missing, and `next` otherwise.
pub fn sweep(needs needs: List(Need), next next: fn() -> Nil) -> Nil {
  case decide(variable: envoy.get("GENESIS_WHOLE_DATA"), needs:) {
    Skip -> unitest.guard(False, next)
    Run -> next()
    Missing(need:) ->
      panic as {
        "GENESIS_WHOLE_DATA is 1 and this sweep's need is missing: " <> need
      }
  }
}

/// The client's tables are extracted (`GENESIS_NO_CLIENT` is not `1`).
pub fn client_tables() -> Need {
  Need("the client's tables", client_tables.present)
}

/// The world database folder is named (`GENESIS_WORLD_DATA`).
pub fn world_database() -> Need {
  Need("the world database folder (GENESIS_WORLD_DATA)", fn() {
    envoy.get("GENESIS_WORLD_DATA") != Error(Nil)
  })
}

/// The real ground folder is there with the client's tables.
pub fn real_ground() -> Need {
  Need("the real ground folder", terrain_support.real_folder_present)
}

/// Both folders the world content's load reads: the world database and the real ground.
pub fn world_content() -> Need {
  Need(
    "the world database folder and the real ground folder",
    world_content_support.present,
  )
}

/// The world database folder and the client's tables, which the route sweeps read.
pub fn route_data() -> Need {
  Need(
    "the world database folder and the client's tables",
    route_world_data.world_data_present,
  )
}

/// The world database's `spawn.tsv` is the file whose counts the test pins.
pub fn spawn_file_pin() -> Need {
  Need("the spawn.tsv the test's counts were made over", fn() {
    world_content_support.spawn_file_sha256()
    == world_content_support.pinned_spawn_sha256
  })
}
