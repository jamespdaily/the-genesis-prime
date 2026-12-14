//// Two functions that take a known kind of time, for the test that the load tool's meter
//// reads time a function works and not time it waits (`load/load_work_test`).

import gleam/erlang/process.{type Subject}

/// Waits in a receive for the answer of another process: the process is not running while it
/// waits.
pub fn waits(answer answer: Subject(Int)) -> Int {
  case process.receive_forever(answer) {
    0 -> 0
    sum -> sum
  }
}

/// Adds up the numbers below `rounds`: the process runs for all of it.
pub fn works(rounds rounds: Int) -> Int {
  case rounds {
    0 -> 0
    _ -> add_up(rounds, 0)
  }
}

fn add_up(rounds: Int, sum: Int) -> Int {
  case rounds {
    0 -> sum
    _ -> add_up(rounds - 1, sum + rounds)
  }
}
