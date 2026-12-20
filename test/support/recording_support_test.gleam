//// The folder of a test (`recording_support.in_folder`): it is removed after the processes
//// that write into it have ended. The evidence is the failing CI log of check run 50532081033:
//// `simplifile.delete` of a test's folder returned `eexist` while a process the test started
//// still wrote into it.

import gleam/erlang/process
import gleam/int
import simplifile
import support/recording_support
import tools/open_wait
import tools/owned_test

/// How many files the writer makes: enough that a removal which does not wait for the writer
/// overtakes it.
const files = 500

/// Source: the CI log of check run 50532081033 (`in_folder`, "the folder was removed", `eexist`). The
/// writer starts writing when the body sends it the go-ahead, as the body's last act, so it
/// is still running when the body ends. It tells whether every write succeeded, then ends; no
/// clock is read. The folder removed under it would fail a write or the removal.
pub fn a_folder_is_removed_after_a_writer_still_running_at_the_end_of_the_body_has_ended_test() -> Nil {
  use <- owned_test.run(60_000)
  let started = process.new_subject()
  let done = process.new_subject()
  let writer =
    process.spawn_unlinked(fn() {
      let go = process.new_subject()
      process.send(started, go)
      let folder = open_wait.received(go, "the go-ahead to write")
      let every_write_succeeded =
        int.range(from: 1, to: files + 1, with: True, run: fn(all, n) {
          simplifile.write(folder <> "/" <> int.to_string(n), "x") == Ok(Nil)
          && all
        })
      process.send(done, every_write_succeeded)
    })
  let go = open_wait.received(started, "the writer's start")

  recording_support.in_folder(fn(folder) {
    recording_support.writes_into(folder:, writer:)
    process.send(go, folder)
  })

  assert process.is_alive(writer) == False
    as "the folder was removed only after the writer ended"
  assert open_wait.received(done, "the writer's report")
    as "every write of the writer succeeded, so the folder was there until it ended"
}
