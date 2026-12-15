//// What a failed test says of a node that ended before it printed what the test
//// waited for. A pure function of the node's exit status and its output, so the
//// report's words are tested without starting a node.

import gleam/int
import gleam/list
import gleam/result
import gleam/string
import support/fixed_seed

/// The report: the exit status, the last quest step the node's bot started (a step
/// named by its quest number, as `tutorial_bot` names them), the last three waits
/// it named (the innermost is a frame read, the ones before it say what the read was
/// for), the seeds its listeners issued, and its last 25 lines.
pub fn of(
  status status: Int,
  output output: String,
  wanted wanted: String,
) -> String {
  let lines = string.split(output, "\n")
  let waits =
    list.filter(lines, fn(line) { string.starts_with(line, "step: ") })
  let quest_steps = list.filter(waits, is_a_quest_step)
  let seeds = list.filter(lines, string.starts_with(_, "seed "))
  "the node ended with status "
  <> int.to_string(status)
  <> " before it printed \""
  <> wanted
  <> "\"; the last quest step the bot started:\n"
  <> string.join(list.drop(quest_steps, list.length(quest_steps) - 1), "\n")
  <> "\nthe last waits the bot named:\n"
  <> string.join(list.drop(waits, list.length(waits) - 3), "\n")
  <> "\nthe seeds the node's listeners issued under "
  <> fixed_seed.salt_variable
  <> ": "
  <> fixed_seed.salt_shown(fixed_seed.test_salt())
  <> " (repeat it: "
  <> fixed_seed.repeat_command(
    name: fixed_seed.test_name(),
    salt: fixed_seed.test_salt(),
  )
  <> "):\n"
  <> string.join(seeds, "\n")
  <> "\nits last lines:\n"
  <> string.join(list.drop(lines, list.length(lines) - 25), "\n")
}

/// Whether a `step: ` line of the bot names a quest (`step: 10527: hoverboard ...`),
/// not a frame read or the entry.
fn is_a_quest_step(line: String) -> Bool {
  case
    string.split_once(string.drop_start(line, string.length("step: ")), ": ")
  {
    Ok(#(first, _)) -> result.is_ok(int.parse(first))
    Error(Nil) -> False
  }
}
