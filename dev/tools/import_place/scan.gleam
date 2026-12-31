//// The scripts the imports run over the client's files, and the answer of the one
//// that reads the client's floors.

import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import shellout

/// The interpreter the repository's scripts are run with.
const python = "python3.13"

/// How many places one run of the floor scan is asked: an argument list has a limit,
/// and each run reads the world's props again.
const places_in_a_run = 4000

pub type Failure {
  CommandFailed(command: String, reason: String)
  Unanswered(output: String)
}

pub fn describe(failure failure: Failure) -> String {
  case failure {
    CommandFailed(command:, reason:) -> command <> " failed: " <> reason
    Unanswered(output:) -> "the floor scan answered " <> output
  }
}

fn command(
  run: String,
  arguments: List(String),
  opt: List(shellout.CommandOpt),
) -> Result(String, Failure) {
  shellout.command(run:, with: arguments, in: ".", opt:)
  |> result.map_error(fn(failed) {
    CommandFailed(
      run <> " " <> string.join(list.take(arguments, 3), " "),
      failed.1,
    )
  })
}

/// What the script of `scripts/data` prints.
pub fn script(
  name name: String,
  arguments arguments: List(String),
) -> Result(String, Failure) {
  run_script(name, arguments, [])
}

fn run_script(
  name: String,
  arguments: List(String),
  opt: List(shellout.CommandOpt),
) -> Result(String, Failure) {
  command(python, ["-I", "scripts/data/" <> name, ..arguments], opt)
}

/// The commit a checkout is at, in nine characters.
pub fn commit(of folder: String) -> Result(String, Failure) {
  command("git", ["-C", folder, "rev-parse", "--short=9", "HEAD"], [])
  |> result.map(string.trim)
}

/// The floor heights of each place of the world.
pub fn of_world(
  world_id world_id: Int,
  places places: List(#(Float, Float)),
) -> Result(Dict(#(Float, Float), List(Float)), Failure) {
  use runs <- result.map(
    list.try_map(list.sized_chunk(places, into: places_in_a_run), fn(asked) {
      // The scan names on stderr each model the client lacks: left on the
      // terminal, so the name is seen and the answer stays one line to a place.
      use output <- result.try(
        run_script(
          "dungeon_scan.py",
          ["floors", int.to_string(world_id), ..list.map(asked, argument)],
          [shellout.LetBeStderr],
        ),
      )
      floors(output:, asked:) |> result.replace_error(Unanswered(output))
    }),
  )
  list.fold(runs, dict.new(), dict.merge)
}

/// The floor heights of each place asked, from `dungeon_scan.py floors`, which
/// answers one line to a place. `Error(Nil)` for an answer that is not one line to
/// each place in order.
pub fn floors(
  output output: String,
  asked asked: List(#(Float, Float)),
) -> Result(Dict(#(Float, Float), List(Float)), Nil) {
  let lines = string.split(output, "\n") |> list.filter(fn(line) { line != "" })
  use pairs <- result.try(
    list.strict_zip(asked, lines) |> result.replace_error(Nil),
  )
  list.try_map(pairs, fn(pair) {
    let #(place, line) = pair
    use #(said, found) <- result.try(string.split_once(line, " "))
    case said == argument(place) {
      True ->
        string.split(found, " ")
        |> list.filter(fn(one) { one != "" })
        |> list.try_map(height)
        |> result.map(fn(heights) { #(place, heights) })
      False -> Error(Nil)
    }
  })
  |> result.map(dict.from_list)
}

fn height(one: String) -> Result(Float, Nil) {
  use #(number, _) <- result.try(string.split_once(one, ":"))
  float.parse(number)
}

/// The place as the scan is asked for it.
pub fn argument(place place: #(Float, Float)) -> String {
  float.to_string(place.0) <> "," <> float.to_string(place.1)
}
