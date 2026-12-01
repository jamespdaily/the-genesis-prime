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
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/string
import simplifile
import support/driven_time
import support/game_wire_support.{TwoEntered}
import support/login_support
import support/recording_support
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

pub fn the_connections_and_the_units_lines_reach_the_file_in_the_writers_order_test() -> Nil {
  use <- owned_test.run(120_000)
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
