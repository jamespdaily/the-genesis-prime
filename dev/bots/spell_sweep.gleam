//// The sweep: a bot per class casts each ability of its bag once and lists the server's answer.
////
//// ```
//// expectation (raw rows) ─▶ press (0x9a) ─▶ frames, stamped ─▶ answer ─▶ Row ─▶ gate lines
//// ```

import bots/game_client
import bots/spell_sweep/answer.{type Answer}
import bots/spell_sweep/expect.{type Expected}
import bots/spell_sweep/gate
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/option.{type Option}

/// One ability's result: the answer to its first press, how long its cast took from start to
/// finish when it started one, the answer to a second press made inside its cooldown, and for
/// a Targeted ability the answer to a press with no target.
pub type Row {
  Row(
    expected: Expected,
    answer: Answer,
    cast_span_ms: Option(Int),
    second_press: Option(Answer),
    without_target: Option(Answer),
  )
}

/// How far apart the bot reads the server's frames while it waits for an answer, in
/// milliseconds.
pub const step_ms = 50

/// The time added to the longest cast time and cooldown of a class in the wait between presses.
pub const wait_margin_ms = 1000

/// The player the sweep presses for: its connection, the frames of its entry, the unit id of
/// the creature the Targeted abilities are pressed at, how it reads what the server wrote, and
/// how it lets time pass.
pub type Seat {
  Seat(
    game: game_client.Game,
    entry: List(Frame),
    creature: Int,
    read: fn(BitArray) -> #(List(Frame), BitArray),
    advance: fn(Int) -> Nil,
  )
}

/// What a sweep did: a row for each ability, the Spell4 id of each press it sent in order, and
/// the bytes read beyond the last frame.
pub type Sweep {
  Sweep(rows: List(Row), pressed: List(Int), have: BitArray)
}

/// How many bag slots the seat's entry holds: the abilities and the innate.
pub fn bag_slots(entry _entry: List(Frame)) -> Int {
  panic as "built in a later commit"
}

/// How long the bot waits after a press before the next, in milliseconds: the longest cast
/// time and cooldown of the class's raw rows and a margin.
pub fn wait_ms(abilities _abilities: List(Expected)) -> Int {
  panic as "built in a later commit"
}

/// Presses each ability of the class once, and the second press of those that hold a cooldown.
pub fn sweep(
  seat _seat: Seat,
  have _have: BitArray,
  abilities _abilities: List(Expected),
) -> Sweep {
  panic as "built in a later commit"
}

/// The rows as the gate reads them.
pub fn lines(rows _rows: List(Row)) -> List(gate.Line) {
  panic as "built in a later commit"
}

/// The rows as the table a person reads.
pub fn table(rows _rows: List(Row)) -> String {
  panic as "built in a later commit"
}

/// What the work gives and how long it took on the real clock, in milliseconds: the wall time
/// the check part reports.
pub fn timed(work _work: fn() -> a) -> #(a, Int) {
  panic as "built in a later commit"
}
