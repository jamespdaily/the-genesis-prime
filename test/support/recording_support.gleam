//// What the tests of a recorder share: a folder of its own under `build/`, the
//// wire recording read back from it, and a recorder that writes into it.

import genesis_prime/platform/recording/recorder.{
  type WireRecorder, type WriteError,
}
import genesis_prime/platform/recording/wire_recording
import genesis_prime/platform/recording/writer.{
  type Records, type Writer, Records,
}
import genesis_prime/platform/seed.{type Seed}
import gleam/bit_array
import gleam/crypto
import gleam/erlang/process.{type Name, type Pid}
import gleam/list
import gleam/option.{None, Some}
import gleam/otp/static_supervisor as supervisor
import gleam/string
import simplifile
import tools/open_wait

/// A new folder under `build/` that no other test uses, made empty.
pub fn new_folder() -> String {
  let folder =
    "build/test_folder/"
    <> string.lowercase(bit_array.base16_encode(crypto.strong_random_bytes(8)))
  let assert Ok(Nil) = simplifile.create_directory_all(folder)
    as "the test's folder was not made"
  folder
}

/// Runs `body` with a new folder under `build/`, and removes the folder after the processes
/// registered with `writes_into` have ended. A test that fails an assertion ends its process
/// before the removal, so a guardian process that monitors the caller removes the folder, after
/// the writers, when the caller ends for any reason. What can remain is a folder of a test
/// whose node was killed, with the guardian, and a `gleam` or other operating system process
/// the test started and did not register, which goes on writing into it.
pub fn in_folder(body: fn(String) -> a) -> a {
  let folder = new_folder()
  remove_when_owner_ends(folder)
  let result = body(folder)
  let assert Ok(Nil) = remove_after_writers(folder) as "the folder was removed"
  result
}

/// Tells the folder that `writer` writes into it: the folder is removed only after `writer` has
/// ended, so an end of the body that leaves `writer` running does not meet its next write. A
/// supervisor stands for its children, which it ends before it ends itself.
pub fn writes_into(folder folder: String, writer writer: Pid) -> Nil {
  add_writer(folder, writer)
}

// The three externals below keep the registry in an ETS table that outlives every test process,
// since the folder's guardian reads it after the test that registered a writer has ended.
// No Gleam package covers it: `gleam_stdlib` and `gleam_erlang` hold no ETS table.
@external(erlang, "recording_support_ffi", "add_writer")
fn add_writer(folder: String, writer: Pid) -> Nil

@external(erlang, "recording_support_ffi", "writers_of")
fn writers_of(folder: String) -> List(Pid)

@external(erlang, "recording_support_ffi", "forget")
fn forget(folder: String) -> Nil

/// Waits until `pid` has ended, with no limit of its own (an end that never comes shows as the
/// test's deadline, naming `what`).
fn wait_for_end(pid: Pid, what: String) -> Nil {
  let _down =
    process.new_selector()
    |> process.select_specific_monitor(process.monitor(pid), fn(down) { down })
    |> open_wait.selected(what)
  Nil
}

/// Waits until each process registered for `folder` has ended, and removes the folder.
fn remove_after_writers(folder: String) -> Result(Nil, simplifile.FileError) {
  list.each(writers_of(folder), wait_for_end(
    _,
    "the end of a writer into " <> folder,
  ))
  forget(folder)
  simplifile.delete(folder)
}

/// Starts the guardian that removes `folder` once the calling process has
/// ended. A folder already removed is no error: the caller removes it itself
/// when its body finishes.
fn remove_when_owner_ends(folder: String) -> Nil {
  let owner = process.self()
  let _guardian =
    process.spawn_unlinked(fn() {
      wait_for_end(owner, "the end of the test that owns " <> folder)
      let _removed = remove_after_writers(folder)
      Nil
    })
  Nil
}

/// The text of the one wire recording in the folder, whole or cut as the
/// shell left it.
pub fn wire_text_in(folder: String) -> String {
  let assert Ok([name]) = simplifile.read_directory(folder)
    as "one wire recording in the folder"
  let assert Ok(text) = simplifile.read(folder <> "/" <> name)
    as "the wire recording reads"
  text
}

/// A wire recorder that writes into `folder`, on the client build the tests are
/// made for and with no table digest and no realm.
pub fn wire_recorder(folder folder: String) -> WireRecorder {
  recorder.new(
    folder:,
    client_build: 16_042,
    tables_digest: None,
    realm: None,
    character_slots: 2,
    camp_countdown_ms: None,
    dev_commands: None,
    content: None,
  )
}

/// A writer supervisor started for the test and linked to the calling process, so it ends with
/// the test, and its name.
pub fn started_writers() -> Name(writer.WriterSupervisor) {
  let writers = process.new_name("test_writers")
  let assert Ok(_started) =
    supervisor.new(supervisor.OneForOne)
    |> supervisor.restart_tolerance(intensity: 3, period: 10)
    |> supervisor.add(writer.supervisor(name: writers, shutdown_ms: 1000))
    |> supervisor.start
    as "the writer supervisor started"
  writers
}

/// How long a shell waits for a writer's answer in a test, which no test reaches.
pub const answer_ms = 3_600_000

/// The recording of a listener whose connections are recorded into `folder`: a wire recorder,
/// a writer supervisor (`started_writers`), and a wait for a writer's answer that no test reaches
/// (`answer_ms`).
pub fn records(folder folder: String) -> Records {
  Records(
    recorder: wire_recorder(folder:),
    writers: started_writers(),
    answer_ms:,
  )
}

/// The writer of a connection's recording in `folder`, owned by the calling process as the
/// connection's shell owns it, a failed write told to `failed`, and the path of its file. A call
/// to it waits `answer_ms`.
pub fn started_writer(
  folder folder: String,
  answer_ms answer_ms: Int,
  failed failed: fn(WriteError) -> Nil,
) -> #(Writer, String) {
  let records = records(folder:)
  let assert Ok(Some(wire)) =
    recorder.open_if(
      recorder: Some(records.recorder),
      rule_name: "game_rule",
      connection: 1,
      accept_ordinal: 1,
      seed: counting_seed(),
    )
    as "the recording opens"
  let assert Ok(started) =
    writer.start(supervisor: records.writers, wire:, answer_ms:, failed:)
    as "the writer starts"
  #(started, recorder.path(wire:))
}

/// The recording at `path`, closed by its connection: `read` refuses a file whose sequence
/// numbers do not grow, and one that was never closed.
pub fn whole_recording(path path: String) -> wire_recording.Recording {
  let assert Ok(text) = simplifile.read(path) as "the file reads"
  let assert Ok(recording) = wire_recording.read(text)
    as "the file is a whole recording whose sequence numbers grow"
  recording
}

/// The recording at `path` as far as it goes, whether or not it is closed.
pub fn recording_so_far(path path: String) -> wire_recording.Recording {
  let assert Ok(text) = simplifile.read(path) as "the file reads"
  let assert Ok(recording) = wire_recording.read_so_far(text)
    as "the file is a recording as far as it goes"
  recording
}

/// The lines of the recording at `path` as far as it goes.
pub fn lines_so_far(path path: String) -> List(wire_recording.Line) {
  recording_so_far(path:).lines
}

/// The seed of `counting_seed_bytes`.
pub fn counting_seed() -> Seed {
  let assert Ok(counting) = seed.from_bytes(counting_seed_bytes())
    as "32 bytes are a seed"
  counting
}

/// 32 bytes counting up from 0: a seed whose every byte is different.
pub fn counting_seed_bytes() -> BitArray {
  list.repeat(Nil, 32)
  |> list.index_map(fn(_, byte) { <<byte>> })
  |> bit_array.concat
}

@external(erlang, "erlang", "unique_integer")
fn unique_integer(options: List(UniqueOption)) -> Int

type UniqueOption {
  Positive
  Monotonic
}

/// A number no other call gives, rising with each call.
pub fn unique_number() -> Int {
  unique_integer([Positive, Monotonic])
}
