//// A game connection's recording through the whole server, with its unit a process of its own
//// (genesis_prime/platform/recording/writer): the connection starts one writer, every join it
//// sends carries it, and the unit writes the unstamped inputs it takes through it, named by its
//// rule, so the file holds the link's lines and the unit's in the order the writer took them
//// (`wire_recording.read` refuses a file whose sequence does not grow). Expected values are the
//// writer's doc comments and the rule's own name. Every wait is for an event the test's own
//// condition ends.

import bots/game_client
import genesis_prime/platform/recording/wire_recording.{type Line}
import genesis_prime/root/server
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import simplifile
import support/driven_time
import support/game_wire_support.{TwoEntered}
import support/login_support
import support/recording_support
import support/supervisor_children
import tools/owned_test

const unit_shell = "genesis_prime/unit/process"

/// The server's tree on the driven clock `time`, its game connections recorded into `folder`
/// when it is given.
fn started_recording(
  folder folder: option.Option(String),
  time time: driven_time.Time,
) -> login_support.Started {
  login_support.start_with(time:, change: fn(settings) {
    server.Settings(
      ..settings,
      game: server.Served(
        ..settings.game,
        wire_recorder: option.map(folder, recording_support.wire_recorder),
      ),
    )
  })
}

/// The recordings in `folder` by the number of their connection, the first connection first.
fn recording_files(folder folder: String) -> List(String) {
  let assert Ok(names) = simplifile.read_directory(folder)
    as "the recording folder reads"
  names
  |> list.sort(fn(first, second) {
    int.compare(connection_number(first), connection_number(second))
  })
  |> list.map(fn(name) { folder <> "/" <> name })
}

/// The number between the last dash and the suffix of a recording's file name.
fn connection_number(name: String) -> Int {
  let assert Ok(last) = list.last(string.split(name, "-"))
    as "a recording's name holds the connection's number"
  let assert Ok(number) = int.parse(string.replace(last, ".jsonl", ""))
    as "the number is an integer"
  number
}

fn unit_lines(lines lines: List(Line)) -> List(wire_recording.Input) {
  list.filter_map(lines, fn(line) {
    case line {
      wire_recording.TookBy(shell:, input:, ..) if shell == unit_shell ->
        Ok(input)
      wire_recording.TookBy(..)
      | wire_recording.Took(..)
      | wire_recording.Wrote(..) -> Error(Nil)
    }
  })
}

// Whole server: the unit's recording holds an order or a start only a listener holds: the connection's file, the writer's order and a unit's lines under the server's tree
pub fn the_connections_and_the_units_lines_reach_the_file_in_the_writers_order_test() -> Nil {
  use <- owned_test.run(60_000)
  use folder <- recording_support.in_folder
  let time = driven_time.new()
  let TwoEntered(started:, first:, second:, first_have:, ..) =
    game_wire_support.two_players_enter(
      started: started_recording(folder: Some(folder), time:),
      first_class: 4,
      level: 1,
    )
  // The second player moves five times at once while its unit's news reaches the first's unit:
  // the second's link takes reads and the first's unit takes the map's and the relays' inputs,
  // two shells of two players writing at once.
  list.each([0.0, 1.0, 2.0, 3.0, 4.0], fn(step) {
    game_client.send_world(
      game: second,
      message_id: 0x0637,
      body: game_client.moves_body(client_clock: 0x1234, commands: [
        game_client.position_command(x: 100.5 +. step, y: 50.25, z: -200.75),
      ]),
    )
  })
  let #(_moves, _first_have) =
    game_client.read_kept(game: first, have: first_have, count: 5)
  game_client.close(game: second)
  game_client.close(game: first)
  login_support.await_no_game_connection(started)
  login_support.stop(started)
  let files = recording_files(folder:)
  assert list.length(files) == 2 as "one recording for each game connection"
  let lines =
    list.map(files, fn(path) { recording_support.whole_recording(path:).lines })
  assert list.any(lines, fn(of_one) { unit_lines(lines: of_one) != [] })
    as "a unit's input is a line of its connection's file, named by the unit's rule"
  assert list.all(lines, fn(of_one) {
    list.any(of_one, fn(line) {
      case line {
        wire_recording.Took(input: wire_recording.Read(..), ..) -> True
        wire_recording.Took(..)
        | wire_recording.TookBy(..)
        | wire_recording.Wrote(..) -> False
      }
    })
  })
    as "and the link's reads are lines of the same files"
}

// Whole server: the unit's recording holds an order or a start only a listener holds: the connection's file, the writer's order and a unit's lines under the server's tree
pub fn a_second_stay_of_one_connection_writes_through_the_same_writer_test() -> Nil {
  use <- owned_test.run(60_000)
  use folder <- recording_support.in_folder
  // A second stay of one connection is a second join of the connection's shell: the second
  // player camps out and plays again (`game_client.camp_and_play`), so the map starts another
  // unit for it. The second unit finds the connection's one writer in its join: no writer is
  // started for it, and its inputs are lines of the same file.
  let time = driven_time.new()
  let TwoEntered(started:, first:, second:, second_character:, second_have:, ..) =
    game_wire_support.two_players_enter(
      started: started_recording(folder: Some(folder), time:),
      first_class: 4,
      level: 1,
    )
  let assert Ok(writers) = process.named(started.settings.writers)
    as "the writer supervisor runs"
  assert list.length(supervisor_children.in_start_order(writers)) == 2
    as "each of the two connections has its writer"
  let #(_entry, second_have) =
    game_client.camp_and_play(
      game: second,
      have: second_have,
      character_id: second_character,
    )
  assert list.length(supervisor_children.in_start_order(writers)) == 2
    as "the second unit started no writer of its own"
  let assert [_first_file, second_file] = recording_files(folder:)
    as "one recording for each connection"
  let before = list.length(unit_lines(lines: so_far(path: second_file)))
  // The first player's client drops: the map tells the second's new unit that the first's unit
  // is gone, which the unit takes as an input of its own, and writes before it writes the 0x355.
  game_client.close(game: first)
  let #(_gone, _second_have) =
    game_client.read_message(
      game: second,
      have: second_have,
      message_id: 0x0355,
    )
  assert list.length(unit_lines(lines: so_far(path: second_file))) > before
    as "the second unit's input is a line of the connection's file, though the first unit had ended"
  game_client.close(game: second)
  login_support.await_no_game_connection(started)
  login_support.stop(started)
}

/// The lines of a recording its connection has not closed yet.
fn so_far(path path: String) -> List(Line) {
  recording_support.lines_so_far(path:)
}

// Whole server: the unit's recording holds an order or a start only a listener holds: the connection's file, the writer's order and a unit's lines under the server's tree
pub fn a_connection_with_no_recorder_starts_no_writer_and_writes_no_unit_line_test() -> Nil {
  use <- owned_test.run(60_000)
  // Rows: a game connection of a recorded server has one writer, a child of the writer
  // supervisor, once it has played into the world; one of a server that records nothing has
  // none and no file.
  list.each([True, False], fn(recorded) {
    use folder <- recording_support.in_folder
    let time = driven_time.new()
    let started =
      started_recording(
        folder: case recorded {
          True -> Some(folder)
          False -> None
        },
        time:,
      )
    let #(game, character) =
      game_wire_support.new_player(
        started:,
        number: 1,
        character_name: "Zed Qu",
      )
    game_wire_support.send_play(game:, character_id: character)
    let #(_burst, _have) = game_client.read_entry_kept(game:, have: <<>>)
    let assert Ok(writers) = process.named(started.settings.writers)
      as "the writer supervisor runs"
    let count = list.length(supervisor_children.in_start_order(writers))
    case recorded {
      True -> {
        assert count == 1 as "a recorded game connection has one writer"
        assert list.length(recording_files(folder:)) == 1 as "and one file"
      }
      False -> {
        assert count == 0
          as "a game connection of a server that records nothing has no writer"
        assert simplifile.read_directory(folder) == Ok([])
          as "and writes no file"
      }
    }
    game_client.close(game:)
    login_support.await_no_game_connection(started)
    login_support.stop(started)
  })
}
